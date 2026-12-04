#!/usr/bin/env python3
"""Hosted-only download of the exact public WAT v0.12.0 asset, never execute."""
import argparse
import hashlib
from pathlib import Path
import platform
import urllib.parse
import urllib.request

PINS = {
    "arm64": ("wat_server-arm64-macos.zip", 1542579,
              "8eb5135485c562c7d9ea7f878cbcdb369d706458c67768cac9e5d5c3037a11a7"),
    "x86_64": ("wat_server-x86_64-macos.zip", 1599539,
               "a805792a9bfab3b6c28e451bc739c44b09f5423a28171a3c649d370628ebac97"),
}
HOSTS = {"github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"}


def check_url(url):
    parsed = urllib.parse.urlsplit(url)
    if (parsed.scheme != "https" or parsed.hostname not in HOSTS
            or parsed.username is not None or parsed.password is not None
            or parsed.port not in (None, 443)):
        raise ValueError("redirect outside the pinned HTTPS release service")


class RestrictedRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        check_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if platform.system() != "Darwin" or platform.machine() not in PINS:
        raise SystemExit("unsupported hosted macOS architecture")
    name, length, digest = PINS[platform.machine()]
    url = f"https://github.com/g-plane/wasm-language-tools/releases/download/v0.12.0/{name}"
    check_url(url)
    opener = urllib.request.build_opener(RestrictedRedirect())
    with opener.open(urllib.request.Request(url, headers={"User-Agent": "CrossKit-hosted-WAT-probe"}), timeout=30) as response:
        check_url(response.geturl())
        data = response.read(length + 1)
        if len(data) != length or response.read(1):
            raise SystemExit("unexpected pinned archive length")
    if hashlib.sha256(data).hexdigest() != digest:
        raise SystemExit("pinned archive SHA-256 mismatch")
    with args.output.open("xb") as file:
        file.write(data)
    print(f"Verified publisher archive {name}: {length} bytes, SHA-256 {digest}")


if __name__ == "__main__":
    main()
