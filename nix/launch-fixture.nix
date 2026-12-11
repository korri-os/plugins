# A plugin folder as `korrid plugin-run` takes it in a build-host fixture.
# plugin-run reads a folder only under the device's plugin roots
# (/run/korrid-dev/plugins, /var/lib/korri-plugins); elsewhere it reads the
# launch manifest beside plugin.ts: the entry, the source inventory and the
# files map. This writes that manifest for the folder's sources, with each
# program path under its `<program>/<path key>` key as korrid resolves it
# (Core ADR 0107).
{
  pkgs,
  name,
  # The folder's source files, relative to plugins/<name>.
  sources ? [ "plugin.ts" ],
  # `<program>/<path key>` -> absolute path.
  files,
  # The folder; a generated one (a libretro core's) is a derivation.
  directory ? ../plugins + "/${name}",
}:
pkgs.runCommand "korri-${name}-launch-fixture"
  {
    manifest = builtins.toJSON {
      entry = "plugin.ts";
      inherit sources files;
    };
    passAsFile = [ "manifest" ];
  }
  ''
    mkdir -p "$out"
    ${pkgs.lib.concatMapStringsSep "\n" (
      source: "install -D -m 0644 ${directory + "/${source}"} \"$out/${source}\""
    ) sources}
    cp "$manifestPath" "$out/manifest.json"
  ''
