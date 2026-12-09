# tests/integration/home-manager-test.nix
#
# Covers modules/home/default.nix, the entry point every host shares.
#
# Settings the entry point owns are read from a raw import of the file;
# identity and module wiring are read from the merged configuration of real
# outputs: home-manager.nix imports
# whatever modules/home/discover.nix discovers and sets no enable flags, so the
# merged config is the only place a module that failed to load, or one turned
# off by a stray definition, shows up.
{
  inputs,
  system,
  ...
}:

let
  pkgs = import inputs.nixpkgs { inherit system; };
  inherit (pkgs) lib;
  helpers = import ../lib/test-helpers.nix { inherit pkgs lib; };

  hmConfig = import ../../modules/home/default.nix {
    inherit pkgs lib inputs;
    config = { };
  };

  jitoHome =
    inputs.self.darwinConfigurations.kakaostyle-jito.config.home-manager.users."jito.hello".home;
  linuxHome = inputs.self.homeConfigurations.baleen-linux.config.home;

  homeModules = import ../../modules/home/discover.nix { inherit lib; };

  hmUsers = host: builtins.attrValues host.config.home-manager.users;
  darwinUsers = hmUsers inputs.self.darwinConfigurations.baleens-MacBook-Pro;
  linuxUsers = [ inputs.self.homeConfigurations.baleen-linux.config ];

  # attrNames is sorted, so this compares the declared module set exactly.
  importsEveryModule =
    category: users:
    users != [ ]
    && lib.all (
      u: builtins.attrNames u.modules.${category} == builtins.attrNames homeModules.${category}
    ) users;

  # Check that the shared selection reaches real outputs. The profile is
  # evaluated for each output's own platform, since it selects macOS-only
  # tools on Darwin and Chrome on x86_64-linux only.
  development =
    platform:
    (import ../../modules/home/development.nix {
      inherit lib;
      pkgs = inputs.nixpkgs.legacyPackages.${platform};
    }).modules;
  enablesDevelopment =
    platform: users:
    let
      selected = development platform;
    in
    lib.all (
      u:
      lib.all
        (
          category:
          lib.all (name: u.modules.${category}.${name}.enable == selected.${category}.${name}.enable) (
            builtins.attrNames selected.${category}
          )
        )
        [
          "programs"
          "packages"
        ]
    ) users;

in
{
  platforms = [ "any" ];
  value = helpers.testSuite "home-manager" [
    # Nothing is hardcoded to one username, including the home directory:
    # hosts take it from users.users, standalone profiles from modules/flake/home.nix.
    (helpers.assertTest "host-identity-follows-host-user" (
      jitoHome.username == "jito.hello" && jitoHome.homeDirectory == "/Users/jito.hello"
    ) "a host's Home Manager user must follow its dotfiles.hosts user")

    (helpers.assertTest "standalone-identity-follows-profile" (
      linuxHome.username == "baleen" && linuxHome.homeDirectory == "/home/baleen"
    ) "a standalone Linux profile must use its own user and /home directory")

    (helpers.assertTest "state-version-is-pinned" (
      hmConfig.home.stateVersion == "24.11"
    ) "home.stateVersion must stay pinned; bumping it silently changes defaults")

    (helpers.assertTest "xdg-enabled" hmConfig.xdg.enable
      "xdg.enable must be true; several modules write into XDG paths"
    )

    # Enabling is owned by each module's option default (see
    # unit/platform-defaults-test.nix); an enable block here would override it.
    (helpers.assertTest "sets-no-enable-flags" (
      !(hmConfig ? modules)
    ) "home-manager.nix must not set modules.*; each module's enable default owns the decision")

    (helpers.assertTest "darwin-imports-every-program" (importsEveryModule "programs" darwinUsers)
      "baleens-MacBook-Pro Home Manager config must declare exactly the modules under modules/home/programs"
    )

    (helpers.assertTest "darwin-imports-every-package-category"
      (importsEveryModule "packages" darwinUsers)
      "baleens-MacBook-Pro Home Manager config must declare exactly the modules under modules/home/packages"
    )

    (helpers.assertTest "linux-imports-every-program" (importsEveryModule "programs" linuxUsers)
      "Linux Home Manager config must declare exactly the modules under modules/home/programs"
    )

    (helpers.assertTest "linux-imports-every-package-category"
      (importsEveryModule "packages" linuxUsers)
      "Linux Home Manager config must declare exactly the modules under modules/home/packages"
    )

    (helpers.assertTest "darwin-selects-shared-development"
      (enablesDevelopment "aarch64-darwin" darwinUsers)
      "the Mac development composition must apply every shared development selection"
    )

    (helpers.assertTest "linux-selects-shared-development"
      (enablesDevelopment "x86_64-linux" linuxUsers)
      "standalone Linux must apply every shared development selection"
    )
  ];
}
