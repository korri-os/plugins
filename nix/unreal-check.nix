# Package, admission and offline unit checks for the Unreal engine adapter
# (@korri:unreal). The package holds only the generated manifest, plugin.ts
# and adapter.ts; the tests stay in this repository.
{
  pkgs,
  package,
  contract,
  hostPackage,
}:
pkgs.runCommand "korri-unreal-plugin-check"
  {
    nativeBuildInputs = [
      pkgs.bun
      pkgs.jq
      pkgs.typescript
    ];
  }
  ''
    jq -e '
      .publisher == {namespace: "@korri"} and
      .entry == "plugin.ts" and .sources == ["adapter.ts", "plugin.ts"] and
      .packages == {} and .files == {} and .services == {} and .ports == {} and
      (has("requires") | not) and (has("hosts") | not)
    ' ${package}/manifest.json
    (cd ${package} && find . -mindepth 1 | sort) > contents.txt
    printf '%s\n' ./adapter.ts ./manifest.json ./plugin.ts | diff -u - contents.txt
    ${hostPackage}/bin/korri-plugin seed ${package} https://cache.example.invalid > receipt.json
    jq -e '.id == "@korri:unreal" and .desired.state == "Enabled" and .previous == null' receipt.json
    mkdir -p work/plugins/unreal work/contracts/generated
    cp ${package}/plugin.ts ${package}/adapter.ts work/plugins/unreal/
    cp ${../plugins/unreal/plugin.test.ts} work/plugins/unreal/plugin.test.ts
    cp -r ${contract}/. work/contracts/generated/
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/unreal/plugin.ts
    bun test plugins/unreal/plugin.test.ts
    touch "$out"
  ''
