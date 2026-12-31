# Querubín Logistics · demostración aislada de Vacaciones y Nómina

**Datos simulados.** Portal de Vacaciones y Nómina: cada persona consulta su recibo y solicita vacaciones; RH comprueba saldo y cobertura antes de decidir. Los importes son simulados y la segunda quincena es una proyección.

## Cómo explicarlo en tres minutos

- **0:00–0:40 · El problema.** Una hoja de cálculo puede cuadrar en total y asignar días o importes a la persona equivocada. En Nómina, distingue el recibo simulado de la proyección. Muestra un aviso y la fecha a la que corresponde.
- **0:40–1:30 · La decisión.** Entra como empleado, elige dos días hábiles y sigue el folio. En un caso con diez días, solicitar deja diez. RH, con otra identidad, revisa la cobertura y aprueba: quedan ocho. Repite la consulta y comprueba que siguen siendo ocho. Un compañero sin permiso no debe ver el folio.
- **1:30–2:20 · La ingeniería.** Excel aporta el corte inicial. El importador concilia por clave, quincena y concepto en centavos. PostgreSQL, no el navegador, autoriza y registra cada transición. El portal Next.js lee con los permisos de la sesión. El retorno al libro se valida por folio antes de sustituirlo: no hay dos sistemas escribiendo decisiones en paralelo.
- **2:20–3:00 · La prueba y el límite.** Enseña el historial de un folio, un acceso rechazado y el SHA servido frente al de GitHub. Son diez perfiles simulados: no se emiten recibos fiscales ni se ordenan pagos. Para un cliente se deben acordar fuentes, reglas, permisos, infraestructura y criterios de aceptación antes de usar datos reales. No se atribuyen ahorros ni resultados comerciales a esta demostración.

## Una decisión comprobable: ¿se puede aprobar esta ausencia?

**Una solicitud no es un descuento.** Con diez días disponibles, pedir dos deja diez. Cuando RH aprueba con otra identidad, quedan ocho. Si se pierde la respuesta, primero se consulta el folio: ni el navegador ni una notificación sustituyen al saldo confirmado. En un conflicto por cobertura la segunda solicitud queda pendiente, no rechazada.

| Pregunta de revisión | Evidencia que hay que abrir | Qué no demuestra |
|---|---|---|
| ¿Qué cambió para el empleado? | [Formulario](../web/components/acciones.tsx), [motivos y límites](../web/components/vacaciones.ts), [casos de teclado y reintento](../web/tests/portal-ci.mjs) | La interfaz de CI usa transporte simulado. |
| ¿Qué impide descontar dos veces? | [RLS por identidad](../qa-sql/rls.sql), [API con sesiones firmadas](../qa-sql/identity/verify.py), [saldo independiente](../control-saldos/src/main.rs) | Una secuencia controlada no es una prueba de carga. |
| ¿Qué identifica esta entrega? | [Revisión previa al cambio](workflows/ci.yml) | Un build local no es una ejecución de Actions ni acredita el despliegue de la rama. |

### Límites operativos y de confianza

```mermaid
flowchart LR
  subgraph Source[Referencia de RH]
    X[Excel aprobado] -->|huella y validación por tabla| PY[Python ETL]
    PY -->|carga administrativa| S[Staging privado]
  end
  subgraph Cloud[Supabase]
    S -->|conciliar antes de aceptar| DB[(PostgreSQL)]
    A[Auth: sesión vigente] -->|identidad y rol| R[RPC y políticas por fila]
    R -->|escritura transaccional| DB
    DB -->|vistas por identidad| R
    DB -->|aviso privado sin filas| RT[Realtime]
  end
  subgraph Interface[Portal en Vercel]
    UI[React y Next.js]
  end
  UI -->|iniciar sesión| A
  UI <-->|calendario, solicitud, decisión y saldo| R
  RT -.->|volver a consultar| UI
  DB -.->|conciliación aparte| RS[Rust: saldo]
  DB -->|lectura consistente: folios, decisiones y saldos| OP[Operador local de RH]
  OP -->|clave y folio| COPY[Copia privada en Excel]
  COPY -->|recálculo y comparación por persona| V{¿Cuadra y sigue vigente?}
  V -->|sí, con cambios y --apply| X
  V -->|no| STOP[Conservar el maestro]
  GH[GitHub: código y pruebas] -->|commit verificado| UI
```

El Excel importado es el origen certificado; desde la carga, PostgreSQL gobierna las solicitudes y sus decisiones. El retorno al mismo libro es manual y no reimporta el lote. GitHub no transporta registros de trabajadores. La revisión del libro y el commit son huellas distintas; el corte debe sobrevivir a una nueva publicación de código.

