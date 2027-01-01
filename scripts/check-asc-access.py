"""Read-only App Store Connect signing preflight. Never logs credentials,
JWTs, account IDs, response bodies or signing assets."""
import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BUNDLE = "app.therefuel.Refuel"
ORIGIN = "https://api.appstoreconnect.apple.com"


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def jwt_signature(der):
    # P-256 ECDSA DER signature -> JWT's fixed-width R || S.
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise ValueError("Invalid ECDSA signature")
    offset, parts = 2, []
    for _ in range(2):
        if offset + 2 > len(der) or der[offset] != 0x02:
            raise ValueError("Invalid integer")
        n = der[offset + 1]
        end = offset + 2 + n
        if not 1 <= n <= 33 or end > len(der):
            raise ValueError("Invalid integer length")
        raw = der[offset + 2:end]
        parts.append(int.from_bytes(raw, "big").to_bytes(32, "big"))
        offset = end
    if offset != len(der):
        raise ValueError("Unexpected signature length")
    return b"".join(parts)


def token(key_path):
    now = int(time.time())
    header = {"alg": "ES256", "kid": os.environ["ASC_KEY_ID"], "typ": "JWT"}
    payload = {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 120, "aud": "appstoreconnect-v1"}
    msg = ".".join(b64(json.dumps(x, separators=(",", ":")).encode()) for x in (header, payload))
    sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path],
                         input=msg.encode("ascii"), capture_output=True, check=True).stdout
    return msg + "." + b64(jwt_signature(sig))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def get(path, args, bearer, label):
    query = urllib.parse.urlencode(args)
    req = urllib.request.Request(ORIGIN + path + ("?" + query if query else ""), headers={
        "Authorization": "Bearer " + bearer, "Accept": "application/json"
    })
    try:
        with urllib.request.build_opener(NoRedirect()).open(req, timeout=30) as result:
            return json.loads(result.read(1_000_000))["data"]
    except urllib.error.HTTPError as err:
        print(f"Apple API {label}: HTTP {err.code}.", file=sys.stderr)
        if err.code == 401:
            print("Verify the issuer ID, key ID and private key belong to the same active Team Key.", file=sys.stderr)
        elif err.code == 403:
            print("The key lacks permission for this endpoint. Review the Team Key role and signing permissions.", file=sys.stderr)
        else:
            print("The Apple API request failed; no response details printed.", file=sys.stderr)
        raise SystemExit(1) from None
    except (urllib.error.URLError, TimeoutError, ValueError, KeyError):
        print(f"Apple API {label}: could not complete the check.", file=sys.stderr)
        raise SystemExit(1) from None


def main():
    try:
        bearer = token(sys.argv[1])
        apps = get("/v1/apps", {"filter[bundleId]": BUNDLE, "limit": 1}, bearer, "app record")
        if not any(item.get("attributes", {}).get("bundleId") == BUNDLE for item in apps):
            print("The Team Key cannot see the matching App Store Connect record. Verify the selected Apple team and bundle ID.", file=sys.stderr)
            return 1
        print("Apple API: matching app record found.")
        identifiers = get("/v1/bundleIds", {"filter[identifier]": BUNDLE, "limit": 1}, bearer, "registered bundle ID")
        if not any(item.get("attributes", {}).get("identifier") == BUNDLE for item in identifiers):
            print("The Team Key cannot see the registered App ID. Verify that the explicit App ID is registered under this Apple team.", file=sys.stderr)
            return 1
        print("Apple API: registered bundle ID is visible.")
        # A successful list proves read access, not create/sign authorization.
        get("/v1/certificates", {"fields[certificates]": "certificateType", "limit": 1}, bearer, "signing certificate read")
        print("Apple API: signing certificate read is permitted. Creation and Xcode signing permissions are checked by the archive operation.")
        return 0
    except (KeyError, IndexError, ValueError, OSError, subprocess.CalledProcessError, OverflowError):
        print("Unable to generate the Apple API authorization token with this key.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
