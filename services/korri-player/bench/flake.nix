{
  # The player's bench on aka: a dev shell to build korri-player outside Nix
  # and to measure it (seams, a bad next item, the level before the first
  # sound). nixpkgs is the revision this repository's flake.lock pins, so the
  # bench's GStreamer and PipeWire are the package's.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/02c087f3fe673c9e317f206a627cb6b910336dbe";
  outputs =
    { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      g = pkgs.gst_all_1;
    in
    {
      devShells.x86_64-linux.default = pkgs.mkShell {
        nativeBuildInputs = [
          pkgs.cargo
          pkgs.rustc
          pkgs.clippy
          pkgs.rustfmt
          pkgs.pkg-config
          pkgs.rustPlatform.bindgenHook
        ];
        buildInputs = [
          g.gstreamer
          g.gst-plugins-base
          g.gst-plugins-good
          g.gst-plugins-bad
          g.gst-plugins-ugly
          g.gst-libav
          pkgs.pipewire
        ];
        packages = [
          pkgs.ffmpeg
          pkgs.lame
          pkgs.caddy
          pkgs.curl
          pkgs.jq
          pkgs.glib-networking
          (pkgs.python3.withPackages (p: [ p.numpy ]))
        ];
        # souphttpsrc needs a GIO TLS backend for https.
        GIO_EXTRA_MODULES = "${pkgs.glib-networking}/lib/gio/modules";
      };
    };
}
