{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
in
{
  options.dotfiles.setup = {
    homebrewRequired = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      description = "Whether the selected host needs Homebrew before activation.";
    };
    tailscaleEnroll = lib.mkOption {
      type = lib.types.package;
      default = pkgs.writeTextFile {
        name = "no-tailscale-enroll";
        destination = "/bin/dotfiles-tailscale-enroll";
        executable = true;
        text = "#!/bin/sh\n";
      };
      description = "Joins this host to the tailnet once; bootstrap.sh runs it, make switch never does.";
    };
  };

  config.dotfiles.setup = {
    homebrewRequired = isDarwin && config.homebrew.enable;
  };
}
