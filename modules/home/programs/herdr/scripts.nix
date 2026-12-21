# Helpers the Herdr module runs; tests/integration/herdr-test.nix builds the same ones.
{ pkgs }:
{
  mergeKey = pkgs.writeShellApplication {
    name = "herdr-merge-key";
    runtimeInputs = [ pkgs.jq ];
    text = builtins.readFile ./merge-key.sh;
  };

  # The new-worktree mod's backend: setup-worktree.sh (Claude Code's
  # WorktreeCreate hook, kept in step with `wt` by wt-hook-consistency-test)
  # takes JSON on stdin, and mods' exec() can't pipe, so this takes arguments.
  newWorktree = pkgs.writeShellApplication {
    name = "herdr-new-worktree";
    runtimeInputs = [
      pkgs.git
      pkgs.jq
    ];
    text = ''
      # Usage: herdr-new-worktree <branch> <folder in the repo>
      jq -n --arg name "$1" --arg cwd "$2" '{name: $name, cwd: $cwd}' \
        | ${pkgs.bash}/bin/bash ${../.config/claude/setup-worktree.sh}
    '';
  };
}
