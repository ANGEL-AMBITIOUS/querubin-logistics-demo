#!/usr/bin/env python3
"""Run from the repository root (qa-sql/concurrencia.py). No cloud, no published port, no host volume.
Prerequisites: Python 3.11+, local Docker, the postgres image pinned by qa-sql/verificar.sh.
Reads only versioned migrations and qa-sql/concurrencia.sql. Prints aggregate JSON.
Deciders are two HR profiles in different groups; the legacy supervisor title grants no decision.
"""

import json
import os
import re
import select
import subprocess as sp
import time
import uuid
from pathlib import Path


def run(*args, stdin=None, limit=45):
    p = sp.run(
        args, input=stdin, text=True, capture_output=True, check=False, timeout=limit
    )
    if p.returncode:
        raise RuntimeError(f"{args[0]} failed, code {p.returncode}: " + safe(p.stderr))
    return p.stdout.strip()


def safe(raw):
    return " / ".join(
        x[:145]
        for x in raw.splitlines()
        if "ERROR:" in x or "FATAL:" in x or "not found" in x
    )[:350]


def check(v, label):
    if not v:
        raise RuntimeError(label)


def literal(s):
    return "'" + s.replace("'", "''") + "'"


def sql(query, db="postgres"):
    return run(
        "docker",
        "exec",
        "-i",
        cid,
        "psql",
        "-XqAt",
        "-U",
        "postgres",
        "-d",
        db,
        "-v",
        "ON_ERROR_STOP=1",
        "-v",
        "VERBOSITY=terse",
        "-f",
        "-",
        stdin=query,
    )


def create_db(case):
    db = "check_" + case.lower()
    check(re.fullmatch("[a-z0-9_]+", db), "bad case")
    sql(f"CREATE DATABASE {db} TEMPLATE postgres;")
    return db


class Actor:
    def __init__(self, db, who):
        self.who = who
        self.b = b""
        self.p = sp.Popen(
            [
                "docker",
                "exec",
                "-i",
                cid,
                "psql",
                "-XqAt",
                "-U",
                "postgres",
                "-d",
                db,
                "-v",
                "ON_ERROR_STOP=1",
                "-v",
                "VERBOSITY=terse",
            ],
            stdin=sp.PIPE,
            stdout=sp.PIPE,
            stderr=sp.STDOUT,
            bufsize=0,
        )
        actors.append(self)
        self.pid = int(
            self.ask(
                helper
                + "\nSET statement_timeout='20s'; SET idle_in_transaction_session_timeout='35s'; SELECT pg_backend_pid();"
            )[-1]
        )

    def send(self, cmd):
        self.marker = ("END" + uuid.uuid4().hex).encode()
        self.p.stdin.write((cmd + "\n\\echo " + self.marker.decode() + "\n").encode())

    def get(self):
        start = time.monotonic()
        while self.marker + b"\n" not in self.b:
            if time.monotonic() - start > 24:
                raise RuntimeError("timed out waiting for actor")
            if not select.select([self.p.stdout], [], [], 1)[0]:
                continue
            part = os.read(self.p.stdout.fileno(), 16384)
            if not part:
                raise RuntimeError(
                    "actor stopped: " + safe(self.b.decode(errors="replace"))
                )
            self.b += part
        a, self.b = self.b.split(self.marker + b"\n", 1)
        return [s for s in a.decode().splitlines() if s.strip()]

    def ask(self, cmd):
        self.send(cmd)
        return self.get()

    def begin(self):
        self.ask(
            f"BEGIN ISOLATION LEVEL READ COMMITTED; SELECT pg_temp.sesion({literal(self.who)}); SET LOCAL ROLE authenticated;"
        )

    def close(self):
        if self.p.poll() is None:
            try:
                self.p.stdin.close()
                self.p.wait(4)
            except (OSError, sp.TimeoutExpired):
                self.p.terminate()
                self.p.wait(3)


def request(a, rng):
    a.begin()
    r = a.ask(
        "SELECT public.solicitar_vacaciones(" + ",".join(map(literal, rng)) + ");"
    )
    a.ask("COMMIT;")
    check(len(r) == 1, "not one request")
    return r[0]


