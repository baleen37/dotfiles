{
  lib,
  config,
  currentSystemName,
  ...
}:
{
  imports = [ ./development.nix ];

  security.sudo.extraConfig = ''
    ${config.dotfiles.user} ALL = (root) NOPASSWD: /run/current-system/sw/bin/darwin-rebuild ^switch --flake (\.|path:(/private)?/tmp/dotfiles-source\.[A-Za-z0-9]+/source)\#${lib.escapeRegex currentSystemName}$
    ${config.dotfiles.user} ALL = (root) NOPASSWD: /run/current-system/sw/bin/nh ^clean all --keep 3$
  '';
}
