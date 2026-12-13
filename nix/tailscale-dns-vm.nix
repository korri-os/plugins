# korri#703: the Tailscale plugin's own unit file, run as the plugin host
# runs it (its program tokens replaced, its state and runtime folders
# added, ADR 0117), lets tailscaled set its own link's DNS in
# systemd-resolved, and nothing else. A disposable VM; no tailnet is joined.
{ pkgs, program }:
let
  # The unit as the plugin host writes it (Korri
  # services/korrid/plugin-host/src/unit/folder.rs): the file as written,
  # with each `{program:tailscale/<key>}` replaced by the file's path.
  units = pkgs.runCommand "korri-tailscale-dns-vm-units" { } ''
    mkdir -p "$out/lib/systemd/system/tailscaled.service.d"
    sed -e 's|{program:tailscale/daemon}|${program}/bin/tailscaled|g' \
      -e 's|{program:tailscale/dns}|${program}/lib/tmpfiles.d/korri-tailscale-dns.conf|g' \
      ${program}/lib/systemd/system/tailscaled.service \
      > "$out/lib/systemd/system/tailscaled.service"
    if grep -F '{program:' "$out/lib/systemd/system/tailscaled.service"; then exit 1; fi
    printf '[Service]\nStateDirectory=korri-plugin-tailscale\nStateDirectoryMode=0700\nRuntimeDirectory=korri-plugin-tailscale\nRuntimeDirectoryMode=0700\n' \
      > "$out/lib/systemd/system/tailscaled.service.d/host.conf"
  '';
  busctl = "${pkgs.systemd}/bin/busctl";
in
pkgs.testers.runNixOSTest {
  name = "korri-tailscale-dns";
  nodes.machine = {
    services.resolved.enable = true;
    security.polkit.enable = true;
    boot.kernelModules = [ "tun" ];
    systemd.packages = [ units ];
  };
  testScript = ''
    import shlex

    RULE = "/run/polkit-1/rules.d/50-korri-tailscale-dns.rules"

    def ifindex(link):
        return machine.succeed(f"cat /sys/class/net/{link}/ifindex").strip()

    def as_user(user, *call):
        # One resolved call over D-Bus, as a dynamic user, the way
        # tailscaled.service runs (DynamicUser=yes, User=...).
        return (
            f"systemd-run --wait --pipe --quiet -p DynamicUser=yes -p User={user} "
            "${busctl} call org.freedesktop.resolve1 /org/freedesktop/resolve1 "
            "org.freedesktop.resolve1.Manager " + " ".join(shlex.quote(a) for a in call)
        )

    def link_dns(user, link):
        return as_user(user, "SetLinkDNS", "ia(iay)", ifindex(link), "1", "2", "4", "100", "100", "100", "100")

    def tailscaled_calls(user, link):
        # The calls whose failure stops tailscaled's DNS (tailscale
        # net/dns/resolved.go), then the best-effort ones.
        index = ifindex(link)
        return [
            link_dns(user, link),
            as_user(user, "SetLinkDomains", "ia(sb)", index, "1", "tailnet.test", "true"),
            as_user(user, "SetLinkDefaultRoute", "ib", index, "false"),
            as_user(user, "SetLinkLLMNR", "is", index, "no"),
            as_user(user, "SetLinkMulticastDNS", "is", index, "no"),
            as_user(user, "SetLinkDNSSEC", "is", index, "no"),
            as_user(user, "SetLinkDNSOverTLS", "is", index, "no"),
        ]

    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("systemd-resolved.service")
    machine.succeed("ip link add dummy0 type dummy", "ip link set dummy0 up")

    with subtest("without the unit's rule, resolved refuses tailscaled's user"):
        machine.succeed("ip link add tailscale0 type dummy", "ip link set tailscale0 up")
        machine.fail(link_dns("tailscaled", "tailscale0"))
        machine.succeed("ip link del tailscale0")

    def started():
        machine.succeed("systemctl start tailscaled.service")
        machine.wait_for_unit("tailscaled.service")
        machine.wait_until_succeeds("test -e /sys/class/net/tailscale0")
        machine.succeed(f"test -L {RULE}")
        machine.succeed(f"test \"$(readlink {RULE})\" = ${program}/share/polkit-1/rules.d/50-korri-tailscale-dns.rules")
        # tailscaled sets its own (empty, signed-out) link DNS as it starts;
        # let that settle so it does not overwrite the probe's.
        machine.sleep(5)

    def allowed_only_on_its_own_link():
        for call in tailscaled_calls("tailscaled", "tailscale0"):
            machine.succeed(call)
        dns = machine.succeed("resolvectl dns tailscale0")
        assert "100.100.100.100" in dns, dns
        domain = machine.succeed("resolvectl domain tailscale0")
        assert "~tailnet.test" in domain, domain
        # Another link, another user, a manager-wide action: refused.
        machine.fail(link_dns("tailscaled", "dummy0"))
        machine.fail(link_dns("korri-other", "tailscale0"))
        machine.fail(as_user("tailscaled", "FlushCaches"))

    with subtest("the unit puts the rule in place, and polkit allows tailscaled"):
        started()
        allowed_only_on_its_own_link()
        # tailscaled itself set its (signed-out) link DNS as it started. Only
        # FlushCaches, manager-wide and outside the rule, is refused, and
        # tailscaled only logs that.
        journal = machine.succeed("journalctl -u tailscaled.service -o cat")
        assert "dns: OScfg:" in journal, journal
        assert "failed to configure resolved" not in journal, journal

    with subtest("a restart keeps it"):
        machine.succeed("systemctl restart tailscaled.service")
        started()
        allowed_only_on_its_own_link()

    with subtest("a reboot drops the rule, and the next start puts it back"):
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("systemd-resolved.service")
        machine.succeed(f"test ! -e {RULE}")
        machine.succeed("ip link add dummy0 type dummy", "ip link set dummy0 up")
        started()
        allowed_only_on_its_own_link()
  '';
}
