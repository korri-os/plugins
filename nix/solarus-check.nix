# The @korri:solarus folder's launch contract through korrid's real sandbox,
# and its `solarus` program running a quest. nix/folder-check.nix admits the
# folder.
{
  pkgs,
  solarusPackage,
  contract,
  korridPackage,
}:
let
  recordArguments = pkgs.writeShellScript "record-solarus-launch" ''
    printf '%s\0' "$@" "$HOME" "$PWD"
  '';
  headless = pkgs.writeShellScript "solarus-headless-test" ''
    exec ${solarusPackage}/bin/solarus-run -no-video -no-audio "$@"
  '';
  folder = import ./launch-fixture.nix {
    inherit pkgs;
    name = "solarus";
    files."solarus/solarus" = "${solarusPackage}/bin/solarus-run";
  };
in
pkgs.runCommand "korri-solarus-plugin-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.typescript
      pkgs.python3
    ];
  }
  ''
    mkdir -p work/plugins/solarus work/contracts/generated work/nix
    cp ${folder}/plugin.ts work/plugins/solarus/plugin.ts
    cp -r ${contract}/. work/contracts/generated/
    cp ${./solarus-check.ts} work/nix/solarus-check.ts
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/solarus/plugin.ts
    bun nix/solarus-check.ts ${folder} ${solarusPackage} \
      ${korridPackage}/bin/korrid ${recordArguments}
    python3 ${./solarus-controller-check.py} ${pkgs.SDL2}/lib/libSDL2.so \
      ${solarusPackage.lib}/share/solarus/gamecontrollerdb.txt
    python3 ${./solarus-runtime-check.py} ${folder} ${solarusPackage} ${pkgs.stdenv.hostPlatform.system} \
      ${korridPackage}/bin/korrid ${headless} ${./solarus-quest}
    touch "$out"
  ''
