#!/usr/bin/env python3
import json
from pathlib import Path
import re
import subprocess
from urllib.request import urlopen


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


def main():
    current = json.loads(PINS.read_text(encoding="utf-8"))
    updated = {}
    for channel in ("stable", "latest"):
        version = read_version(channel)
        if current[channel]["version"] == version:
            updated[channel] = current[channel]
            print(f"{channel}: {version} is already pinned", flush=True)
            continue

        url = f"{BASE_URL}/{channel}-standalone/ibgateway-{channel}-standalone-linux-x64.sh"
        name = f"ibgateway-{channel}-{version}-linux-x64.sh"
        print(f"{channel}: fetching {version}", flush=True)
        fetched = subprocess.check_output(
            ["nix", "store", "prefetch-file", "--json", "--name", name, url],
            text=True,
        )
        if read_version(channel) != version:
            raise RuntimeError(f"The {channel} release changed while downloading it. Retry the update.")
        updated[channel] = {"version": version, "url": url, "hash": json.loads(fetched)["hash"]}

    if updated != current:
        PINS.write_text(json.dumps(updated, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
