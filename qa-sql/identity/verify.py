"""Ephemeral QA only. Nothing in this script uses a cloud URL or source credentials."""

import os
import re
import secrets
import subprocess as sp
import sys
import time
import uuid
from pathlib import Path

PREFIX = "qltest-" + uuid.uuid4().hex[:10]
ids = []
pg = "postgres:17@sha256:1b1eb5b6a5814539681da4115da7c68dba070af277f94e0a771b05d3b2ff4b3a"
auth = "public.ecr.aws/supabase/gotrue@sha256:1736a63078f5922b198c4cbe50f80ab9a2d3b54fe8b7b6cfb2e9dc5dbbc12c6b"
rest = "public.ecr.aws/supabase/postgrest@sha256:1347d7552b88f17832912c06afbf7c43209af6eeeb60834b04aae12c9bd9d5cc"
py = "python@sha256:2dafa4c95926379dcc636436837cce19e084c7c42cf65f141e011529febca06e"


def run(*a, stdin=None, env=None, check=True, limit=60):
    p = sp.run(
        ["docker", *a],
        input=stdin,
        env=env,
        capture_output=True,
        timeout=limit,
        text=True,
        check=False,
    )
    if p.returncode and check:
        hint = [
            t[:120]
            for t in p.stderr.splitlines()
            if re.search(
                "ERROR:|FATAL:|No such|not found|not available|denied|does not exist", t
            )
            and not re.search(
                "secret|password|bearer|http|@|key|token|cookie", t, re.IGNORECASE
            )
        ]
        raise RuntimeError((a[0], p.returncode, hint[:2]))
    return p.stdout.strip() if not p.returncode else ""


def launch(label, image, values, opts=(), args=()):
    id = run(
        "run",
        "-d",
        "--pull=never",
        "--name",
        PREFIX + "-" + label,
        "--network",
        PREFIX,
        "--network-alias",
        label,
        *opts,
        *(part for k in values for part in ("-e", k)),
        image,
        *args,
        env=dict(os.environ, **values),
    )
    ids.append(id)
    return id


def query(sql, user="postgres"):
    return run(
        "exec",
        "-i",
        ids[0],
        "psql",
        "-XqAt",
        "-U",
        user,
        "-d",
        "postgres",
        "-v",
        "VERBOSITY=terse",
        "-v",
        "ON_ERROR_STOP=1",
        "-f",
        "-",
        stdin=sql,
    )


def wait(predicate, cid):
    until = time.monotonic() + 35
    while time.monotonic() < until:
        if run("inspect", "--format", "{{.State.Running}}", cid) != "true":
            logs = run("logs", cid, check=False)
            print(
                "startup categories",
                [
                    s
                    for s in [
                        "migration",
                        "encryption",
                        "required",
                        "failed",
                        "must be",
                        "permission denied",
                        "does not exist",
                        "connection refused",
                        "JWT",
                        "GOTRUE",
                        "schema",
                        "database",
                    ]
                    if s in logs
                ],
            )
            raise RuntimeError("service exited")
        if predicate():
            return
        time.sleep(0.4)
    raise RuntimeError("readiness deadline")


def check_local():
    if not run(
        "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"
    ).startswith("unix://"):
        raise RuntimeError("local only")
    print("docker", run("version", "--format", "{{.Server.Version}}"), flush=True)
    for image in [pg, auth, rest, py]:
        if "--pull" in sys.argv and not run(
            "image", "inspect", image, "--format", "{{.Id}}", check=False
        ):
            run("pull", image, limit=240)
        run("image", "inspect", image, "--format", "{{.Id}}")


