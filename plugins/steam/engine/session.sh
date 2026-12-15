# steam-engine-session <appid>: the Steam plugin's engine runner (P/engine) session
# program, in the game unit (ADR 0083, contract of korri#518). It is the
# product form of the spike's scripts/mini/steam-shim.sh: no Valve client and
# no Steam UI run. korrid has started korri-steam-host for this session
# before this unit; the two talk through the launch channel:
#   $KORRI_STEAM_ENGINE_CHANNEL/commands      the host's command FIFO
#   $KORRI_STEAM_ENGINE_CHANNEL/session.lock  held by this program for its life
#   $KORRI_STEAM_ENGINE_CHANNEL/events.jsonl  the host's events (korrid appends)
# Order: take the session lock; `install <appid>` (the update before every
# launch); `launched <appid>` and its launch sync; the game through Proton;
# `exited <appid>`. The host runs the exit sync, also when this unit is
# killed (it sees the session lock free). With Steam Cloud on, the host holds
# that sync's upload until korrid has restored the one-launch values, after
# this unit has ended (ADR 0101). packages/engine.nix substitutes the
# @...@ paths. No per-game logic.
set -Euo pipefail
umask 077

appid="$1"
channel="$KORRI_STEAM_ENGINE_CHANNEL"
fifo="$channel/commands"
events="$channel/events.jsonl"
root="$STEAM_ENGINE_HOME"
steam="$root/steam"
home="$root/home"
# The person's copy of Valve's Steam Linux Runtime, by its version (step 6).
runtimes="$root/runtime"
runtime="$runtimes/$(basename "$KORRI_STEAM_RUNTIME")"
fhs=@fhs@/bin/korri-steam-engine-fhs
# Korri's nested sandbox (Korri ADR 0124) spells the game unit's X display as
# its socket path, unix:/tmp/.X11-unix/XN. Landlock denies libxcb's abstract
# socket for :N, and libxcb stops there. The FHS and pressure-vessel read only
# the :N spelling: given the path, each puts an empty /tmp/.X11-unix in its
# sandbox, and Wine finds no X server (asama, 2026-12-14: Hades ran and never
# showed a window). So both sandboxes get :N and share socket XN at its own
# path; `env` gives the game the path spelling back inside them.
game_display=()
if [[ "${DISPLAY:-}" =~ ^unix:/tmp/\.X11-unix/X([0-9]+)$ ]]; then
  game_display=(env "DISPLAY=$DISPLAY")
  export DISPLAY=":${BASH_REMATCH[1]}"
fi

say() { printf 'steam-engine-session: %s\n' "$*" >&2; }
notify() {
  if [[ -n "${NOTIFY_SOCKET:-}" ]]; then
    systemd-notify --status="$1" || say "could not report: $1"
  fi
}
fail() {
  # $1: exit status; $2: the refusal korrid shows; $3: diagnostics.
  say "${3:-$2}"
  notify "plugin-launch: $2"
  exit "$1"
}
# One line to the host's FIFO. open() waits until the host reads, so it is
# bounded. The writer is this program's own bash ($BASH, an absolute store
# path): the game unit has no sh on its PATH.
to_host() {
  # The inner shell expands its own arguments.
  # shellcheck disable=SC2016
  timeout "$2" "$BASH" -c 'printf "%s\n" "$1" >"$2"' _ "$1" "$fifo" 7>&-
}
# A refusal the host has not reported itself. A wrapper in the game unit
# (gamescope) can end with 0 around this program's exit and take the STATUS
# text with it, so the session host reports the refusal in its events
# (`launch_refused`), where korrid reads it. Only a word from the host's
# closed list is sent. Best effort: a host that is gone cannot report.
# $1: the word; the rest as for fail.
refuse() {
  local word="$1"
  shift
  to_host "refused $word" 5 2>/dev/null ||
    say "could not report the refusal $word to the engine host"
  fail "$@"
}

# The generated steps of runners.engine.steps; steps only move forward.
# shellcheck source=/dev/null
source @steps@
step_index=-1
reach_step() {
  local index
  # The generated steps module assigns this array.
  # shellcheck disable=SC2154
  for index in "${!launch_steps[@]}"; do
    if [[ "${launch_steps[$index]}" == "$1" ]] && (( index > step_index )); then
      step_index=$index
      notify "korri-step: $1"
      return 0
    fi
  done
}

