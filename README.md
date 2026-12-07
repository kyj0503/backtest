# Backtest (라고할때살걸 백엔드)

주식과 암호화폐의 매매 전략 및 포트폴리오를 검증하는 Go API입니다. 프론트엔드는 별도 저장소에서 관리합니다. [백테스트 콘솔](https://github.com/kyj0503/backtest-console)

## 백테스트 엔진의 참고 원본

기존 Python 백엔드는 기술 전략의 백테스트에 `backtesting.py` 0.6.6을 사용했습니다. 현재 Go 엔진은 이 원본의 전략 실행과 주문 체결 동작을 참고해 직접 구현했습니다. 새 전략이나 주문 기능을 추가할 때 원본의 `Strategy`, `Backtest`와 체결 예제를 참고할 수 있습니다. [backtesting.py 원본 저장소](https://github.com/kernc/backtesting.py) / [공식 API 문서](https://kernc.github.io/backtesting.py/doc/backtesting/backtesting.html)

이 서비스의 Go 코드는 매수 및 매도 수수료를 각각 기록하고 종료일의 미청산 포지션을 마지막 종가로 평가합니다. 적립식 투자, 다중 자산 리밸런싱, 환율 환산의 계산 규칙도 저장소에서 관리합니다. [전략과 체결 구현](backtest_be_go/internal/strategy) / [포트폴리오 엔진](backtest_be_go/internal/engine) / [계산 규칙과 원본 대비 차이](docs/go-migration.md)

## 구성

- `backtest_be_go/`에 HTTP 서버, 운영 도구 `backtestctl`, goose 마이그레이션과 테스트 기준 데이터가 있습니다.
- `database/`에 초기 MySQL 스키마와 운영 DB 전환 절차가 있습니다.
- `compose.dev.yaml`은 Go 개발 서버와 MySQL을, `compose.dev-prod.yaml`은 같은 개발 DB에 연결하는 Go 런타임 이미지를 실행합니다.
- `compose.e2e.yaml`은 고정 시세와 임시 MySQL로 콘솔 브라우저 테스트를 실행합니다.
- `compose.bench.yaml`과 `compose.loadtest.yaml`은 Go API 성능 측정에 사용합니다.
- `compose.devdb.yaml`, `scripts/load-devdb.sh`: 운영 DB 덤프의 로컬 검증용 복사본(덤프 파일은 커밋하지 않는다).
- `compose.yaml`, `scripts/deploy.*`, `.github/workflows/cicd.yml`: OCI 배포(Go).
- `TODO.md`: 미완료 작업, `HISTORY.md`: 구현·검증 이력.

## 로컬 개발

```bash
cp .env.example .env
docker compose -f compose.dev.yaml up -d --build
```

Go API는 `127.0.0.1:8000`, 개발 MySQL은 `127.0.0.1:3306`에서 접근합니다. Go 소스를 바꾼 뒤에는 `docker compose -f compose.dev.yaml restart backtest-be-go`로 다시 컴파일합니다.

콘솔 저장소의 `compose.dev.yaml`을 실행하면 브라우저에서 `localhost:5173`으로 접속할 수 있습니다. 콘솔 프록시는 Docker 네트워크 별칭 `backtest-be-fast`로 Go 서비스에 연결합니다.

## 검증

```bash
docker build --target test ./backtest_be_go          # gofmt, go vet, staticcheck, go test -race
bash scripts/test-go-integration.sh                  # Go 임시 MySQL 통합 테스트
sh scripts/audit-deps.sh go                         # govulncheck
sh scripts/check-schema-parity.sh                    # schema.sql = goose head (COMMENT까지)
docker compose -f compose.e2e.yaml up --build --abort-on-container-exit --exit-code-from e2e
bash scripts/benchmark/run.sh                        # Go API 성능 측정(입력은 로컬 .comparison)
bash scripts/loadtest/run.sh                        # k6 부하 테스트(입력은 로컬 .comparison)
```

모두 임시 컨테이너만 쓰고 운영 DB를 바꾸지 않습니다. 계산 정확성의 기준은 불변식 테스트(현금 보존,
체결 인과성, 수수료·손익 항등식)와 손으로 계산한 원장 사례입니다. Python 출력은 회귀 기록일 뿐입니다
(`backtest_be_go/testdata/README.md`).

## GitHub Actions 배포

- PR(main/develop): Docker 테스트, MySQL 통합 테스트, 의존성 감사, 스키마 정합성, Go 런타임 빌드 및 후보 이미지 검사를 실행합니다.
- main의 배포 대상 변경을 사람이 push하거나 main에서 수동 실행하면 Go 이미지를 게시합니다. 게시된 digest의 보안 검사까지 통과하면 production에 배포합니다.
- develop에서는 CI만 실행합니다. 두 브랜치 모두 워크플로의 paths-ignore에 지정된 파일만 변경한 push는 건너뜁니다. 개발 앱과 DB는 로컬 Compose에서 실행합니다.
- 게시 이미지: `ghcr.io/kyj0503/backtest`, 아키텍처: ARM64, distroless(정적 바이너리 두 개).
- 실행 커밋의 revision과 이미지 digest를 확인한 뒤 Tailscale을 통해 OCI에 배포합니다.
- OCI 컨테이너는 `backtest-be` 하나이며 공개 호스트 포트는 없습니다. 서버 경로는 `/opt/backtest/production`입니다.
- 서버 `.env`는 수동 관리하고 배포가 덮어쓰지 않습니다. `.env.production.example`에 필요한 항목을 기록했습니다.
- GitHub의 production Environment에는 `OCI_SSH_KEY` Secret 및 `OCI_HOST`, `OCI_USER`, `OCI_KNOWN_HOSTS`, `TS_CLIENT_ID`, `TS_AUDIENCE` Variables를 등록합니다.
- GHCR 인증은 자동 `GITHUB_TOKEN`, Tailscale 연결은 저장소, 환경, 브랜치, workflow로 제한한 OIDC를 사용합니다.
- Docker liveness `/health`와 DB readiness `/health/ready`를 모두 `/app/server -healthcheck <path>`로 확인합니다. 실패하면 이전 릴리스를 복원하고 실행은 실패로 유지합니다.
- 운영 서버의 Ubuntu Nginx가 로컬 포트 18000로 요청을 전달합니다.
- main 대상 PR은 사용자가 직접 병합합니다. 최초 환경 설정과 실제 배포 성공 전에는 전환 완료로 간주하지 않습니다.

## DB 운영

앱 배포에서 운영 DB 마이그레이션을 자동 실행하지 않습니다. OCI 관리형 MySQL을 쓰며 전용 CA로 체인을
검증하는 TLS로 접속합니다. CA 파일은 `/opt/backtest/production/tls/oracle-mysql-ca.pem`에 두고 컨테이너의
`/app/tls`에 읽기 전용으로 마운트합니다(`DATABASE_SSL_CA` 또는 `DATABASE_URL`의 `ssl_ca`).

스키마 변경은 `database/schema.sql`과 `backtest_be_go/migrations/`의 새 goose 파일을 함께 고치고
`scripts/check-schema-parity.sh`로 확인합니다. Python 시절 DB의 전환(`backtestctl migrate detect / baseline /
up`)은 [database/README.md](database/README.md)를 따릅니다.

개발 DB는 로컬 `compose.dev.yaml`에서만 실행합니다. 초기 SQL은 빈 볼륨에서만 적용됩니다.
기존 DB에 `schema.sql`을 다시 실행하거나 `down -v`로 보관할 데이터를 삭제하지 마세요.

## API와 프론트엔드 계약

`POST /api/v1/backtest`가 주요 API입니다. 최소 백테스트 기간은 30일입니다. 응답 필드와 계산 정의는
Go API의 응답 계약(asset_id, Time_Weighted_Return, calculation_assumptions 등)을 따르므로
콘솔은 그 계약을 반영한 backtest-console의 `develop`을 씁니다.

콘솔은 `include_*`를 끄고 계산 결과를 먼저 받은 뒤 `/api/v1/prices`, `/exchange-rates`, `/benchmarks`,
`/news`를 각각 조회·재시도합니다. 기존 POST 통합 응답은 기본 옵션으로 계속 지원합니다. 조회·취소·실행
한도는 [API 경계](docs/architecture/api-boundaries.md)를 참고하세요. 프론트엔드의 `MIN_BACKTEST_PERIOD_DAYS`와
백엔드 설정을 함께 유지합니다. CORS는 공통 Nginx에서 처리합니다. 서버 비밀값을 프론트엔드 `VITE_*` 변수에
넣지 않습니다.

[Go 전환 문서](docs/go-migration.md) · [미완료 작업](TODO.md) · [변경 이력](HISTORY.md)
