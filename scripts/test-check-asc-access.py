"""Local tests for JWT raw signature formatting (no real secrets/API calls)."""
import base64
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile

script = Path(__file__).with_name("check-asc-access.py")
spec = importlib.util.spec_from_file_location("asc_access", script)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
assert module.jwt_signature(bytes.fromhex("3006020101020102")) == b"\x00"*31+b"\x01"+b"\x00"*31+b"\x02"
for malformed in (b"", b"\x30\x02\x02\x00", bytes.fromhex("300702010102010200")):
    try:
        module.jwt_signature(malformed)
    except ValueError:
        pass
    else:
        raise AssertionError("Malformed signature accepted")
with tempfile.TemporaryDirectory() as temp:
    key = str(Path(temp)/"synthetic-key.pem")
    subprocess.run(["openssl","genpkey","-algorithm","EC","-pkeyopt","ec_paramgen_curve:P-256","-out",key],
                   check=True, capture_output=True)
    os.environ["ASC_ISSUER_ID"] = "synthetic-test-issuer"
    os.environ["ASC_KEY_ID"] = "SYNTHETIC1"
    parts = module.token(key).split(".")
    assert len(parts) == 3
    def b64decode(value): return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))
    assert json.loads(b64decode(parts[0]))["alg"] == "ES256"
    assert json.loads(b64decode(parts[1]))["aud"] == "appstoreconnect-v1"
    assert len(b64decode(parts[2])) == 64
print("Credential-free signing preflight tests passed.")
