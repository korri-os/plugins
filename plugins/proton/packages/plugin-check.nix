# Checks of the folder's `proton` program (Core ADR 0107). Build for the
# target system on a build machine; nothing here downloads Proton.
# nix/folder-check.nix admits the folder.
{
  pkgs,
  program,
  protonToolName,
}:
pkgs.runCommand "proton-program-check"
  {
    nativeBuildInputs = [ pkgs.python3 ];
  }
  ''
    python3 - ${program} ${pkgs.lib.escapeShellArg protonToolName} <<'PY'
    from pathlib import Path
    import re
    import subprocess
    import sys

    program, tool = Path(sys.argv[1]), sys.argv[2]
    unpack = str(program / 'bin/cachyos-unpack')
    # The program installs the vdf it references from its own closure.
    vdfs = re.findall(r'/nix/store/[^"]+/compatibilitytool[.]vdf', Path(unpack).read_text())
    assert len(vdfs) == 1, vdfs
    vdf = Path(vdfs[0]).read_text()
    assert f'"{tool}"' in vdf and '@' not in vdf, vdf
    for arguments in ([], ['/nonexistent-work-dir'], ['/nonexistent-work-dir', '/nonexistent.tar.xz']):
        result = subprocess.run([unpack, *arguments], capture_output=True)
        assert result.returncode == 1, (arguments, result)
        assert not result.stdout, result.stdout
    PY
    touch "$out"
  ''
