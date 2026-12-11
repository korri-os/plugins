# Checks of the folder's `fex` program (Core ADR 0107). Build for the target
# system on a build machine; nothing here downloads the rootfs.
# nix/folder-check.nix admits the folder.
{ pkgs, program }:
pkgs.runCommand "fex-program-check"
  {
    nativeBuildInputs = [ pkgs.python3 ];
  }
  ''
    python3 - ${program} <<'PY'
    import json
    from pathlib import Path
    import subprocess
    import sys

    program = Path(sys.argv[1])
    files = {'config': str(program / 'share/fex-emu'), 'fex-unpack': str(program / 'bin/fex-unpack')}
    config = Path(files['config'])
    assert json.loads((config / 'Config.json').read_text())['Config']['RootFS'] == 'ArchLinux'
    assert (config / 'AppConfig/steamwebhelper.json').is_file()
    unpack = files['fex-unpack']
    for arguments in ([], ['/nonexistent-work-dir'], ['/nonexistent-work-dir', '/nonexistent.sqsh']):
        result = subprocess.run([unpack, *arguments], capture_output=True)
        assert result.returncode == 1, (arguments, result)
        assert not result.stdout, result.stdout
    PY
    touch "$out"
  ''
