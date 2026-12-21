# Helpers the Herdr module runs; tests/integration/herdr-test.nix builds the same ones.
{ pkgs }:
{
  mergeKey = pkgs.writeShellApplication {
    name = "herdr-merge-key";
    runtimeInputs = [ pkgs.jq ];
    text = builtins.readFile ./merge-key.sh;
  };
}
