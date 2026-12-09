# Zsh Configuration Integration Test
#
# Tests the Zsh shell configuration in modules/home/zsh/
# Verifies shell enablement, key aliases, fzf integration, history settings,
# prompt configuration, direnv integration, and shell functions.
{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  helpers = import ../lib/test-helpers.nix { inherit pkgs lib; };

  # Platform detection
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  # Import zsh module and extract config body via .content
  # (lib.mkIf true {...}).content unwraps the conditional when enable=true
  zshModule = import ../../modules/home/programs/zsh {
    inherit
      inputs
      pkgs
      lib
      isDarwin
      ;
    config = {
      modules.programs.zsh.enable = true;
      home = {
        homeDirectory = "/home/testuser";
        profileDirectory = "/home/testuser/.nix-profile";
      };
    };
  };
  zshConfigBody = zshModule.config.content;

  # Extract zsh settings
  zshSettings = zshConfigBody.programs.zsh;
  worktreePackage = pkgs.worktree;
  homePackages = zshConfigBody.home.packages or [ ];
  shellAliases = zshSettings.shellAliases or { };
  initContent = zshSettings.initContent.content or "";

  # Extract fzf, zoxide, and direnv settings
  fzfSettings = zshConfigBody.programs.fzf or { };
  zoxideSettings = zshConfigBody.programs.zoxide or { };
  direnvSettings = zshConfigBody.programs.direnv or { };
  direnvInstantSettings = zshConfigBody.programs.direnv-instant or { };

  # Helper to check if an alias exists
  hasAlias = aliasName: builtins.hasAttr aliasName shellAliases;

  # Helper to check if alias has expected value
  aliasValueMatches =
    aliasName: expectedValue: (builtins.getAttr aliasName shellAliases) == expectedValue;

  # Helper to check if initContent contains a pattern
  initContentHas = pattern: lib.hasInfix pattern initContent;

  # Helper to check if initContent contains multiple patterns
  initContentHasAll = patterns: builtins.all initContentHas patterns;

in
{
  platforms = [ "any" ];
  value = helpers.testSuite "zsh-configuration" [
    # Basic zsh configuration
    (helpers.assertTest "zsh-enabled" zshSettings.enable "zsh should be enabled")
    (helpers.assertTest "zsh-autocd-disabled" (!zshSettings.autocd) "zsh autocd should be disabled")
    (helpers.assertTest "zsh-dotDir-home-directory" (
      (zshSettings.dotDir or null) == "/home/testuser"
    ) "zsh dotDir should be set to home directory")
    (helpers.assertTest "zsh-completion-enabled" zshSettings.enableCompletion
      "zsh completion should be enabled"
    )
    (helpers.assertTest "zsh-fast-completion" (lib.hasInfix "compinit -C -d" zshSettings.completionInit)
      "zsh should use fast completion (compinit -C)"
    )
    (helpers.assertTest "zsh-compdump-keyed-on-profile" (
      lib.hasInfix "_zcompdump=/home/testuser/.nix-profile\n" zshSettings.completionInit
      && lib.hasInfix "zcompdump-\${_zcompdump:A:t}" zshSettings.completionInit
    ) "compinit dump should be named after the profile store path, or new completions never load")

    # AI CLI shortcuts (cc, co)
    (helpers.assertTest "function-cc-exists" (initContentHas "cc()") "cc() function should exist")
    (helpers.assertTest "alias-co-exists" (hasAlias "co") "alias 'co' should exist")
    (helpers.assertTest "alias-co-value"
      (aliasValueMatches "co" "codex --dangerously-bypass-approvals-and-sandbox")
      "alias 'co' should point to codex with permission bypass"
    )

    # Git aliases
    (helpers.assertTest "alias-ga-exists" (hasAlias "ga") "alias 'ga' (git add) should exist")
    (helpers.assertTest "alias-gc-exists" (hasAlias "gc") "alias 'gc' (git commit) should exist")
    (helpers.assertTest "alias-gco-exists" (hasAlias "gco") "alias 'gco' (git checkout) should exist")
    (helpers.assertTest "alias-gcp-exists" (hasAlias "gcp")
      "alias 'gcp' (git cherry-pick) should exist"
    )
    (helpers.assertTest "alias-gdiff-exists" (hasAlias "gdiff") "alias 'gdiff' (git diff) should exist")
    (helpers.assertTest "alias-gp-exists" (hasAlias "gp") "alias 'gp' (git push) should exist")
    (helpers.assertTest "alias-gs-exists" (hasAlias "gs") "alias 'gs' (git status) should exist")
    (helpers.assertTest "alias-gt-exists" (hasAlias "gt") "alias 'gt' (git tag) should exist")
    (helpers.assertTest "alias-gl-exists" (hasAlias "gl") "alias 'gl' (git prettylog) should exist")

    # Multi-level directory navigation: `cd ...`, `cd ....` etc. are handled
    # by the cd function override (see modules/home/zsh/functions.nix). The
    # function preserves the typed form in shell history. Only ".." remains
    # as a plain alias.
    (helpers.assertTest "alias-dot-dot-exists" (hasAlias "..") "alias '..' (cd ..) should exist")
    (helpers.assertTest "multidot-cd-fn" (initContentHas "cd() {")
      "multi-dot cd function should be defined in initContent"
    )

    # ls color alias
    (helpers.assertTest "alias-ls-color" (hasAlias "ls") "alias 'ls' should exist with --color=auto")

    # Utility aliases
    (helpers.assertTest "alias-la-exists" (hasAlias "la") "alias 'la' (ls -la) should exist")
    (helpers.assertTest "alias-diff-difftastic" (aliasValueMatches "diff" "difft")
      "alias 'diff' should use difftastic"
    )

    # Fzf integration
    (helpers.assertTest "fzf-enabled" fzfSettings.enable "fzf should be enabled")
    (helpers.assertTest "fzf-zsh-integration" fzfSettings.enableZshIntegration
      "fzf zsh integration should be enabled"
    )
    (helpers.assertTest "fzf-tmux-integration" (fzfSettings.tmux.enableShellIntegration or false
    ) "fzf tmux shell integration should be enabled for sesh")
    (helpers.assertTest "zoxide-enabled" (zoxideSettings.enable or false) "zoxide should be enabled")
    (helpers.assertTest "zoxide-zsh-integration" (initContentHas "zoxide-zsh-init")
      "zsh should source the zoxide integration generated at build time"
    )

    # Fzf default options
    (helpers.assertTest "fzf-height-option" (lib.any (opt: lib.hasInfix "--height 40%" opt) (
      fzfSettings.defaultOptions or [ ]
    )) "fzf should have height option set to 40%")

    (helpers.assertTest "fzf-layout-reverse" (lib.any (opt: lib.hasInfix "--layout=reverse" opt) (
      fzfSettings.defaultOptions or [ ]
    )) "fzf should use reverse layout")

    (helpers.assertTest "fzf-preview-bat" (lib.any (opt: lib.hasInfix "bat" opt) (
      fzfSettings.defaultOptions or [ ]
    )) "fzf should use bat for preview")

    # Fzf file widget
    (helpers.assertTest "fzf-file-widget-fd" (lib.hasInfix "fd --type f" (
      fzfSettings.fileWidget.command or ""
    )) "fzf file widget should use fd")

    # Fzf directory widget
    (helpers.assertTest "fzf-cd-widget-fd" (lib.hasInfix "fd --type d" (
      fzfSettings.changeDirWidget.command or ""
    )) "fzf cd widget should use fd for directories")

    # Direnv integration
    (helpers.assertTest "direnv-enabled" direnvSettings.enable "direnv should be enabled")
    (helpers.assertTest "direnv-zsh-integration-disabled" (
      !direnvSettings.enableZshIntegration
    ) "normal direnv zsh integration should be disabled when direnv-instant is enabled")
    (helpers.assertTest "direnv-nix-integration" direnvSettings.nix-direnv.enable
      "direnv nix-direnv should be enabled"
    )
    (helpers.assertTest "direnv-instant-enabled" direnvInstantSettings.enable
      "direnv-instant should be enabled"
    )

    # Direnv auto-allow configuration
    (helpers.assertTest "direnv-config-exists" (builtins.hasAttr "direnv/direnv.toml" (
      zshConfigBody.xdg.configFile or { }
    )) "direnv config file should be configured")
    (helpers.assertTest "direnv-whitelist-home" (lib.hasInfix "whitelist" (
      zshConfigBody.xdg.configFile."direnv/direnv.toml".text or ""
    )) "direnv should whitelist home directory")

    # History configuration in initContent
    (helpers.assertTest "history-ignore-set" (initContentHas "HISTIGNORE")
      "HISTIGNORE should be set in initContent"
    )

    (helpers.assertTest "history-ignore-pwd-ls-cd" (initContentHas "pwd:ls:cd")
      "HISTIGNORE should include pwd, ls, cd"
    )

    # Locale settings
    (helpers.assertTest "locale-utf8" (initContentHasAll [
      "LANG=\"en_US.UTF-8\""
      "LC_ALL=\"en_US.UTF-8\""
    ]) "Locale should be set to en_US.UTF-8")

    # Editor configuration
    (helpers.assertTest "editor-vim" (initContentHasAll [
      "EDITOR=\"vim\""
      "VISUAL=\"vim\""
    ]) "Editor should be set to vim")

    # PATH configuration
    (helpers.assertTest "path-npm-global" (initContentHas "npm-global")
      "PATH should include npm-global directory"
    )
    (helpers.assertTest "path-pnpm-packages" (initContentHas "pnpm-packages")
      "PATH should include pnpm-packages directory"
    )
    (helpers.assertTest "path-cargo-bin" (initContentHas "cargo/bin")
      "PATH should include cargo/bin directory"
    )
    (helpers.assertTest "path-go-bin" (initContentHas "go/bin") "PATH should include go/bin directory")

    # GEM_HOME PATH handling (conditional)
    (helpers.assertTest "path-gem-home-conditional" (initContentHas "GEM_HOME")
      "PATH should include GEM_HOME/bin when GEM_HOME is set"
    )

    # Nix daemon initialization
    (helpers.assertTest "nix-daemon-init" (initContentHas "nix-daemon.sh")
      "Nix daemon should be initialized in initContent"
    )

    # 1Password SSH agent setup
    (helpers.assertTest "onepassword-agent-function" (initContentHas "_setup_1password_agent")
      "_setup_1password_agent function should be defined"
    )
    (helpers.assertTest "onepassword-ssh-auth-sock" (initContentHas "SSH_AUTH_SOCK")
      "SSH_AUTH_SOCK should be configured for 1Password"
    )

    # Recover terminal input modes after an ungraceful SSH disconnect. A remote
    # TUI killed by a dropped connection never runs its teardown, so the local
    # terminal stays in whatever mode it left behind. Mouse tracking leaks click
    # escapes; the kitty keyboard protocol leaks key reports, which surface as
    # stray `1;1:3u` while typing.
    (helpers.assertTest "ssh-disconnect-input-mode-reset" (initContentHasAll [
      "_reset_terminal_input_modes"
      "add-zsh-hook precmd _reset_terminal_input_modes"
      "1000l"
      "1002l"
      "1003l"
      "1006l"
      "1015l"
      # Kitty keyboard protocol: pop the stack, then clear the flags outright
      # since a crashed program may never have pushed. `CSI = 0 ; 1 u` uses
      # mode 1, which resets every unset bit, so flags=0 disables all of them.
      "[<u"
      "[=0;1u"
      # Bracketed paste
      "2004l"
    ]) "zsh should clear mouse tracking and keyboard protocol state before showing a prompt")

    # Shell functions
    (helpers.assertTest "function-shell-exists" (initContentHas "shell()")
      "shell() function for nix shell should exist"
    )
    (helpers.assertTest "alias-assh-exists" (initContentHas "alias assh=")
      "assh alias for autossh should exist"
    )

    # Rust worktree CLI shell integration
    (helpers.assertTest "wt-package-installed-by-zsh-module" (lib.elem worktreePackage homePackages)
      "enabling the zsh module should install the worktree flake package"
    )
    (helpers.assertTest "wt-loads-rust-shell-integration" (initContentHas "wt-zsh-init")
      "zsh should source the Rust wt shell integration generated at build time"
    )

    # The zsh module pre-sets this guard to register its own fast-path hook;
    # if upstream renames it, the stock hook would also register and run.
    (helpers.assertTest "direnv-instant-hook-guard" (lib.hasInfix "__DIRENV_INSTANT_HOOKED" (
      builtins.readFile "${inputs.direnv-instant}/hooks/zsh.sh"
    )) "direnv-instant zsh hook should still be guarded by __DIRENV_INSTANT_HOOKED")

    # SSH wrapper with autossh
    (helpers.assertTest "ssh-wrapper-autossh" (initContentHas "autossh")
      "ssh wrapper should use autossh if available"
    )

    # macOS-specific Homebrew PATH (only test on Darwin)
    (helpers.assertTest "homebrew-path-macos" (
      !pkgs.stdenv.hostPlatform.isDarwin
      # Skip on Linux, or check on Darwin
      || lib.any (line: lib.hasInfix "/opt/homebrew" line) (lib.splitString "\n" initContent)
    ) "Homebrew PATH should be configured for macOS")

    # Zsh plugins (should be empty list)
    (helpers.assertTest "zsh-plugins-empty" (
      builtins.length (zshSettings.plugins or [ ]) == 0
    ) "zsh plugins list should be empty (custom functions used instead)")

    # npm configuration
    (helpers.assertTest "npm-config-prefix" (initContentHas "NPM_CONFIG_PREFIX")
      "NPM_CONFIG_PREFIX should be set for global npm packages"
    )

    # GitHub token configuration
    (helpers.assertTest "github-token-not-exported" (
      !initContentHas "GITHUB_TOKEN"
    ) "GITHUB_TOKEN should not be exported from shell init")

    # 1Password SSH agent platform-specific detection tests (Darwin-only)
    (helpers.assertTest "onepassword-group-containers" (
      if isDarwin then (initContentHas "Group Containers") else true # Skip on non-Darwin platforms
    ) "_setup_1password_agent should check Group Containers on macOS")

    (helpers.assertTest "onepassword-fallback-locations" (
      if isDarwin then (initContentHas ".1password/agent.sock") else true # Skip on non-Darwin platforms
    ) "_setup_1password_agent should check fallback socket locations")

    # ssh wrapper edge cases
    (helpers.assertTest "ssh-wrapper-autossh-poll" (initContentHas "AUTOSSH_POLL")
      "ssh wrapper should set AUTOSSH_POLL for autossh"
    )

    (helpers.assertTest "ssh-wrapper-first-poll" (initContentHas "AUTOSSH_FIRST_POLL")
      "ssh wrapper should set AUTOSSH_FIRST_POLL for autossh"
    )

    # SSH agent setup for GUI applications (macOS)
    (helpers.assertTest "ssh-agent-gui-function" (
      !pkgs.stdenv.hostPlatform.isDarwin
      # Skip on Linux, or check on Darwin
      || initContentHas "setup_ssh_agent_for_gui"
    ) "setup_ssh_agent_for_gui() function should exist")
    (helpers.assertTest "ssh-agent-launchctl" (
      !pkgs.stdenv.hostPlatform.isDarwin
      # Skip on Linux, or check on Darwin
      || initContentHas "launchctl setenv"
    ) "SSH agent should be configured for GUI apps via launchctl")
  ];
}
