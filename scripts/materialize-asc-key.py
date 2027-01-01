"""Write a downloaded ASC .p8 file from a protected CI secret.

Accepts PEM text or the Base64 representation of the *file contents*. An iOS
Shortcut can encode a selected file without coercing it to its display name.
Never print any input, decoded value or exception details.
"""
import base64
import binascii
import os
from pathlib import Path
import sys

HEADER = b"-----BEGIN PRIVATE KEY-----"
FOOTER = b"-----END PRIVATE KEY-----"


def normalize_key(value: str) -> bytes:
    value = value.strip().lstrip("\ufeff").strip()
    if not value or len(value) > 16384:
        raise ValueError("Invalid key")
    if value.startswith(HEADER.decode("ascii")):
        data = value.encode("ascii")
    else:
        try:
            data = base64.b64decode("".join(value.split()), validate=True)
        except (binascii.Error, UnicodeError, ValueError):
            raise ValueError("Invalid key") from None
    data = data.removeprefix(b"\xef\xbb\xbf").strip()
    if not data.startswith(HEADER) or not data.endswith(FOOTER):
        raise ValueError("Invalid key")
    body = b"".join(data[len(HEADER):-len(FOOTER)].split())
    if not body:
        raise ValueError("Invalid key")
    # Validate the payload alphabet and padding before canonicalizing PEM.
    base64.b64decode(body, validate=True)
    lines = [body[i:i + 64] for i in range(0, len(body), 64)]
    return b"\n".join([HEADER, *lines, FOOTER, b""])


def main() -> int:
    try:
        data = normalize_key(os.environ["ASC_PRIVATE_KEY"])
        path = Path(sys.argv[1])
        # Exclusive creation prevents overwriting any existing file.
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(data)
    except (KeyError, IndexError, OSError, ValueError):
        print("ASC_PRIVATE_KEY must be PEM text or Base64 of the complete .p8 file, not its name or ID.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
