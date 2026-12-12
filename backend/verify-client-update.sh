#!/usr/bin/env bash
set -Eeuo pipefail

base_url="${1:-https://loltk.teck.io.vn}"
base_url="${base_url%/}"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

curl -fsS "$base_url/game_api/server_list?verify=1" -o "$tmp_dir/server.xml"
curl -fsS "$base_url/patch/patch.xml" -o "$tmp_dir/patch.xml"
curl -fsS "$base_url/patch/notice.txt" -o "$tmp_dir/notice.txt"

python3 - "$base_url" "$tmp_dir/server.xml" "$tmp_dir/patch.xml" <<'PY'
import sys
import urllib.request
import xml.etree.ElementTree as ET
import zlib

base, server_path, manifest_path = sys.argv[1:]
server = ET.parse(server_path).getroot()
entries = server.findall("r")
assert entries, "server list has no <r> entry"
entry = entries[0]
assert entry.get("url") and entry.get("port"), "game host/port missing"
patch_proxy = entry.get("patchproxy", "")
assert patch_proxy == base + "/patch/patch.xml", f"unexpected patchproxy: {patch_proxy}"
print(f"PASS server list: {entry.get('url')}:{entry.get('port')}")

manifest = ET.parse(manifest_path).getroot()
versions = manifest.findall("version")
assert [v.get("value") for v in versions] == ["2.4.51", "2.4.52"], "patch chain must end at client build 2.4.52"
for version in versions:
    files = version.findall("patchfile")
    assert len(files) == 1, f"expected one patch file in {version.get('value')}"
    patch = files[0]
    url = base + patch.get("url", "")
    with urllib.request.urlopen(url, timeout=15) as response:
        data = response.read()
        assert response.status == 200
    size = int(patch.get("size", "-1"))
    crc = f"{zlib.crc32(data):08X}"
    assert len(data) == size, f"{url}: size {len(data)} != {size}"
    assert crc == patch.get("crc", "").upper(), f"{url}: CRC {crc} != {patch.get('crc')}"
    print(f"PASS patch {version.get('value')}: {size} bytes CRC {crc}")
print("PASS notice route returned HTTP 200")
PY