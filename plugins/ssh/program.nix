# The `ssh` program of the @korri:ssh plugin folder (Korri ADR 0107, 0117):
# the patched OpenSSH, its configuration, the preparation and start scripts
# and the unit file the plugin host runs as written.
{ pkgs }:
let
  # OpenSSH normally signals readiness after even one address binds. The
  # firewall must not open both families for a partly occupied listener set.
  openssh = pkgs.openssh.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./require-complete-listeners.patch ];
  });
  upstream = import ./upstream.nix { inherit pkgs openssh; };
  configuration = pkgs.runCommand "korri-sshd-config" { } ''
    mkdir -p "$out/etc/ssh"
    cat ${./sshd_config} ${upstream.config} > "$out/etc/ssh/sshd_config"
    ${pkgs.buildPackages.openssh}/bin/sshd -G -T -f "$out/etc/ssh/sshd_config" > /dev/null
  '';
  config = "${configuration}/etc/ssh/sshd_config";
  substitute =
    path:
    pkgs.lib.replaceStrings
      [ "@openssh@" "@coreutils@" "@config@" ]
      [ (toString openssh) (toString pkgs.coreutils) config ]
      (builtins.readFile path);
  preparation = pkgs.writeShellScriptBin "korri-sshd-prepare" (substitute ./prepare.sh);
  startup = pkgs.writeShellScriptBin "korri-sshd-start" (substitute ./start.sh);
in
# plugin.ts opens the port the pinned NixOS module listens on; keep them one.
assert pkgs.lib.assertMsg (
  upstream.ports.allowedTCPPorts == [ 2222 ]
  && pkgs.lib.hasInfix "allowedTCPPorts: [2222]" (builtins.readFile ./plugin.ts)
) "plugins/ssh: plugin.ts ports must equal the OpenSSH module's ports";
pkgs.runCommand "korri-ssh-program"
  {
    passthru = { inherit openssh upstream config; };
  }
  ''
    mkdir -p "$out/bin" "$out/etc/ssh" "$out/lib/systemd/system"
    ln -s ${openssh}/bin/sshd ${openssh}/bin/ssh-keygen "$out/bin/"
    ln -s ${preparation}/bin/korri-sshd-prepare ${startup}/bin/korri-sshd-start "$out/bin/"
    ln -s ${config} "$out/etc/ssh/sshd_config"
    cp ${./korri-ssh.service} "$out/lib/systemd/system/korri-ssh.service"
  ''
