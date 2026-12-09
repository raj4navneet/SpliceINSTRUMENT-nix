# SpliceINSTRUMENT-nix

Pure declarative Nix packaging, patched Wine-WinRT 11.0 runtime, and Linux DAW/yabridge integration for **Splice INSTRUMENT** (standalone synthesizer and VST3 plugin) on NixOS and Linux.

## Key Features

- **Patched Wine-WinRT 11.0 Runtime (`packages/wine-winrt-patched.nix`):** Reproducibly relocates and patches the pinned Wine 11.0 WOW64 + WinRT MR 10060 runtime (`ntdll.so`, `ntdll.dll`, `ole32.dll`, `winex11.so`) with zero binary payloads in git and zero Wine source recompilation. Fixes:
  - **Interactive WebView2 UI inside Linux DAWs (`winex11.so`):** Eliminates Wine 10/11 + yabridge X11 reparenting click/drag offset so knobs, sliders, search typing, and preset selection respond accurately at any window position.
  - **Zero FX Close / REAPER `[UI]` Toggle Crashes (`ole32.dll`, `ntdll.dll`, `ntdll.so`):** Fixes cross-process `RevokeDragDrop` access violations on `msedgewebview2.exe` child HWNDs, Winelib DWARF `DW_CFA_GNU_args_size` (`0x2e`) unwinding, and `LanguageHandler` stack-overflow crashes.
  - Full patch analysis: [`docs/WINE_WINRT_PATCHES.md`](./docs/WINE_WINRT_PATCHES.md).
- **Native-Grade Low-Latency Audio (`runner/splice-instrument.sh`, `seed-config/INSTRUMENT.settings`):**
  - Native Windows Audio (`WASAPI`) at 48 kHz / 128-sample quantum (~2.67 ms) with `PIPEWIRE_LATENCY="128/48000"` and `PULSE_LATENCY_MSEC=10`.
  - Hybrid CPU Performance-core affinity (`taskset -c 0-15` when `nproc > 16`) to prevent E-core DSP micro-stutters.
  - Automatic SQLite IR database healing (`INSTRUMENT_Common_IR.db` ID `1608633`) resolving Spitfire Audio Error #4.
  - Wine Mono pre-caching and `WINEDLLOVERRIDES="d3d11,dxgi=n,b;mscoree,mshtml=d"` eliminating Wine Mono installer popups.
- **First-Class DAW / VST3 Integration (`splice-instrument-daw`, `wrapDawForSpliceInstrument`):**
  - Automatically synchronizes patched `ntdll.dll` and `ole32.dll` into existing `$WINEPREFIX/drive_c/windows/system32/` prefixes.
  - Seeds declarative [`seed-config/yabridge.toml`](./seed-config/yabridge.toml) (`disable_pipes = true`, `editor_disable_host_scaling = true`).
  - Exports `DXVK_CONFIG="dxgi.enableDummyCompositionSwapchain=True"`, Chromium WebView2 sandbox flags, `NIX_PROFILES`, and patched Wine-WinRT paths for REAPER or any Linux VST3 host.

## Architecture

- **`packages/wine-winrt-patched.nix` & `scripts/patch_wine_winrt.py` + `scripts/wine_winrt_patch_specs.py`:** Pure Nix derivation building the relocated, patched `wine-winrt-11.0` runtime.
- **`packages/default.nix`:** Packages `splice-instrument` (standalone), `splice-instrument-daw` (DAW/VST3 environment launcher), declarative registry patches, seed configs, icons, and desktop entries.
- **`packages/wrap-daw.nix`:** Reusable `wrapDawForSpliceInstrument` Nix helper to wrap `pkgs.reaper` (or another DAW) declaratively for both CLI and desktop menu launches.
- **`packages/registry-patches.nix`:** Pure `pkgs.writeText` + `pkgs.linkFarm` registry patches for X11 (`UseTakeFocus="N"`), theme, WebView2 policy, and DXVK DLL overrides.
- **`packages/dependencies.nix`:** Declarative WebView2 runtime installer fetch helper.
- **`seed-config/`:** Low-latency WASAPI `INSTRUMENT.settings` and `yabridge.toml` baselines.

## Usage

### Standalone Synthesizer
```bash
nix run "git+ssh://git@github.com/raj4navneet/SpliceINSTRUMENT-nix.git"
```

### Launch REAPER (or any Linux DAW) with Splice INSTRUMENT VST3 Fixes
```bash
nix run "git+ssh://git@github.com/raj4navneet/SpliceINSTRUMENT-nix.git#splice-instrument-daw" -- reaper
```

Or, once `pkgs.SpliceINSTRUMENT` is installed in your NixOS environment:
```bash
splice-instrument-daw reaper
```

### Import into NixOS Flake (`/etc/nixos/flake.nix`)
```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    affinity-nix.url = "github:mrshmllow/affinity-nix";
    splice-instrument-nix = {
      url = "git+ssh://git@github.com/raj4navneet/SpliceINSTRUMENT-nix.git";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.wine-winrt-src.follows = "affinity-nix";
    };
  };

  outputs = { nixpkgs, splice-instrument-nix, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        {
          nixpkgs.overlays = [
            splice-instrument-nix.overlays.default
          ];

          environment.systemPackages = with pkgs; [
            SpliceINSTRUMENT
            # Wrap REAPER (or another Linux DAW) so desktop & CLI launches
            # automatically inherit patched Wine-WinRT 11.0 + DXVK + WebView2 fixes:
            (wrapDawForSpliceInstrument { dawPackage = reaper; })
            yabridge
            yabridgectl
          ];
        }
      ];
    };
  };
}
```

### Flake Outputs (`x86_64-linux`)
- `packages.default` / `packages.SpliceINSTRUMENT` / `packages.splice-instrument`: Complete package with `splice-instrument`, `splice-instrument-daw`, registry patches, and seed configs.
- `packages.wine-winrt`: Patched Wine-WinRT 11.0 runtime.
- `packages.wine-winrt-unpatched`: Upstream unmodified `affinity-nix` Wine-WinRT 11.0 runtime.
- `lib.x86_64-linux.wrapDawForSpliceInstrument`: Helper function to wrap Linux DAW derivations.
- `overlays.default`: Exposes all packages above plus `wrapDawForSpliceInstrument`.
