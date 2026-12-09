# Repository Guidelines

Nix flakes dotfiles for nix-darwin Macs and standalone Home Manager on Linux,
assembled with flake-parts. 디렉터리 구조와 사용법은 `README.md`(Architecture,
Customization)가 기준이다.

## 구조 규칙

- 호스트 파일은 `hosts/`, 재사용 모듈은 class별로 `modules/{flake,home,darwin,nixos}/`에
  둔다(ADR 0007).
- `modules/flake/`의 모든 `.nix`는 import-tree가 flake-parts 모듈로 불러온다.
  flake 모듈이 아닌 헬퍼는 `_` 접두 경로(`_mksystem/`)에 둔다.
- 호스트 선언은 `modules/flake/hosts.nix`의 `dotfiles.hosts` 한 곳뿐이다.
  호스트를 추가·제거하면 정확한 호스트 목록을 검사하는 `integration-machine-builds`도
  함께 고친다.
- `modules/home/{programs,packages}/`의 `<name>.nix`나 `<name>/default.nix`는
  자동으로 발견된다. 각 모듈은 `options.modules.<category>.<name>.enable`을
  `lib.mkEnableOption`(기본 false, Git·SSH만 기본 true)으로 선언하고, 모듈이
  import하는 헬퍼와 설정 자산은 그 모듈 디렉터리 안에 둔다.
- 기능 선택은 `hosts/darwin/<host>.nix`의 `home-manager.users.${config.dotfiles.user}`
  아래에서 한다. 개발 호스트와 standalone 프로필이 함께 쓰는 선택은
  `modules/home/development.nix` 하나에 둔다. `hosts/darwin/common.nix`만 쓰는 호스트에는
  GUI 앱과 개인 자동화가 없어야 한다.
- 호스트 이름(flake 출력 이름)은 `config.dotfiles.host`, 사용자는 시스템 모듈에서
  `config.dotfiles.user`, Home Manager에서 `config.home.username`으로 읽고, 플랫폼은
  `pkgs.stdenv.hostPlatform.isDarwin`으로 판단한다. specialArgs는 `inputs`와 `self`뿐이다.
- 바이너리 캐시는 `modules/cache-config.nix`가 기준이다. `flake.nix`의 `nixConfig`는
  import할 수 없어 같은 값을 복사해 두며, `unit-cache-config`가 둘의 일치를 검사한다.
- macOS는 Determinate Nix를 쓴다. `nix.enable`은 꺼져 있고 Nix 설정은
  `determinateNix.customSettings`로 한다.

## 명령

명령은 `Makefile`로 실행한다. 최초 설치는 `make bootstrap`, 적용은 `make switch`다.
호스트는 `hostname -s`로 고르고 `modules/flake/hosts.nix`에 선언돼 있어야 한다.
flake는 Git 체크아웃 그대로라서 새 파일은 `git add`해야 Nix가 본다. switch는 실제
환경을 바꾸므로 검증에는 `make build`를 쓴다. macOS의 make는 GNU Make 3.81이므로
레시피는 한 줄로 두고, 사전 검사나 분기 로직을 Makefile에 다시 쌓지 않는다.
`make`가 없는 최소 Debian에서는 `bash ./bootstrap.sh`를 직접 실행한다.

| 명령                   | 용도                                               |
| ---------------------- | -------------------------------------------------- |
| `make check`           | 지원 플랫폼 전체 평가                              |
| `make test`            | 현재 플랫폼의 unit·integration assertion 빌드      |
| `make test-containers` | NixOS VM 테스트 (Linux + `/dev/kvm` 전용)          |
| `make format`          | treefmt (nixfmt, statix, deadnix, shfmt, Prettier) |
| `make lint`            | pre-commit 전체 훅                                 |

## 테스트

테스트는 assertion이 성립할 때만 빌드되는 derivation이다. `tests/unit/`·
`tests/integration/`의 `<feature>-test.nix`가 자동으로 check가 된다. 테스트를 쓰기 전에
`tests/README.md`의 "What belongs in a test"를 읽는다. 조용히 깨질 수 있는 값을
실제 모듈이나 출력에서 검사한다.

## 커밋과 PR

`feat(darwin): ...`, `fix(ci): ...`, `refactor: ...` 형식으로 한 가지 작업만 담는다.
PR은 `.github/pull_request_template.md`를 따라 실행한 검증 명령과 결과, 검증 플랫폼을
적는다.

## 비밀정보

개인 키와 복호화된 데이터는 저장소와 Nix store 밖에 둔다. `DOTFILES_AGE_KEY_REF`에는
키가 아니라 1Password 참조를 넣는다. `HM_USER`는 standalone Home Manager 프로필만
고르고 호스트 사용자는 바꾸지 않는다.

## Agent skills

- 이슈·스펙 작업 전 `docs/agents/issue-tracker.md`를 읽는다.
- 이슈 분류 전 `docs/agents/triage-labels.md`를 읽는다.
- 코드 탐색과 설계 작업 전 `docs/agents/domain.md`를 읽는다.
