# -----------------------------------------------------------------------------
# Flake: flake.nix
# Purpose: Declarative Nix flake packaging Splice INSTRUMENT standalone,
#          patched Wine-WinRT 11.0 runtime, and Linux DAW/yabridge helpers.
# Issue Reference: http://localhost:3000/agy/nixos-config/issues/31
# -----------------------------------------------------------------------------

{
  description = "Splice INSTRUMENT virtual instrument synthesizer and VST3 runtime for NixOS under patched Wine-WinRT 11.0";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";

    # Pinned Wine 11.0 runtime with WinRT MR 10060 (Windows.UI.Composition)
    wine-winrt-src = {
      url = "github:mrshmllow/affinity-nix/c1e1f894f90c0610021a06836dcd6b033bff034c";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      wine-winrt-src,
    }:
    flake-utils.lib.eachSystem [ "x86_64-linux" ] (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config = {
            allowUnfree = true;
          };
        };

        wine-winrt-unpatched = wine-winrt-src.packages.${system}.wine;

        wine-winrt = pkgs.callPackage ./packages/wine-winrt-patched.nix {
          unpatchedWinePackage = wine-winrt-unpatched;
        };

        splice-instrument = pkgs.callPackage ./packages/default.nix {
          winePackage = wine-winrt;
        };

        wrapDawForSpliceInstrument = pkgs.callPackage ./packages/wrap-daw.nix {
          spliceInstrumentPackage = splice-instrument;
        };
      in
      {
        packages = {
          default = splice-instrument;
          SpliceINSTRUMENT = splice-instrument;
          splice-instrument = splice-instrument;
          wine-winrt = wine-winrt;
          wine-winrt-unpatched = wine-winrt-unpatched;
        };

        apps = {
          default = {
            type = "app";
            program = "${splice-instrument}/bin/splice-instrument";
            meta = splice-instrument.meta;
          };
          splice-instrument = {
            type = "app";
            program = "${splice-instrument}/bin/splice-instrument";
            meta = splice-instrument.meta;
          };
          splice-instrument-daw = {
            type = "app";
            program = "${splice-instrument}/bin/splice-instrument-daw";
            meta = splice-instrument.meta;
          };
        };

        lib = {
          inherit wrapDawForSpliceInstrument;
        };
      }
    )
    // {
      overlays.default =
        final: prev:
        let
          system = final.stdenv.hostPlatform.system;
          wineWinrtUnpatched = wine-winrt-src.packages.${system}.wine;
          wineWinrtPatched = final.callPackage ./packages/wine-winrt-patched.nix {
            unpatchedWinePackage = wineWinrtUnpatched;
          };
          spliceInstrumentPackage = final.callPackage ./packages/default.nix {
            winePackage = wineWinrtPatched;
          };
        in
        {
          wine-winrt-unpatched = wineWinrtUnpatched;
          wine-winrt = wineWinrtPatched;
          SpliceINSTRUMENT = spliceInstrumentPackage;
          splice-instrument = spliceInstrumentPackage;
          wrapDawForSpliceInstrument = final.callPackage ./packages/wrap-daw.nix {
            inherit spliceInstrumentPackage;
          };
        };
    };
}
