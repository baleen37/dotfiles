# Shared NixOS system policy.
{ config, pkgs, ... }:
let
  cacheSettings = (import ../cache-config.nix) // {
    trusted-users = [
      "root"
      config.dotfiles.user
    ];
  };
in
{
  nix.settings = cacheSettings // {
    trusted-substituters = cacheSettings.substituters;
  };
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 7d";
  };

  # Home Manager owns completion and the prompt; NixOS owns the login shell.
  programs.zsh = {
    enable = true;
    enableGlobalCompInit = false;
    promptInit = "";
  };
  users.users.${config.dotfiles.user}.shell = pkgs.zsh;
}