### Secuencia del folio y recuperación

```mermaid
sequenceDiagram
  actor E as Empleado
  participant P as Portal
  participant D as PostgreSQL
  actor H as RH
  E->>P: Abrir solicitud
  P->>D: calendario_vacaciones con sesión
  D-->>P: Desde, hasta y festivos
  E->>P: Elegir periodo y confirmar
  P->>D: solicitar_vacaciones(inicio, fin)
  alt Sin días hábiles o fuera de ventana
    D-->>P: 23514 y motivo estable, sin folio nuevo
  else Periodo viable
    D-->>P: Folio pendiente, saldo 10
    H->>D: Aprobar o rechazar con motivo (folio ajeno)
    D->>D: Calendario → área → fila → sesión, días, saldo y cobertura
    alt Viable
      D-->>H: Decisión y bitácora confirmadas
    else No viable o ya resuelto
      D-->>H: 23514 con el motivo; solo queda rechazar con motivo
    end
    P->>D: Releer con la identidad del empleado
    D-->>P: Saldo confirmado con la sesión del titular
    P-->>E: Un solo descuento de 2 si la aprobación se confirmó
    H->>D: Solicitar instantánea de lectura (operador local)
    D-->>H: Origen, controles, eventos, saldos y folios
    H->>H: Actualizar copia y recalcular en Microsoft Excel
    H->>D: Releer y comparar antes de reemplazar
    Note over H,D: Si cambió el libro o el corte, se cancela el reemplazo
  end
```

[Migración base con el calendario y la decisión](../supabase/migrations/20261231030001_vacaciones_nomina.sql) · [contrato de vacaciones](../qa-sql/contrato_vacaciones.sql). Los códigos `QL_VAC_NO_WORKDAYS` y `QL_VAC_RANGE` viajan en `details`; el cliente conserva las fechas y el servidor vuelve a validar. Si un nuevo festivo cambia un periodo de dos días hábiles a uno, `QL_VAC_DAYS_CHANGED` impide aprobarlo bajo bloqueos de calendario, área y fila. El folio conserva los días solicitados, queda pendiente y no genera descuento. RH puede rechazarlo con motivo; la persona vuelve a solicitar el periodo correcto. No reintentar una escritura incierta automáticamente.

### Datos mínimos de esta decisión

```mermaid
erDiagram
  areas_cobertura ||--o{ tbl_empleados : area
  tbl_empleados ||--o{ tbl_solicitudes_vac : "emp_id y area"
  tbl_solicitudes_vac ||--o{ tbl_auditoria : sol_id
  auth_users |o--o{ tbl_auditoria : actor
  meta_carga ||--o{ controles_excel : libro_sha256
  areas_cobertura { text area PK }
  tbl_empleados {
    text emp_id PK
    text area FK
  }
  tbl_solicitudes_vac {
    text sol_id PK
    text emp_id FK
    text area FK
    text estado
  }
  tbl_auditoria {
    uuid id PK
    text sol_id FK
    uuid actor FK
  }
  auth_users { uuid id PK }
  meta_carga { text lote PK }
  controles_excel {
    smallint orden PK
    text libro_sha256 FK
  }
```

Este es un subgrafo, no el inventario total. `auth_users` representa `auth.users`. La FK de la solicitud es **compuesta**, no dos relaciones independientes. [Aserciones sobre el catálogo](../qa-sql/contrato_vacaciones.sql) y [diccionario completo](../supabase/sql/diccionario.sql). Los índices por persona, área, actor, folio y revisión sostienen la consulta y la conciliación.

| Identidad | Operación permitida | Rechazo exigido |
|---|---|---|
| Sin sesión o sesión revocada | Ningún dato de personal | No hay lectura de saldos ni llamada efectiva de escritura. |
| Empleado (incluido el cargo histórico de supervisor) | Consultar lo propio y solicitar dentro del calendario | Sin folios ajenos, lectura por área, autoaprobación ni escritura directa. |
| RH | Revisar a todo el personal y resolver folios ajenos | Sin atajo directo sobre la tabla ni autoaprobación. |
| Carga controlada | Reproducir un lote idéntico sin borrar decisiones | No aceptar contenido cambiado bajo la misma huella. |

### Qué demuestra QA

