# ADR 0007: 호스트 파일은 `hosts/`, 재사용 모듈은 `modules/<class>/`에 둔다

- 상태: 채택
- 날짜: 2026-12-09

mitchellh식 `machines/` + `users/shared/` 배치를 버리고, 인기 Nix 설정
레포(dustinlyons, ryan4yin, srid, AlexNabokikh 등)가 수렴한 `hosts/` +
`modules/{home,darwin,nixos}/` 배치로 옮긴다. `users/shared/`에는 사용자
정보가 아니라 darwin 시스템 모듈까지 포함한 재사용 모듈이 들어 있어 이름과 내용이
어긋났다. 모듈 선택 방식(`mkEnableOption` + 호스트 파일에서 활성화)과 flake-parts
조립은 그대로 유지한다.
