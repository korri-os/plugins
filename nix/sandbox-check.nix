# Package, admission and offline unit checks for the sandbox modifier
# (@korri:sandbox). The package holds only the generated manifest and
# plugin.ts; the tests stay in this repository.
{
  pkgs,
  package,
  contract,
  hostPackage,
}:
pkgs.runCommand "korri-sandbox-plugin-check"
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
      .entry == "plugin.ts" and .sources == ["plugin.ts"] and
      .packages == {} and .files == {} and .services == {} and .ports == {} and
      (has("requires") | not) and (has("hosts") | not)
    ' ${package}/manifest.json
    (cd ${package} && find . -mindepth 1 | sort) > contents.txt
    printf '%s\n' ./manifest.json ./plugin.ts | diff -u - contents.txt
    ${hostPackage}/bin/korri-plugin seed ${package} https://cache.example.invalid > receipt.json
    jq -e '.id == "@korri:sandbox" and .desired.state == "Enabled" and .previous == null' receipt.json
    mkdir -p work/plugins/sandbox work/contracts/generated
    cp ${package}/plugin.ts work/plugins/sandbox/
    cp ${../plugins/sandbox/plugin.test.ts} work/plugins/sandbox/plugin.test.ts
    cp -r ${contract}/. work/contracts/generated/
    cd work
    tsc --noEmit --strict --skipLibCheck --target ES2022 --module ESNext \
      --moduleResolution Bundler plugins/sandbox/plugin.ts
    bun test plugins/sandbox/plugin.test.ts
    touch "$out"
  ''
