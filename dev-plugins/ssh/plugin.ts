export const name = "ssh"
export const title = "OpenSSH (key-only device administration)"
// DEV-ONLY (Korri dev_plugins): the programs come from this repository's flake.
// Placeholder shape, not approved: programs.<name>.nix = { flake, run? }.
export const programs = {
  "config": { nix: { flake: "../..#dev.ssh.config", run: "etc/ssh/sshd_config" } },
  "prepare": { nix: { flake: "../..#dev.ssh.prepare", run: "bin/korri-sshd-prepare" } },
  "ssh-keygen": { nix: { flake: "../..#dev.ssh.ssh-keygen", run: "bin/ssh-keygen" } },
  "sshd": { nix: { flake: "../..#dev.ssh.sshd", run: "bin/sshd" } },
  "start": { nix: { flake: "../..#dev.ssh.start", run: "bin/korri-sshd-start" } },
}
export const services = ["korri-ssh"]
