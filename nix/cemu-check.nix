# The `cemu` program of the @korri:cemu folder: build evidence, licenses,
# Turnip, graphic packs and a runtime start. nix/folder-check.nix admits the
# folder and runs plugin.test.ts.
{
  pkgs,
  cemuPackage,
}:
pkgs.runCommand "korri-cemu-package-check"
  {
    nativeBuildInputs = with pkgs; [
      python3
      shellcheck
      strace
      xorg.xorgserver
      xorg.xauth
    ];
  }
  ''
    python3 ${../plugins/cemu}/bench/check_samples.py
    python3 ${../plugins/cemu/build-evidence-check.py} ${cemuPackage} ${cemuPackage.evidence}
    shellcheck ${cemuPackage}/bin/cemu
    python3 ${../plugins/cemu/license-check.py} ${cemuPackage} ${cemuPackage.licenses}
    python3 ${../plugins/cemu/turnip-check.py} ${cemuPackage} ${pkgs.stdenv.hostPlatform.parsed.cpu.name} ${../plugins/cemu/patches/mesa-26.2-ir3-fmadz.patch}
    python3 ${../plugins/cemu/graphic-packs-check.py} ${cemuPackage}
    ${pkgs.xvfb-run}/bin/xvfb-run -a python3 ${../plugins/cemu/runtime-check.py} ${cemuPackage} "$out/runtime"
    mkdir -p "$out"
    cp -R ${cemuPackage}/nix-support/cemu-build "$out/"
    cp -R ${cemuPackage.evidence}/nix-support/cemu-build "$out/diagnostics"
  ''
