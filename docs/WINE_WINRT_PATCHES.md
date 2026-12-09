# Wine-WinRT 11.0 Runtime Patches & VST3 Architecture

This document records the four binary-level runtime patches applied by `packages/wine-winrt-patched.nix` (`scripts/patch_wine_winrt.py` + `scripts/wine_winrt_patch_specs.py`) against the pinned `wine-winrt-src` (`mrshmllow/affinity-nix@c1e1f89`) Wine 11.0 WOW64 runtime.

---

## 1. Why Equal-Length Store-Path Relocation Is Required

Upstream `wine-symlink` wraps `/nix/store/<hash>-wine-wow64-11.0` (59 bytes total, 15-character basename). Inside Wine, `bin/.wine` resolves `/proc/self/exe` to locate `lib/wine/x86_64-unix/wine`, `ntdll.so`, `winex11.so`, and `wineserver`. If `lib/wine/x86_64-unix/wine` remains a symlink to the unpatched store path, Wine transparently falls back into the unpatched runtime.

`packages/wine-winrt-patched.nix` sets `name = "wine-winrt-11.0"` (also 15 characters / 59-byte store path), copies `bin/*`, `bin/.wine`, and all non-`.a` files in `lib/wine/x86_64-unix/` with exact ASCII store-path relocation, and asserts post-build that zero stale references to the unpatched store path remain.

---

## 2. Applied Binary Patches

| Target Binary | Function / Symbol | Root Cause | Patch Summary |
|---|---|---|---|
| `x86_64-unix/ntdll.so` | `execute_cfa_instructions` | GCC 15/16 Winelib binaries (`yabridge-host.exe.so`) emit DWARF opcode `0x2e` (`DW_CFA_GNU_args_size`) followed by a ULEB128 operand (`0x20`). Wine logged `unknown CFA opcode 2e` without consuming the operand, then misparsed `0x20` as another CFA opcode. | Recognizes `0x2e` and advances past its ULEB128 operand cleanly. |
| `x86_64-windows/ntdll.dll` | `virtual_unwind` | After `unix_dwarf_virtual_unwind`, Wine only cleared `dispatch->LanguageHandler = NULL` when `module == NULL`. Because `yabridge-host.exe.so` is an `LDR_WINE_INTERNAL` Winelib module (`module != NULL`), Wine invoked Linux `sysv_abi` `__gxx_personality_v0` with Windows `ms_abi` registers, recursing 256× until 1 MB stack overflow (`virtual_setup_exception stack overflow`). | Unconditionally clears `dispatch->LanguageHandler` after `unix_dwarf_virtual_unwind`. |
| `x86_64-windows/ole32.dll` | `RevokeDragDrop` | `msedgewebview2.exe` registers an in-process `IDropTarget*` in `prop_oledroptarget` on its cross-process child HWND. During `IPlugView::removed()` (closing FX window or toggling REAPER `[UI]`), `yabridge-host.exe` called `RevokeDragDrop` on that child HWND and dereferenced `msedgewebview2.exe`'s foreign heap pointer (`0xc0000005` access violation). | Replaces `IsWindow` check with `GetWindowThreadProcessId` and compares the owner PID against `TEB->ClientId.UniqueProcess` (`%gs:0x30+0x40`), returning `DRAGDROP_E_INVALIDHWND` (`0x80040100`) for cross-process HWNDs. |
| `x86_64-unix/winex11.so` | `map_event_coords` & `X11DRV_GetCursorPos` | Under Wine 10/11 + yabridge X11 reparenting (`robbert-vdh/yabridge#382`, `#409`), `msedgewebview2.exe`'s cross-process HWND retains `(0,0)`-relative `client_rect` in wineserver, while `map_event_coords` switched to root-window screen coordinates whenever `event->root == root_window` and `X11DRV_GetCursorPos` clobbered server cursor coordinates with `XQueryPointer`. | Forces window-local coordinate calculation (`event->x + client_rect.left`, `event->y + client_rect.top`) and preserves wineserver cursor position in `X11DRV_GetCursorPos`. |

Every patch is asserted to match a **unique** byte offset; if upstream `wine-winrt-src` ever changes, the Nix build fails loudly rather than silently producing a broken runtime.

---

## 3. Existing Prefix Self-Healing & yabridge Configuration

- **System32 DLL Sync:** Existing Wine prefixes cache copies of `ntdll.dll` and `ole32.dll` inside `$WINEPREFIX/drive_c/windows/system32/`. Both `splice-instrument` and `splice-instrument-daw` automatically compare (`cmp -s`) and atomically sync patched `ntdll.dll` and `ole32.dll` from `$WINE_ROOT/lib/wine/x86_64-windows/` on launch.
- **`yabridge.toml` (`seed-config/yabridge.toml`):** Sets `disable_pipes = true` (prevents WebView2 child processes from locking stdio pipes during teardown) and `editor_disable_host_scaling = true` (keeps 1:1 pointer hit-testing).
- **HiDPI Scaling (`LogPixels`):** The prefix registry defaults to `UseTakeFocus="N"`. For compact 1080p/1440p plugin windows inside REAPER, setting `"LogPixels"=dword:00000078` (120 DPI) fits Splice INSTRUMENT cleanly at ~959×639 without clipping, whereas `0x120` (288 DPI) targets high-density 4K scaling.
