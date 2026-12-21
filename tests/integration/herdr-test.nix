{
  inputs,
  system,
  pkgs ? import inputs.nixpkgs { inherit system; },
  lib ? pkgs.lib,
  ...
}:

let
  helpers = import ../lib/test-helpers.nix { inherit pkgs lib; };

  homeConfig = inputs.home-manager.lib.homeManagerConfiguration {
    inherit pkgs;
    extraSpecialArgs = { inherit inputs; };
    modules = [
      ../../modules/home/programs/herdr
      {
        modules.programs.herdr.enable = true;
        home = {
          username = "test";
          homeDirectory = if pkgs.stdenv.hostPlatform.isDarwin then "/Users/test" else "/home/test";
          stateVersion = "24.11";
        };
      }
    ];
  };

  inherit (homeConfig) config;
  herdrSimPackage = inputs.herdr-sim.packages.${system}.default;

  scripts = import ../../modules/home/programs/herdr/scripts.nix { inherit pkgs; };
in
{
  # The app's herdr-sim mods run `herdr-sim` from PATH; without it the Changes
  # panel shows an error instead of PRs.
  herdr-sim-on-path =
    helpers.assertTest "herdr-sim-on-path" (builtins.elem herdrSimPackage config.home.packages)
      "herdr-sim should be installed for the Herdr app's mods";

  # Only the desktop app is used, so the terminal UI and its config stay out.
  herdr-tui-not-installed = helpers.assertTest "herdr-tui-not-installed" (
    !(builtins.elem pkgs.herdr config.home.packages) && !(config.xdg.configFile ? "herdr/config.toml")
  ) "the Herdr terminal UI and its config.toml should not be installed";

  # keys.json is Herdr's own file: the switch adds Cmd+Shift+N without
  # dropping other keys, keeps a binding the person already chose (that key,
  # or the action moved to another key), and never breaks the switch on a
  # missing or invalid file.
  herdr-merge-key = pkgs.runCommand "herdr-merge-key-test" { nativeBuildInputs = [ pkgs.jq ]; } ''
    m=${lib.getExe scripts.mergeKey}
    echo '{"global":{"cmd-n":"space.new"},"terminal":{"cmd-c":"terminal.copy"}}' > keys.json
    $m keys.json cmd-shift-n mod.open:new-worktree
    jq -e '.global["cmd-shift-n"] == "mod.open:new-worktree" and .global["cmd-n"] == "space.new" and .terminal["cmd-c"] == "terminal.copy"' keys.json

    echo '{"global":{"cmd-shift-n":"space.new"}}' > mine.json
    $m mine.json cmd-shift-n mod.open:new-worktree
    jq -e '.global["cmd-shift-n"] == "space.new"' mine.json

    echo '{"global":{"cmd-alt-n":"mod.open:new-worktree"}}' > moved.json
    $m moved.json cmd-shift-n mod.open:new-worktree
    jq -e '.global | has("cmd-shift-n") | not' moved.json

    $m missing.json cmd-shift-n mod.open:new-worktree
    test ! -e missing.json && test ! -e missing.json.tmp

    echo '{"global": {,}' > broken.json
    $m broken.json cmd-shift-n mod.open:new-worktree
    test "$(cat broken.json)" = '{"global": {,}' && test ! -e broken.json.tmp
    touch $out
  '';

  # Cmd+Shift+N's dialog passes <branch> <folder> to this wrapper; it must
  # land where `wt` does, also when started from a subfolder of the repo.
  herdr-new-worktree =
    pkgs.runCommand "herdr-new-worktree-test" { nativeBuildInputs = [ pkgs.git ]; }
      ''
        export HOME=$TMPDIR
        git config --global user.name test
        git config --global user.email test@example.com
        git init -q -b main repo
        git -C repo commit -q --allow-empty -m init
        mkdir repo/sub
        got=$(${lib.getExe scripts.newWorktree} feat/x "$PWD/repo/sub")
        test "$got" = "$PWD/repo/.worktrees/feat-x"
        test "$(git -C "$got" branch --show-current)" = feat/x
        touch $out
      '';
}
