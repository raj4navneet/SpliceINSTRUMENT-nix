# -----------------------------------------------------------------------------
# Module: packages/default.nix
# Purpose: Package Splice INSTRUMENT standalone launcher, DAW/VST3 wrapper,
#          declarative registry patches, seed configs, and desktop entries.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------

{
  lib,
  stdenv,
  callPackage,
  makeWrapper,
  winePackage,
  coreutils,
  diffutils,
  sqlite,
  util-linux,
  gnugrep,
  ...
}:
let
  wine = winePackage;
  registryPatches = (callPackage ./registry-patches.nix { }).combined;
  dependencies = callPackage ./dependencies.nix { };
in
stdenv.mkDerivation {
  pname = "SpliceINSTRUMENT";
  version = "2.4.18";

  src = ./..;

  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall

    mkdir -p $out/bin $out/share/splice-instruments $out/share/applications $out/share/icons/hicolor

    cp -r $src/seed-config $out/share/splice-instruments/
    cp $src/runner/splice-instrument.sh $out/share/splice-instruments/
    cp $src/runner/splice-instrument-daw.sh $out/share/splice-instruments/
    chmod +x $out/share/splice-instruments/splice-instrument.sh
    chmod +x $out/share/splice-instruments/splice-instrument-daw.sh

    ln -s ${registryPatches} $out/share/splice-instruments/registry-patches
    ln -s ${dependencies} $out/share/splice-instruments/dependencies

    cp $src/splice-instrument.desktop $out/share/applications/

    for size in 16x16 32x32 48x48 256x256; do
      mkdir -p $out/share/icons/hicolor/$size/apps
      if [ -f $src/icons/$size/splice-instrument.png ]; then
        cp $src/icons/$size/splice-instrument.png $out/share/icons/hicolor/$size/apps/
      fi
    done

    WINE_EXEC=""
    for candidate in "${wine}/bin/wine-winrt" "${wine}/bin/affinity-wine" "${wine}/bin/wine"; do
      if [ -x "$candidate" ] || [ -f "$candidate" ]; then
        WINE_EXEC="$candidate"
        break
      fi
    done

    WINESERVER_EXEC=""
    for candidate in "${wine}/bin/wine-winrt-wineserver" "${wine}/bin/affinity-wineserver" "${wine}/bin/wineserver"; do
      if [ -x "$candidate" ] || [ -f "$candidate" ]; then
        WINESERVER_EXEC="$candidate"
        break
      fi
    done

    WINEBOOT_EXEC=""
    for candidate in "${wine}/bin/wine-winrt-wineboot" "${wine}/bin/affinity-wineboot" "${wine}/bin/wineboot"; do
      if [ -x "$candidate" ] || [ -f "$candidate" ]; then
        WINEBOOT_EXEC="$candidate"
        break
      fi
    done

    WRAPPER_ARGS=(
      $out/share/splice-instruments/splice-instrument.sh $out/bin/splice-instrument
      --prefix PATH : ${lib.makeBinPath [ wine coreutils diffutils gnugrep sqlite util-linux ]}
      --set SPLICE_SHARE_DIR "$out/share/splice-instruments"
      --set WINE_ROOT "${wine}"
      --set WINE_BIN "$WINE_EXEC"
    )
    if [ -n "$WINESERVER_EXEC" ]; then
      WRAPPER_ARGS+=(--set WINESERVER_BIN "$WINESERVER_EXEC")
    fi
    if [ -n "$WINEBOOT_EXEC" ]; then
      WRAPPER_ARGS+=(--set WINEBOOT_BIN "$WINEBOOT_EXEC")
    fi

    makeWrapper "''${WRAPPER_ARGS[@]}"

    makeWrapper $out/share/splice-instruments/splice-instrument-daw.sh $out/bin/splice-instrument-daw \
      --prefix PATH : ${lib.makeBinPath [ wine coreutils diffutils gnugrep sqlite ]} \
      --set SPLICE_SHARE_DIR "$out/share/splice-instruments" \
      --set WINE_ROOT "${wine}"

    runHook postInstall
  '';

  meta = with lib; {
    description = "Splice Instruments virtual instrument plugin and standalone synthesizer under patched Wine-WinRT";
    homepage = "https://splice.com/instruments";
    license = licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "splice-instrument";
  };
}
