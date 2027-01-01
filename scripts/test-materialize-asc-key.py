"""Credential-free tests for the ASC secret input format."""
import base64
import importlib.util
from pathlib import Path
import tempfile
import subprocess
import os
import sys

script = Path(__file__).with_name("materialize-asc-key.py")
spec = importlib.util.spec_from_file_location("asc_key", script)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

# Synthetic placeholder for format tests; never a real credential.
pem = b"-----BEGIN PRIVATE KEY-----\nc3ludGhldGljLXBsYWNlaG9sZGVy\n-----END PRIVATE KEY-----\n"
encoded = base64.b64encode(pem).decode()
assert module.normalize_key(pem.decode()) == pem
assert module.normalize_key(encoded) == pem
assert module.normalize_key("\n".join(encoded[i:i + 20] for i in range(0, len(encoded), 20))) == pem
assert module.normalize_key("\ufeff" + pem.decode().replace("\n", " ")) == pem
assert module.normalize_key(pem.decode().replace("\n", "\r")) == pem
assert module.normalize_key(pem.decode().replace("\n", "")) == pem
for invalid in ("AuthKey_EXAMPLE.p8", base64.b64encode(b"AuthKey_EXAMPLE.p8").decode(), "1234567890", "not-base64!"):
    try:
        module.normalize_key(invalid)
    except ValueError:
        pass
    else:
        raise AssertionError("Malformed key input accepted")
with tempfile.TemporaryDirectory() as tmp:
    out = Path(tmp) / "key.p8"
    env = dict(os.environ, ASC_PRIVATE_KEY=encoded)
    result = subprocess.run([sys.executable, str(script), str(out)], env=env, capture_output=True)
    assert result.returncode == 0 and out.read_bytes() == pem
    assert out.stat().st_mode & 0o777 == 0o600
    assert result.stdout == b"" and result.stderr == b""
    result = subprocess.run([sys.executable, str(script), str(out)], env=env, capture_output=True)
    assert result.returncode != 0
print("ASC input format tests passed (synthetic material only).")
