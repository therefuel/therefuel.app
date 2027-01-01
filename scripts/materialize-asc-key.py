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
        raise ValueError("empty or oversized input")
    if value.startswith(HEADER.decode("ascii")):
        try:
            data = value.encode("ascii")
        except UnicodeError:
            raise ValueError("non-ASCII characters in raw PEM") from None
    else:
        try:
            data = base64.b64decode("".join(value.split()), validate=True)
        except (binascii.Error, UnicodeError, ValueError):
            raise ValueError("input is neither raw PEM nor valid outer Base64") from None
    data = data.removeprefix(b"\xef\xbb\xbf").strip()
    if not data.startswith(HEADER):
        raise ValueError("PEM header not detected")
    if not data.endswith(FOOTER):
        raise ValueError("PEM footer not detected")
    body = b"".join(data[len(HEADER):-len(FOOTER)].split())
    if not body:
        raise ValueError("PEM payload is empty")
    # Validate the payload alphabet and padding before canonicalizing PEM.
    try:
        base64.b64decode(body, validate=True)
    except (binascii.Error, ValueError):
        raise ValueError("PEM payload is not valid Base64") from None
    lines = [body[i:i + 64] for i in range(0, len(body), 64)]
    return b"\n".join([HEADER, *lines, FOOTER, b""])


def main() -> int:
    try:
        data = normalize_key(os.environ["ASC_PRIVATE_KEY"])
        path = Path(sys.argv[1])
        # Exclusive creation prevents overwriting any existing file.
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(data)
    except ValueError as exc:
        # Only emit fixed diagnostic labels, never arbitrary exception text.
        allowed = {"empty or oversized input", "non-ASCII characters in raw PEM",
                   "input is neither raw PEM nor valid outer Base64",
                   "PEM header not detected", "PEM footer not detected",
                   "PEM payload is empty", "PEM payload is not valid Base64"}
        reason = str(exc) if str(exc) in allowed else "unexpected normalization error"
        print("ASC_PRIVATE_KEY diagnostic: " + reason, file=sys.stderr)
        return 1
    except OSError:
        print("ASC_PRIVATE_KEY diagnostic: could not create protected key file", file=sys.stderr)
        return 1
    except (KeyError, IndexError):
        print("ASC_PRIVATE_KEY must be PEM text or Base64 of the complete .p8 file, not its name or ID.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
