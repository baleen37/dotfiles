{
  inputs,
  self,
  pkgs,
  lib,
  ...
}:
let
  helpers = import ../lib/test-helpers.nix { inherit pkgs lib; };
  mkSystem = import ../../modules/flake/_mksystem/default.nix { inherit inputs self; };
  minimal = mkSystem "requirements-probe" {
    system = "aarch64-darwin";
    user = "probe";
    darwin = true;
    machineModules = [ ../../hosts/darwin/common.nix ];
  };
  requirements = modules: (minimal.extendModules { inherit modules; }).config.dotfiles.setup;
  empty = requirements [ ];
  brew = requirements [ { homebrew.enable = true; } ];
  nixos = (import ../lib/nixos-fixture.nix { inherit inputs self; }).config.dotfiles.setup;
  overridden =
    builtins.tryEval
      (requirements [ { dotfiles.setup.homebrewRequired = false; } ]).homebrewRequired;
in
{
  platforms = [ "any" ];
  value = helpers.testSuite "setup-requirements" [
    (helpers.assertTest "minimal-host" (
      !empty.homebrewRequired
    ) "minimal hosts must not require Homebrew")
    (helpers.assertTest "brew" brew.homebrewRequired
      "bootstrap must install Homebrew when the host enables it"
    )
    (helpers.assertTest "nixos" (
      !nixos.homebrewRequired
    ) "NixOS must not evaluate Darwin-only requirements")
    (helpers.assertTest "computed-policy-is-read-only" (
      !overridden.success
    ) "host modules must not override computed requirements")
  ];
}
