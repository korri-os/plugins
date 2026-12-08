# DEV-ONLY (Korri plugin-model sketch, services/korrid/src/dev_plugins.rs).
#
# Each plugin.nix file key, alone, as a flake output that a dev plugin in
# dev-plugins/<name>/ names in its placeholder `programs` export
# (`programs.<key>.nix = { flake = "../..#dev.<name>.<key>", run }`).
#
# The output is the store output that holds `files.<key>`, read from the
# file's own string context, so plugin.nix stays the one source: no package
# is rebuilt or renamed, and `$out/<run>` is exactly the installed file.
# `run` is passed through so a check can compare it with the dev plugin.
{ lib, definitions }:
let
  holder =
    plugin: key: file:
    let
      context = builtins.getContext file;
      drvs = builtins.attrNames context;
      drv = builtins.head drvs;
      outputs = context.${drv}.outputs or [ ];
      parts = builtins.match "(/nix/store/[^/]+)/(.+)" (builtins.unsafeDiscardStringContext file);
    in
    assert lib.assertMsg (
      builtins.length drvs == 1 && builtins.length outputs == 1 && parts != null
    ) "dev program ${plugin}.${key}: the file must be a path inside exactly one derivation output";
    {
      type = "derivation";
      name = "dev-${plugin}-${key}";
      drvPath = builtins.appendContext drv { ${drv} = { allOutputs = true; }; };
      outPath = builtins.appendContext (builtins.elemAt parts 0) {
        ${drv} = {
          inherit outputs;
        };
      };
      outputName = builtins.head outputs;
      run = builtins.elemAt parts 1;
    };
in
lib.mapAttrs (plugin: definition: lib.mapAttrs (holder plugin) (definition.files or { })) definitions