def decide(f, approve=True):
    return f"SELECT public.resolver_solicitud_vacaciones({literal(f)}, {str(approve).lower()}, 'Prueba de concurrencia');"


def checked(command):
    return (
        "\\set ON_ERROR_STOP off\n"
        + command
        + "\n\\echo STATUS :SQLSTATE\n\\if :ERROR\n\\echo MESSAGE :LAST_ERROR_MESSAGE\n\\endif\n\\set ON_ERROR_STOP on"
    )


def code(out):
    return next(t.split(" ")[1] for t in out if t.startswith("STATUS "))


def snapshot(db):
    state = sql(
        "SELECT count(*),count(*) FILTER(WHERE estado='Aprobada'),count(*) FILTER(WHERE estado='Rechazada'),count(*) FILTER(WHERE estado='Pendiente'),coalesce(sum(dias) FILTER(WHERE estado='Aprobada'),0),(SELECT count(*) FROM public.tbl_auditoria) FROM public.tbl_solicitudes_vac;",
        db,
    )
    return dict(
        zip(
            ("requests", "approved", "rejected", "pending", "days", "audit_rows"),
            map(int, state.split("|")),
        )
    )


def balance(actor):
    actor.begin()
    out = actor.ask(
        "SELECT saldo FROM public.saldos WHERE emp_id=(SELECT emp_id FROM public.mi_perfil);"
    )
    actor.ask("COMMIT;")
    return int(out[-1])


def blocked(db, a, b):
    until = time.monotonic() + 7
    while time.monotonic() < until:
        r = sql(
            f"SELECT wait_event FROM pg_stat_activity WHERE datname=current_database() AND pid={b.pid} AND {a.pid}=ANY(pg_blocking_pids(pid)) AND wait_event_type='Lock';",
            db,
        )
        if r:
            return r
        if select.select([b.p.stdout], [], [], 0)[0]:
            break
        time.sleep(0.025)
    raise RuntimeError("did not observe B blocked by A")


def race(key, kind):
    db = create_db(key)
    user = Actor(db, "empleado")
    sup = Actor(db, "rh2")
    rh = Actor(db, "rh")
    colega = Actor(db, "colega")
    initial = balance(user)
    f1 = request(
        user,
        ("2027-01-04", "2027-01-11")
        if kind == "balance"
        else ("2026-12-21", "2026-12-22"),
    )
    f2 = f1
    if kind == "balance":
        f2 = request(user, ("2027-01-12", "2027-01-19"))
    if kind == "coverage":
        f2 = request(colega, ("2026-12-21", "2026-12-22"))
    pending = balance(user)
    check(initial == pending == 10, "pending consumed days")
    a, b = (rh, sup) if kind == "reject" else (sup, rh)
    a.begin()
    check(a.ask(decide(f1, kind != "reject")) == [f1], "A missing folio")
    b.begin()
    b.send(checked(decide(f2)))
    wait = blocked(db, a, b)
    during = balance(user)
    check(during == 10, "dirty read")
    a.ask("ROLLBACK;" if kind == "rollback" else "COMMIT;")
    out = b.get()
    status = code(out)
    if status == "00000":
        check(f2 in out, "B did not return folio")
        b.ask("COMMIT;")
    else:
        b.ask("ROLLBACK;")
    final = balance(user)
    state = snapshot(db)
    reason = next(
        (
            key
            for key in (
                "El folio ya tiene resolución",
                "Sin saldo",
                "Cobertura",
                "Solapada",
            )
            if any(key in row for row in out)
        ),
        None,
    )
    result = {
        "id": key,
        "kind": kind,
        "wait": wait,
        "B_sqlstate": status,
        "B_reason": reason,
        "balance": [initial, pending, during, final],
        **state,
    }
    print(json.dumps(result, ensure_ascii=False), flush=True)
    expected = {
        "same": ("23514", "El folio ya tiene resolución", 8, [1, 1, 0, 0, 2, 2]),
        "reject": ("23514", "El folio ya tiene resolución", 10, [1, 0, 1, 0, 0, 2]),
        "rollback": ("00000", None, 8, [1, 1, 0, 0, 2, 2]),
        "balance": ("23514", "Sin saldo", 4, [2, 1, 0, 1, 6, 3]),
        "coverage": ("23514", "Cobertura", 8, [2, 1, 0, 1, 2, 3]),
    }[kind]
    check(
        (status, reason, final, list(state.values())) == expected,
        "result differs from expected business outcome",
    )
    return result


