# @korri:systems (plugins/systems): korrid admits the folder as it does on a
# device (`korrid-dev-declaration`, the first step of `korri-plugin-dev`),
# then the declaration is type-checked and plugin.test.ts compares it with
# the public plugins' systems. Nothing here reaches the network.
{
  pkgs,
  devDeclaration,
}:
let
  inherit (pkgs.lib) fileset;
  # The public plugins whose plugin.ts declares systems (plugin.test.ts).
  others = [
    "android-app"
    "bitsybox"
    "cemu"
    "eden"
    "pyxel"
    "solarus"
    "steam"
    "zquest-classic"
  ];
  folder = fileset.toSource {
    root = ./.;
    fileset = ./plugin.ts;
  };
  sources = fileset.toSource {
    root = ../.;
    fileset = fileset.unions (
      [
        ./plugin.ts
        ./plugin.test.ts
      ]
      ++ map (name: ../. + "/${name}/plugin.ts") others
    );
  };
in
pkgs.runCommand "korri-systems-plugin-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.typescript
    ];
    PUBLIC_LIBRETRO_SYSTEMS = builtins.toJSON (import ../libretro/systems.nix);
  }
  ''
    id=$(${pkgs.lib.getExe devDeclaration} --namespace @korri ${folder} plugin.ts)
    test "$id" = "@korri:systems"
    mkdir work
    cp -R --no-preserve=mode ${sources} work/plugins
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/systems/plugin.ts
    bun test plugins/systems/plugin.test.ts
    touch "$out"
  ''
