{ pkgs, ... }:
pkgs.runCommand "debian-remote-access-integration"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.sops
      pkgs.age
    ];
  }
  ''
    export PYTHONDONTWRITEBYTECODE=1
    python3 ${./debian-remote-access.py} ${../..}
    # The checked-in native declarations must stay valid without keys or host changes.
    python3 -c 'import json, sys; from pathlib import Path; sys.path.insert(0, sys.argv[1] + "/hosts/debian"); from packages import validate_declaration; from syncthing import load_policy; validate_declaration(json.loads(Path(sys.argv[1], "hosts/remote-access.json").read_text())); load_policy(Path(sys.argv[1], "hosts/syncthing.json"))' ${../..}
    touch "$out"
  ''
