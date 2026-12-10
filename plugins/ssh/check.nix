# The @korri:ssh plugin folder (Core ADR 0107, 0117): korrid admits it as it
# does on a device, and the `ssh` program holds every path plugin.ts names,
# with a unit file that names them by token.
{
  pkgs,
  program,
  devDeclaration,
}:
let
  folder = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = ./plugin.ts;
  };
in
pkgs.runCommand "korri-ssh-folder-check" { } ''
  set -eu
  id=$(${pkgs.lib.getExe devDeclaration} --namespace @korri ${folder} plugin.ts)
  test "$id" = "@korri:ssh"
  test -x ${program}/bin/korri-sshd-prepare
  test -x ${program}/bin/korri-sshd-start
  unit=${program}/lib/systemd/system/korri-ssh.service
  grep -Fx 'User=root' "$unit"
  grep -Fx 'Type=notify' "$unit"
  grep -Fx 'ExecStartPre={program:ssh/prepare}' "$unit"
  grep -Fx 'ExecStart={program:ssh/start}' "$unit"
  # The start script runs the patched daemon with the packaged config.
  grep -F ${program.config} ${program}/bin/korri-sshd-start
  touch "$out"
''
