# Querubín Logistics · demostración aislada

**¿Qué impide que una aprobación repetida descuente dos veces las vacaciones?** Esta demo muestra cómo comprobarlo desde la interfaz hasta PostgreSQL. Usa diez perfiles simulados. No contiene el libro de trabajo, sesiones, clientes ni nómina real. [Verificación de la rama principal](https://github.com/ANGEL-AMBITIOUS/querubin-logistics-demo/actions/workflows/ci.yml).

## Problema y resultado que se busca

Un total puede cuadrar aunque el recibo esté asignado a otra persona. Un segundo clic puede descontar dos veces. Un aviso que confunde una fecha inválida con un festivo no ayuda a corregirla. Aquí una persona puede consultar su recibo simulado y solicitar días; otra revisa cobertura y resuelve. RH ve el conjunto. Un compañero no debe ver un folio ajeno.

## Recorrido de tres minutos

1. **0:00–0:40 · Encontrar el problema.** En Vista general señala el aviso de cobertura y su fecha. Distingue un recibo simulado de una proyección. En Personal filtra el directorio, abre el detalle y regresa sin perder la selección.
2. **0:40–1:30 · Seguir un folio.** Usa el caso de prueba de diez días disponibles. Solicitar dos conserva diez. Aprobar deja ocho. La segunda decisión se rechaza y siguen siendo ocho. Muestra una fecha festiva y otra fuera del intervalo: ambas impiden enviar, pero los mensajes son distintos.
3. **1:30–2:20 · Explicar por qué.** La clave es el folio, no la posición en la hoja. La base valida identidad, área, calendario y estado antes de descontar. El navegador ayuda a corregir la entrada; no concede permisos. Enseña la prueba de acceso denegado y la bitácora.
4. **2:20–3:00 · Mostrar la evidencia.** Abre el trabajo de CI del commit y sus pasos. Explica qué fallaría con un centavo cambiado, una sesión sin vínculo o un segundo cierre. Para un piloto se acuerdan fuentes, roles, calendarios y criterios de aceptación; esta muestra no acredita ahorros ni carga comercial.

## Arquitectura y flujo de datos

```mermaid
flowchart LR
  Source[Filas sintéticas] --> ETL[Python: claves y centavos]
  ETL --> Check[Conciliación por concepto]
  SQL[Casos SQL sintéticos] --> PG[PostgreSQL 17 aislado]
  PG --> Ledger[Folios, decisiones y auditoría]
  Ledger --> Balance[Saldo y cierres]
  Fixtures[Respuestas locales de prueba] --> UI[Next.js + React]
  UI --> Browser[Pruebas de navegador]
  Rust[Rust: cálculo independiente] --> Check
```

Son bancos de prueba separados. El [importador](../etl/maestro.py) compara por persona, periodo y concepto; los errores no se compensan entre sí. El [retorno](../etl/retorno.py) comprueba el folio y el saldo previo. En operación el corte inicial viene de Excel, PostgreSQL es la autoridad de las decisiones y el operador valida la vuelta al libro. Este repositorio no abre ese libro ni se conecta a esa base.

## Modelo relacional principal

```mermaid
erDiagram
  AREAS_COBERTURA ||--o{ TBL_EMPLEADOS : agrupa
  TBL_EMPLEADOS ||--o{ TBL_NOMINA_QUINCENAL : recibe
  TBL_EMPLEADOS ||--o{ TBL_SOLICITUDES_VAC : solicita
  TBL_SOLICITUDES_VAC ||--o{ TBL_AUDITORIA : registra
  META_CARGA ||--o{ CONTROLES_EXCEL : identifica
```

El padrón usa `emp_id`; los recibos, `(emp_id, periodo_id)`. Las solicitudes y los recibos validan el par `(emp_id, area)`. Cada evento de auditoría apunta a `sol_id`. Cada control de Excel referencia el lote por su huella. El catálogo de prueba contiene 26 tablas con RLS forzada, 17 claves foráneas y 10 vistas con permisos del invocador. No hay escritura directa de las tablas para `anon` ni `authenticated`.

## Decisiones, seguridad y límites

| Decisión | Prueba que la puede refutar |
|---|---|
| Dinero decimal y claves únicas, no totales flotantes | [Pruebas del importador](../etl/test_maestro.py) y [retorno](../etl/test_retorno.py): alterar o duplicar una clave debe fallar. |
| El saldo resta aprobaciones y cierres vigentes una vez | [Cálculo independiente](../control-saldos/src/main.rs) y [casos SQL](../qa-sql/calendario.sql): titular y operador deben coincidir; la autoaprobación se rechaza. |
| Permisos por fila y revisión al resolver, no botones ocultos | [Ensayo de PostgreSQL](../qa-sql/verificar.sh): aplica las migraciones, comprueba permisos, revierte y reaplica. |
| Un aviso sirve para corregir la entrada | [Formulario](../web/components/acciones.tsx) y [pruebas de navegador](../web/tests/portal-ci.mjs): el festivo y el rango inválido se distinguen incluso sin antigüedad; las fechas válidas no eliminan el requisito. |
| Datos locales y fallos visibles | [Origen permitido](../web/lib/origin.ts), [contraprueba](../web/tests/sandbox.test.mjs) y [lista de archivos](../qa/boundary.py). La demo no admite un servidor de datos externo. |

Si una respuesta se pierde, primero se consulta el folio. No se reenvía una operación incierta. Ante una desconexión la pantalla avisa y permite recuperar la lectura. Una compensación de ensayo conserva la auditoría; no es una cancelación de vacaciones reales.

El navegador usa respuestas locales controladas. La suite SQL sí ejecuta PostgreSQL, sin red. Ninguna de las dos sustituye una sesión Google real, una prueba de carga, una implantación con datos personales o una validación fiscal. No hay pagos, sincronización automática ni credenciales para acceder al sistema privado.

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
