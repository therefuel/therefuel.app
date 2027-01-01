#!/usr/bin/env python3
"""Portable App Store Connect Team Key preflight and optional GitHub setup.

Python 3.9+, OpenSSL; GitHub CLI only for --apply. No project checkout needed.
Never writes secrets by default or prints private keys, JWTs, or API bodies.
"""
import argparse
import base64
import binascii
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

HEADER = b"-----BEGIN PRIVATE KEY-----"
FOOTER = b"-----END PRIVATE KEY-----"
APPLE = "https://api.appstoreconnect.apple.com"


class SetupError(Exception):
    """Fixed, non-secret diagnostic."""


def normalize_key(raw):
    data = raw.strip().removeprefix(b"\xef\xbb\xbf").strip()
    if not data or len(data) > 16384:
        raise SetupError("Empty or oversized key file.")
    if not data.startswith(HEADER):
        try:
            data = base64.b64decode(b"".join(data.split()), validate=True)
        except (binascii.Error, ValueError):
            raise SetupError("Input is neither raw PEM nor valid outer Base64.") from None
    data = data.removeprefix(b"\xef\xbb\xbf").strip()
    if not data.startswith(HEADER) or not data.endswith(FOOTER):
        raise SetupError("Complete PEM header and footer required.")
    body = b"".join(data[len(HEADER):-len(FOOTER)].split())
    try:
        if not body or not base64.b64decode(body, validate=True):
            raise ValueError()
    except (binascii.Error, ValueError):
        raise SetupError("PEM payload is empty or invalid Base64.") from None
    return b"\n".join([HEADER, *(body[i:i + 64] for i in range(0, len(body), 64)), FOOTER, b""])


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def raw_signature(der):
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise SetupError("Unexpected ECDSA signature format.")
    offset, parts = 2, []
    for _ in range(2):
        if offset + 2 > len(der) or der[offset] != 2:
            raise SetupError("Unexpected ECDSA signature format.")
        length = der[offset + 1]
        end = offset + 2 + length
        if not 1 <= length <= 33 or end > len(der):
            raise SetupError("Unexpected ECDSA signature format.")
        integer = der[offset + 2:end]
        if integer[0] & 0x80:
            raise SetupError("Unexpected ECDSA signature format.")
        try:
            parts.append(int.from_bytes(integer, "big").to_bytes(32, "big"))
        except OverflowError:
            raise SetupError("Expected a P-256 key.") from None
        offset = end
    if offset != len(der):
        raise SetupError("Unexpected ECDSA signature format.")
    return b"".join(parts)


def execute(args, *, data=None, label):
    try:
        result = subprocess.run(args, input=data, capture_output=True, timeout=60, check=False)
    except (OSError, subprocess.TimeoutExpired):
        raise SetupError(label + " failed or timed out.") from None
    if result.returncode:
        # Never forward subprocess output: it can contain sensitive material.
        raise SetupError(label + " failed.") from None
    return result.stdout


def token(key_path, key_id, issuer_id):
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": issuer_id, "iat": now, "exp": now + 120, "aud": "appstoreconnect-v1"}
    msg = ".".join(b64url(json.dumps(x, separators=(",", ":")).encode()) for x in (header, claims))
    sig = execute(["openssl", "dgst", "-sha256", "-sign", str(key_path), "-passin", "pass:"],
                  data=msg.encode("ascii"), label="JWT signature")
    return msg + "." + b64url(raw_signature(sig))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def apple_get(path, query, bearer, label):
    req = urllib.request.Request(APPLE + path + "?" + urllib.parse.urlencode(query),
                                 headers={"Authorization": "Bearer " + bearer, "Accept": "application/json"})
    try:
        with urllib.request.build_opener(NoRedirect()).open(req, timeout=30) as response:
            result = json.loads(response.read(1_000_000))["data"]
            if not isinstance(result, list):
                raise ValueError()
            return result
    except urllib.error.HTTPError as err:
        hint = {401: "Verify the matching active key, issuer and private file.",
                403: "Review Team Key permissions."}.get(err.code, "Review Apple API availability.")
        raise SetupError(f"Apple {label}: HTTP {err.code}. {hint}") from None
    except (OSError, ValueError, KeyError, TypeError):
        raise SetupError(f"Apple {label}: request failed.") from None


