{
  config,
  pkgs,
  lib,
  inputs,
  ...
}:

{
  imports = [
    inputs.direnv-instant.homeModules.direnv-instant
    inputs.sops-nix.homeManagerModules.sops
    ./secrets.nix

    # Darwin GUI ownership and LaunchServices repair.
    ./darwin/vscode-launchservices.nix
    ./darwin/keyboard-input.nix
  ]
  # Every module under programs/ and packages/, each enabled by its own option
  # default (see modules/home/discover.nix).
  ++ (
    let
      discovered = import ./discover.nix { inherit lib; };
    in
    builtins.attrValues discovered.programs ++ builtins.attrValues discovered.packages
  );

  # username and homeDirectory come from users.users on hosts and from
  # modules/flake/home.nix for standalone profiles.
  home.stateVersion = "24.11";

  # New hosts get a shell and encryption without selecting optional tools.
  programs.zsh.enable = lib.mkDefault true;
  home.packages = lib.mkIf (!config.modules.packages.security.enable) [ pkgs.age ];

  xdg.enable = true;

  manual.manpages.enable = false;
}
