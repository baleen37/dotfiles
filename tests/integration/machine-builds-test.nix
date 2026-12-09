# tests/integration/machine-builds-test.nix
#
# Every host declared in modules/flake/hosts.nix must evaluate. That is most of
# the value here: reaching into `.config` forces the module tree, so a broken
# machine file, a bad option name, or a merge conflict between modules fails
# this check instead of failing someone's `make switch`.
#
# Beyond evaluating, only settings that are easy to lose silently are asserted:
# stateVersion (activation fails without it), hostName on NixOS, and
# allowUnfree (set once in modules/flake/_mksystem/default.nix; losing it breaks unfree packages).
{
  inputs,
  system,
  ...
}:

let
  pkgs = import inputs.nixpkgs { inherit system; };
  inherit (pkgs) lib;
  helpers = import ../lib/test-helpers.nix { inherit pkgs lib; };

  darwinHosts = inputs.self.darwinConfigurations;
  nixosHosts = inputs.self.nixosConfigurations;
  # Keep the NixOS composition checks meaningful without a deployed NixOS host.
  nixosTestHosts = nixosHosts // {
    nixos-probe = import ../lib/nixos-fixture.nix {
      inherit inputs;
      inherit (inputs) self;
    };
  };

  darwinNames = builtins.attrNames darwinHosts;
  nixosNames = builtins.attrNames nixosHosts;

  expectedDarwin = [
    "baleen-m2-pro"
    "baleen-macbook"
    "baleens-MacBook-Pro"
    "kakaostyle-jito"
    "macbook-pro"
  ];
  expectedNixos = [ ];
  hostsAreDeclared = darwinNames == expectedDarwin && nixosNames == expectedNixos;

  darwinUsers = lib.mapAttrs (_: host: builtins.attrNames host.config.home-manager.users) darwinHosts;
  nixosUsers = lib.mapAttrs (_: host: builtins.attrNames host.config.home-manager.users) nixosHosts;

  expectedDarwinUsers = {
    baleen-m2-pro = [ "baleen" ];
    baleen-macbook = [ "baleen" ];
    baleens-MacBook-Pro = [ "baleen" ];
    kakaostyle-jito = [ "jito.hello" ];
    macbook-pro = [ "baleen" ];
  };
  expectedNixosUsers = { };

  # Every Home Manager user's git email on every host, as a flat list.
  gitEmails = lib.concatMap (
    host: map (u: u.programs.git.settings.user.email) (lib.attrValues host.config.home-manager.users)
  ) (lib.attrValues darwinHosts ++ lib.attrValues nixosHosts);

  allHosts = hosts: predicate: lib.all (host: predicate host.config) (lib.attrValues hosts);

in
{
  platforms = [ "any" ];
  value = helpers.testSuite "machine-builds" [
    # Guards against a host silently vanishing from the flake, e.g. a typo in a
    # hosts.nix `class` value dropping it from both mapAttrs calls.
    (helpers.assertTest "every-host-is-declared" hostsAreDeclared
      "modules/flake/hosts.nix should expose exactly the known Darwin and NixOS hosts"
    )

    (helpers.assertTest "output-users-match-host-metadata" (
      darwinUsers == expectedDarwinUsers && nixosUsers == expectedNixosUsers
    ) "Darwin and NixOS outputs should retain the explicit host user mapping")

    # A per-host override of the commit email goes unnoticed until a pushed
    # commit shows up under the wrong account.
    (helpers.assertTest "every-host-commits-as-the-same-email" (
      gitEmails != [ ] && lib.all (e: e == lib.head gitEmails) gitEmails
    ) "every host's Home Manager git email must match; set it once in modules/home/programs/git.nix")

    (helpers.assertTest "darwin-hosts-set-state-version" (allHosts darwinHosts (
      c: (c.system.stateVersion or null) != null
    )) "every Darwin host needs system.stateVersion; activation fails without it")

    (helpers.assertTest "darwin-hosts-install-system-packages" (allHosts darwinHosts (
      c: builtins.length c.environment.systemPackages > 0
    )) "every Darwin host should end up with system packages")

    (helpers.assertTest "darwin-hosts-load-home-manager" (allHosts darwinHosts (
      c: builtins.attrNames c.home-manager.users != [ ]
    )) "every Darwin host should configure at least one Home Manager user")

    (helpers.assertTest "nixos-hosts-set-state-version" (allHosts nixosTestHosts (
      c: (c.system.stateVersion or null) != null
    )) "every NixOS host needs system.stateVersion; activation fails without it")

    (helpers.assertTest "nixos-hosts-set-hostname" (lib.all (matches: matches) (
      lib.mapAttrsToList (name: host: host.config.networking.hostName == name) nixosTestHosts
    )) "every NixOS hostname must match its output for automatic local selection")

    # Losing the key list only shows up as "Permission denied (publickey)" the
    # next time someone tries to ssh into the host.
    (helpers.assertTest "nixos-host-users-authorize-github-keys" (allHosts nixosTestHosts (
      c:
      let
        keys = toString inputs.baleen37-keys;
        hostUsers = builtins.attrNames c.home-manager.users;
      in
      hostUsers != [ ]
      && lib.all (
        u: lib.elem keys (map toString c.users.users.${u}.openssh.authorizedKeys.keyFiles)
      ) hostUsers
    )) "every NixOS host user must authorize the baleen37-keys input (github.com/baleen37.keys)")

    (helpers.assertTest "every-host-allows-unfree"
      (
        allHosts darwinHosts (c: c.nixpkgs.config.allowUnfree)
        && allHosts nixosTestHosts (c: c.nixpkgs.config.allowUnfree)
      )
      "modules/flake/_mksystem/default.nix must set nixpkgs.config.allowUnfree for every host; unfree packages fail to evaluate without it"
    )

    # Home Manager configures zsh, but NixOS logs users into bash unless the
    # system says otherwise; nothing fails, the shell just looks unconfigured.
    (helpers.assertTest "nixos-host-users-log-into-zsh" (allHosts nixosTestHosts (
      c:
      lib.all (u: lib.getName c.users.users.${u}.shell == "zsh") (builtins.attrNames c.home-manager.users)
    )) "every NixOS host user must have zsh as login shell (modules/flake/_mksystem/default.nix)")
  ];
}
