{
  pkgs,
  tailscale,
  devDeclaration,
}:
pkgs.runCommand "korri-tailscale-package-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
  # The `tailscale` program of the plugin folder (Core ADR 0107, 0117).
  program=${tailscale}
  source=${../plugins/tailscale}
  # korrid admits the folder as it does on a device.
  id=$(${pkgs.lib.getExe devDeclaration} --namespace @korri ${
    pkgs.lib.fileset.toSource {
      root = ../plugins/tailscale;
      fileset = ../plugins/tailscale/plugin.ts;
    }
  } plugin.ts)
  test "$id" = "@korri:tailscale"
  cli=$program/bin/tailscale
  daemon=$program/bin/tailscaled
  test "$(readlink "$cli")" = ${pkgs.tailscale}/bin/tailscale
  test "$(readlink "$daemon")" = ${pkgs.tailscale}/bin/tailscaled
  test -x "$cli"
  test -x "$daemon"
  account=$program/bin/korri-tailscale-account
  test -x "$account"
  # plugin.ts declares the program's paths, its one service, its port and
  # the one account (Core ADR 0089) by program path.
  grep -F 'daemon: "bin/tailscaled",' $source/plugin.ts
  grep -F 'unit: "lib/systemd/system/tailscaled.service",' $source/plugin.ts
  grep -Fx 'export const services = ["tailscale/unit"]' $source/plugin.ts
  grep -Fx 'export const ports = { allowedUDPPorts: [41641] }' $source/plugin.ts
  grep -F 'program: "tailscale/account",' $source/plugin.ts
  # No Tailscale mark ships (README.md, "Logo").
  ! grep -q 'logo:' $source/plugin.ts

  # The unit file runs as written, with the program's paths as tokens.
  unit=$program/lib/systemd/system/tailscaled.service
  grep -Fx 'Type=notify' "$unit"
  grep -Fx 'DynamicUser=yes' "$unit"
  grep -Fx 'DeviceAllow=/dev/net/tun rw' "$unit"
  grep -Fx 'CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW' "$unit"
  grep -Fx 'AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW' "$unit"
  grep -Fx 'ExecStart={program:tailscale/daemon} --state=''${STATE_DIRECTORY}/tailscaled.state --socket=''${RUNTIME_DIRECTORY}/tailscaled.sock --port=41641' "$unit"
  grep -Fx 'ExecStopPost={program:tailscale/daemon} --cleanup' "$unit"
  # The auth key is an encrypted systemd credential (Core ADR 0117).
  grep -Fx 'LoadCredentialEncrypted=authkey:tailscale.authkey' "$unit"
  ! grep -q '^LoadCredential=' "$unit"

  # korri#703: before each start, as root, the unit links the polkit rule
  # into /run and makes polkit load it. The rule names the unit's user and
  # tailscaled's own link, and no tailnet.
  grep -F 'dns: "lib/tmpfiles.d/korri-tailscale-dns.conf",' $source/plugin.ts
  grep -Fx 'User=tailscaled' "$unit"
  grep -Fx 'ExecStartPre=-+systemd-tmpfiles --create {program:tailscale/dns}' "$unit"
  grep -Fx 'ExecStartPre=-+systemctl try-reload-or-restart polkit.service' "$unit"
  rules=$program/share/polkit-1/rules.d/50-korri-tailscale-dns.rules
  grep -Fx "L+ /run/polkit-1/rules.d/50-korri-tailscale-dns.rules - - - - $rules" \
    $program/lib/tmpfiles.d/korri-tailscale-dns.conf
  grep -F 'subject.user == "tailscaled"' "$rules"
  grep -F 'action.lookup("interface") == "tailscale0"' "$rules"
  if grep -q 'ts\.net' "$rules"; then exit 1; fi

  "$cli" version > cli-version
  "$daemon" --version > daemon-version
  test "$(head -n 1 cli-version)" = ${pkgs.lib.escapeShellArg pkgs.tailscale.version}
  test "$(head -n 1 daemon-version)" = ${pkgs.lib.escapeShellArg pkgs.tailscale.version}

  # Never consult the build machine's daemon or join a tailnet.
  if "$cli" --socket="$TMPDIR/not-running.sock" status --json > status 2> error; then
    echo "tailscale status succeeded without a daemon" >&2
    exit 1
  fi
  test -s error

  # The account host against the plugin's own CLI with no daemon: it says the
  # daemon does not answer, and ends at the end of its input.
  mkdir run
  printf 'status\n' | RUNTIME_DIRECTORY="$TMPDIR/run" timeout 60 "$account" > account-events
  jq -e -s '. == [{"event": "signin_failed", "reason": "daemon_unreachable"}]' account-events
  RUNTIME_DIRECTORY="$TMPDIR/run" timeout 10 "$account" < /dev/null > account-empty
  test ! -s account-empty

  mkdir -p "$out"
  cp cli-version daemon-version "$out/"
''
