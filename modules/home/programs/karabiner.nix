# Karabiner-Elements configuration
# Manages keyboard customization via Home Manager, generated from Nix.
#
# Design: Hyper key implemented entirely in Karabiner (Secure Input immune).
#   right_command (held) → set hyper=1, emit F19 (Hammerspoon modal trigger)
#   right_command (released) → set hyper=0
#   While hyper=1:
#     - App launchers: toggle pattern. If app is frontmost → osascript hide.
#       Otherwise → software_function.open_application (launch/focus).
#     - Local bindings: forward as mega-chord (cmd+ctrl+opt+shift+key) so
#       target app's own shortcut handler picks it up.
#   Keep this in complex_modifications. Karabiner applies simple_modifications
#   before complex_modifications, so simple right_command → F19 would prevent
#   right_command+key app launchers from matching.
{
  config,
  lib,
  ...
}:

let
  cfg = config.modules.programs.karabiner;

  # App definitions: key → { bundle = bundleId; proc = processName; }
  # `proc` is the AppleScript process name (sometimes different from bundle).
  # Discover via: osascript -e 'tell application "System Events" to get name of every application process'
  hyperApps = {
    i = {
      bundle = "dev.herdr.app";
      proc = "Herdr";
    };
    e = {
      bundle = "com.apple.mail";
      proc = "Mail";
    };
    h = {
      bundle = "com.kapeli.dashdoc";
      proc = "Dash";
    };
    k = {
      bundle = "com.kakao.KakaoTalkMac";
      proc = "KakaoTalk";
    };
    n = {
      bundle = "notion.id";
      proc = "Notion";
    };
    o = {
      bundle = "md.obsidian";
      proc = "Obsidian";
    };
    m = {
      bundle = "com.tinyspeck.slackmacgap";
      proc = "Slack";
    };
    t = {
      bundle = "com.culturedcode.ThingsMac";
      proc = "Things3";
    };
  };

  # key_code → bundle_identifier. Forward as mega-chord (cmd+ctrl+opt+shift+key)
  # so the app's own global shortcut handler triggers. Replaces Hammerspoon's
  # bindPassThrough — moved here for Secure Input immunity.
  hyperLocal = {
    b = "com.surteesstudios.Bartender";
    u = "com.flexibits.cardhop.mac";
  };

  megaMods = [
    "left_command"
    "left_control"
    "left_option"
    "left_shift"
  ];

  hyperVar = "hyper";

  # right_command itself: set variable + emit F19 (for Hammerspoon modal).
  hyperTrigger = {
    type = "basic";
    from = {
      key_code = "right_command";
      modifiers.optional = [ "any" ];
    };
    to = [
      {
        set_variable = {
          name = hyperVar;
          value = 1;
        };
      }
      { key_code = "f19"; }
    ];
    to_after_key_up = [
      {
        set_variable = {
          name = hyperVar;
          value = 0;
        };
      }
    ];
  };

  # Toggle pattern: if app is frontmost → hide via osascript. Otherwise → open.
  # `^` and `$` anchor the bundle id regex (frontmost_application_if uses regex).
  mkHideManipulator = key: app: {
    type = "basic";
    from = {
      key_code = key;
      modifiers.optional = [ "any" ];
    };
    conditions = [
      {
        type = "variable_if";
        name = hyperVar;
        value = 1;
      }
      {
        type = "frontmost_application_if";
        bundle_identifiers = [ "^${lib.escapeRegex app.bundle}$" ];
      }
    ];
    to = [
      {
        shell_command = ''osascript -e 'tell application "System Events" to set visible of process "${app.proc}" to false' '';
      }
    ];
  };

  mkOpenManipulator = key: app: {
    type = "basic";
    from = {
      key_code = key;
      modifiers.optional = [ "any" ];
    };
    conditions = [
      {
        type = "variable_if";
        name = hyperVar;
        value = 1;
      }
      {
        type = "frontmost_application_unless";
        bundle_identifiers = [ "^${lib.escapeRegex app.bundle}$" ];
      }
    ];
    to = [
      {
        software_function.open_application.bundle_identifier = app.bundle;
      }
    ];
  };

  mkAppToggle = key: app: [
    (mkHideManipulator key app)
    (mkOpenManipulator key app)
  ];

  mkLocalBinding = key: _bundleId: {
    type = "basic";
    from = {
      key_code = key;
      modifiers.optional = [ "any" ];
    };
    conditions = [
      {
        type = "variable_if";
        name = hyperVar;
        value = 1;
      }
    ];
    to = [
      {
        key_code = key;
        modifiers = megaMods;
      }
    ];
  };

  appManipulators = lib.concatLists (lib.mapAttrsToList mkAppToggle hyperApps);
  localManipulators = lib.mapAttrsToList mkLocalBinding hyperLocal;

  hyperRule = {
    description = "Hyper key: Secure Input-immune app toggles and local bindings";
    manipulators = [ hyperTrigger ] ++ appManipulators ++ localManipulators;
  };

  karabinerConfig = {
    profiles = [
      {
        name = "Default profile";
        selected = true;
        complex_modifications.rules = [
          hyperRule
        ]
        ++ lib.optionals config.modules.darwin.keyboard-input.reserveCommandSpace [
          {
            description = "Cmd+Space: open Raycast";
            manipulators = [
              {
                type = "basic";
                from = {
                  key_code = "spacebar";
                  modifiers = {
                    mandatory = [ "command" ];
                    optional = [ "caps_lock" ];
                  };
                };
                to = [
                  { software_function.open_application.bundle_identifier = "com.raycast.macos"; }
                ];
              }
            ];
          }
        ];
        virtual_hid_keyboard.keyboard_type_v2 = "ansi";
      }
    ];
  };

in
{
  options.modules.programs.karabiner = {
    enable = lib.mkEnableOption "Karabiner-Elements (macOS)";
    configJSON = lib.mkOption {
      type = lib.types.str;
      default = builtins.toJSON karabinerConfig;
      readOnly = true;
      internal = true;
      description = "Generated karabiner.json contents.";
    };
  };

  # Karabiner-Elements refuses a read-only karabiner.json ("cannot be saved
  # safely"), so install a writable copy instead of a Nix store symlink.
  # Nix stays the source of truth: every switch overwrites GUI edits.
  config = lib.mkIf cfg.enable {
    home.activation.karabinerConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p "$HOME/.config/karabiner"
      run install -m 600 ${builtins.toFile "karabiner.json" (builtins.toJSON karabinerConfig)} "$HOME/.config/karabiner/.karabiner.json.tmp"
      run mv -f "$HOME/.config/karabiner/.karabiner.json.tmp" "$HOME/.config/karabiner/karabiner.json"
    '';
  };
}