- `bash qa-sql/verificar.sh`: PostgreSQL 17 efímero sin red. Aplica la [migración base](../supabase/migrations/20261231030001_vacaciones_nomina.sql), exige el [inventario exacto](../qa-sql/estado.sql) (21 tablas con PK, política y FORCE RLS; 9 vistas con invocador; funciones, disparadores y políticas enumerados), la revierte y la reaplica con esquema idéntico. Con [datos sintéticos](../qa-sql/datos.sql) comprueba la compuerta de nómina al centavo, procedencia, supervisión y conciliación, [RLS por identidad](../qa-sql/rls.sql), el [conector del libro](../qa-sql/carga.sql) y que la consulta 11 detecta un centavo alterado, una fila repetida y una hoja ausente.
- `python3 -B qa-sql/identity/verify.py --pull`: en un Docker local aislado descarga, solo si faltan, las imágenes fijadas; el ensayo no expone puertos. GoTrue emite sesiones de cuatro cuentas ficticias y PostgREST aplica las RPC y RLS. Cubre dos empleados, el cargo histórico de supervisor y RH, rechazo sin sesión, escrituras por tabla denegadas, error por fecha o festivo, endpoints inexistentes y revocación. No usa el proveedor externo de Google ni certifica WebSocket.
- `QL_REAL_API=1 bash web/tests/comprobar.sh` desde la raíz con Chromium desechable e imágenes locales. Ejecuta la suite de interfaz y después el formulario con transporte HTTP real hacia Auth y PostgREST por la red desechable de Docker. Un empleado solicita, otro no ve el folio, RH decide y el titular vuelve a entrar. Un cambio de festivos debe inhabilitar Aprobar, permitir Rechazar solo con motivo y conservar los días originales y la auditoría.
- Para una prueba humana, elegir un folio sintético y dos usuarios de igual rol. Verificar autorización y denegación, reconexión, relectura tras perder confirmación y auditoría del mismo folio. Registrar SHA, entorno, estado y resultado agregado; no publicar identificadores ni sesiones.

## Cómo recorrer el portal

El portal abre en **Vacaciones**. Cada empleado consulta su saldo y estado, y registra su propia solicitud. RH filtra por persona y toma las decisiones; ninguna persona aprueba su propia solicitud. **Nómina** muestra los recibos de los periodos disponibles: RH puede consultar a todo el personal y el resto de las cuentas solo sus propios recibos. El cargo histórico de supervisor no amplía el acceso.

La conciliación se comprueba en Supabase y el libro maestro se recalcula en Excel. Las consultas de control son para el operador y no se agregan al menú del portal. Los datos son de demostración y no constituyen comprobantes fiscales ni instrucciones de pago.

## Ejecutar y verificar

| Carpeta | Responsabilidad | Frontera |
|---|---|---|
| `etl/` | Proyección del libro, conciliación y retorno de vacaciones | `sol_id` y `emp_id`; nunca publica datos |
| `control-saldos/` | Oráculo Rust de días | TSV local; no lee credenciales |
| `supabase/{migrations,rollback,sql}/` | Contratos, cambios reversibles y consultas revisadas | FK, RLS, ACL, sesión y registro de decisiones |
| `qa-sql/` | PostgreSQL efímero, GoTrue, PostgREST y concurrencia | Identidades sintéticas y red interna |
| `web/` | Portal de Vacaciones y Nómina, React y Next.js | Usuario conectado, no rol privilegiado |

**Un comando desde la raíz:** `./verificar.sh`. Requiere Node 26, npm, Python 3.13 con `uv`, Rust con rustfmt y clippy, Docker local, `actionlint`, `shellcheck`, `ruff`, `gitleaks` y Chrome para el Chromium desechable de Playwright. Deben estar libres los puertos locales 3279 y 58671. Usa el lockfile web y las imágenes fijadas por digest. No conecta al proyecto remoto ni abre el libro de RH. El estado de commit **local** se publica únicamente tras correr la suite sobre el SHA limpio. No es GitHub Actions.

### Controles de la demostración de Vacaciones y Nómina


- El mapa de las diez hojas y los controles 01–11 están en [controles.sql](../supabase/sql/controles.sql); 12–15 reutilizan inventario, diccionario, ensayo de cierres y supervisión. El resultado no certifica que los textos privados de Studio o la instalación de otro cliente estén actualizados.
- La consulta 11 compara los registros de entrada con el padrón, las quincenas y las solicitudes del corte por valor tipado y con multiplicidad. Un nuevo movimiento legítimo puede requerir conciliar el retorno, no borrar la diferencia. La devolución de Excel se acredita por separado. Sin documentos de cierre no hay constancia de pago.
- `bash qa-sql/verificar.sh` inyecta en PostgreSQL desechable un centavo de diferencia, una fila duplicada y una hoja ausente. Las tres deben detectarse y la transacción se revierte.
