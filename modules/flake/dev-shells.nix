_:

{
  perSystem =
    { pkgs, ... }:
    {
      devShells.default = pkgs.mkShell {
        packages = with pkgs; [
          # Core Nix tooling
          deadnix
          statix

          # Development utilities
          git
          gnumake
          pre-commit
          jq
          yq

          # Testing tools
          bats

          # Optional: common utilities
          curl
          wget
        ];

        shellHook = ''
          echo "Dotfiles development environment loaded"
          echo "Available commands:"
          echo "  make format     - Format all files"
          echo "  make test       - Execute unit and integration assertions"
        '';
      };
    };
}
