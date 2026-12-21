#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Script: runner/splice-instrument-daw.sh
# Purpose: Launch any Linux DAW (e.g. REAPER) with the patched Wine-WinRT 11.0
#          runtime, DXVK/WebView2 flags, and synced Splice prefix DLLs.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------
set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "Usage: splice-instrument-daw <daw-command> [args...]" >&2
  echo "Example: splice-instrument-daw reaper" >&2
  exit 1
fi

DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/splice-instruments"
WINEPREFIX="${WINEPREFIX:-$DATA_DIR}"
SHARE_DIR="${SPLICE_SHARE_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
WINE_ROOT="${WINE_ROOT:-}"

synchronize_patched_system_dlls() {
  local system32_dir="${WINEPREFIX}/drive_c/windows/system32"
  if [[ -z "$WINE_ROOT" || ! -d "$system32_dir" || ! -w "$system32_dir" ]]; then
    return 0
  fi

  local dll_name source_dll target_dll staging_dll
  for dll_name in ntdll.dll ole32.dll; do
    source_dll="${WINE_ROOT}/lib/wine/x86_64-windows/${dll_name}"
    target_dll="${system32_dir}/${dll_name}"
    if [[ ! -f "$source_dll" ]]; then
      continue
    fi
    if [[ ! -f "$target_dll" ]] || ! cmp -s "$source_dll" "$target_dll"; then
      staging_dll="${target_dll}.tmp.$$"
      cp -f "$source_dll" "$staging_dll"
      chmod 0644 "$staging_dll"
      mv -f "$staging_dll" "$target_dll"
    fi
  done
}

ensure_yabridge_configuration() {
  local seed_toml="${SHARE_DIR}/seed-config/yabridge.toml"
  if [[ ! -f "$seed_toml" ]]; then
    return 0
  fi

  local target_dir target_toml
  for target_dir in \
    "${HOME}/.vst3/yabridge" \
    "${HOME}/.vst3/yabridge/Splice/Splice INSTRUMENT.vst3"; do
    target_toml="${target_dir}/yabridge.toml"
    if [[ -d "$target_dir" && -w "$target_dir" && ! -f "$target_toml" ]]; then
      cp -f "$seed_toml" "$target_toml"
      chmod 0644 "$target_toml"
    fi
  done
}

WEBVIEW2_ARGS="--no-sandbox --disable-gpu-sandbox --disable-direct-composition --use-gl=angle --use-angle=d3d11 --ignore-gpu-blocklist --enable-gpu-rasterization --disable-features=RendererCodeIntegrity"

synchronize_webview2_registry_policy() {
  local webview2_reg="${SHARE_DIR}/registry-patches/03-webview2.reg"
  local system_reg="${WINEPREFIX}/system.reg"
  local user_reg="${WINEPREFIX}/user.reg"
  if [[ -z "$WINE_ROOT" || ! -f "$webview2_reg" || ! -f "$system_reg" || ! -f "$user_reg" ]]; then
    return 0
  fi
  if [[ ! -w "$system_reg" || ! -w "$user_reg" ]]; then
    return 0
  fi

  local needs_sync=0
  local reg_file
  for reg_file in "$system_reg" "$user_reg"; do
    if ! grep -A 3 -F 'WebView2\\AdditionalBrowserArguments]' "$reg_file" | grep -Fq -- "\"*\"=\"${WEBVIEW2_ARGS}\""; then
      needs_sync=1
      break
    fi
  done

  if [[ "$needs_sync" -eq 1 && -x "${WINE_ROOT}/bin/wine" ]]; then
    WINEPREFIX="$WINEPREFIX" \
    WINESERVER="${WINE_ROOT}/bin/wineserver" \
    WINELOADER="${WINE_ROOT}/bin/wine" \
    WINEDLLPATH="${WINE_ROOT}/lib/wine" \
    WINEDEBUG="-all,fixme-all" \
    "${WINE_ROOT}/bin/wine" regedit /S "$webview2_reg" 2>/dev/null || true
  fi
}

heal_common_ir_database() {
  local common_ir_db="${WINEPREFIX}/drive_c/users/$(whoami)/Splice/INSTRUMENT/INSTRUMENT Common/Samples/INSTRUMENT_Common_IR.db"
  if [[ -f "$common_ir_db" && -w "$common_ir_db" ]] && command -v sqlite3 >/dev/null 2>&1; then
    chmod 644 "$common_ir_db" 2>/dev/null || true
    sqlite3 "$common_ir_db" "INSERT OR IGNORE INTO Files (ID, Container) VALUES (1608633, 1);" 2>/dev/null || true
  fi
}

synchronize_patched_system_dlls
synchronize_webview2_registry_policy
heal_common_ir_database
ensure_yabridge_configuration

if [[ -n "$WINE_ROOT" ]]; then
  export PATH="${WINE_ROOT}/bin:${PATH}"
  export WINE="${WINE_ROOT}/bin/wine"
  export WINELOADER="${WINE_ROOT}/bin/wine"
  export WINESERVER="${WINE_ROOT}/bin/wineserver"
  export WINEDLLPATH="${WINE_ROOT}/lib/wine"
  export LD_LIBRARY_PATH="${WINE_ROOT}/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
fi

export NIX_PROFILES="${NIX_PROFILES:-/run/current-system/sw ${HOME}/.nix-profile}"
export DXVK_CONFIG="dxgi.enableDummyCompositionSwapchain=True"
if [[ -z "${DXVK_FILTER_DEVICE_NAME:-}" ]] && grep -qs '^0x8086$' /sys/class/drm/card*/device/vendor 2>/dev/null; then
  export DXVK_FILTER_DEVICE_NAME="Intel"
fi
export WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS="$WEBVIEW2_ARGS"
export WINEDLLOVERRIDES="d3d11,dxgi=n,b;mscoree,mshtml=d"
export WINEDEBUG="${WINEDEBUG:--all,fixme-all}"
export PULSE_LATENCY_MSEC="${PULSE_LATENCY_MSEC:-10}"
export PIPEWIRE_LATENCY="${PIPEWIRE_LATENCY:-256/48000}"

exec "$@"
