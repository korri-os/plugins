#!/usr/bin/env bash
# Every bench scenario against one player binary, summarised one line each.
# On aka: PLAYER=/nix/store/...-korri-player-0.1.0/bin/korri-player bench/proof.sh
set -uo pipefail
cd /home/simon/korri-player-bench
: "${PLAYER:?PLAYER must name the korri-player binary to measure}"
export PLAYER
mkdir -p results
run() { local name=$1; shift; timeout 300 bench/run.sh "$@" > "results/$name.json" 2>"results/$name.err"; }
# One line: the scenario's figures, then its events in order.
show() { local file=$1 figures=$2; printf '%s | %s\n' "$(jq -r "$figures" "$file")" "$(jq -r "$events" "$file")"; }
events='[.events[] | select(.event and .event != "buffering" and .event != "position") | "\(.event):\(.id // "")\(if .gapless == null then "" else "/gapless=\(.gapless)" end)\(if .kind then "/\(.kind)" else "" end)"] | join(" ")'
for f in flac m4a opus mp3 lame.mp3; do
  run "seam-$f" seam "$f"
  show "results/seam-$f.json" '"seam '"$f"': gap=\(.seam.gap_samples) silence=\(.seam.longest_silence_near_seam) corr=\(.seam.corr_before)/\(.seam.corr_after) gain=\(.seam.gain) first10ms=\(.seam.first_10ms_peak) steady=\(.seam.steady_peak) node_before_load=\(.node_before_load.id) restore=\(.node_before_load.restore) set_ms=\(.set_ms) vol_after=\(.node_after_set.channelVolumes)"' || tail -3 "results/seam-$f.err"
done
for k in 404 notaudio refused; do
  run "badnext-$k" badnext "$k"
  show "results/badnext-$k.json" '"badnext '"$k"': a heard \(.coverage_of_a.span_samples)/\(.coverage_of_a.expected) samples, head/tail corr \(.coverage_of_a.head_corr)/\(.coverage_of_a.tail_corr)"' || tail -3 "results/badnext-$k.err"
done
run seekflush seekflush
jq -r '"seek while playing: new position heard after \(.seek_heard_after_ms) ms (corr \(.corr))"' results/seekflush.json || tail -3 results/seekflush.err
run jump jump
show results/jump.json '"jump while playing: b heard after \(.b_heard_after_ms) ms, stale peak between \(.peak_between)"' || tail -3 results/jump.err
run disconnect disconnect
jq -r '"korrid disconnects: unit \(.after_close | join(" "))"' results/disconnect.json || tail -3 results/disconnect.err
if [[ -n "${STREAM_URL:-}" ]]; then
  run stream stream "$STREAM_URL"
  show results/stream.json '"stream: loaded dur=\(.loaded.dur) seekable=\(.loaded.seekable); seek to 30 heard pos \(.seek.first_pos_after.pos) after \(.seek.s) s"' || tail -3 results/stream.err
fi
