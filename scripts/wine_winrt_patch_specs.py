# -----------------------------------------------------------------------------
# Module: scripts/wine_winrt_patch_specs.py
# Purpose: Verified byte-level patch definitions for Wine-WinRT 11.0 fixing
#          yabridge/REAPER WebView2 pointer hit-testing and teardown crashes.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------

from dataclasses import dataclass


@dataclass(frozen=True)
class BinaryPatchSpec:
    subdirectory: str
    filename: str
    patch_name: str
    original_hex: str
    replacement_hex: str


WINE_WINRT_BINARY_PATCHES: tuple[BinaryPatchSpec, ...] = (
    # GCC 15/16 Winelib binaries (yabridge-host.exe.so) emit DW_CFA_GNU_args_size
    # (0x2e) with a ULEB128 operand; consuming it prevents execute_cfa_instructions
    # from misinterpreting the operand byte as an unknown CFA opcode during teardown.
    BinaryPatchSpec(
        subdirectory="x86_64-unix",
        filename="ntdll.so",
        patch_name="ntdll.so:execute_cfa_instructions(DW_CFA_GNU_args_size)",
        original_hex=(
            "f60569c8050001"
            "0f8437faffff"
            "450fb6ca"
            "488d0d1b110400"
        ),
        replacement_hex=(
            "4180fa2e"
            "750a"
            "0fb603"
            "48ffc3"
            "a880"
            "75f6"
            "e92ffaffff"
            "909090"
        ),
    ),
    # Unconditionally clear dispatch->LanguageHandler after unix_dwarf_virtual_unwind
    # so Wine never calls Linux sysv_abi __gxx_personality_v0 with Windows ms_abi
    # registers when unwinding Winelib (LDR_WINE_INTERNAL) frames.
    BinaryPatchSpec(
        subdirectory="x86_64-windows",
        filename="ntdll.dll",
        patch_name="ntdll.dll:virtual_unwind(clear_winelib_language_handler)",
        original_hex=(
            "48837b3000"
            "7484"
            "48837dd800"
            "0f8579ffffff"
        ),
        replacement_hex=(
            "48837b3000"
            "7484"
            "9090909090"
            "909090909090"
        ),
    ),
    # Replace IsWindow with GetWindowThreadProcessId at RevokeDragDrop entry so
    # cross-process teardown can compare owner PID against TEB->ClientId.UniqueProcess.
    BinaryPatchSpec(
        subdirectory="x86_64-windows",
        filename="ole32.dll",
        patch_name="ole32.dll:RevokeDragDrop(query_window_process_id)",
        original_hex=(
            "f605d912020008"
            "0f85cb000000"
            "4889d9"
            "ff151ac30500"
            "85c0"
            "0f8422010000"
        ),
        replacement_hex=(
            "488d55f8"
            "4889d9"
            "ff1513c30500"
            "85c0"
            "0f842b010000"
            "8b45f8"
            "e9bb000000"
            "90"
        ),
    ),
    # Return DRAGDROP_E_INVALIDHWND if HWND belongs to another process, preventing
    # yabridge-host.exe from dereferencing msedgewebview2.exe's IDropTarget* pointer.
    BinaryPatchSpec(
        subdirectory="x86_64-windows",
        filename="ole32.dll",
        patch_name="ole32.dll:RevokeDragDrop(verify_current_process_id)",
        original_hex=(
            "48894c2420"
            "4c8d0da0b10200"
            "4c8d05edba0200"
            "b903000000"
            "488d15e9110200"
            "e854be0100"
            "e90cffffff"
        ),
        replacement_hex=(
            "65488b0c2530000000"
            "394140"
            "0f855f000000"
            "e92fffffff"
            + ("90" * 18)
        ),
    ),
    # Use window-local event coordinates in map_event_coords so cross-process WebView2
    # HWNDs reparented inside yabridge/DAW containers receive accurate pointer positions.
    BinaryPatchSpec(
        subdirectory="x86_64-unix",
        filename="winex11.so",
        patch_name="winex11.so:map_event_coords(use_window_local_coordinates)",
        original_hex=(
            "4c39e8"
            "0f8416010000"
            "4c39d0"
            "0f84b0010000"
        ),
        replacement_hex=(
            "4c39e8"
            "0f8416010000"
            "4c39d0"
            "909090909090"
        ),
    ),
    # Preserve wineserver cursor coordinates in X11DRV_GetCursorPos instead of
    # overwriting them with root-window XQueryPointer coordinates.
    BinaryPatchSpec(
        subdirectory="x86_64-unix",
        filename="winex11.so",
        patch_name="winex11.so:X11DRV_GetCursorPos(preserve_server_cursor_position)",
        original_hex=(
            "e893b4feff"
            "448b55a8"
            "488903"
        ),
        replacement_hex=(
            "e893b4feff"
            "448b55a8"
            "909090"
        ),
    ),
)
