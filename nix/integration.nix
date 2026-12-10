# Host binaries are integration-test dependencies, never plugin package inputs.
# Core ADR 0117: SSH, Sunshine, Tailscale and the viewer are plugin folders,
# not packages, so Core's package-lifecycle VM tests no longer take them
# from here.
{
  pkgs,
  system,
  korri,
}:
let
  hostPackage = korri.packages.${system}.korri-plugin-host;
in
{
  packages.korri-plugin-host = hostPackage;
  checks = {
    korri-plugin-host = hostPackage;
    inherit (korri.checks.${system})
      korri-device-cache
      korri-input-module
      korri-bundle-module
      korri-ssh-host-support
      ;
  };
}
