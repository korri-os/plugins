# @korri:save-detection (plugins/save-detection): korrid admits the folder
# as it does on a device (`korrid-dev-declaration`, the first step of
# `korri-plugin-dev`), then the handler is type-checked and plugin.test.ts
# runs it offline. Nothing here reaches the network (Core ADR 0121: no test
# calls a paid API).
{
  pkgs,
  devDeclaration,
}:
let
  inherit (pkgs.lib) fileset;
  folder = fileset.toSource {
    root = ./.;
    fileset = fileset.unions [
      ./plugin.ts
      ./detect.ts
    ];
  };
  sources = fileset.toSource {
    root = ./.;
    fileset = fileset.unions [
      ./plugin.ts
      ./detect.ts
      ./plugin.test.ts
    ];
  };
in
pkgs.runCommand "korri-save-detection-plugin-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.typescript
    ];
  }
  ''
    id=$(${pkgs.lib.getExe devDeclaration} --namespace @korri ${folder} detect.ts plugin.ts)
    test "$id" = "@korri:save-detection"
    mkdir work
    cp -R --no-preserve=mode ${sources}/. work/
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler --allowImportingTsExtensions plugin.ts
    bun test plugin.test.ts
    touch "$out"
  ''
