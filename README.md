# Nix Dotfiles

Nix flakes-based dotfiles for macOS (nix-darwin) and standalone Linux Home
Manager profiles, with native Debian and Windows integration. Tests are Nix
derivations: `make test` executes unit and integration checks; NixOS VM
tests require Linux with KVM.

## Highlights

- **Host platforms**: macOS `aarch64-darwin`, standalone Linux Home Manager `x86_64-linux`, and native Debian; shared checks and tools also support `aarch64-linux`
- **Windows**: native apps from `winget configure` — see [hosts/windows/README.md](hosts/windows/README.md)
- **Native remote access**: bootstrap prepares APT packages on Debian; `make switch` applies Nix/Homebrew on macOS and shared sops-backed policy — see [docs/remote-access.md](docs/remote-access.md)
- **Typed host declarations**: every machine is one entry in `modules/flake/hosts.nix`
- **One user configuration**: `modules/home/` is shared by every host and Home Manager profile
- **Assertions as derivations**: unit, integration, and NixOS VM tests all run through `nix flake check`
- **Claude Code setup**: `CLAUDE.md`, settings, and statusline deployed to `~/.claude`

## Quick Start

```bash
git clone https://github.com/baleen37/dotfiles.git
cd dotfiles
make bootstrap
make build   # Optional: verify without activating
make switch
```

Nix does not need to be installed before bootstrap. On macOS, `make` comes with
the Command Line Tools that `git clone` already requires. Where `make` is missing
(minimal Debian), run `bash ./bootstrap.sh` and copy the `switch` recipe from
the `Makefile`.

Run these commands as your normal user. You need Git and administrator access;
bootstrap installs missing Xcode Command Line Tools, Determinate Nix and the
selected host's Homebrew prerequisites. Installer downloads are hash-verified.
Apple's CLT dialog and initial authentication may require your input.

| Command                     | What it does                                                        |
| --------------------------- | ------------------------------------------------------------------- |
| `make bootstrap`            | Install Nix, prepare the age identity, first nix-darwin activation  |
| `make build`                | Build this host's configuration without activating it               |
| `make switch`               | Apply this host's configuration                                     |
| `HM_USER=other make switch` | Select another standalone profile on Linux (default `<user>-linux`) |

Everything selects the local host with `hostname -s`, which must be declared in
`modules/flake/hosts.nix` before bootstrap. The flake is the Git checkout itself:
`git add` new files before Nix can see them. `make switch` runs no preflight of
its own; a missing identity, permission or prerequisite surfaces as the
underlying Nix or activation error.

### 1Password and secret preparation

Bootstrap prepares the pinned 1Password CLI without installing or opening the
desktop app. Existing hosts install their selected desktop app during switch.

1. Bootstrap validates and preserves an existing age identity if present.
2. Otherwise, it reuses 1Password desktop authentication when available. Approve
   the access request. If unavailable, it falls back to terminal `op account add`
   and `op signin`; have your sign-in address, email, Secret Key and password ready.
3. It reads `Private / dotfiles/sops / age-key`, validates the identity, and
   installs it at `~/.config/sops/age/keys.txt` with mode `0600`.
4. It checks decryption of declared SOPS files before reporting readiness.

| Secure Note field | Type      | Contents                                |
| ----------------- | --------- | --------------------------------------- |
| `age-key`         | Concealed | Existing age private key                |
| `age-recipient`   | Text      | Public `age1…` recipient for encryption |

The default reference uses vault/item IDs so renaming the note is safe. Override
it with `DOTFILES_AGE_KEY_REF=op://vault/item/field`; never pass
key material as an argument. Set `OP_BIOMETRIC_UNLOCK_ENABLED=false` for terminal
authentication only. Existing CLI sessions or `OP_SERVICE_ACCOUNT_TOKEN` also work.

