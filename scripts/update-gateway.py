#!/usr/bin/env python3
import json
from pathlib import Path
import re
from shutil import copyfileobj
import subprocess
from tempfile import TemporaryDirectory
from urllib.request import urlopen
from zipfile import ZipFile


BASE_URL = "https://download2.interactivebrokers.com/installers/ibgateway"
PINS = Path(__file__).resolve().parents[1] / "packages/gateway-sources.json"


def read_version(channel):
    url = f"{BASE_URL}/{channel}-standalone/version.json"
    with urlopen(url, timeout=30) as response:
        body = response.read().decode("utf-8")
    match = re.fullmatch(rf"\s*ibgateway{channel}_callback\((.+)\);?\s*", body, re.DOTALL)
    if not match:
        raise ValueError(f"Unexpected version metadata at {url}")
    version = json.loads(match.group(1))["buildVersion"]
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)+[a-z]*", version):
        raise ValueError(f"Unexpected {channel} version: {version}")
    return version


def prefetch(url, name):
    result = subprocess.check_output(
        ["nix", "store", "prefetch-file", "--json", "--name", name, url],
        text=True,
    )
    return json.loads(result)["hash"]


def read_client_portal_pin(url):
    # The upstream ZIP uses a fixed URL with no separate version endpoint.
    # Download it afresh and parse and hash the same bytes.
    with TemporaryDirectory() as directory:
        archive = Path(directory) / "clientportal.gw.zip"
        with urlopen(url, timeout=60) as response, archive.open("wb") as output:
            copyfileobj(response, output)

        with ZipFile(archive) as bundle, bundle.open(
            "dist/ibgroup.web.core.iblink.router.clientportal.gw.jar"
        ) as jar, ZipFile(jar) as app:
            manifest = app.read("META-INF/MANIFEST.MF").decode("utf-8")

        match = re.search(r"^When-Built: (\d{4}-\d{2}-\d{2})T", manifest, re.MULTILINE)
        if not match:
            raise ValueError("Client Portal Gateway manifest has no build date")

        return {
            "version": match.group(1),
            "url": url,
            "hash": prefetch(archive.as_uri(), archive.name),
        }


def main():
    current = json.loads(PINS.read_text(encoding="utf-8"))
    updated = current.copy()
    for channel in ("stable", "latest"):
        version = read_version(channel)
        if current[channel]["version"] == version:
            print(f"{channel}: {version} is already pinned", flush=True)
            continue

        url = f"{BASE_URL}/{channel}-standalone/ibgateway-{channel}-standalone-linux-x64.sh"
        name = f"ibgateway-{channel}-{version}-linux-x64.sh"
        print(f"{channel}: fetching {version}", flush=True)
        digest = prefetch(url, name)
        if read_version(channel) != version:
            raise RuntimeError(f"The {channel} release changed while downloading it. Retry the update.")
        updated[channel] = {"version": version, "url": url, "hash": digest}

    portal = read_client_portal_pin(current["clientPortal"]["url"])
    updated["clientPortal"] = portal
    status = "already pinned" if portal == current["clientPortal"] else "updated"
    print(f"Client Portal Gateway: {portal['version']} {status}", flush=True)

    if updated != current:
        PINS.write_text(json.dumps(updated, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
