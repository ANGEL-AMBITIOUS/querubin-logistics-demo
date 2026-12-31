"""Container-only client; all input generated for the synthetic application."""

import json
import os
import sys
import time
from urllib import error, request


def call(path, data=None, user=None, expected=(200,), method=None):
    url = (
        "http://auth:9999" if path.startswith("/auth/") else "http://api:3000"
    ) + path.removeprefix("/auth")
    h = {"Content-Type": "application/json"}
    if user:
        h["Authorization"] = "Bearer " + user
    req = request.Request(
        url,
        headers=h,
        data=None if data is None else json.dumps(data).encode(),
        method=method,
    )
    try:
        r = request.urlopen(req, timeout=6)
    except error.HTTPError as e:
        r = e
    b = r.read()
    x = json.loads(b) if b else None
    if r.status not in expected:
        raise RuntimeError(
            (
                path.split("?")[0],
                r.status,
                str(x.get("code", "-"))[:10] if isinstance(x, dict) else "status",
            )
        )
    return x


def main():
    if sys.argv[1] == "prepare":
        for _ in range(50):
            try:
                call("/auth/health")
                call("/")
                break
            except (OSError, RuntimeError):
                time.sleep(0.25)
        else:
            raise RuntimeError("readiness")

    def sign(i):
        body = {
            "email": "e0" + str(i) + "@example.test",
            "password": "Qa7!" + os.environ["SIMULATED_ONLY"],
        }
        if sys.argv[1] == "prepare":
            call("/auth/signup", body, expected=(200, 201))
            return None
        session = call("/auth/token?grant_type=password", body)
        if i == 1:
            renewed = call(
                "/auth/token?grant_type=refresh_token",
                {"refresh_token": session["refresh_token"]},
            )
            assert renewed["user"]["id"] == session["user"]["id"]
            assert renewed["refresh_token"] != session["refresh_token"]
            assert call("/mi_perfil?select=rol", user=renewed["access_token"]) == call(
                "/mi_perfil?select=rol", user=session["access_token"]
            )
            session = renewed
            print("QA session renewed; identity and role preserved")
        return session["access_token"]

    e, s, rh, x = [sign(i) for i in (1, 2, 3, 4)]
    if sys.argv[1] == "prepare":
        print("four synthetic accounts OK")
        return

    def balance():
        rows = call("/saldos?select=saldo", user=e)
        assert len(rows) == 1
        return int(rows[0]["saldo"])

    if sys.argv[1] == "stale":
        assert balance() == 8
        assert call(
            "/rpc/solicitar_vacaciones",
            {"p_inicio": "2027-01-11", "p_fin": "2027-01-12"},
            e,
        )
        assert balance() == 8
        print("Second pending request without another deduction OK")
        return

    areas = set()
    for employee, own, peer in ((e, "E01", "E04"), (x, "E04", "E01")):
        profile, = call("/mi_perfil?select=rol,emp_id,area", user=employee)
        assert profile["rol"] == "empleado" and profile["emp_id"] == own
        areas.add(profile["area"])
        assert call("/saldos?select=emp_id", user=employee) == [{"emp_id": own}]
        assert call("/saldos?select=emp_id&emp_id=eq." + peer, user=employee) == []
    assert len(areas) == 2 and None not in areas
    print("Same-role isolation OK: two areas, two own balances, two peer denials")
    cal = "/rpc/calendario_vacaciones"
    call(cal, {}, expected=(401, 403))
    windows = [call(cal, {}, user) for user in (e, s, rh, x)]
    assert (
        all(w == windows[0] for w in windows) and "2026-12-25" in windows[0]["festivos"]
    )
    denied = []
    for day, expected in [
        ("2026-12-25", "QL_VAC_NO_WORKDAYS"),
        ("2027-02-01", "QL_VAC_RANGE"),
    ]:
        invalid = call(
            "/rpc/solicitar_vacaciones", {"p_inicio": day, "p_fin": day}, e, (400, 409)
        )
        assert invalid["code"] == "23514" and invalid.get("details") == expected
        denied.append(
            {"day": day, "code": invalid["code"], "details": invalid["details"]}
        )
    print("PORTAL " + json.dumps({"calendar": windows[0], "denied": denied}))
    assert balance() == 10
    print(
        "calendar: two JWT error codes, no balance change; two employee identities, one supervisor, one RH"
    )
    action = "/rpc/solicitar_vacaciones"
    days = {"p_inicio": "2026-12-21", "p_fin": "2026-12-22"}
    call(action, days, expected=(401, 403))
    f = call(action, days, e)
    assert f and balance() == 10
    resolve = "/rpc/resolver_solicitud_vacaciones"
    payload = {"p_sol_id": f, "p_aprobar": True, "p_motivo": "Control interno QA"}
    assert call("/tbl_solicitudes_vac?select=sol_id&sol_id=eq." + str(f), user=x) == []
    assert call(resolve, payload, x, (403,))["code"] == "42501"
    assert len(call("/saldos?select=saldo", user=x)) == 1
    assert call("/mi_perfil?select=rol,emp_id", user=s) == [{"rol": "supervisor", "emp_id": "E02"}]
    assert call("/saldos?select=emp_id", user=s) == [{"emp_id": "E02"}]
    assert call("/solicitudes?select=sol_id&sol_id=eq." + str(f), user=s) == []
    credit = "/creditos_nomina?select=emp_id,aviso,retenido,desde,hasta"
    for token, own, other, notice, amount in (
        (e, "E01", "E02", "QA-Aviso-1", "21.31"),
        (s, "E02", "E01", "QA-Aviso-2", "35.17"),
    ):
        (row,) = call(credit, user=token)
        assert row == {"emp_id": own, "aviso": notice, "retenido": amount,
                       "desde": "2026-12-01", "hasta": "2026-12-15"}
        assert call(credit + "&emp_id=eq." + other, user=token) == []
        assert call("/recibos?select=emp_id&emp_id=eq." + other, user=token) == []
        assert len(call("/recibos?select=emp_id", user=token)) == 2
    assert len(call(credit, user=rh)) == 2 and call(credit, user=x) == []
    assert call(credit, expected=(401,))["code"] == "42501"
    guest = call("/auth/signup", {}, expected=(200, 201))
    assert guest["user"]["is_anonymous"] is True
    for read in (credit, "/solicitudes?select=emp_id", "/saldos?select=emp_id", "/recibos?select=emp_id"):
        assert call(read, user=guest["access_token"]) == []
    assert call(action, days, guest["access_token"], (403,))["code"] == "42501"
    assert len(call("/saldos?select=saldo", user=rh)) == 4
    for role in (e, x, s, rh):
        for method, body in [
            ("POST", {}),
            ("PATCH", {"estado": "Aprobada"}),
            ("DELETE", None),
        ]:
            path = (
                "/tbl_solicitudes_vac"
                if method == "POST"
                else "/tbl_solicitudes_vac?sol_id=eq." + str(f)
            )
            assert call(path, body, role, (403,), method)["code"] == "42501"
    assert call(resolve, payload, e, (403,))["code"] == "42501"
    assert call(resolve, payload, s, (403,))["code"] == "42501"
    assert call(resolve, payload, rh) == f and balance() == 8
    assert call(resolve, payload, rh, (400, 409))["code"] == "23514" and balance() == 8
    other = call(action, {"p_inicio": "2027-01-04", "p_fin": "2027-01-04"}, s)
    assert (
        call("/tbl_solicitudes_vac?select=sol_id&sol_id=eq." + str(other), user=e) == []
    )
    assert call(resolve, {**payload, "p_sol_id": other}, s, (403,))["code"] == "42501"
    assert (
        call(resolve, {**payload, "p_sol_id": other, "p_aprobar": False}, rh) == other
    )
    # Only the published product surface exists; anything else is a 404 from the API.
    call("/tabla_inexistente?select=*", user=rh, expected=(404,))
    call("/rpc/funcion_inexistente", {}, rh, (404,))
    assert {r["tipo"] for r in call("/cola_rh?select=tipo", user=rh)} <= {"Vacaciones"}
    (kpi,) = call("/resumen_rh?select=*", user=rh)
    assert set(kpi) == {"empleados", "deposito", "neto_q23", "neto_q24", "pendientes", "actualizado"}
    assert call("/resumen_rh?select=*", user=e) == []
    assert call("/recibos?select=emp_id", expected=(401,))["code"] == "42501"
    print("Unknown endpoints 404; RH queue only vacations; summary contract; anonymous receipts denied")
    call("/auth/logout?scope=local", {}, e, (200, 204))
    assert call("/saldos?select=saldo", user=e) == []
    call(cal, {}, e, (403,))
    print(
        "signed local sessions, unauthenticated and cross-identity denial, credit exact, guest JWT denied, supervisor own only, RH approval/rejection, repeated decision refused, revocation, 10/10/8 OK"
    )


try:
    main()
except (
    AssertionError,
    RuntimeError,
    OSError,
    ValueError,
    TypeError,
    KeyError,
    IndexError,
) as e:
    import traceback

    print(
        "failure",
        type(e).__name__,
        traceback.extract_tb(sys.exc_info()[2])[-1].lineno,
        str(e)[:98] if isinstance(e, RuntimeError) else "",
    )
