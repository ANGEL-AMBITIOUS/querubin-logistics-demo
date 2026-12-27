# Querubín Logistics — demostración aislada

Este árbol contiene el portal, las reglas de saldos, la importación y el esquema de prueba, sin credenciales de producción. Solo admite respuestas sintéticas locales. No es un origen de despliegue, respaldo de datos ni paquete de migración para una base real. Los identificadores de revisión son de prueba.

## Comprobar antes de cada push

Usa Python 3.13, Rust estable, Node 26, Docker local, Chrome, ShellCheck y actionlint. Desde la raíz, en un entorno limpio:

```bash
set -euo pipefail
docker context show
[[ $(docker context inspect --format '{{(index .Endpoints "docker").Host}}') == unix://* ]]
docker version --format '{{.Server.Version}}'
actionlint
python3 -B qa/boundary.py
python3 -B -m unittest discover -s qa
python3 -m venv .venv
.venv/bin/python -m pip install --require-hashes --only-binary=:all: -r requirements.txt
.venv/bin/python -B -m unittest discover -s etl -t .
(cd control-saldos && cargo fmt --check && cargo test --locked && cargo clippy --locked --all-targets -- -D warnings)
shellcheck qa-sql/verificar.sh web/tests/comprobar.sh
bash qa-sql/verificar.sh
(cd web && npm ci --ignore-scripts --no-audit && npm audit --omit=dev --audit-level=high && npm test && npm run typecheck && npm run lint && bash tests/comprobar.sh)
git status --short
```

Docker levanta PostgreSQL 17 de forma temporal, sin red ni puertos; prueba esquema, permisos, reversión y reaplicación. Las pruebas del navegador usan datos ficticios en loopback. No subas artefactos, libros, credenciales ni registros. Ante un fallo no envíes cambios.