# 1. The session lock, for this program's whole life. Children close fd 7, so a
# Wine process that outlives the game cannot hold it. The game unit's cgroup
# goes into the file for the host's pid translation (truncating keeps the lock).
exec 7>>"$channel/session.lock"
flock -w 30 7 || refuse session_busy 126 'Steam engine: another session holds this launch' 'session lock busy'
sed -n 's/^0:://p' /proc/self/cgroup >"$channel/session.lock"

# Events of the host, from byte offset $1 on, one JSON object per line.
events_from() { tail -c +"$(( $1 + 1 ))" "$events" 2>/dev/null || true; }
events_size() { stat -c %s "$events" 2>/dev/null || echo 0; }
send() {
  say "command: $1"
  to_host "$1" 10 ||
    fail 126 'Steam engine: the engine host does not answer' "cannot write '$1' to the host"
}
# A line's string field, for the host's own fixed JSON (no nesting).
field() { jq -r --arg key "$1" '.[$key] // empty' <<<"$2" 2>/dev/null || true; }
# The host's end before the game: its engine states, a refusal of the start
# wrapper or of the host (`launch_refused host_failed`), its stop, or, once it
# has written any event, its host lock free again (a crash, for example in
# steamclient.so, writes nothing). Returns 1 while the host runs.
host_gone() {
  local all line
  all=$(events_from 0)
  if line=$(grep -aE '"event":"(engine_map_missing|engine_mismatch)"' <<<"$all" | tail -n 1) && [[ -n "$line" ]]; then
    fail 126 'Steam engine: this engine build is not available on this device' "$line"
  fi
  if line=$(grep -aF '"event":"engine_refused"' <<<"$all" | tail -n 1) && [[ -n "$line" ]]; then
    fail 126 'Steam engine: Steam refused the pinned engine' "$line"
  fi
  if line=$(grep -aF '"reason":"host_failed"' <<<"$all" | tail -n 1) && [[ -n "$line" ]]; then
    local message
    message=$(field message "$line")
    fail 126 "${message:-Steam engine: the engine host stopped}" "$line"
  fi
  if grep -aqF '"phase":"stopped"' <<<"$all"; then
    fail 126 'Steam engine: the engine host stopped' 'host phase stopped'
  fi
  if [[ -n "$all" ]] && flock -n "$channel/host.lock" true 7>&-; then
    fail 126 'Steam engine: the engine host stopped' 'host lock free: the host is gone'
  fi
  return 1
}

# 2. A signed-in (or offline) engine. Without a saved login korrid shows the
# QR sign-in; this launch waits for it, or korrid stops it on Cancel.
say "waiting for the engine host"
deadline=$((SECONDS + 1800))
until events_from 0 | grep -aqE '"event":"logon_state".*("logged_on":true|"offline":true)'; do
  host_gone || true
  (( SECONDS < deadline )) || refuse signin_timeout 124 'Steam engine: no Steam sign-in' 'no signed-in engine within 1800 s'
  sleep 0.5
done

# 3. Install or update before every launch.
mark=$(events_size)
send "install $appid"
result=""
deadline=$((SECONDS + 4000))
while [[ -z "$result" ]]; do
  while IFS= read -r line; do
    case "$line" in
      *'"event":"app_progress","appid":'"$appid",*) reach_step update ;;
      *'"event":"app_job_finished","appid":'"$appid",*'"kind":"install"'*) result=$(field result "$line") ;;
    esac
  done < <(events_from "$mark")
  [[ -n "$result" ]] && break
  host_gone || true
  (( SECONDS < deadline )) || refuse install_timeout 124 'Steam engine: the game update did not finish' 'install timeout'
  sleep 0.5
done
case "$result" in
  installed|already_installed) ;;
  offline)
    [[ -f "$steam/steamapps/appmanifest_$appid.acf" ]] ||
      refuse not_installed_offline 126 'Steam engine: the game is not installed and Steam is offline' "install result $result" ;;
  *) refuse install_failed 126 'Steam engine: Steam could not install or update the game' "install result $result" ;;
esac

