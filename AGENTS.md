# Repository Guidelines

## 프로젝트 구조와 모듈 배치

호스트 파일(`hosts/`)과 클래스별 재사용 모듈(`modules/{home,darwin,nixos}/`)을 나누는 일반적인 배치를 따릅니다(ADR 0007). **flake-parts는 유지**하며, 패키지·오버레이 배치는 기존 [Misterio77 standard](https://github.com/Misterio77/nix-starter-configs/tree/main/standard) 방식을 유지합니다.

- `flake.nix`는 입력과 지원 플랫폼을 선언하고, `modules/flake/`가 flake-parts로 호스트 선언과 출력을 구성합니다. 시스템 생성 함수는 `modules/flake/_mksystem/`, HM 모듈 탐색은 `modules/home/discover.nix`에 둡니다.
- `pkgs/default.nix`는 커스텀 패키지를 정의하고, `modules/flake/packages.nix`가 패키지 출력으로 연결합니다. 사용자에게 설치할 패키지 목록은 `modules/home/packages/`에 둡니다.
- `overlays/default.nix`는 `additions`, `modifications`, `worktree`를 이름으로 공개합니다. 적용 순서는 이 순서대로 명시하며, `modules/flake/args.nix`에서 개발용 패키지와 시스템 구성에 전달합니다.
- 호스트별 설정과 기능 선택은 `hosts/`, 재사용 모듈은 `modules/<class>/`에 둡니다. `modules/home/programs/`와 `modules/home/packages/`의 `<name>.nix` 또는 `<name>/default.nix`는 자동으로 발견됩니다. 도구별 설정 자산은 해당 프로그램 디렉터리에 함께 둡니다.
- `modules/flake/_mksystem/default.nix`는 호스트 모듈, `modules/darwin` 또는 `modules/nixos`, `modules/home`을 조립합니다. macOS 추가 시스템 설정은 `modules/darwin/system/`, 사용자 세션 설정은 `modules/home/darwin/`에 둡니다. 개발 도구 공통 선택은 `development.nix`를 명시적으로 import하며 최소 호스트에는 적용하지 않습니다.
- 운영 스크립트는 `scripts/`, 설계 기록은 `docs/`, 테스트는 `tests/`에 둡니다. 설정 정책과 패키지·의존성 선언은 Nix가 소유하고, 스크립트는 준비·빌드·적용 실행을 담당합니다.

`modules/nixos/`와 `modules/home-manager/` 공개 출력은 다른 저장소에서 재사용할 모듈이 실제로 필요할 때 추가합니다. 템플릿과 이름만 맞추기 위한 디렉터리 이동이나 빈 구조는 추가하지 않습니다.

## 빌드·테스트·개발 명령

Nix flakes와 Git을 준비하고 다음 명령을 사용하세요.

최초 설치는 `bash ./bootstrap.sh`, 첫 적용은 `bash ./switch.sh`로 실행합니다.
두 스크립트는 just에 의존하지 않습니다. bootstrap 직후 just가 PATH에 있다고 가정하지
마세요. 개발 프로필 적용 후 새 로그인 셸이나 `nix develop`에서 just를 사용합니다.

| 명령                                                    | 용도                                   |
| ------------------------------------------------------- | -------------------------------------- |
| `nix develop`                                           | 저장소 개발 도구가 포함된 셸 실행      |
| `just install-hooks`                                    | pre-commit 및 pre-push 훅 설치         |
| `nix flake check --no-build --all-systems --show-trace` | 지원 플랫폼 전체 평가                  |
| `just test-build`                                       | 현재 플랫폼의 단위·통합 assertion 빌드 |
| `./switch.sh --build`                                   | 호스트 설정을 활성화 없이 빌드         |

`./bootstrap.sh`는 도구와 기존 age identity를 준비하고, `./switch.sh`는 시스템에 설정을 적용합니다. 호스트는 `hostname -s`로 선택하며 호스트 인자와 `--home`은 지원하지 않습니다. NixOS 외 Linux에서는 독립 Home Manager를 자동 선택하며 `HM_USER`로 프로필을 지정합니다. Debian에서는 Home Manager 적용 후 네이티브 원격 접속 설정을 적용합니다. 적용 명령은 실제 사용자 환경을 변경하므로 `./switch.sh --build` 검증과 구분하세요.

## 코드 스타일과 이름 규칙

`.editorconfig`를 따르세요. Nix·셸·YAML·JSON은 공백 2칸, Python은 4칸, justfile 레시피는 공백 4칸을 사용합니다. UTF-8, LF, 파일 끝 개행을 유지하세요.

`just format`은 treefmt를 통해 nixfmt, statix, deadnix, shfmt, Prettier를 실행합니다. `just lint`는 ShellCheck와 bashate를 포함한 pre-commit 검사를 실행합니다. 파일명은 기존의 설명적인 소문자·하이픈 패턴을 따르세요. 공유 구현은 `modules/home/`에, 호스트별 기능 선택은 머신 모듈에 둡니다.

## 테스트 작성 지침

테스트는 assertion 성공 시 빌드되는 Nix derivation입니다. `tests/unit/`와 `tests/integration/`에 `<feature>-test.nix`를 추가하고 `tests/lib/test-helpers.nix`의 `assertTest`와 `testSuite`를 활용하세요.

실제 모듈의 동작과 설정 간 불변조건을 검증하세요. 테스트 안에서 정의한 값만 재확인하는 assertion은 피하세요. 상세 계약은 `tests/README.md`를 확인하세요. 수치형 커버리지 기준은 지정되어 있지 않습니다.

`just check`는 전체 플랫폼을 평가만 하고, `just test`는 KVM 유무와 관계없이 현재 플랫폼의 단위·통합 assertion을 실제 빌드합니다. `just test-build`는 `test`의 별칭입니다. VM 테스트는 Linux와 KVM에서 `just test-containers`로 명시적으로 실행합니다.

## 커밋과 Pull Request

최근 이력처럼 `fix(ci): ...`, `feat(darwin): ...`, `chore: ...` 형식을 사용하세요. 변경 목적이 드러나는 짧은 제목을 작성하고 커밋 범위를 한 가지 작업으로 제한하세요.

PR은 `.github/pull_request_template.md`를 따라 요약, 구체적 변경사항, 실행한 검증 명령과 결과, 검증 플랫폼을 기록하세요. 관련 문서를 갱신하고 새로운 의존성은 사전에 논의하세요.

## 비밀정보와 설정

개인 키와 복호화된 데이터는 저장소 및 Nix store 밖에 보관하세요. `DOTFILES_AGE_KEY_REF` 환경 변수에는 키 자체가 아닌 1Password 참조를 전달합니다. 호스트 사용자는 `modules/flake/hosts.nix`에서 선언하며, `HM_USER`는 독립 Home Manager 프로필만 선택합니다.