Invalid, empty or symlinked identities fail without replacement. No personal
SOPS secrets are currently declared: `No secrets declared for this configuration`
is expected and does not mean personal SSH/GPG keys were restored. Switch never
fetches keys from 1Password. See [SOPS secrets](#sops-secrets) to declare them.

On Debian, bootstrap prepares Nix tools, native prerequisites and the identity;
switch applies Home Manager followed by remote-access secrets and services.
The `baleen-linux` profile includes Chrome. `SOPS_AGE_KEY_FILE` selects the Debian
identity path. `make build` builds Home Manager without activating it.

### macOS permissions

Hosts that manage GUI apps need **System Settings > Privacy & Security > App
Management** for the app hosting the terminal (for example Herdr Core). Nothing
checks it beforehand: if `make switch` fails while installing an app, allow it
there, quit and reopen the terminal app, then rerun. `sudo` does not grant this
consent. Grant app-specific permissions, such as Hammerspoon Accessibility,
when needed.

### Repeated runs without a sudo password

On macOS, bootstrap requests administrator authentication only when CLT, Nix,
Homebrew or the first nix-darwin activation actually needs it. Re-running it with those prerequisites installed
does not request sudo authentication; 1Password authentication is separate.

The `macbook-pro.nix` machine configuration allows passwordless sudo for its
selected host's `darwin-rebuild switch --flake .#<host>` and `nh clean all --keep 3`,
exactly as `make switch` runs them. Apply once interactively with `make switch` to install the sudo rules; that first
application still needs administrator authentication. Other hosts keep their
existing policies. See [ADR 0003](docs/adr/0003-passwordless-repeat-bootstrap-and-switch.md).

### Hosts and profiles

| Output                                    | Names                                                               |
| ----------------------------------------- | ------------------------------------------------------------------- |
| `darwinConfigurations` (`aarch64-darwin`) | `macbook-pro`, `baleen-macbook`, `baleen-m2-pro`, `kakaostyle-jito` |
| `homeConfigurations`                      | `baleen`, `jito.hello`, `testuser`, `baleen-linux`                  |

Host users are declared in `modules/flake/hosts.nix`. `HM_USER` selects only a
standalone Home Manager output; it does not change a host's system user.
On Linux outside NixOS, standalone mode is selected automatically.
Without `HM_USER`, it selects the unique profile matching the login
user and platform. An explicit profile for a different platform is rejected.
For Windows installation, follow [the platform guide](hosts/windows/README.md).

### Nix Cache Behavior

Local builds are accelerated by binary substituters, especially `https://baleen-nix.cachix.org`, `https://nix-community.cachix.org`, and `https://cache.nixos.org/`. When CI pushes a built closure to Cachix on `main` or tags, local `nix build` and `make switch` can download matching store paths instead of rebuilding them.

GitHub `actions/cache` is CI-only. It can speed repeated workflow runs on GitHub-hosted runners, but it does not make local macOS builds faster. Do not store credentials in cached paths.

## Task runner

Run `make` to list targets. Every target is one command that calls a script in
the repository root or `scripts/`, so the targets stay compatible with the GNU
Make 3.81 that macOS ships. Logic longer than one line belongs in `scripts/`.

## Daily Usage

```bash
make switch                          # Apply the full system for this host
make format                          # Format with treefmt (nix fmt)
make lint                            # Run all pre-commit hooks
make update                          # Update flake inputs (nix flake update)
```

### Platform Capability Matrix

| Make target         | Darwin (`aarch64-darwin`) | Linux (`x86_64-linux`) | Linux (`aarch64-linux`) |
| ------------------- | :-----------------------: | :--------------------: | :---------------------: |
| **Core Operations** |                           |                        |                         |
| switch              |            ✅             |           ✅           |           ❌            |
| format              |            ✅             |           ✅           |           ✅            |
| **Testing**         |                           |                        |                         |
| test                |            ✅             |           ✅           |           ✅            |
| test-build          |            ✅             |           ✅           |           ✅            |
| test-containers     |            ❌¹            |          ✅²           |           ✅²           |

¹ NixOS VM tests need a Linux builder; Determinate Nix disables the macOS
linux-builder, so run them in CI or a Linux VM.
² VM execution requires readable and writable Linux `/dev/kvm`. `make test`
always runs local unit and integration assertions, while `make check` only
evaluates the platform matrix. VM tests are separate: `make test-containers`.

### SOPS secrets

Declare real encrypted files in the appropriate machine's Home Manager module:

```nix
home-manager.users.${config.dotfiles.user} = {
  sops.defaultSopsFile = ../../secrets/personal.yaml;
  sops.secrets.github-ssh = {
    path = "/Users/${config.dotfiles.user}/.ssh/id_ed25519_github";
    mode = "0600";
  };
  sops.secrets.api-token = { }; # Point the consuming app to this file path.
  sops.secrets.gpg-export = { };
  modules.secrets.gpgImports = [ "gpg-export" ];
};
```

Use the actual home directory on Linux. The example file above is not shipped:
provide your recipient public key and encrypted contents before enabling it.
Use `.sops.yaml` recipients and `sops updatekeys` when adding recipients. Never
commit the private identity, exported plaintext keys or token values.

Secrets install synchronously before dependent Home Manager files are linked.
GPG imports run only after that installation succeeds, preserve the existing
keyring, and are repeatable. Exported GPG keys are supported; ownertrust is not
automatically changed. The normal SOPS login service also restores runtime
secret files after login. Real SSH/GPG authentication still needs verification
with your actual services; synthetic fixture tests do not prove that.

The older `make secrets-backup` and `make secrets-restore` tar targets remain for
compatibility only. They are not used by bootstrap or switch and do not include
the age identity. No new real backup or encrypted personal secret is fabricated
by these scripts.

## Architecture

The layout separates host files (`hosts/`) from reusable modules split by class (`modules/{home,darwin,nixos}/`), the shape most popular Nix configurations use (ADR 0007). Flake-parts continues to assemble the outputs, and the package/overlay layout retains [Misterio77’s standard template](https://github.com/Misterio77/nix-starter-configs/tree/main/standard):

- Define custom packages in `pkgs/` and named overlays in `overlays/`.
- Assemble flake outputs in `modules/flake/`; keep the system factory in `modules/flake/_mksystem/`.
- Select host-specific features in `hosts/` and keep shared user configuration in `modules/home/`.
- Add public `modules/nixos/` or `modules/home-manager/` outputs only when another repository needs reusable modules. Do not add empty directories or move files solely to match the template.

### Directory Structure

```text
dotfiles/
├── Makefile             # Public task runner (CI and local development)
├── flake.nix            # Inputs; outputs are assembled by modules/flake/
├── overlays/default.nix # Named additions, modifications, and worktree overlays
├── pkgs/default.nix     # Custom package definitions
├── hosts/
│   ├── darwin/
│   │   ├── common.nix         # Minimal shared system and 1Password downgrade guard
│   │   ├── macbook-pro.nix    # Per-host apps and user features
│   │   ├── baleen-macbook.nix
│   │   └── kakaostyle-jito.nix
│   ├── debian/            # Native Debian preparation and service application
│   └── windows/           # winget configuration for the Windows side (not Nix)
├── modules/
│   ├── flake/             # flake-parts modules that assemble the outputs
│   │   ├── hosts.nix      # Typed dotfiles.hosts entries (the only place a host is declared)
│   │   ├── systems.nix    # hosts -> darwinConfigurations / nixosConfigurations
│   │   ├── home.nix       # Standalone homeConfigurations
│   │   ├── checks.nix     # tests/ -> flake checks
│   │   ├── packages.nix   # Exports packages from pkgs/
│   │   ├── dev-shells.nix # nix develop shell
│   │   ├── formatter.nix  # treefmt (nixfmt, statix, deadnix, shfmt, prettier)
│   │   └── _mksystem/     # System factory (Darwin or NixOS + Home Manager); `_` keeps import-tree out
│   ├── home/              # Home Manager modules
│   │   ├── default.nix    # Home Manager entry point
│   │   ├── discover.nix   # Auto-discovers programs/ and packages/
│   │   ├── development.nix # Explicit shared development-tool selection
│   │   ├── darwin/        # macOS Home Manager input and LaunchServices settings
│   │   ├── programs/      # One file (or directory) per tool; .config/ holds raw config files
│   │   └── packages/      # Categorized package lists (core, dev, cloud, ai, ...)
│   ├── darwin/
│   │   ├── default.nix    # macOS system policy (Determinate Nix and caches)
│   │   └── system/        # Optional macOS preferences, Homebrew and activation
│   ├── nixos/default.nix  # NixOS system policy (Nix, GC, login shell)
│   └── cache-config.nix   # Binary caches shared by darwin and nixos (mirrored in flake.nix)
└── tests/               # unit/, integration/, containers/, lib/
```

### Source and secrets boundary

Nix evaluates the checkout as a Git flake, so only tracked files reach the
store; ignored keys and plaintext backups never do. Keep private data outside
the repository and never track it.

### How a Host Is Built

1. `modules/flake/hosts.nix` declares each host's `system`, `class`
   (`darwin` or `nixos`), system `user`, `machineModules`, and optional
   `homeModules` overrides.
2. `modules/flake/systems.nix` passes each entry to `modules/flake/_mksystem/default.nix`.
3. `modules/flake/_mksystem/default.nix` combines machine modules, `modules/darwin/default.nix` or
   `modules/nixos/default.nix`, and Home Manager with `modules/home/default.nix`.
4. `modules/home/discover.nix` imports every module under `modules/home/programs/`
   and `modules/home/packages/`. Optional features default to off. Machine files select
   `modules.<category>.<name>.enable` under `home-manager.users.${config.dotfiles.user}`.
   New hosts receive Zsh, Git, the SSH client and age.

Development hosts explicitly import `modules/home/development.nix` into their
Home Manager configuration. Standalone Home Manager profiles use the same
selection; machine-specific apps and extra features stay in machine files.

## Customization

**Add a package**: add it to the matching category file in
`modules/home/packages/` (for example `dev.nix`), or configure the tool in
`modules/home/programs/<name>.nix`. New files there are imported automatically;
do not edit `modules/home/default.nix`.

**Add a macOS app**: edit `homebrew.casks` or `homebrew.masApps` in
`hosts/darwin/<host>.nix`. Shared implementations stay in `modules/home/`.

**Disable a module on one host**: edit its machine file, for example
`home-manager.users.${config.dotfiles.user}.modules.programs.hammerspoon.enable = false;`.
The Mac files also tie Hammerspoon, Karabiner, RustDesk, Herdr and VS Code casks
to their feature switches. Selections shared by development hosts and standalone Home Manager live in
`modules/home/development.nix`; `HM_USER` still selects the standalone output.

**Add a host**: add an entry to `dotfiles.hosts` in `modules/flake/hosts.nix`,
then update the expected host list in `tests/integration/machine-builds-test.nix`.

```nix
newmachine = {
  system = "aarch64-darwin";
  class = "darwin";
  user = "newusername";
  machineModules = [ ../../hosts/darwin/newmachine.nix ];
};
```

Create `hosts/darwin/newmachine.nix` with the minimal system import:

```nix
{ ... }:
{
  imports = [ ./common.nix ];
}
```

Import `../../modules/darwin/system` to select the shared macOS preferences,
power daemon and cleanup scripts, then declare apps and user features in this
machine file. Commit or `git add` both files before running bootstrap on the
new Mac.

**Pair a Mac with Syncthing**: Macs that enable `modules.programs.syncthing`
sync `~/wiki`. Run `make syncthing-id` on the new Mac (it writes `syncthingId`
into its `hosts.nix` entry), commit, `make switch` on each Mac, then add the
device in the hub's web UI. Devices and folders added in a Mac's web UI are
removed on the next switch.

**Add a test**: create `tests/unit/<feature>-test.nix` or
`tests/integration/<feature>-test.nix`; it becomes
`checks.<system>.{unit,integration}-<feature>` automatically. Read
[tests/README.md](tests/README.md) first.

## Testing

Every check is a Nix derivation that builds if an assertion holds. For development,
install pre-commit and run `make install-hooks` once. See
[tests/README.md](tests/README.md) for the contract and helper inventory.

```bash
make check            # Evaluate every supported platform; no assertion execution
make test             # Execute local unit and integration assertions (no KVM needed)
make test-all         # Evaluate all platforms and execute local assertions
make test-build       # Alias for make test
make test-containers  # NixOS VM tests (Linux + /dev/kvm)
```

The NixOS VM tests live in `tests/containers/` (smoke, basic system, services,
packages) and are registered explicitly in `tests/default.nix`.

CI (`.github/workflows/ci.yml`) runs pre-commit, `make test`, and a closure
build on Darwin `aarch64-darwin` and standalone Home Manager `x86_64-linux`,
plus bootstrap tools on `aarch64-linux`, then pushes successful builds to Cachix.

## Baleen Toolkit

Home Manager installs the `bl` command:

```bash
bl --help                 # Usage information
bl list                   # Show available commands
bl gc stats               # Show cache, disk, and stale worktree sizes
bl gc --dry-run           # Show cleanup plan without deleting
bl gc                     # Confirm and clean regenerable development data
```

## Claude Code Integration

`modules/home/programs/claude-code.nix` deploys the files in
`modules/home/programs/.config/claude/` (`CLAUDE.md`, `settings.json`,
`statusline.sh`, and a worktree hook) to `~/.claude`. `CLAUDE.md` is refreshed
on every switch; `settings.json` and other runtime-mutated files are copied only
when absent, so local edits survive rebuilds.

Commands, agents, skills, and hooks come from the external plugin
[baleen37/claude-plugins](https://github.com/baleen37/claude-plugins), not from
this repository.

## Herdr

Only the Herdr desktop app is used. `modules/home/programs/herdr.nix` installs the
[herdr-sim](https://github.com/baleen37/herdr-sim) build pinned in `flake.lock`
on PATH, where the app's herdr-sim mods (Changes panel, PR icons) run it, and
gates the `herdr-app` cask on macOS.

## Documentation

- **[AGENTS.md](./AGENTS.md)** - Conventions for coding agents (CLAUDE.md imports it)
- **[tests/README.md](./tests/README.md)** - Test contract and helpers
- **[docs/](./docs/)** - Design notes and plans

## Troubleshooting

**1Password will not start after a switch:** a downgraded app may be unable to
read a database written by a newer version (`UnknownSchema` in the app log).
The Darwin package is pinned in `overlays/default.nix`; activation refuses to replace
a newer installed version with an older one. Update the package version, download
URL and hash together, build it, then apply with `make switch`. Preserve the
existing vault data; deleting it does not resolve the version mismatch.

**direnv reports a missing profile:** allow cache regeneration to finish. An
`interrupted by the user` message means it was cancelled. Rerun `direnv reload`;
a successful later entry reports `Using cached dev shell`.

**Build failures:** fix the reported evaluation or build error, then retry
`make build`. On Linux outside NixOS this builds the selected
standalone Home Manager profile; use `HM_USER` to select a different matching profile.

**Formatting failure in `make test`**: run `make format`, or `make fmt-diff` to
see the full treefmt diff.

**Container tests fail on macOS**: expected. Use `make test` locally and
leave the VM tests to CI.

---

_Nix flakes + flake-parts, with a `hosts/` + `modules/<class>/` layout and a standard package/overlay layout._

### Staged Debian activation

Normal switch checks both the Home Manager identity and native remote-access
secrets/tools before activating Home Manager. Native services are applied only
after Home Manager succeeds. If a later stage fails, the error identifies what
completed; there is no cross-backend transaction or automatic rollback. Fix the
reported problem and rerun switch. `--build` reads no identity and changes no services.

Mac development hosts import `hosts/darwin/development.nix`; minimal hosts
continue to import `common.nix` alone. Managed GUI apps are derived from their
feature flags in `modules/darwin/system/apps.nix`, rather than duplicating
app names in every host. Per-host sudo policies remain in each machine file.
