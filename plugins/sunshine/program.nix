# The `sunshine` program of the @korri:sunshine plugin folder (Korri ADR
# 0107, 0117): Sunshine, its runtime and input-seat helpers, and the unit
# files the plugin host runs as written.
{
  pkgs,
  sunshinePackage,
}:
let
  lib = pkgs.lib;
  substitute =
    path: replacements:
    lib.replaceStrings (builtins.attrNames replacements) (builtins.attrValues replacements) (
      builtins.readFile path
    );
  # A stringified source path embeds the whole flake hash and loses its context.
  # Package only the app bytes, with a tracked reference shared by both consumers.
  appsPackage = pkgs.writeTextFile {
    name = "korri-sunshine-apps";
    destination = "/share/sunshine/apps.json";
    text = builtins.readFile ./apps.json;
  };
  appsFile = "${appsPackage}/share/sunshine/apps.json";
  runtimePackage = pkgs.writeShellScriptBin "korri-sunshine-run" (
    substitute ./runtime.sh {
      "@coreutils@" = toString pkgs.coreutils;
      "@gnugrep@" = toString pkgs.gnugrep;
      "@jq@" = toString pkgs.jq;
      "@pipewire@" = toString pkgs.pipewire;
      "@sunshine@" = toString sunshinePackage;
      "@sway@" = toString pkgs.sway;
      "@apps@" = appsFile;
    }
  );
  rulesPackage = pkgs.writeTextFile {
    name = "korri-sunshine-input-rules";
    destination = "/lib/udev/rules.d/99-z-korri-sunshine-input.rules";
    text = builtins.readFile ./99-z-korri-sunshine-input.rules;
  };
  rulesFile = "${rulesPackage}/lib/udev/rules.d/99-z-korri-sunshine-input.rules";
  setupPackage = pkgs.writeShellScriptBin "korri-sunshine-input-seat-setup" (
    substitute ./input-seat-setup.sh {
      "@coreutils@" = toString pkgs.coreutils;
      # glibc ships getent in its own output, not in glibc.bin.
      "@getent@" = toString pkgs.getent;
      "@groupadd@" = toString pkgs.shadow;
      "@groupdel@" = toString pkgs.shadow;
      "@rules@" = toString rulesFile;
      "@udevadm@" = toString pkgs.systemd;
    }
  );
in
pkgs.runCommand "korri-sunshine-program"
  {
    passthru = {
      sunshine = sunshinePackage;
      inherit appsFile rulesFile;
    };
  }
  ''
    mkdir -p "$out/bin" "$out/share/sunshine" "$out/lib/udev/rules.d" "$out/lib/systemd/system"
    ln -s ${sunshinePackage}/bin/sunshine "$out/bin/sunshine"
    ln -s ${runtimePackage}/bin/korri-sunshine-run "$out/bin/korri-sunshine-run"
    ln -s ${setupPackage}/bin/korri-sunshine-input-seat-setup "$out/bin/korri-sunshine-input-seat-setup"
    ln -s ${pkgs.coreutils}/bin/sleep "$out/bin/sleep"
    ln -s ${appsFile} "$out/share/sunshine/apps.json"
    ln -s ${rulesFile} "$out/lib/udev/rules.d/99-z-korri-sunshine-input.rules"
    for unit in ${./korri-sunshine.service} ${./korri-sunshine-input-setup.service} ${./korri-sunshine-certificate-control.socket}; do
      cp "$unit" "$out/lib/systemd/system/$(stripHash "$unit")"
    done
  ''
