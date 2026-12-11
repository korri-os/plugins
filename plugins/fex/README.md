# FEX

`@korri:fex` ships the FEX x86 emulation runtime for runners that require it.
It declares no runner and no handler.

## Files

`@korri:fex` is a plugin folder (Core ADR 0107). Its one program, `fex`
(`program.nix`, flake output `korri-fex-program`), names these paths. A runner
that names an artifact of this plugin reads them from its launch input under
`@korri:fex/fex/<key>`:

| Key | File |
|---|---|
| `config` | FEX configuration directory: `Config.json` and `AppConfig/steamwebhelper.json`, moved unchanged from the Steam plugin |
| `fex-unpack` | Native program that unpacks the verified rootfs files; korrid runs it, runners do not |

## Artifact `@korri:fex/rootfs`

`plugin.ts` declares the pinned x86 rootfs as the artifact `rootfs`, for
`aarch64-linux` only (Core ADR 0052): an x86_64 device runs x86 code natively,
skips the artifact, and a runner that lists it starts without it. Its version
is `archlinux-2026-01-08-mesa-26.1.2`: the ArchLinux 2026-01-08 squashfs
(1.16 GB) followed by ten Arch Mesa `1:26.1.2-1` overlay packages (0.03 GB),
each with its URL, `sha256:<hex>` and `bytes` from the server's
Content-Length. `plugin.ts` is the single source of these pins. The rootfs is
not in the plugin closure.

A runner that lists `@korri:fex/rootfs` in its `artifacts` receives the ready
directory, `<storage-root>/cache/fex/rootfs/archlinux-2026-01-08-mesa-26.1.2/`,
in its launch input as `artifacts["@korri:fex/rootfs"]`. korrid downloads,
resumes and verifies the files, runs `fex-unpack` in a work directory, makes
the tree read-only, flushes it and renames it to the ready directory. See ADR
0012.

## `fex-unpack <work-dir> <squashfs> <overlay>...`

korrid invokes it with the verified files in declared order.

1. It unsquashes the base into `<work-dir>` and makes the tree writable for
   the overlays.
2. It extracts each overlay package over it, in order, without the package
   metadata files.
3. It opens every file and directory to the group class for read and
   traverse, removes group write, and clears setuid and setgid bits.
4. It checks the Mesa files and the x86_64 and i686 Freedreno ICD machine
   types, as the former Nix build did.

Step 3 exists because the game user reads the rootfs through the cache's
POSIX ACL, and the group bits of each file are its ACL mask. Without it, the
image's owner-only modes (`etc/shadow`, `var/lib/private`) and every overlay
file stay unreadable: tar creates them under the cache's default ACL, whose
mask is empty, and does not chmod them afterwards. The RG353M showed 94 such
paths, among them `usr/lib/libGLX_mesa.so.0.0.0`, on 2026-10-21.

It writes only under `<work-dir>`. Exit status: 0 ready, 1 failed (including
usage). Diagnostics go to stderr; stdout carries nothing korrid reads. tar,
squashfs-tools and zstd come from Nix. Nothing is compiled on the device.

## Checks

Build these on a build machine, never on a device. `packages/check.nix` runs
`rootfs/test_unpack.py` against small synthetic archives, `bash -n` and
shellcheck. The tests unpack owner-only modes (0500, 0600, 0700) and assert
group read and traverse, no group write and no setuid or setgid bit. One test
also sets the RG353M cache ACL on the work directory and asserts the game
user's effective rights; the Nix sandbox refuses ACLs, so that test skips
there and runs where ACLs work:

```sh
nix shell nixpkgs#acl nixpkgs#squashfsTools nixpkgs#zstd -c \
  sh -c 'cd plugins/fex/rootfs && python3 -m unittest -v test_unpack'
```
 `packages/plugin-check.nix` checks the built package for the target
system.
