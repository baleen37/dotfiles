# Shared macOS system policy; desktop preferences are selected by machines.
{ config, inputs, ... }:
{
  imports = [ inputs.determinate.darwinModules.default ];

  determinateNix = {
    customSettings = (import ../cache-config.nix) // {
      trusted-users = [
        "root"
        config.dotfiles.user
      ];
    };
    determinateNixd.garbageCollector.strategy = "automatic";
  };
}
