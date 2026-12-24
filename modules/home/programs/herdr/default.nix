{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.programs.herdr;

  # The Herdr app's herdr-sim mods (Changes panel, PR icons) run `herdr-sim`
  # from PATH, so the pinned build goes on PATH here.
  herdrSimPackage = inputs.herdr-sim.packages.${pkgs.stdenv.hostPlatform.system}.default;

  scripts = import ./scripts.nix { inherit pkgs; };
in
{
  # On macOS this also gates the herdr-app cask (hosts/darwin/*.nix).
  options.modules.programs.herdr.enable = lib.mkEnableOption "Herdr desktop app support";

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        home.packages = [ herdrSimPackage ];
        # Herdr Core's installer uses this directory; SSH shells need it too.
        home.sessionPath = [ "${config.home.homeDirectory}/.local/bin" ];
        # One place for every new worktree: Herdr's New worktree default
        # (<dir>/<repo>/<branch>, worktrees.directory unset), and `wt` and
        # Claude Code's WorktreeCreate hook follow it.
        home.sessionVariables.WT_WORKTREES_DIR = "${config.home.homeDirectory}/.herdr/worktrees";
      }

      # The app comes from a macOS cask. Cmd+Shift+N opens Herdr's own New
      # worktree dialog (new-worktree/main.js). keys.json is Herdr's own file,
      # so the key is merged in; a key already bound is left alone. Herdr
      # treats an edited keys.json as the person's, so after this first merge
      # on a new Mac, Herdr upgrades no longer add their new default keys to it.
      (lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
        xdg.configFile = {
          "herdr-app/mods/new-worktree/mod.json".source = ./new-worktree/mod.json;
          "herdr-app/mods/new-worktree/main.js".source = ./new-worktree/main.js;
          # Session Rails, from the same pinned source as the CLI it runs, so
          # it needs no herdr-sim checkout. The folder is linked whole: Herdr
          # refuses main.js's `./links.js` import if each file is its own link.
          "herdr-app/mods/sim-rails".source = "${inputs.herdr-sim}/herdr-app/mods/sim-rails";
        };
        home.activation.herdrKeys = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${lib.getExe scripts.mergeKey} "${config.xdg.configHome}/herdr-app/keys.json" cmd-shift-n mod.open:new-worktree
        '';
      })
    ]
  );
}
