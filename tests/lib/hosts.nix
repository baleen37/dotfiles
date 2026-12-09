# tests/lib/hosts.nix
#
# The `dotfiles.hosts` table from modules/flake/hosts.nix, evaluated on its own
# so tests can read host metadata without going through the flake outputs.
{ lib }:
(lib.evalModules {
  modules = [ ../../modules/flake/hosts.nix ];
}).config.dotfiles.hosts
