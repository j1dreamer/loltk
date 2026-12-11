#!/usr/bin/env bash
set -Eeuo pipefail

core_root="${CORE_ROOT:-/opt/ttyx/Server}"
wine_prefix="${WINEPREFIX:-/var/lib/ttyx-wine/prefix}"
log_dir="${LOG_DIR:-/var/log/ttyx-wine}"
xvfb_runner="${XVFB_RUN:-xvfb-run}"
wine_bin="${WINE_BIN:-wine}"
wineserver_bin="${WINESERVER_BIN:-wineserver}"

for command_name in "$wine_bin" "$wineserver_bin" "$xvfb_runner"; do
  command -v "$command_name" >/dev/null 2>&1 || {
    echo "Required command not found: $command_name" >&2
    exit 2
  }
done

[[ -f "$core_root/coreconfig.xml" ]] || { echo "Missing $core_root/coreconfig.xml" >&2; exit 2; }
for item in \
  "serverlog:hp_serverlog.exe" \
  "servermanager:hp_servermanager.exe" \
  "servermail:hp_servermail.exe" \
  "servergateway:hp_servergateway.exe" \
  "serverbattle:hp_serverbattle.exe"; do
  component="${item%%:*}"
  executable="${item##*:}"
  [[ -d "$core_root/$component" && -f "$core_root/bin/$executable" ]] || {
    echo "Missing component or executable: $component/$executable" >&2
    exit 2
  }
done

mkdir -p "$wine_prefix" "$log_dir"
export WINEPREFIX="$wine_prefix"
export WINEDEBUG="${WINEDEBUG:--all}"

# Match the original Windows launcher: synchronize the shared config, then start services in order.
for component in servermanager servermail serverlog servergateway serverbattle; do
  install -m 0644 "$core_root/coreconfig.xml" "$core_root/$component/coreconfig.xml"
done

pids=()
cleanup() {
  trap - EXIT INT TERM
  for pid in "${pids[@]:-}"; do kill "$pid" 2>/dev/null || true; done
  "$wineserver_bin" -k >/dev/null 2>&1 || true
  for pid in "${pids[@]:-}"; do wait "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT INT TERM

start_component() {
  local component="$1" executable="$2"
  (
    cd "$core_root/$component"
    exec "$xvfb_runner" -a "$wine_bin" "$core_root/bin/$executable"
  ) >>"$log_dir/$component.log" 2>&1 &
  local pid=$!
  pids+=("$pid")
  sleep 1
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "${component} exited during startup; inspect $log_dir/${component}.log" >&2
    return 1
  fi
}

start_component serverlog hp_serverlog.exe
start_component servermanager hp_servermanager.exe
start_component servermail hp_servermail.exe
start_component servergateway hp_servergateway.exe
start_component serverbattle hp_serverbattle.exe

echo "Wine compatibility services started. Logs: $log_dir"
set +e
wait -n "${pids[@]}"
status=$?
set -e
echo "A Wine service exited; stopping the remaining services." >&2
exit "$status"
