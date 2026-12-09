{ pkgs, ... }:
pkgs.runCommand "make-command-contract"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.gnumake
      pkgs.bash
      pkgs.jq
    ];
  }
  ''
    export PYTHONDONTWRITEBYTECODE=1
    python3 ${./make-commands.py} ${../..}
    touch "$out"
  ''