# 4. The launch sync. A Steam Cloud conflict starts no game: korrid turns it
# into a save split and sends `resolve` before the next launch. When another
# device's save has not finished uploading, the host reports `cloud_pending`
# and waits: korrid asks the person and answers the host with `retry` or
# `play-anyway` (owner decision, 2026-11-21). This program waits with no
# limit while the question is open; korrid stops the unit on Cancel.
# The sync then holds (`sync_held`) until korrid has written the game's
# settings after Steam's download (ADR 0101), and korrid's `release` ends
# it. A hold that ends without a release (`hold_expired`), or this
# program's own limit during a hold, starts no game.
reach_step sync
mark=$(events_size)
send "launched $appid"
result=""
# The host's own limit (KORRI_STEAM_LAUNCH_SYNC_SECONDS, 120 s) and a margin;
# it starts again with each answer, as the host's does.
limit=$(( ${KORRI_STEAM_LAUNCH_SYNC_SECONDS:-120} + 10 ))
deadline=$((SECONDS + limit))
answers=0
held="" expired=""
while [[ -z "$result" ]]; do
  asking="" answered=0 holding=""
  while IFS= read -r line; do
    case "$line" in
      *'"event":"sync_finished","appid":'"$appid",'"kind":"launch"'*) result=$(field result "$line") ;;
      *'"event":"cloud_pending","appid":'"$appid",*) asking=1 ;;
      *'"event":"cloud_pending_answered","appid":'"$appid",*) asking="" answered=$((answered + 1)) ;;
      *'"event":"sync_held","appid":'"$appid",'"kind":"launch"'*) holding=1 ;;
    esac
  done < <(events_from "$mark")
  [[ -n "$result" ]] && break
  if (( answered > answers )); then
    answers=$answered
    deadline=$((SECONDS + limit))
  fi
  # The hold has its own limit in the host; this program's starts again.
  if [[ -n "$holding" && -z "$held" ]]; then
    held=1
    deadline=$((SECONDS + limit))
  fi
  host_gone || true
  [[ -n "$asking" ]] || (( SECONDS < deadline )) || { result=timeout expired=1; break; }
  sleep 0.5
done
say "launch sync: $result"
if [[ "$result" == conflict ]]; then
  fail 126 'steam-cloud-conflict' "Steam Cloud conflict for AppID $appid"
fi
if [[ "$result" == hold_expired || ( -n "$expired" && -n "$held" ) ]]; then
  refuse settings_not_applied 126 "Steam engine: Korri did not apply the game's settings in time" "launch sync $result: no release"
fi

# 5. The game, from Steam's own launch entry in appinfo.vdf.
reach_step game
installdir=$(sed -n 's/^[[:space:]]*"installdir"[[:space:]]*"\(.*\)"$/\1/p' "$steam/steamapps/appmanifest_$appid.acf" | head -n 1)
# The launch entry of the build that is installed: the installed depots'
# platform first (a Linux depot runs natively, a Windows one through Proton),
# and only an entry whose executable is on disk. Never start a missing file.
# A Windows entry's paths match the files case-insensitively, as on Windows
# (appinfo names vvvvvv.exe, the depot ships VVVVVV.exe); a Linux entry's
# match exactly. Either resolves only inside the install folder.
manifest="$steam/steamapps/appmanifest_$appid.acf"
order=$(python3 @launchEntry@ "$steam/appcache/appinfo.vdf" "$appid" --platforms "$manifest" 2>/dev/null) ||
  order="windows linux"
