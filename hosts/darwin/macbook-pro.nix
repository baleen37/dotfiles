{
  lib,
  config,
  ...
}:
{
  imports = [ ./development.nix ];

  security.sudo.extraConfig = ''
    ${config.dotfiles.user} ALL = (root) NOPASSWD: /run/current-system/sw/bin/darwin-rebuild ^switch --flake \.\#${lib.escapeRegex config.dotfiles.host}$
    ${config.dotfiles.user} ALL = (root) NOPASSWD: /run/current-system/sw/bin/nh ^clean all --keep 3$
  '';
}