def calendar_race():
    db = create_db("t11")
    employee = Actor(db, "empleado")
    decisor = Actor(db, "rh2")
    editor = Actor(db, "rh")  # SQL operator, no SET ROLE on this session.
    folio = request(employee, ("2027-01-25", "2027-01-26"))
    before = snapshot(db)
    check(before["pending"] == 1 and balance(employee) == 10, "bad initial balance")
    editor.ask("BEGIN; INSERT INTO public.dias_festivos VALUES ('2027-01-26','QA');")
    decisor.begin()
    decisor.send(checked(decide(folio)))
    wait = blocked(db, editor, decisor)
    editor.ask("COMMIT;")
    out = decisor.get()
    decisor.ask("ROLLBACK;")
    check(
        code(out) == "23514" and any("Cambiaron los días hábiles" in m for m in out),
        "approval ignored the committed holiday",
    )
    check(
        snapshot(db) == before and balance(employee) == 10,
        "stale approval changed requests, audit or balance",
    )
    return {"id": "T11", "wait": wait, "sqlstate": code(out), "balance": 10, **before}


def revocation_race(expiry=False):
    """Prove the caller was active before waiting and revoked before the lock released."""
    outcomes = {}
    key = "T13" if expiry else "T12"
    for action in ("approve", "reject", "submit"):
        db = create_db(key + "_" + action)
        employee = Actor(db, "empleado")
        role = "empleado" if action == "submit" else "rh2"
        caller = employee if action == "submit" else Actor(db, role)
        editor = Actor(db, "rh")
        if action == "submit":
            command = "SELECT public.solicitar_vacaciones('2027-01-25','2027-01-26');"
        else:
            folio = request(employee, ("2027-01-25", "2027-01-26"))
            command = decide(folio, action == "approve")
        before = snapshot(db)
        check(balance(employee) == 10, "initial balance")
        editor.ask("BEGIN; LOCK TABLE public.dias_festivos IN ROW EXCLUSIVE MODE;")
        caller.begin()
        count = "SELECT count(*) FROM public.mi_perfil;"
        check(caller.ask(count) == ["1"], "missing initial profile")
        caller.send(checked(command))
        check(blocked(db, editor, caller) == "relation", "missing calendar wait")
        target = (
            " WHERE user_id IN (SELECT id FROM auth.users WHERE raw_app_meta_data->>'actor'="
            + literal(role)
            + ")"
        )
        if expiry:
            sql(
                "UPDATE auth.sessions SET not_after=clock_timestamp()" + target + ";",
                db,
            )
            check(
                sql(
                    "SELECT bool_and(not_after > a.query_start AND not_after <= clock_timestamp()) FROM auth.sessions CROSS JOIN pg_stat_activity a"
                    + target
                    + f" AND a.pid={caller.pid};",
                    db,
                )
                == "t",
                "expiry outside wait",
            )
        else:
            sql("DELETE FROM auth.sessions" + target + ";", db)
        witness = Actor(db, role)
        witness.begin()
        check(witness.ask(count) == ["0"], "revocation not confirmed")
        witness.ask("ROLLBACK;")
        editor.ask("COMMIT;")
        status = code(caller.get())
        caller.ask("COMMIT;" if status == "00000" else "ROLLBACK;")
        check(status == "42501", f"{action} after revocation returned {status}")
        check(snapshot(db) == before, "revoked action had effects")
        if action != "submit":
            check(balance(employee) == 10, "balance changed after denial")
        outcomes[action] = status
    return {"id": key, **outcomes, "changed": False}


