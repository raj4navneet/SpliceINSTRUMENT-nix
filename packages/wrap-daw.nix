# -----------------------------------------------------------------------------
# Module: packages/wrap-daw.nix
# Purpose: Reusable Nix helper wrapping any Linux DAW derivation (e.g. REAPER)
#          so both CLI and desktop launches execute with Splice INSTRUMENT's
#          patched Wine-WinRT 11.0, DXVK, WebView2, and yabridge environment.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------

{
  runtimeShell,
  symlinkJoin,
  spliceInstrumentPackage,
}:
{
  dawPackage,
  binaryName ? dawPackage.meta.mainProgram or dawPackage.pname or dawPackage.name,
}:
symlinkJoin {
  name = "${dawPackage.name}-splice-instrument";
  paths = [ dawPackage ];

  postBuild = ''
    if [ ! -e "${dawPackage}/bin/${binaryName}" ]; then
      echo "wrapDawForSpliceInstrument: expected binary ${dawPackage}/bin/${binaryName} not found" >&2
      exit 1
    fi

    rm -f "$out/bin/${binaryName}"
    cat > "$out/bin/${binaryName}" <<EOF
#!${runtimeShell}
exec "${spliceInstrumentPackage}/bin/splice-instrument-daw" "${dawPackage}/bin/${binaryName}" "\$@"
EOF
    chmod 0755 "$out/bin/${binaryName}"

    if [ -d "$out/share/applications" ]; then
      for desktop_entry in "$out"/share/applications/*.desktop; do
        [ -e "$desktop_entry" ] || continue
        if [ -L "$desktop_entry" ]; then
          cp --remove-destination "$(readlink -f "$desktop_entry")" "$desktop_entry"
          chmod 0644 "$desktop_entry"
        fi
        sed -i "s|${dawPackage}/bin/${binaryName}|$out/bin/${binaryName}|g" "$desktop_entry"
      done
    fi
  '';

  meta = (dawPackage.meta or { }) // {
    description = "${dawPackage.meta.description or dawPackage.pname or dawPackage.name} (wrapped with Splice INSTRUMENT Wine-WinRT fixes)";
    mainProgram = binaryName;
  };
}