def main():
    check_local()
    run("network", "create", "--internal", PREFIX)
    try:
        if run("network", "inspect", PREFIX, "--format", "{{.Internal}}") != "true":
            raise RuntimeError("external network not allowed")
        db = launch(
            "db",
            pg,
            {"POSTGRES_HOST_AUTH_METHOD": "trust"},
            ("--tmpfs", "/var/lib/postgresql/data"),
        )
        wait(
            lambda: (
                run(
                    "exec",
                    db,
                    "sh",
                    "-c",
                    'test "$(cat /proc/1/comm)" = postgres && pg_isready -q -U postgres && echo ready',
                    check=False,
                )
                == "ready"
            ),
            db,
        )
        setup = Path("qa-sql/preparar.sql").read_text()
        query(setup[: setup.index("create table auth.users")])
        query(
            "CREATE ROLE auth_admin LOGIN NOSUPERUSER; ALTER SCHEMA auth OWNER TO auth_admin; ALTER ROLE auth_admin SET search_path=auth,public; CREATE ROLE api_user LOGIN NOINHERIT; GRANT anon,authenticated TO api_user;"
        )
        ephemeral = secrets.token_hex(36)
        auth_id = launch(
            "auth",
            auth,
            {
                "GOTRUE_API_HOST": "0.0.0.0",
                "GOTRUE_API_PORT": "9999",
                "API_EXTERNAL_URL": "http://auth:9999",
                "GOTRUE_SITE_URL": "http://localhost:3000",
                "GOTRUE_DB_DRIVER": "postgres",
                "GOTRUE_DB_DATABASE_URL": "postgres://auth_admin@db:5432/postgres?sslmode=disable",
                "GOTRUE_DB_NAMESPACE": "auth",
                "GOTRUE_JWT_SECRET": ephemeral,
                "GOTRUE_JWT_AUD": "authenticated",
                "GOTRUE_JWT_DEFAULT_GROUP_NAME": "authenticated",
                "GOTRUE_EXTERNAL_EMAIL_ENABLED": "true",
                "GOTRUE_MAILER_AUTOCONFIRM": "true",
                "GOTRUE_DISABLE_SIGNUP": "false",
                "GOTRUE_EXTERNAL_ANONYMOUS_USERS_ENABLED": "true",
                "GOTRUE_RATE_LIMIT_EMAIL_SENT": "100",
                "GOTRUE_RATE_LIMIT_SIGN_UP_SIGN_INS": "100",
            },
        )
        wait(
            lambda: (
                query("select (to_regclass('auth.sessions') is not null)::int;") == "1"
            ),
            auth_id,
        )
        print(
            "Auth schema present",
            query(
                "select count(*) from pg_class where relnamespace='auth'::regnamespace and relkind='r';"
            ),
        )
        exercise(query, run, launch, setup, ephemeral, rest, py, PREFIX)
    finally:
        for id in reversed(ids):
            run("rm", "-fv", id, check=False)
        run("network", "rm", PREFIX)
        if run("ps", "-aq", "--filter", "name=" + PREFIX):
            raise RuntimeError("test container not cleaned")
        print("isolated network removed")


