#!/usr/bin/env python3
# -----------------------------------------------------------------------------
# Script: scripts/patch_wine_winrt.py
# Purpose: Relocate and patch the pinned Wine-WinRT 11.0 runtime cleanly inside
#          a Nix derivation output using specs from wine_winrt_patch_specs.py.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------

import argparse
from collections import defaultdict
import os
from pathlib import Path
import re
import stat

from wine_winrt_patch_specs import BinaryPatchSpec, WINE_WINRT_BINARY_PATCHES


def resolve_wine_symlink_directory(input_package: Path) -> Path:
    if (input_package / "lib").exists():
        return input_package

    affinity_wrapper = input_package / "bin" / "affinity-wine"
    if affinity_wrapper.is_file():
        wrapper_text = affinity_wrapper.read_text(encoding="utf-8", errors="ignore")
        match = re.search(r"(/nix/store/[a-z0-9]{32}-wine-symlink)", wrapper_text)
        if match:
            return Path(match.group(1))

    raise RuntimeError(
        f"Unable to locate wine-symlink directory from input package {input_package}"
    )


def apply_unique_binary_patch(binary_bytes: bytearray, spec: BinaryPatchSpec) -> None:
    original_pattern = bytes.fromhex(spec.original_hex)
    replacement_bytes = bytes.fromhex(spec.replacement_hex)

    if len(original_pattern) != len(replacement_bytes):
        raise ValueError(
            f"{spec.patch_name}: length mismatch "
            f"({len(original_pattern)} != {len(replacement_bytes)})"
        )

    match_offset = binary_bytes.find(original_pattern)
    if match_offset == -1:
        raise RuntimeError(
            f"{spec.patch_name}: expected pattern {spec.original_hex} not found"
        )

    if binary_bytes.find(original_pattern, match_offset + 1) != -1:
        raise RuntimeError(
            f"{spec.patch_name}: pattern {spec.original_hex} matched multiple offsets"
        )

    print(f"  [OK] {spec.patch_name}: patched {len(original_pattern)} bytes at 0x{match_offset:x}")
    binary_bytes[match_offset : match_offset + len(original_pattern)] = replacement_bytes


def copy_with_store_relocation(
    source_path: Path,
    destination_path: Path,
    source_store_bytes: bytes,
    output_store_bytes: bytes,
    file_mode: int,
) -> None:
    relocated_bytes = source_path.read_bytes().replace(source_store_bytes, output_store_bytes)
    destination_path.write_bytes(relocated_bytes)
    destination_path.chmod(file_mode)


def apply_all_binary_patches(
    source_wine_root: Path,
    output_directory: Path,
    source_store_bytes: bytes,
    output_store_bytes: bytes,
) -> None:
    grouped_specs: dict[tuple[str, str], list[BinaryPatchSpec]] = defaultdict(list)
    for spec in WINE_WINRT_BINARY_PATCHES:
        grouped_specs[(spec.subdirectory, spec.filename)].append(spec)

    for (subdirectory, filename), specs in grouped_specs.items():
        print(f"==> Patching lib/wine/{subdirectory}/{filename}...")
        source_path = source_wine_root / "lib" / "wine" / subdirectory / filename
        raw_bytes = source_path.read_bytes()
        if subdirectory == "x86_64-unix":
            raw_bytes = raw_bytes.replace(source_store_bytes, output_store_bytes)

        patched_bytes = bytearray(raw_bytes)
        for spec in specs:
            apply_unique_binary_patch(patched_bytes, spec)

        destination_path = output_directory / "lib" / "wine" / subdirectory / filename
        destination_path.write_bytes(patched_bytes)
        destination_path.chmod(0o755)


def verify_no_stale_store_references(
    output_directory: Path, source_store_bytes: bytes
) -> None:
    directories_to_check = (
        output_directory / "bin",
        output_directory / "lib" / "wine" / "x86_64-unix",
    )
    for directory in directories_to_check:
        for entry in directory.iterdir():
            if entry.is_symlink() or not entry.is_file():
                continue
            if source_store_bytes in entry.read_bytes():
                raise RuntimeError(
                    f"Relocation check failed: {entry} still references unpatched Wine store path"
                )


def build_patched_wine_runtime(source_package: Path, output_directory: Path) -> None:
    source_symlink = resolve_wine_symlink_directory(source_package)
    source_wine_root = Path(os.path.realpath(source_symlink / "lib")).parent
    source_store_bytes = str(source_wine_root).encode("ascii")
    output_store_bytes = str(output_directory).encode("ascii")

    if len(source_store_bytes) != len(output_store_bytes):
        raise ValueError(
            "Equal-length store-path relocation invariant violated: "
            f"{source_wine_root} ({len(source_store_bytes)} bytes) != "
            f"{output_directory} ({len(output_store_bytes)} bytes)"
        )

    (output_directory / "bin").mkdir(parents=True, exist_ok=True)
    (output_directory / "lib" / "wine").mkdir(parents=True, exist_ok=True)
    (output_directory / "include").symlink_to(source_wine_root / "include")
    (output_directory / "share").symlink_to(source_wine_root / "share")

    for binary_entry in (source_symlink / "bin").iterdir():
        destination_binary = output_directory / "bin" / binary_entry.name
        if binary_entry.name == "wine64":
            destination_binary.symlink_to(output_directory / "bin" / "wine")
            continue
        copy_with_store_relocation(
            binary_entry,
            destination_binary,
            source_store_bytes,
            output_store_bytes,
            0o755,
        )

    copy_with_store_relocation(
        source_wine_root / "bin" / ".wine",
        output_directory / "bin" / ".wine",
        source_store_bytes,
        output_store_bytes,
        0o755,
    )

    patched_targets = {(spec.subdirectory, spec.filename) for spec in WINE_WINRT_BINARY_PATCHES}

    for wine_subdirectory in (source_wine_root / "lib" / "wine").iterdir():
        if not wine_subdirectory.is_dir():
            continue
        destination_subdirectory = output_directory / "lib" / "wine" / wine_subdirectory.name
        destination_subdirectory.mkdir(parents=True, exist_ok=True)

        for entry in wine_subdirectory.iterdir():
            if (wine_subdirectory.name, entry.name) in patched_targets:
                continue
            # Copy non-archive x86_64-unix binaries locally so /proc/self/exe resolves
            # inside $out instead of falling back into the unpatched Wine store path.
            if wine_subdirectory.name == "x86_64-unix" and not entry.name.endswith(".a"):
                copy_with_store_relocation(
                    entry,
                    destination_subdirectory / entry.name,
                    source_store_bytes,
                    output_store_bytes,
                    stat.S_IMODE(entry.stat().st_mode),
                )
            else:
                (destination_subdirectory / entry.name).symlink_to(entry)

    apply_all_binary_patches(
        source_wine_root, output_directory, source_store_bytes, output_store_bytes
    )
    verify_no_stale_store_references(output_directory, source_store_bytes)
    print(f"==> Successfully built patched Wine-WinRT runtime at {output_directory}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Build relocated, patched Wine-WinRT 11.0 runtime for Splice INSTRUMENT."
    )
    parser.add_argument("--source-symlink", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    arguments = parser.parse_args()
    build_patched_wine_runtime(arguments.source_symlink, arguments.output_dir)


if __name__ == "__main__":
    main()
