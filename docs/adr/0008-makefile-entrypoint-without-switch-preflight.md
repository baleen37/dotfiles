# ADR 0008: Makefile 하나로 실행하고 switch의 사전 검사를 없앤다

- 상태: 채택
- 날짜: 2026-12-09
- 대체 범위: ADR 0001 전체, ADR 0004·0006의 switch 계약(필터 스냅샷, `--build` 인자,
  identity·복호화 사전 검사, Debian `check`·`--build` 모드)

## 결정

진입점은 `Makefile` 하나다. macOS의 make(GNU Make 3.81)는 `git clone`에 필요한
Command Line Tools에 들어 있어 새 Mac에서도 바로 쓸 수 있다. just와 `switch.sh`는 없앤다.

`make switch`는 플랫폼마다 한두 줄이다. macOS는
`sudo darwin-rebuild switch --flake .#<host>` 뒤에 `nh clean`을 돌린다. Linux는 Home Manager
activation을 실행하고, Debian이면 `hosts/debian/apply.sh switch`를 이어서 실행한다.
`make build`는 같은 출력을 활성화 없이 빌드한다.

다음 사전 검사는 두지 않는다. 실패는 Nix나 활성화가 내는 에러로 드러난다.

- Git 추적 파일과 `hosts.local.nix`로 만들던 `/tmp` 필터 스냅샷. flake는 Git 체크아웃
  그대로이며, 새 파일은 `git add`해야 보인다. 호스트는 `hosts.nix`에만 선언한다.
- switch 전 identity·복호화 검사와 bootstrap 도구 확인
- macOS App Management 권한 사전 검사
- 호스트 등록·사용자 일치 검사, 사용하지 않던 NixOS 분기

`bootstrap.sh`는 Nix·Homebrew·identity 준비를 맡고, 새 Mac에서는 첫 nix-darwin 활성화
(기본 `/etc` 파일 이동과 실패 시 복원)도 한다. 그 뒤의 적용은 `make switch`다.

## 이유

switch 로직이 스크립트 세 개와 약 300줄로 커져 있었다. 대부분은 Nix가 어차피 내는 실패를
더 일찍, 더 친절하게 알리기 위한 코드였다. 그 대가로 진입점이 둘(just·스크립트)로 갈렸고,
필터 스냅샷 때문에 sudo 규칙과 테스트가 임시 경로까지 알아야 했다.

## 결과

- 키가 없거나 권한이 없으면 활성화 도중에 실패할 수 있다. 실패 메시지는 덜 친절하다.
- untracked 파일은 `git add` 전에는 빌드·테스트에 보이지 않는다.
- `make test`의 `tests/integration/make-commands.py`가 sudo 규칙과 맞는 정확한 switch 명령을
  검사하고, `tests/integration/setup-scripts.sh`가 bootstrap과 첫 활성화 복원을 검사한다.
