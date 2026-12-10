// @korri:ssh, a plugin folder (Korri ADR 0107, 0117): key-only OpenSSH on
// TCP 2222 for device administration. The plugin host runs the unit file of
// the `ssh` program as written and opens the port.
export const name = "ssh"
export const title = "OpenSSH (key-only device administration)"

export const programs = {
  ssh: {
    nix: { flake: "../..#korri-ssh-program" },
    paths: {
      prepare: "bin/korri-sshd-prepare",
      start: "bin/korri-sshd-start",
      unit: "lib/systemd/system/korri-ssh.service",
    },
  },
}

export const services = ["ssh/unit"]

// The pinned NixOS OpenSSH module's port (upstream.nix); program.nix checks
// that the two agree.
export const ports = { allowedTCPPorts: [2222] }