def preflight(args, key_path):
    execute(["openssl", "pkey", "-in", str(key_path), "-passin", "pass:", "-noout"],
            label="OpenSSL private key validation")
    print("Private key passed OpenSSL validation.")
    bearer = token(key_path, args.key_id, args.issuer_id)
    for path, field, label in (("/v1/apps", "bundleId", "app record"),
                                ("/v1/bundleIds", "identifier", "registered bundle ID")):
        rows = apple_get(path, {f"filter[{field}]": args.bundle_id, "limit": 1}, bearer, label)
        if not any(isinstance(row, dict) and row.get("attributes", {}).get(field) == args.bundle_id for row in rows):
            raise SetupError(f"Apple {label}: matching bundle ID not found.")
        print(f"Apple {label}: matching record found.")
    apple_get("/v1/certificates", {"fields[certificates]": "certificateType", "limit": 1},
              bearer, "certificate read permission")
    print("Apple certificate read permission confirmed.")
    print("Read-only checks passed. Team ID association and distribution signing still require Xcode verification.")


def github_get(path):
    data = execute(["gh", "api", "--hostname", "github.com", path], label="GitHub environment inspection")
    try:
        result = json.loads(data)
        if not isinstance(result, dict):
            raise ValueError()
        return result
    except ValueError:
        raise SetupError("GitHub environment inspection returned an unexpected response.") from None


def check_environment(args):
    path = f"repos/{args.repo}/environments/{urllib.parse.quote(args.environment, safe='')}"
    env = github_get(path)
    policy = env.get("deployment_branch_policy") or {}
    if not policy.get("custom_branch_policies") or policy.get("protected_branches"):
        raise SetupError("Environment must restrict deployments to an explicitly selected release branch.")
    rules = github_get(path + "/deployment-branch-policies?per_page=100")
    branches = rules.get("branch_policies", [])
    if rules.get("total_count") != 1 or len(branches) != 1 or branches[0].get("name") != args.release_branch or branches[0].get("type") != "branch":
        raise SetupError("Environment must allow exactly the specified branch, without tags or wildcard rules.")
    if not any(rule.get("type") == "required_reviewers" and rule.get("reviewers") for rule in env.get("protection_rules", [])):
        raise SetupError("Required environment reviewers are not configured. Do not store this key until protected.")
    print("GitHub environment branch and reviewer checks passed.")


def apply_secrets(args, pem):
    check_environment(args)
    values = (("APPLE_TEAM_ID", args.team_id.encode("ascii")),
              ("ASC_KEY_ID", args.key_id.encode("ascii")),
              ("ASC_ISSUER_ID", args.issuer_id.encode("ascii")),
              ("ASC_PRIVATE_KEY", pem))
    for name, value in values:
        try:
            execute(["gh", "secret", "set", name, "--app", "actions",
                     "--repo", "github.com/" + args.repo, "--env", args.environment],
                    data=value, label=f"Setting {name}")
        except SetupError:
            raise SetupError(f"Setting {name} failed. Earlier secrets may have been updated. Do not deploy; correct and rerun all four.") from None
        print(f"Updated environment secret: {name}")
    print("Four environment secrets configured. No workflow was triggered by this tool.")


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle-id", required=True)
    parser.add_argument("--team-id", required=True)
    parser.add_argument("--key-id", required=True)
    parser.add_argument("--issuer-id", required=True)
    parser.add_argument("--key-file", required=True, type=Path, help="Path to local .p8 file, never key text")
    parser.add_argument("--repo", help="GitHub.com owner/repository")
    parser.add_argument("--environment", help="Existing protected environment name")
    parser.add_argument("--release-branch", help="Exact allowed release branch")
    parser.add_argument("--apply", action="store_true", help="Explicitly write four environment secrets after checks")
    args = parser.parse_args(argv)
    if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", args.bundle_id):
        parser.error("Provide a valid explicit bundle ID.")
    if not all(re.fullmatch(r"[A-Z0-9]{10}", v) for v in (args.team_id, args.key_id)):
        parser.error("Team ID and Key ID must each be 10 uppercase letters/digits.")
    if not re.fullmatch(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", args.issuer_id):
        parser.error("Issuer ID must be a UUID.")
    if args.apply:
        if not args.repo or not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", args.repo):
            parser.error("--apply requires --repo owner/repository.")
        if not args.environment or args.environment.startswith("-") or not args.release_branch or any(x in args.release_branch for x in "*?[]"):
            parser.error("--apply requires an existing --environment and exact --release-branch.")
    return args


def main(argv=None):
    args = parse_args(argv)
    try:
        with args.key_file.open("rb") as source:
            pem = normalize_key(source.read(16385))
        with tempfile.TemporaryDirectory(prefix="asc-setup-") as temp:
            path = Path(temp) / "AuthKey.p8"
            with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as file:
                file.write(pem)
            preflight(args, path)
        if args.apply:
            apply_secrets(args, pem)
        else:
            print("Check-only mode: no GitHub secrets or settings changed.")
        return 0
    except SetupError as err:
        print(str(err), file=sys.stderr)
        return 1
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        print("Unable to complete setup; verify the local key and required tools.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
