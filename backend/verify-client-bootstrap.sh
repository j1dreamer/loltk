#!/usr/bin/env bash
set -Eeuo pipefail

base_url="${1:-http://103.232.122.74:8089}"
base_url="${base_url%/}"
expected_http_base="${EXPECTED_GAME_HTTP_BASE:-$base_url}"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

fetch_200() {
  local url="$1" output="$2" status
  status="$(curl --silent --show-error --max-time 20 --output "$output" --write-out '%{http_code}' "$url")"
  if [[ "$status" != 200 ]]; then
    echo "FAIL HTTP $status: $url" >&2
    exit 1
  fi
  echo "PASS HTTP 200: $url ($(wc -c < "$output") bytes)"
}

fetch_200 "$base_url/healthz" "$tmp_dir/health"
fetch_200 "$base_url/server_apk.xml" "$tmp_dir/server.xml"
fetch_200 "$base_url/patch/notice.txt" "$tmp_dir/notice.txt"
fetch_200 "$base_url/patch/patch.xml" "$tmp_dir/patch.xml"

python3 - "$base_url" "$expected_http_base" "$tmp_dir/server.xml" "$tmp_dir/patch.xml" <<'PY'
import sys
import urllib.request
import xml.etree.ElementTree as ET
import zlib

base, expected_http_base, server_path, manifest_path = sys.argv[1:]

def check_head(url):
    request = urllib.request.Request(
        url,
        method="HEAD",
        headers={"User-Agent": "TTYX-bootstrap-check/1"},
    )
    with urllib.request.urlopen(request, timeout=20) as response:
        assert response.status == 200, f"HEAD {url}: HTTP {response.status}"
        length = response.headers.get("Content-Length")
        assert length is not None and int(length) > 0, f"HEAD {url}: missing/invalid Content-Length"
        body = response.read()
        assert body == b"", f"HEAD {url}: response unexpectedly has a body ({len(body)} bytes)"
        print(f"PASS HEAD 200: {url} (Content-Length {length}; empty body)")

for path in ("/server_apk.xml", "/patch/notice.txt", "/patch/patch.xml"):
    check_head(base + path)

server = ET.parse(server_path).getroot()
rows = server.findall("r")
assert len(rows) == 1, f"expected one game server, found {len(rows)}"
row = rows[0]
assert row.get("url") == "103.232.122.74", f"unexpected game IP: {row.get('url')}"
assert row.get("port") == "8902", f"unexpected game port: {row.get('port')}"
assert row.get("noticeUrl") == expected_http_base + "/patch/notice.txt", f"notice URL is not the expected direct HTTP origin: {row.get('noticeUrl')}"
assert row.get("patchproxy") == expected_http_base + "/patch/patch.xml", f"patch URL is not the expected direct HTTP origin: {row.get('patchproxy')}"
print(f"PASS server list: game TCP {row.get('url')}:{row.get('port')}; update URLs use {expected_http_base}")

manifest = ET.parse(manifest_path).getroot()
versions = manifest.findall("version")
assert [v.get("value") for v in versions] == ["2.4.51", "2.4.52"], "unexpected patch chain"
for version in versions:
    patch = version.find("patchfile")
    assert patch is not None
    path = patch.get("url", "")
    assert path.startswith("/patch/patch.xml?file=cn."), f"unexpected patch path: {path}"
    url = base + path
    check_head(url)
    req = urllib.request.Request(url, headers={"User-Agent": "TTYX-bootstrap-check/1"})
    with urllib.request.urlopen(req, timeout=20) as response:
        data = response.read()
        assert response.status == 200
    size = int(patch.get("size", "-1"))
    crc = f"{zlib.crc32(data):08X}"
    assert len(data) == size, f"{version.get('value')}: size {len(data)} != {size}"
    assert crc == patch.get("crc", "").upper(), f"{version.get('value')}: CRC {crc} != {patch.get('crc')}"
    print(f"PASS patch {version.get('value')}: {size} bytes CRC {crc}")
print("PASS direct HTTP client update chain")
PY
