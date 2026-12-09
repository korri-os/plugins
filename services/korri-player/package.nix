# korri-player: the `@korri` player program (Korri ADR 0112). `treaty` is
# Korri's contracts/player crate, placed at `treaty/` where Cargo.toml's
# path dependency expects it.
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
  src = pkgs.runCommand "korri-player-source" { } ''
    cp -r ${crate} "$out"
    chmod -R u+w "$out"
    cp -r ${treaty} "$out/treaty"
  '';
in
pkgs.rustPlatform.buildRustPackage {
  pname = "korri-player";
  version = "0.1.0";
  inherit src;
  cargoLock.lockFile = ./Cargo.lock;
  nativeBuildInputs = [
    pkgs.pkg-config
    pkgs.rustPlatform.bindgenHook
    # Sets GST_PLUGIN_SYSTEM_PATH_1_0 and GIO_EXTRA_MODULES (glib-networking's
    # TLS, for https items) in the program's wrapper.
    pkgs.wrapGAppsNoGuiHook
  ];
  buildInputs = [
    gst.gstreamer
    # playbin, appsink, audioconvert, Ogg, Opus, Vorbis
    gst.gst-plugins-base
    # souphttpsrc, FLAC, MP4 (qtdemux), MP3 (mpg123, mpegaudioparse)
    gst.gst-plugins-good
    # AAC
    gst.gst-libav
    pkgs.pipewire
    pkgs.glib-networking
  ];
  meta = {
    description = "Plays what korrid hands it through its own PipeWire stream";
    mainProgram = "korri-player";
    platforms = pkgs.lib.platforms.linux;
  };
}
