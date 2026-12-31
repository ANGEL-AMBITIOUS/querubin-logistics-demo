#!/usr/bin/env bash
# Local gate, not a GitHub Actions run. Never accesses a cloud database or real workbook.
set -euo pipefail
cd "$(dirname "$0")"
export NEXT_TELEMETRY_DISABLED=1 QL_REAL_API=1
export PYTHONDONTWRITEBYTECODE=1
for bin in node npm uv cargo docker shellcheck actionlint ruff gitleaks; do
  command -v "$bin" >/dev/null || { echo "Missing tool: $bin" >&2; exit 1; }
done
[[ $(docker context inspect --format '{{.Endpoints.docker.Host}}') == unix://* ]] || exit 1
docker version --format 'Local Docker {{.Server.Version}}'
actionlint
shellcheck verificar.sh qa-sql/verificar.sh web/tests/comprobar.sh
git grep --cached -I -h -e . -- '*.ts' '*.tsx' '*.py' '*.mjs' '*.sql' '*.rs' '*.sh' '*.applescript' '*.yml' | gitleaks stdin --redact --no-banner --log-level error
ruff check etl/{retorno,test_retorno,excel_return,test_excel_return}.py qa-sql/identity/*.py
py=(uv run --no-project --python 3.13 --with-requirements requirements.txt python -B)
"${py[@]}" -m unittest discover -s etl -t . -v
(
  cd control-saldos
  cargo fmt --check
  cargo test --locked
  cargo clippy --locked --all-targets -- -D warnings
)
bash qa-sql/verificar.sh
"${py[@]}" qa-sql/identity/verify.py --pull
(
  cd web
  npm ci --ignore-scripts
  npm audit --omit=dev --audit-level=high
  npm test
  npm run typecheck
  npm run lint
  bash tests/comprobar.sh
)
git diff --check
printf 'Local suite passed; HEAD=%s, tracked changes=%s\n' "$(git rev-parse HEAD)" "$(git status --porcelain --untracked-files=no | wc -l | tr -d ' ')"