def controls():
    db = create_db("controls")
    u = Actor(db, "empleado")
    v = Actor(db, "rh2")
    folio = request(u, ("2026-12-21", "2026-12-22"))
    state = snapshot(db)
    u.begin()
    r = u.ask(checked(decide(folio)))
    check(code(r) == "42501", "self approval was not denied")
    u.ask("ROLLBACK;")
    u.begin()
    r = u.ask(checked("SELECT public.solicitar_vacaciones('2026-12-22','2026-12-23');"))
    check(
        code(r) == "23514" and any("Solapada" in i for i in r), "overlap not rejected"
    )
    u.ask("ROLLBACK;")
    u.begin()
    r = u.ask(checked("SELECT public.solicitar_vacaciones('2027-02-01','2027-02-02');"))
    check(
        code(r) == "23514" and any("Revisar fechas" in i for i in r),
        "calendar boundary failed",
    )
    u.ask("ROLLBACK;")
    check(state == snapshot(db), "failed command changed durable state")
    v.begin()
    v.ask(decide(folio))
    v.ask("COMMIT;")
    check(balance(u) == 8, "recovery failed")
    return {
        "self_approval": "42501",
        "overlap": "23514",
        "out_of_window": "23514",
        "failed_attempts_changed_state": False,
        "after_valid_decision": 8,
    }


def rejected(actor, cmd):
    actor.begin()
    out = actor.ask(checked(cmd))
    actor.ask("ROLLBACK;")
    return code(out), next(
        (v[len("MESSAGE ") :] for v in out if v.startswith("MESSAGE ")), None
    )


def temporal_cases():
    db = create_db("calendar")
    employee = Actor(db, "empleado")

    # Both dates were incorrectly reported as a range violation in the audited commit.
    def calendar():
        employee.begin()
        values = employee.ask("SELECT public.calendario_vacaciones()::text;")
        employee.ask("COMMIT;")
        return json.loads(values[-1])

    def denial(start, end, expected):
        employee.begin()
        # Capture PostgreSQL's machine-readable details rather than comparing translated UI text.
        result = employee.ask(f"""DO $test$ DECLARE tag text; BEGIN
          PERFORM public.solicitar_vacaciones({literal(start)}, {literal(end)});
          RAISE EXCEPTION 'request must not be accepted';
        EXCEPTION WHEN check_violation THEN
          GET STACKED DIAGNOSTICS tag = PG_EXCEPTION_DETAIL;
          IF tag IS DISTINCT FROM {literal(expected)} THEN
            RAISE EXCEPTION 'expected {expected}, observed %',tag;
          END IF;
        END $test$;""")
        employee.ask("ROLLBACK;")
        return result

    first = calendar()
    check(
        first["desde"] == "2026-12-21"
        and first["hasta"] == "2027-01-29"
        and "2026-12-25" in first["festivos"],
        "calendar differs from test source",
    )
    denial("2026-12-25", "2026-12-25", "QL_VAC_NO_WORKDAYS")
    denial("2026-12-26", "2026-12-27", "QL_VAC_NO_WORKDAYS")
    denial("2027-02-01", "2027-02-01", "QL_VAC_RANGE")
    denial("2027-01-05", "2027-01-04", "QL_VAC_RANGE")
    sql(
        "UPDATE public.parametros_ley SET fecha='2027-01-28' WHERE clave='HastaVac';",
        db,
    )
    check(calendar()["hasta"] == "2027-01-28", "read contract kept obsolete bound")
    denial("2027-01-29", "2027-01-29", "QL_VAC_RANGE")
    check(
        snapshot(db)["requests"] == 0 and balance(employee) == 10,
        "denial changed state",
    )
    request(employee, ("2027-01-28", "2027-01-28"))
    check(snapshot(db)["pending"] == 1, "last allowed day failed")
    return {
        "id": "T7",
        "distinct_causes": True,
        "current_last_day": "2027-01-28",
        "invalid_saved": 0,
    }


def separate_areas():
    db = create_db("areas")
    employee = Actor(db, "empleado")
    decisor = Actor(db, "rh2")
    other = Actor(db, "rh")
    f = request(employee, ("2026-12-21", "2026-12-22"))
    decisor.begin()
    decisor.ask(decide(f))
    # Force an overlapping call through the same lock primitive, using a different, real fixture area.
    other.begin()
    other.ask("SET LOCAL lock_timeout='2s';")
    out = other.ask(
        checked("SELECT public.solicitar_vacaciones('2026-12-21','2026-12-22');")
    )
    check(
        code(out) == "23514" and any("Cobertura" in r for r in out),
        "Grupo 02 did not reach its own coverage rule before Grupo 01 committed",
    )
    other.ask("ROLLBACK;")
    decisor.ask("COMMIT;")
    check(
        balance(employee) == 8 and snapshot(db)["approved"] == 1,
        "independent decision lost",
    )
    return {"id": "T9", "independent_area": "Cobertura", "first_balance": 8}


