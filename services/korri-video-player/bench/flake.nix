{
  # The video player's bench: a dev shell on aka to build korri-video-player
  # outside Nix and to prove it (a headless Sway with Xwayland, an HTTP
  # origin that wants a header, korrid's side of the treaty), and the same
  # driver for the device. nixpkgs is the revision the repository's
  # flake.lock pins, so the bench's GStreamer is the package's.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/4975466d324710c576dc11ad614684e6bd8cad8e";
  outputs =
    { nixpkgs, ... }:
    let
      forSystem =
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          g = pkgs.gst_all_1;
          python = pkgs.python3;
        in
        {
          shell = pkgs.mkShell {
            nativeBuildInputs = [
              pkgs.cargo
              pkgs.rustc
              pkgs.clippy
              pkgs.rustfmt
              pkgs.pkg-config
              pkgs.rustPlatform.bindgenHook
              pkgs.gobject-introspection
            ];
            buildInputs = [
              g.gstreamer
              g.gst-plugins-base
              g.gst-plugins-good
              g.gst-plugins-bad
              g.gst-libav
              pkgs.pipewire
            ];
            packages = [
              pkgs.ffmpeg
              pkgs.sway
              pkgs.xwayland
              pkgs.jq
              pkgs.grim
              pkgs.curl
              (python.withPackages (p: [
                p.pygobject3
                p.gst-python
              ]))
            ];
          };
          # korrid's side of the treaty and the HTTP origin, for the device:
          # Python only, so the closure stays small.
          drive = pkgs.runCommand "korri-video-bench" { } ''
            mkdir -p "$out/bin" "$out/share"
            cp ${./drive.py} "$out/share/drive.py"
            cp ${./origin.py} "$out/share/origin.py"
            ln -s ${pkgs.pipewire}/bin/pw-dump "$out/bin/pw-dump"
            printf '#!%s\nexec %s %s "$@"\n' ${pkgs.runtimeShell} ${python}/bin/python3 "$out/share/drive.py" > "$out/bin/korri-video-drive"
            printf '#!%s\nexec %s %s "$@"\n' ${pkgs.runtimeShell} ${python}/bin/python3 "$out/share/origin.py" > "$out/bin/korri-video-origin"
            chmod +x "$out/bin/korri-video-drive" "$out/bin/korri-video-origin"
          '';
        };
      x86 = forSystem "x86_64-linux";
      arm = forSystem "aarch64-linux";
    in
    {
      devShells.x86_64-linux.default = x86.shell;
      packages.x86_64-linux.drive = x86.drive;
      packages.aarch64-linux.drive = arm.drive;
    };
}