# $1: the folder; $2: the path in it; $3: file or dir; $4: the entry's OS.
resolve() {
  local fold=()
  [[ "$4" == windows ]] && fold=(--fold)
  python3 @launchEntry@ --resolve "$1" "$2" "$3" "${fold[@]}" 2>/dev/null
}
os="" entry="" install="" exe=""
for candidate in $order; do
  found=$(python3 @launchEntry@ "$steam/appcache/appinfo.vdf" "$appid" --os "$candidate" 2>/dev/null) || continue
  EXE="" INSTALLDIR=""
  eval "$found"
  # Steam names the folder from the manifest's installdir; it is one folder in common.
  folder=${installdir:-$INSTALLDIR}
  [[ -n "$EXE" && -n "$folder" && "$folder" != */* ]] || continue
  install=$(resolve "$steam/steamapps/common" "$folder" dir linux) || continue
  if exe=$(resolve "$install" "$EXE" file "$candidate"); then
    os=$candidate entry=$found
    break
  fi
done
[[ -n "$entry" ]] ||
  refuse no_launch_entry 126 'Steam engine: Steam has no launch entry for this game' "no launch entry for the installed build of $appid (tried: $order)"
EXE="" WORKDIR="" INSTALLDIR="" ARGV=()
eval "$entry"

account=""
[[ -f "$home/.korri-steam-account" ]] && account=$(head -c 64 "$home/.korri-steam-account")
export HOME="$home"
export STEAM_COMPAT_CLIENT_INSTALL_PATH="$steam"
export STEAM_COMPAT_DATA_PATH="$steam/steamapps/compatdata/$appid"
export STEAM_COMPAT_INSTALL_PATH="$install"
export STEAM_COMPAT_LIBRARY_PATHS="$steam/steamapps"
export STEAM_COMPAT_TOOL_PATHS="$KORRI_PROTON_CACHYOS:$runtime"
export STEAM_COMPAT_SHADER_PATH="$steam/steamapps/shadercache/$appid"
export STEAM_COMPAT_APP_ID="$appid" STEAM_COMPAT_PROTON=1 STEAM_COMPAT_FLAGS=search-cwd
export SteamAppId="$appid" SteamGameId="$appid" SteamOverlayGameId="$appid"
export SteamEnv=1 SteamClientLaunch=1
[[ -n "$account" ]] && export SteamUser="$account" SteamAppUser="$account"
# The engine's IPC endpoint (spike FINDINGS section 3: Steam3Master, default port).
export Steam3Master=127.0.0.1:57343
export MESA_SHADER_CACHE_DIR="$STEAM_COMPAT_SHADER_PATH"
# The engine library a native game's Steam API loads (Valve's folder per platform).
export LD_LIBRARY_PATH="$install:@engineLibraryPath@"
if [[ -n "${KORRI_FEX_ROOTFS:-}" ]]; then
  export FEX_ROOTFS="$KORRI_FEX_ROOTFS" FEX_APP_CONFIG_LOCATION="$KORRI_FEX_CONFIG/"
  export FEX_APP_DATA_LOCATION="$steam/fex-data/"
  mkdir -p "$FEX_APP_DATA_LOCATION"
fi
# Controllers: no Steam Input runs. The game reads Korri Seat's pads directly,
# with the settings the spike's sessions played with (section 9, `ctl-1`).
# pressure-vessel shares the host's /dev, Korri Seat's pads included.
export SDL_JOYSTICK_DISABLE_UDEV=1 SDL_JOYSTICK_HIDAPI_STEAMXBOX=0
unset SteamVirtualGamepadInfo_Proton EnableConfiguratorSupport \
  SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD SDL_GAMECONTROLLER_IGNORE_DEVICES LD_PRELOAD
# A native Linux game runs in this FHS, with the host's drivers. A Windows
# game runs in the Steam Linux Runtime, where pressure-vessel brings the
# host's graphics drivers in itself.
if [[ "$os" != windows ]]; then
  export LIBGL_DRIVERS_PATH=/run/opengl-driver/lib/dri
  export __EGL_VENDOR_LIBRARY_DIRS=/run/opengl-driver/share/glvnd/egl_vendor.d
  export LIBVA_DRIVERS_PATH=/run/opengl-driver/lib/dri
fi
export GTK_IM_MODULE=xim
mkdir -p "$STEAM_COMPAT_DATA_PATH" "$STEAM_COMPAT_SHADER_PATH"

# Valve's legacycompat folder, from korrid's legacycompat artifact (korri#589).
# Proton copies its steamclient.dll and steamclient64.dll from
# $STEAM_COMPAT_CLIENT_INSTALL_PATH/legacycompat into the prefix, where the
# game's steam_api loads them. Proton's ntdll points their exports at
# lsteamclient, which loads $HOME/.steam/@sdkLink@/steamclient.so, the engine.
# Without the folder, steam_api finds no steamclient.dll and the game cannot
# start the Steam API. Only a link of this program's is ever replaced.
legacycompat="$KORRI_STEAM_LEGACYCOMPAT/legacycompat"
[[ -f "$legacycompat/steamclient.dll" && -f "$legacycompat/steamclient64.dll" ]] ||
  fail 126 'Steam engine: the Steam client files are missing' "no steamclient DLLs in $legacycompat"
if [[ -L "$steam/legacycompat" || ! -e "$steam/legacycompat" ]]; then
  ln -sfnT "$legacycompat" "$steam/legacycompat" ||
    fail 126 'Steam engine: the Steam client files are missing' "cannot link $steam/legacycompat"
else
  fail 126 'Steam engine: the Steam client files are missing' "$steam/legacycompat is not a link"
fi

# 6. Valve's Steam Linux Runtime, which Proton runs in (ADR 0083). korrid's
# artifact is read-only, and pressure-vessel locks and writes files beside the
# runtime it starts, as it does in Steam's own steamapps/common. So the
# session runs a copy in the person's engine folder, one per runtime version,
# made once and replaced only by a new version.
if [[ "$os" == windows && ! -f "$runtime/.korri-ready" ]]; then
  say "copying the Steam Linux Runtime into $runtime"
  rm -rf -- "$runtime.partial"
  mkdir -p "$runtimes"
  { cp -a --no-preserve=ownership "$KORRI_STEAM_RUNTIME/." "$runtime.partial/" &&
    chmod -R u+w "$runtime.partial" &&
    touch "$runtime.partial/.korri-ready" &&
    rm -rf -- "$runtime" &&
    mv -T "$runtime.partial" "$runtime"; } ||
    refuse runtime_missing 126 'Steam engine: the Steam Linux Runtime could not be prepared' "cannot copy $KORRI_STEAM_RUNTIME"
fi
if [[ "$os" == windows ]]; then
  for old in "$runtimes"/*; do
    [[ "$old" == "$runtime" || ! -e "$old" ]] || rm -rf -- "$old"
  done
  # The container sees the person's Steam folder, Proton and the runtime
  # through the STEAM_COMPAT_* paths. It also needs, read-only, the korrid
  # artifacts the Steam folder links to: legacycompat, the engine (the host
  # links each file of Valve's engine folder, such as linuxarm64/steamclient.so,
  # to korrid's engine package; lsteamclient loads it, and without it steam.exe
  # stops on "steamclient_main.c line 375"), and on ARM the FEX root file
  # system and its config for x86 Linux helpers.
  shared=("$KORRI_STEAM_LEGACYCOMPAT")
  IFS=: read -ra folders <<<"@engineLibraryPath@"
  for folder in "${folders[@]}"; do
    for file in "$folder"/*; do
      [[ -L "$file" && -e "$file" ]] || continue
      target=$(dirname "$(readlink -f "$file")")
      [[ " ${shared[*]} " == *" $target "* ]] || shared+=("$target")
    done
  done
  [[ -n "${KORRI_FEX_ROOTFS:-}" ]] && shared+=("$KORRI_FEX_ROOTFS" "$KORRI_FEX_CONFIG")
  PRESSURE_VESSEL_FILESYSTEMS_RO=$(IFS=:; printf '%s' "${shared[*]}")
  export PRESSURE_VESSEL_FILESYSTEMS_RO
  # Locale generation costs about 5 s per start on Thor (2026-12-05: 6.0 s
  # against 1.2 s without it). A locale the runtime lacks falls back to C.
  export PRESSURE_VESSEL_GENERATE_LOCALES=0
  # The controllers winebus will see, in the log, from the runtime's own SDL2
  # with Proton's libraries first, as winebus loads it. Beside the game, so
  # the launch does not wait for it.
  # shellcheck disable=SC2016
  LD_LIBRARY_PATH="$KORRI_PROTON_CACHYOS/files/lib/$(uname -m)-linux-gnu:$LD_LIBRARY_PATH" \
    "$fhs" "$runtime/_v2-entry-point" --verb=run -- python3 -c '
import ctypes, os, sys
sdl = ctypes.CDLL("libSDL2-2.0.so.0")
sdl.SDL_GetError.restype = ctypes.c_char_p
sdl.SDL_JoystickNameForIndex.restype = ctypes.c_char_p
if sdl.SDL_Init(0x2000 | 0x1000) != 0:
    sys.exit("controllers will not work: SDL_Init: %s" % sdl.SDL_GetError().decode())
names = [sdl.SDL_JoystickNameForIndex(i).decode() for i in range(sdl.SDL_NumJoysticks())]
print("steam-engine-session: controllers in the runtime: %d %s" % (len(names), names), file=sys.stderr)
' 7>&- </dev/null >/dev/null &
fi

# A 1x1 X window that keeps gamescope's toplevel mapped for the whole session.
# Without it gamescope 3.16.31 can ack a configure that sway dropped and abort
# (xdg_wm_base error 4) when the first Wine windows map and vanish at once
# (spike FINDINGS section 9: 7 of 17 launches aborted before, 0 of 29 after).
# Only inside gamescope, whose children carry GAMESCOPE_WAYLAND_DISPLAY.
# Without gamescope (Thor, 2026-12-05) the window is a second sway window of
# the launch: korrid refuses to pick one ("several windows found for exact
# launch"), never hands the pads to the game, and the game gets no input.
placeholder=""
if [[ -n "${DISPLAY:-}" && -n "${GAMESCOPE_WAYLAND_DISPLAY:-}" ]]; then
  "$fhs" "${game_display[@]}" python3 @placeholder@ 7>&- &
  placeholder=$!
fi

if [[ -n "$WORKDIR" ]]; then
  cwd=$(resolve "$install" "$WORKDIR" dir "$os") ||
    refuse game_files_missing 126 'Steam engine: the game files are missing' "no working folder $WORKDIR in $install"
else
  cwd=$(dirname "$exe")
fi
cd "$cwd" || refuse game_files_missing 126 'Steam engine: the game files are missing' "cannot enter $cwd"
say "AppID $appid: $os entry, $EXE as $exe"
if [[ "$os" == windows ]]; then
  # Proton in the runtime it was built for, as Steam starts it: the runtime's
  # entry point, then Proton's own command line (its toolmanifest.vdf).
  "$fhs" "$runtime/_v2-entry-point" --verb=waitforexitandrun -- "${game_display[@]}" \
    "$KORRI_PROTON_CACHYOS/proton" waitforexitandrun "$exe" "${ARGV[@]}" 7>&- &
else
  "$fhs" "${game_display[@]}" "$exe" "${ARGV[@]}" 7>&- &
fi
game=$!
game_started=$SECONDS

finish() {
  # Every process started for this app carries its SteamAppId.
  local environ pid
  for environ in /proc/[0-9]*/environ; do
    pid=${environ#/proc/}; pid=${pid%/environ}
    [[ "$pid" != "$$" && "$pid" != "$BASHPID" ]] || continue
    if grep -azqxF "SteamAppId=$appid" "$environ" 2>/dev/null; then kill -KILL "$pid" 2>/dev/null || true; fi
  done
  [[ -z "$placeholder" ]] || kill "$placeholder" 2>/dev/null || true
  # The host runs the exit sync. Wait until it has the command, so it does not
  # also take the freed session lock as an end without `exited`.
  local mark
  mark=$(events_size)
  to_host "exited $appid" 10 || say 'cannot send exited'
  for _ in $(seq 1 20); do
    events_from "$mark" | grep -aqF "\"command\":\"exited\",\"appid\":$appid," && break
    sleep 0.5
  done
}
trap 'trap - TERM INT; say "stop requested"; finish; exit 143' TERM INT
status=0
wait "$game" || status=$?
trap - TERM INT
say "AppID $appid exited (status $status)"
# A game that stops with an error soon after its start did not run
# (korri#594: a launcher that ends with 255, a missing library). A wrapper
# around this program (gamescope) ends with 0 whatever this program returns,
# so the host reports it, as it reports a refusal. Later, a status other than
# 0 says nothing: games end that way after hours of play.
failed=""
if (( status != 0 && SECONDS - game_started < ${KORRI_STEAM_EARLY_EXIT_SECONDS:-60} )); then
  failed=1
  to_host 'refused game_failed' 5 2>/dev/null ||
    say 'could not report the failed start to the engine host'
fi
finish
if [[ -n "$failed" ]]; then
  fail 1 'Steam engine: the game stopped right after it started' "AppID $appid ended with status $status after $((SECONDS - game_started)) s"
fi
exit 0
