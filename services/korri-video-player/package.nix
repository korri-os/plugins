# korri-video-player: the `@korri` video player program (Korri ADR 0123).
# `treaty` is Korri's contracts/player crate, placed at `treaty/` where
# Cargo.toml's path dependency expects it.
{ pkgs, treaty }:
let
  gst = pkgs.gst_all_1;
  crate = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
    ];
  };
  src = pkgs.runCommand "korri-video-player-source" { } ''
    cp -r ${crate} "$out"
    chmod -R u+w "$out"
    cp -r ${treaty} "$out/treaty"
  '';
in
pkgs.rustPlatform.buildRustPackage {
  pname = "korri-video-player";
  version = "0.1.0";
  inherit src;
  cargoLock.lockFile = ./Cargo.lock;
  nativeBuildInputs = [
    pkgs.pkg-config
    pkgs.rustPlatform.bindgenHook
    # Sets GST_PLUGIN_SYSTEM_PATH_1_0 (every plugin set below, and
    # PipeWire's) and GIO_EXTRA_MODULES (glib-networking's TLS, for https
    # items) in the program's wrapper.
    pkgs.wrapGAppsNoGuiHook
  ];
  buildInputs = [
    gst.gstreamer
    # playbin, typefind, queue2, audioconvert/audioresample, videoconvert,
    # and the GL elements: glimagesink (GLES on EGL in an X11 window) with
    # glupload and glcolorconvert, which take NV12 and DMABuf from a decoder
    gst.gst-plugins-base
    # souphttpsrc (HTTP with per-item headers), qtdemux (MP4, MOV),
    # matroskademux (MKV, WebM), and the stateful V4L2 decoders
    # v4l2h264dec and v4l2h265dec (the Thor's Iris)
    gst.gst-plugins-good
    # h264parse and h265parse: the V4L2 decoders take only parsed
    # byte-stream access units; also the AAC and AC-3 parsers' companions
    gst.gst-plugins-bad
    # avdec_h264, avdec_h265 and the rest: the software fallback; avdec_aac,
    # avdec_ac3, avdec_eac3 for sound
    gst.gst-libav
    # libpipewire: the player's own native stream, which the pipeline's
    # audio sink writes into and takes its clock from (src/audio.rs)
    pkgs.pipewire
    pkgs.glib-networking
  ];
  meta = {
    description = "Plays a movie in its own X11 window, with sound through its own PipeWire stream";
    mainProgram = "korri-video-player";
    platforms = pkgs.lib.platforms.linux;
  };
}