def lost_reply():
    db = create_db("retry")
    user = Actor(db, "empleado")
    sup = Actor(db, "rh2")
    def discard(actor, command, field):
        # Never read the command's reply. Verify the commit from another connection.
        actor.begin()
        actor.send(command + "\nCOMMIT;")
        until = time.monotonic() + 7
        while time.monotonic() < until:
            if snapshot(db)[field] == 1:
                actor.close()
                return
            time.sleep(0.03)
        raise RuntimeError("commit never became visible to another session")

    create = "SELECT public.solicitar_vacaciones('2026-12-21','2026-12-22');"
    discard(user, create, "pending")
    user = Actor(db, "empleado")
    check(rejected(user, create)[0] == "23514", "ambiguous request retry")
    check(
        snapshot(db) == {
            "requests": 1, "approved": 0, "rejected": 0, "pending": 1,
            "days": 0, "audit_rows": 1,
        } and balance(user) == 10,
        "retry duplicated the request or affected balance",
    )
    user.begin()
    rows = user.ask("SELECT sol_id FROM public.tbl_solicitudes_vac;")
    user.ask("COMMIT;")
    check(len(rows) == 1, "request missing from employee history")
    f = rows[0]
    discard(sup, decide(f), "approved")
    retry = Actor(db, "rh2")
    deny = rejected(retry, decide(f))
    check(deny == ("23514", "El folio ya tiene resolución"), "ambiguous retry")
    check(
        snapshot(db)
        == {
            "requests": 1,
            "approved": 1,
            "rejected": 0,
            "pending": 0,
            "days": 2,
            "audit_rows": 2,
        }
        and balance(user) == 8,
        "retry changed the decision",
    )
    return {
        "id": "T10",
        "discarded_reply": True,
        "lost_request_and_decision": True,
        "approvals": 1,
        "days": 2,
        "audit_rows": 2,
    }


def session_cases():
    db = create_db("access")
    # Keep the request eligible for coverage so this case asserts identity only.
    sql("UPDATE public.tbl_empleados SET area='Grupo 01' WHERE emp_id='E04';", db)
    u = Actor(db, "empleado")
    s = Actor(db, "rh2")
    f = request(s, ("2026-12-21", "2026-12-22"))
    u.begin()
    other = u.ask(
        "SELECT count(*) FROM public.tbl_solicitudes_vac WHERE sol_id="
        + literal(f)
        + ";"
    )
    u.ask("COMMIT;")
    check(other == ["0"], "second request was visible")
    v = rejected(s, decide(f))
    check(v[0] == "42501", "privileged self approval was not denied")
    anon = u.ask(
        "BEGIN;SET LOCAL ROLE anon;\n"
        + checked("SELECT public.solicitar_vacaciones('2026-12-21','2026-12-22');")
    )
    u.ask("ROLLBACK;")
    check(code(anon) == "42501", "anonymous role could submit")
    u.ask(
        "BEGIN; SELECT pg_temp.sesion('empleado'); DELETE FROM auth.sessions WHERE user_id=auth.uid(); SET LOCAL ROLE authenticated;"
    )
    revoked = u.ask("SELECT count(*) FROM public.saldos;")
    u.ask("ROLLBACK;")
    check(revoked == ["0"], "revoked identity kept access")
    check(balance(u) == 10, "demo user did not recover")
    return {
        "id": "T8",
        "other_request_visible": 0,
        "self_approval_hr": v[0],
        "anon": code(anon),
        "revoked_visible": 0,
        "after_rollback": 10,
    }


