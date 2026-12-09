# -----------------------------------------------------------------------------
# Module: packages/wine-winrt-patched.nix
# Purpose: Reproducible derivation applying yabridge/WebView2 fixes to the
#          pinned Wine-WinRT 11.0 runtime without recompiling Wine from source.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------

{
  lib,
  stdenvNoCC,
  python3,
  unpatchedWinePackage,
}:
let
  patchScriptsDir = ../scripts;
in
stdenvNoCC.mkDerivation {
  # Keep name length strictly 15 characters ("wine-winrt-11.0") to match upstream
  # "wine-wow64-11.0" (59-byte store path) for safe in-place binary relocation.
  name = "wine-winrt-11.0";

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  nativeBuildInputs = [ python3 ];

  installPhase = ''
    runHook preInstall

    PYTHONDONTWRITEBYTECODE=1 python3 ${patchScriptsDir}/patch_wine_winrt.py \
      --source-symlink "${unpatchedWinePackage}" \
      --output-dir "$out"

    runHook postInstall
  '';

  passthru = {
    unpatched = unpatchedWinePackage;
  };

  meta = with lib; {
    description = "Patched Wine-WinRT 11.0 runtime for Splice INSTRUMENT standalone and VST3 (yabridge/REAPER)";
    homepage = "https://github.com/raj4navneet/SpliceINSTRUMENT-nix";
    license = licenses.lgpl21Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "wine";
  };
}
