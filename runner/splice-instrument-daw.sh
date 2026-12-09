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

synchronize_patched_system_dlls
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
export WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS="--no-sandbox --disable-gpu-sandbox --disable-features=RendererCodeIntegrity"
export WINEDLLOVERRIDES="d3d11,dxgi=n,b;mscoree,mshtml=d"
export PULSE_LATENCY_MSEC="${PULSE_LATENCY_MSEC:-10}"
export PIPEWIRE_LATENCY="${PIPEWIRE_LATENCY:-128/48000}"

exec "$@"