if __name__ == "__main__":
    check(
        run(
            "docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}"
        ).startswith("unix://"),
        "local Docker only",
    )
    server = run("docker", "version", "--format", "{{.Server.Version}}")
    print("docker", server)
    image = re.search(
        r"^imagen=(postgres:17@sha256:[0-9a-f]{64})$",
        Path("qa-sql/verificar.sh").read_text(),
        re.MULTILINE,
    )[1]
    run("docker", "image", "inspect", image, "--format", "{{.Id}}")
    migrations = sorted(Path("supabase/migrations").glob("*.sql"))
    check(
        len(migrations) >= 1
        and all((Path("supabase/rollback") / (p.stem + ".down.sql")).is_file() for p in migrations),
        "unpaired migration",
    )
    source = Path("qa-sql/concurrencia.sql").read_text()
    i = source.index("create function pg_temp.sesion")
    helper = source[i : source.index("$$;", i) + 3]
    data = source[:i]
    name = "ql-proof-" + uuid.uuid4().hex[:10]
    actors = []
    cid = run(
        "docker",
        "run",
        "--pull=never",
        "--name",
        name,
        "-d",
        "--rm",
        "--network",
        "none",
        "--tmpfs",
        "/var/lib/postgresql/data",
        "-e",
        "POSTGRES_HOST_AUTH_METHOD=trust",
        image,
        "-c",
        "listen_addresses=",
    )
    results = []
    errors = []
    try:
        until = time.monotonic() + 40
        while time.monotonic() < until:
            if (
                sp.run(
                    [
                        "docker",
                        "exec",
                        cid,
                        "sh",
                        "-c",
                        'test "$(cat /proc/1/comm)" = postgres && pg_isready -q -U postgres',
                    ],
                    check=False,
                    stdout=sp.DEVNULL,
                    stderr=sp.DEVNULL,
                ).returncode
                == 0
            ):
                break
            time.sleep(0.35)
        else:
            raise RuntimeError("engine did not start")
        print("PostgreSQL", sql("show server_version;"))
        check(
            sql("select current_setting('listen_addresses')='';") == "t",
            "unexpected TCP listener",
        )
        sql(Path("qa-sql/preparar.sql").read_text(), "postgres")
        sql(
            "\n".join(
                "BEGIN; SET LOCAL ROLE migrador; SET LOCAL client_min_messages=warning;\n"
                + f.read_text()
                + "\nCOMMIT;"
                for f in migrations
            ),
            "postgres",
        )
        sql(Path("qa-sql/contrato_vacaciones.sql").read_text())
        sql(data, "postgres")
        print("synthetic baseline prepared", flush=True)
        for key, k in [
            ("T1", "same"),
            ("T2", "reject"),
            ("T3", "rollback"),
            ("T4", "balance"),
            ("T5", "coverage"),
            ("T6", "negative"),
            ("T7", "calendar"),
            ("T8", "access"),
            ("T9", "areas"),
            ("T10", "retry"),
            ("T11", "holiday"),
            ("T12", "revoked"),
            ("T13", "expired"),
        ]:
            try:
                if k in ("areas", "retry", "holiday", "revoked", "expired"):
                    x = {
                        "areas": separate_areas,
                        "retry": lost_reply,
                        "holiday": calendar_race,
                        "revoked": revocation_race,
                        "expired": lambda: revocation_race(expiry=True),
                    }[k]()
                    print(json.dumps(x))
                    results.append(x)
                elif k == "negative":
                    x = controls()
                    x = dict(id=key, **x)
                    print(json.dumps(x, ensure_ascii=False))
                    results.append(x)
                elif k in ("calendar", "access"):
                    x = temporal_cases() if k == "calendar" else session_cases()
                    print(json.dumps(x, ensure_ascii=False))
                    results.append(x)
                else:
                    results.append(race(key, k))
            except (
                RuntimeError,
                OSError,
                sp.SubprocessError,
                ValueError,
                IndexError,
                StopIteration,
            ) as exc:
                print("FAILED", key, str(exc)[:220], flush=True)
                errors.append(key)
            finally:
                for a in actors:
                    a.close()
                actors.clear()
        check(not errors, "review " + ",".join(errors))
        print(
            "Observed five advisory waits, one calendar writer and six invalidations during a wait. This verifies SQL behavior, not live authentication."
        )
    finally:
        run("docker", "rm", "-f", cid)
        check(
            not run("docker", "ps", "-aq", "--filter", "name=^/" + name + "$"),
            "container left",
        )
        print("container removed")

    check(len(results) == 13, "incomplete set")
    print(
        "PASS T1-T13: isolated PostgreSQL, synthetic identities; not a live portal test"
    )
