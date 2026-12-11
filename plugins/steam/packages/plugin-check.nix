# Checks of the folder's `steam` program with the `fex` program's config
# (Core ADR 0107). nix/folder-check.nix admits the folders.
{
  pkgs,
  program,
  fexProgram,
}:
pkgs.runCommand "steam-program-check"
  {
    nativeBuildInputs = [ pkgs.python3 ];
  }
  ''
    python3 - ${program} ${fexProgram} ${
      if pkgs.stdenv.hostPlatform.isAarch64 then "arm" else "x86"
    } <<'PY'
    import json
    from pathlib import Path
    import subprocess
    import sys
    import tempfile

    program, fex = map(Path, sys.argv[1:3])
    arm = sys.argv[3] == 'arm'
    # Core ADR 0083: no FEX or Proton build is required. The runners name
    # those plugins' artifacts, and korrid passes the files of the plugins
    # that declare them.
    files = {name: str(program / 'bin' / name) for name in (
        'korri-steam-host', 'steam-engine-session', 'steam-legacycompat-unpack',
        'steam-runtime-unpack', 'steam-session')}
    for name in ('steam-legacycompat-unpack', 'steam-runtime-unpack'):
        result = subprocess.run([files[name]], capture_output=True)
        assert result.returncode == 1 and b'usage' in result.stderr, (name, result.stderr)
    # The engine runner's programs refuse a bad start before they touch anything.
    host = files['korri-steam-host']
    result = subprocess.run([host], env={'HOME': '/nonexistent/home'}, capture_output=True)
    assert result.returncode == 2 and b'usage' in result.stderr, result.stderr
    result = subprocess.run([host, '/nonexistent/linuxarm64/steamclient.so'], env={'HOME': '/x/home'},
                            capture_output=True)
    assert result.returncode == 2 and b'steamclient.so' in result.stderr, result.stderr
    engine_session = files['steam-engine-session']
    assert subprocess.run([engine_session], capture_output=True).returncode == 2
    result = subprocess.run([engine_session, '401710'], env={}, capture_output=True)
    assert result.returncode == 2 and b'STEAM_ENGINE_HOME' in result.stderr, result.stderr
    runner = files['steam-session']
    assert Path(runner).is_file()
    assert subprocess.run([runner], capture_output=True).returncode == 2
    assert subprocess.run([runner, '401710;false'], capture_output=True).returncode == 2
    result = subprocess.run([runner, '401710'], env={}, capture_output=True)
    assert result.returncode == 2, result.stderr
    assert b'STEAM_HOME' in result.stderr
    home = tempfile.mkdtemp()
    result = subprocess.run([runner, '401710'], env={'STEAM_HOME': home, 'HOME': home},
                            capture_output=True)
    assert result.returncode == 2, result.stderr
    if arm:
        assert b'KORRI_FEX_CONFIG must be an absolute path' in result.stderr, result.stderr
        runtime = {
            'STEAM_HOME': home, 'HOME': home,
            'KORRI_FEX_CONFIG': str(fex / 'share/fex-emu'),
            'KORRI_FEX_ROOTFS': '/nonexistent/fex/rootfs/archlinux-2026-01-08-mesa-26.1.2',
            'KORRI_PROTON_CACHYOS': home,
        }
        result = subprocess.run([runner, '401710'], env=runtime, capture_output=True)
        assert result.returncode == 2, result.stderr
        assert b'KORRI_FEX_ROOTFS is not a directory' in result.stderr, result.stderr
    else:
        # x86_64 needs only Proton: no FEX path is checked.
        assert b'KORRI_PROTON_CACHYOS must be an absolute path' in result.stderr, result.stderr
        assert b'FEX' not in result.stderr, result.stderr
        result = subprocess.run(
            [runner, '401710'],
            env={'STEAM_HOME': home, 'HOME': home, 'KORRI_PROTON_CACHYOS': '/nonexistent/proton'},
            capture_output=True,
        )
        assert result.returncode == 2, result.stderr
        assert b'KORRI_PROTON_CACHYOS is not a directory' in result.stderr, result.stderr
    PY
    touch "$out"
  ''
