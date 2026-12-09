{
  inputs,
  self,
  overlays ? [ ],
}:

name:
{
  system,
  user,
  darwin ? false,
  homeModules ? { },
  machineModules ? [ ],
}:

let
  inherit (inputs.nixpkgs) lib;
  systemFunc = if darwin then inputs.darwin.lib.darwinSystem else lib.nixosSystem;

  # Compose machine, user OS policy and user Home Manager configuration.
  userOSConfig = if darwin then ../../darwin else ../../nixos;
  userHMConfig = ../../home;

  hmModule =
    if darwin then
      inputs.home-manager.darwinModules.home-manager
    else
      inputs.home-manager.nixosModules.home-manager;

in
systemFunc {
  specialArgs = {
    inherit inputs self;
  };

  modules = [
    ./setup-requirements.nix
    {
      options.dotfiles = {
        host = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          description = "The host's dotfiles.hosts name, which is also its flake output name.";
        };
        user = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          description = "The host's system user, from its dotfiles.hosts entry.";
        };
      };
      config.dotfiles = {
        host = name;
        inherit user;
      };
    }
    { nixpkgs.hostPlatform = system; }
  ]
  ++ machineModules
  ++ [
    userOSConfig
    # Home Manager integration
    hmModule
    {
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        backupFileExtension = "backup";
        users.${user} = lib.mkMerge [
          (import userHMConfig)
          homeModules
        ];
        extraSpecialArgs = {
          inherit inputs self;
        };
      };

      # Set required home-manager options
      users.users.${user} = {
        home = if darwin then "/Users/${user}" else "/home/${user}";
      }
      // lib.optionalAttrs (!darwin) {
        isNormalUser = true;
        # The Macs' keys as published on GitHub, pinned by flake.lock.
        openssh.authorizedKeys.keyFiles = [ inputs.baleen37-keys ];
      };

      # `just switch` picks the flake output by `hostname -s`; a machine module
      # may still override it.
      networking.hostName = lib.mkDefault name;

      # Apply overlays
      nixpkgs.overlays = overlays;

      # The only unfree switch for system builds (darwin and NixOS); perSystem
      # pkgs get theirs from modules/flake/args.nix.
      nixpkgs.config.allowUnfree = true;
    }
  ];
}
