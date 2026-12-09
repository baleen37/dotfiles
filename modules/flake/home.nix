{
  inputs,
  self,
  withSystem,
  ...
}:

let
  inherit (inputs) home-manager;

  mkHomeConfig =
    userName:
    {
      system ? "aarch64-darwin",
    }:
    withSystem system (
      { pkgs, ... }:
      let
        isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
      in
      home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = {
          inherit inputs self;
        };
        modules = [
          ../home/default.nix
          ../home/development.nix
          {
            home.username = userName;
            home.homeDirectory = if isDarwin then "/Users/${userName}" else "/home/${userName}";
          }
        ];
      }
    );
in
{
  flake.homeConfigurations = {
    baleen = mkHomeConfig "baleen" { };
    "jito.hello" = mkHomeConfig "jito.hello" { };
    testuser = mkHomeConfig "testuser" { };
    "baleen-linux" = mkHomeConfig "baleen" { system = "x86_64-linux"; };
  };
}
