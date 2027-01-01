"""Portable setup tests: synthetic key, mocked network/secret writes."""
import base64
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("setup_asc", Path(__file__).with_name("setup-asc.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def expect_failure(func, *args):
    try:
        func(*args)
    except module.SetupError:
        return
    raise AssertionError("Expected SetupError")


def decode(segment):
    return base64.urlsafe_b64decode(segment + "=" * (-len(segment) % 4))


with tempfile.TemporaryDirectory() as tmp:
    key = Path(tmp) / "test.p8"
    subprocess.run(["openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256",
                    "-out", str(key)], check=True, capture_output=True)
    pem = key.read_bytes()
    assert module.normalize_key(pem) == pem
    assert module.normalize_key(pem.replace(b"\n", b" ")) == pem
    assert module.normalize_key(base64.b64encode(pem)) == pem
    for invalid in (b"", b"AuthKey_EXAMPLE.p8", b"-----BEGIN PRIVATE KEY-----\ninvalid!\n-----END PRIVATE KEY-----"):
        expect_failure(module.normalize_key, invalid)
    cli = ["--bundle-id", "com.example.sample", "--team-id", "SYNTHETIC1",
           "--key-id", "SYNTHETIC2", "--issuer-id", "00000000-0000-4000-8000-000000000000",
           "--key-file", str(key)]
    args = module.parse_args(cli)
    header, claims, sig = module.token(key, args.key_id, args.issuer_id).split(".")
    assert json.loads(decode(header))["kid"] == args.key_id
    assert json.loads(decode(claims))["iss"] == args.issuer_id
    assert len(decode(sig)) == 64

    def apple(path, query, bearer, label):
        if path == "/v1/apps":
            assert query["filter[bundleId]"] == args.bundle_id
            return [{"attributes": {"bundleId": args.bundle_id}}]
        if path == "/v1/bundleIds":
            assert query["filter[identifier]"] == args.bundle_id
            return [{"attributes": {"identifier": args.bundle_id}}]
        assert path == "/v1/certificates"
        return []

    captured = io.StringIO()
    with patch.object(module, "apple_get", side_effect=apple), patch.object(module, "apply_secrets") as apply, contextlib.redirect_stdout(captured):
        assert module.main(cli) == 0
        apply.assert_not_called()
    assert pem.decode() not in captured.getvalue() and "Check-only" in captured.getvalue()

    opts = cli + ["--repo", "example/mobile", "--environment", "beta", "--release-branch", "release/internal", "--apply"]
    args = module.parse_args(opts)
    environment = {"deployment_branch_policy": {"custom_branch_policies": True, "protected_branches": False},
                   "protection_rules": [{"type": "required_reviewers", "reviewers": [{"type": "User"}]}]}
    policy = {"total_count": 1, "branch_policies": [{"name": args.release_branch, "type": "branch"}]}
    with patch.object(module, "github_get", side_effect=[environment, policy]), patch.object(module, "execute", return_value=b"") as exec_mock, contextlib.redirect_stdout(io.StringIO()):
        module.apply_secrets(args, pem)
        calls = exec_mock.call_args_list
        assert len(calls) == 4
        assert [call.args[0][3] for call in calls] == ["APPLE_TEAM_ID", "ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY"]
        assert calls[-1].kwargs["data"] == pem
        assert pem.decode() not in " ".join(calls[-1].args[0])
        assert all("github.com/example/mobile" in call.args[0] for call in calls)
    with patch.object(module, "github_get", side_effect=[environment, {"total_count": 2, "branch_policies": policy["branch_policies"]}]), patch.object(module, "execute") as exec_mock:
        expect_failure(module.apply_secrets, args, pem)
        exec_mock.assert_not_called()
    with patch.object(module, "github_get", side_effect=[dict(environment, protection_rules=[]), policy]), patch.object(module, "execute") as exec_mock:
        expect_failure(module.apply_secrets, args, pem)
        exec_mock.assert_not_called()

print("Portable setup tests passed (synthetic key and mocked remote operations only).")
