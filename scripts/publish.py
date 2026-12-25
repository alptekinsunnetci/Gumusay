#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Publishes the draft release that the Build workflow made for a tag, and
commits its Homebrew cask to Casks/. Runs on any system with Python 3.

    GITHUB_TOKEN=… python scripts/publish.py

The version comes from the file VERSION. The token needs write access to the
contents of the repository.
"""
import base64
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
API = "https://api.github.com/repos/alptekinsunnetci"
TOKEN = os.environ.get("GITHUB_TOKEN", "").strip()


def call(method, path, body=None):
    request = urllib.request.Request(
        f"{API}/{path}",
        method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={
            "Authorization": f"Bearer {TOKEN}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "gumusay-publish",
        },
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def fill(cask, version, sha256, notarized):
    """A notarized app opens without the parts between "# {not notarized" and
    "# }"; for others only these two lines go."""
    part = re.compile(r"  # \{not notarized\n(.*?)  # \}\n", re.S)
    cask = part.sub("" if notarized else r"\1", cask)
    cask = re.sub(r"\n{3,}", "\n\n", cask).replace("\n\nend\n", "\nend\n")
    return cask.replace("__VERSION__", version).replace("__SHA256__", sha256)


def main():
    if not TOKEN:
        sys.exit("GITHUB_TOKEN is not set")
    version = (ROOT / "VERSION").read_text().strip()
    image = f"Gumusay-{version}.dmg"

    release = next((r for r in call("GET", "Gumusay/releases") if r["tag_name"] == f"v{version}"), None)
    if not release:
        sys.exit(f"no draft for v{version}; push the tag and wait for the Build workflow")
    assets = {asset["name"]: asset for asset in release["assets"]}
    if not {image, "SHA256SUMS.txt"} <= assets.keys():
        sys.exit(f"v{version} lacks {image} or SHA256SUMS.txt")
    sha256 = (assets[image].get("digest") or "").removeprefix("sha256:")
    if not re.fullmatch(r"[0-9a-f]{64}", sha256):
        sys.exit(f"GitHub reports no SHA-256 for {image}")

    if release["draft"]:
        release = call("PATCH", f"Gumusay/releases/{release['id']}", {"draft": False, "make_latest": "true"})
        print("published:", release["html_url"])

    cask = (ROOT / "resources/gumusay.rb").read_text("utf-8")
    cask = fill(cask, version, sha256, notarized="notarization.json" in assets)
    path = "Gumusay/contents/Casks/gumusay.rb"
    change = {"message": f"gumusay {version}", "content": base64.b64encode(cask.encode()).decode()}
    try:
        current = call("GET", path)
        if base64.b64decode(current["content"]).decode() == cask:
            print("the cask is up to date")
            return
        change["sha"] = current["sha"]
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
    print("cask:", call("PUT", path, change)["commit"]["html_url"])


if __name__ == "__main__":
    main()
