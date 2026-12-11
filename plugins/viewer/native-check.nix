# Admission, native artefacts, corresponding source and settings of the
# @korri:viewer plugin folder (Core ADR 0107, 0117). The picture and
# sound/input checks of the binary are Korri's own (clients/viewer), run
# with this repository's package set.
{
  pkgs,
  program,
  devDeclaration,
  korri,
}:
let
  pc = pkgs.stdenv.hostPlatform.isx86_64;
  folder = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.unions [
      ./plugin.ts
      ./settings.ts
    ];
  };
in
pkgs.runCommand "korri-viewer-native-check"
  {
    nativeBuildInputs = [
      pkgs.gnugrep
      pkgs.gnutar
      pkgs.xz
      pkgs.python3
      pkgs.openssl
      pkgs.jq
      pkgs.bun
      pkgs.typescript
    ];
  }
  ''
    set -eu
    # korrid admits the folder as it does on a device.
    id=$(${pkgs.lib.getExe devDeclaration} --namespace @korri ${folder} plugin.ts settings.ts)
    test "$id" = "@korri:viewer"
    test -x ${program}/bin/korri-viewer
    test -s ${program}/share/moonlight/korri-inputplumber-gamecontrollerdb.txt
    test -x ${program}/bin/korri-viewer-identity-bootstrap
    # korrid compares this file with its own copy: it must be the Korri
    # input's generated treaty, byte for byte.
    cmp ${program}/share/korri-viewer/viewer.ts ${korri}/contracts/generated/viewer.ts
    python3 ${./test-identity-bootstrap.py} ${program}/bin/korri-viewer-identity-bootstrap ${program}/bin/korri-viewer
    unit=${program}/lib/systemd/system/korri-viewer-setup.service
    grep -Fx 'User=korri' "$unit"
    grep -Fx 'Type=exec' "$unit"
    grep -Fx 'Group=korri' "$unit"
    grep -Fx 'ExecStartPre=+{program:viewer/install} -d -m 0700 -o korri -g korri /home/korri/.config/moonlight' "$unit"
    grep -Fx 'ExecStart={program:viewer/sleep} infinity' "$unit"
    ! grep -E '^Exec(Stop|StopPost)=|rm |nix |network-online|sunshine' "$unit"
    grep -Fx 'export const services = ["viewer/unit"]' ${folder}/plugin.ts
    ${program}/bin/korri-viewer --help > help
    grep -F 'GPL-3.0-or-later' help
    # Only the PC build includes nightjar-core, which makes it GPL-3.0-only
    # (korri#391).
    ${pkgs.lib.optionalString pc "grep -F 'GPL-3.0-only' help"}
    test -s ${program.viewer.package}/share/licenses/korri-viewer/LICENSE
    # The notices of what the binary's recipe builds in (korri#521), for its
    # own feature set: the crates of nightjar-core and the Rust parts, and
    # nanors' licence, which nightjar-core's Reed-Solomon code ports.
    notices=${program.viewer.package}/share/licenses/korri-viewer/NOTICES.txt
    ${
      if pc then
        ''
          grep -Fx 'RUST CRATES IN THE BINARY (x86_64-unknown-linux-gnu, features nightjar,rust-audio-output,rust-egl-presenter,rust-x11-window)' "$notices"
          grep -Fx 'nanors' "$notices"
          grep -F 'Copyright (c) 2021 Joseph Calderon' "$notices"
          grep -Fx '  nightjar-core 0.1.0' "$notices"
        ''
      else
        ''
          grep -Fx 'RUST CRATES IN THE BINARY (aarch64-unknown-linux-gnu)' "$notices"
          ! grep -Fx '  nightjar-core 0.1.0' "$notices"
        ''
    }
    # GPL-3 corresponding source, in the same closure as the binary.
    tar -tJf ${program}/share/source/share/korri-viewer/korri-viewer-source.tar.xz > sources
    for expected in \
      korri-viewer-source/BUILDING.txt \
      korri-viewer-source/licenses/NOTICES.txt \
      korri-viewer-source/korri/clients/viewer/default.nix \
      korri-viewer-source/korri/clients/viewer/notices.nix \
      korri-viewer-source/korri/clients/viewer/Cargo.lock \
      korri-viewer-source/korri/clients/viewer/LICENSE \
      korri-viewer-source/korri/clients/viewer/src/main.rs \
      korri-viewer-source/korri/contracts/viewer/src/lib.rs \
      korri-viewer-source/moonlight-common-c/src/Limelight.h \
      korri-viewer-source/moonlight-common-c/CMakeLists.txt \
      korri-viewer-source/korri/clients/viewer/vendor/README.md \
      korri-viewer-source/korri/clients/viewer/vendor/nightjar/protocol/client/Cargo.toml
    do
      grep -Fx "$expected" sources
    done
    grep -q '^korri-viewer-source/moonlight-common-c/enet/' sources
    grep -q '^korri-viewer-source/vendor/openssl-[0-9]' sources
    # The binary streams with nightjar-core, draws with the Rust EGL
    # presenter and X11 window (Korri's ADR 0062 switch) and plays through
    # the Rust audio output (the owner's call); the source says how to build
    # those features.
    tar -xJOf ${program}/share/source/share/korri-viewer/korri-viewer-source.tar.xz \
      korri-viewer-source/BUILDING.txt > building
    ${
      if pc then
        ''
          grep -F -- '--features nightjar,rust-audio-output,rust-egl-presenter,rust-x11-window' building
        ''
      else
        ''
          grep -F -- '--offline in korri/clients/viewer' building
          ! grep -F -- '--features nightjar' building
          grep -Fx 'korri-viewer-source/korri/clients/viewer/ffmpeg/0001-v4l2-request.patch' sources
        ''
    }
    # The viewer owns its settings and their native-argument regression tests.
    mkdir -p settings-check/viewer
    cp ${folder}/plugin.ts ${folder}/settings.ts settings-check/viewer/
    cp ${./settings.test.mts} settings-check/viewer/settings.test.ts
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler settings-check/viewer/plugin.ts
    bun test ./settings-check/viewer/settings.test.ts
    touch "$out"
  ''
