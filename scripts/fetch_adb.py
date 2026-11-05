#!/usr/bin/env python3
"""Fetch the pinned official ADB archives, or verify the offline cache."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
RESOURCE_DIR = ROOT / "resources" / "adb"


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify-only", action="store_true", help="Check cached files without downloading")
    args = parser.parse_args()
    manifest = json.loads((RESOURCE_DIR / "manifest.json").read_text(encoding="utf-8"))
    for name, entry in manifest.items():
        if Path(name).name != name or not name.endswith(".zip"):
            raise ValueError("Invalid archive filename in manifest")
        destination = RESOURCE_DIR / name
        if destination.is_file() and sha256(destination) == entry["sha256"]:
            print(f"Verified {name}")
            continue
        if args.verify_only:
            raise RuntimeError(f"Missing or invalid archive: {destination}")
        url = urllib.parse.urlparse(entry["url"])
        if url.scheme != "https" or url.hostname != "dl.google.com":
            raise ValueError("ADB archives must come from the official HTTPS repository")
        print(f"Downloading {name} from {entry['url']}", flush=True)
        temporary = None
        try:
            with tempfile.NamedTemporaryFile(dir=RESOURCE_DIR, suffix=".part", delete=False) as stream:
                temporary = Path(stream.name)
                with urllib.request.urlopen(entry["url"], timeout=90) as response:
                    while True:
                        chunk = response.read(1024 * 1024)
                        if not chunk:
                            break
                        stream.write(chunk)
            if temporary.stat().st_size != entry["bytes"] or sha256(temporary) != entry["sha256"]:
                raise RuntimeError(f"Checksum or size mismatch: {name}")
            os.replace(temporary, destination)
            temporary = None
            print(f"Verified {name}")
        finally:
            if temporary is not None:
                temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