def exercise(query, run, launch, setup, ephemeral, rest, py, prefix):
    # Use real auth tables. Only storage and multicast delivery are stubbed for this isolated API test.
    query(
        "GRANT REFERENCES(id) ON auth.users TO migrador; GRANT TRIGGER ON auth.users, auth.identities TO migrador; GRANT SELECT ON auth.sessions, auth.identities TO migrador; GRANT USAGE ON SCHEMA auth TO migrador,anon,authenticated,service_role;"
    )
    query(setup[setup.index("set role migrador;") :])
    print("real auth tables ready", flush=True)
    query(
        "".join(
            "BEGIN;SET LOCAL ROLE migrador;SET LOCAL client_min_messages=warning;\n"
            + p.read_text()
            + "\nCOMMIT;\n"
            for p in sorted(Path("supabase/migrations").glob("*.sql"))
        )
    )
    query(Path(__file__).with_name("fixture.sql").read_text())
    print("fixture ready", flush=True)
    # The standalone GoTrue image enables RLS on sessions without the managed Auth privileges.
    # Scope the synthetic migration owner to the signed caller's own current session, never all users.
    query("""CREATE POLICY qa_current_session ON auth.sessions FOR SELECT TO migrador
      USING(user_id=(SELECT auth.uid()) AND id=((SELECT auth.jwt())->>'session_id')::uuid);
      INSERT INTO public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
      VALUES ('E04','Prueba 4','XXXX000000004','Grupo 02','empleado','2025-12-18',400,1,12,365,1.05,420);""")
    launch(
        "api",
        rest,
        {
            "PGRST_DB_URI": "postgres://api_user@db:5432/postgres?sslmode=disable",
            "PGRST_DB_SCHEMAS": "public",
            "PGRST_DB_ANON_ROLE": "anon",
            "PGRST_JWT_SECRET": ephemeral,
            "PGRST_SERVER_PORT": "3000",
            "PGRST_DB_EXTRA_SEARCH_PATH": "public,extensions",
            "PGRST_DB_POOL": "5",
            "PGRST_LOG_LEVEL": "error",
        },
    )
    guard = secrets.token_urlsafe(22)

    def client(stage):
        result = run(
            "run",
            "--pull=never",
            "--network",
            prefix,
            "-i",
            "--rm",
            "--read-only",
            "--cap-drop=ALL",
            "-e",
            "SIMULATED_ONLY",
            py,
            "python",
            "-IB",
            "-",
            stage,
            env=dict(os.environ, SIMULATED_ONLY=guard),
            stdin=Path(__file__).with_name("client.py").read_text(),
        )
        if stage == "flow":
            contracts = [
                line[7:] for line in result.splitlines() if line.startswith("PORTAL ")
            ]
            if len(contracts) != 1:
                raise RuntimeError("Expected a single API-to-portal contract")
            sp.run(
                ["node", "qa-sql/identity/portal.mjs"],
                input=contracts[0],
                text=True,
                check=True,
                timeout=12,
            )
        print(
            "\n".join(
                line for line in result.splitlines() if not line.startswith("PORTAL ")
            )[:390],
            flush=True,
        )
        if not result.endswith(" OK"):
            raise RuntimeError("client failed: " + stage)

    # Credentials exist only inside the isolated test. No application data or service keys.
    client("prepare")
    query("""update auth.users u set raw_app_meta_data=u.raw_app_meta_data||jsonb_build_object('role',e.rol) from public.tbl_empleados e where u.email=lower(e.emp_id)||'@example.test';
    insert into privado.identidades(usuario_id,emp_id) select u.id,e.emp_id from auth.users u join public.tbl_empleados e on u.email=lower(e.emp_id)||'@example.test';""")
    if query("select count(*) from privado.identidades;") != "4":
        raise ValueError("unbound fixture users")
    query("insert into public.tbl_nomina_quincenal select * from privado.calcular_nomina();")
    if query("select count(*) from public.tbl_nomina_quincenal;") != "8":
        raise RuntimeError("Expected two synthetic periods per profile")
    query("""insert into privado.rh_creditos(folio,clave,instituto,desde,hasta,tipo,factor,aviso,esperado,retenido,diferencia,control)
      values ('QA-I-1','E01','Infonavit','2026-12-01','2026-12-15','Cuota',21.31,'QA-Aviso-1',21.31,21.31,0,'Cuadra'),
             ('QA-I-2','E02','Infonavit','2026-12-01','2026-12-15','Cuota',35.17,'QA-Aviso-2',35.17,35.17,0,'Cuadra');""")
    if "--browser" in sys.argv:
        import json

        from loopback import gateway

        relay = launch(
            "relay",
            py,
            {},
            ("--read-only", "--cap-drop=ALL"),
            ("python", "-IB", "-c", "import time; time.sleep(240)"),
        )

        def browser(*args):
            import select

            with gateway(relay):
                # An inherited pipe to the attached browser. No new process or session replay.
                with os.fdopen(3, 'w', closefd=False) as pipe:
                    print(json.dumps({'stale': bool(args), 'password': 'Qa7!' + guard}), file=pipe, flush=True)
                if not select.select([sys.stdin], [], [], 100)[0]:
                    raise TimeoutError('Browser response timed out')
                line = sys.stdin.readline()
                if not line:
                    raise RuntimeError('Browser closed before completing the scenario')
                return json.loads(line)

        result = browser()
        row = query("""select s.sol_id,s.dias,s.estado,count(a.id)
               from public.tbl_solicitudes_vac s join public.tbl_auditoria a using(sol_id)
               where s.emp_id='E01' group by s.sol_id,s.dias,s.estado;""")
        if (
            row != f"{result['folio']}|2|Aprobada|2"
            or query("select count(*) from public.tbl_solicitudes_vac;") != "1"
        ):
            raise RuntimeError("Browser and persisted decisions differ")
        print(
            "Browser: four logins, three identities, one matching folio; 2 days approved, two audit rows"
        )
        client("stale")
        pending = query(
            "select sol_id from public.tbl_solicitudes_vac where estado='Pendiente' and dias=2;"
        )
        query("insert into public.dias_festivos values ('2027-01-12','QA');")
        rejected = browser("--stale")
        rows = query("""select s.sol_id,s.dias,s.estado,count(a.id)
             from public.tbl_solicitudes_vac s join public.tbl_auditoria a using(sol_id)
             where s.estado='Rechazada' group by s.sol_id,s.dias,s.estado;""")
        if (
            not pending
            or rejected["folio"] != pending
            or rows != f"{pending}|2|Rechazada|2"
        ):
            raise RuntimeError("Stale browser decision did not reconcile")
        print(
            "Browser: changed calendar blocked approval; reasoned rejection matched second folio and audit"
        )
        return
    client("flow")
    if (
        query(
            "select count(*),count(*) filter(where estado='Aprobada'),count(*) filter(where estado='Rechazada') from public.tbl_solicitudes_vac;"
        )
        != "2|1|1"
    ):
        raise RuntimeError("durable states do not reconcile")
    print("two requests: one approval, one rejection")


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--pull"], ["--browser"]):
        raise SystemExit("Optional argument: --pull (images), --browser (local test portal)")
    main()
