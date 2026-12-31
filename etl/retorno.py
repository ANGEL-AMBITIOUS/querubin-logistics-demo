"""Pure vacation projection: no credentials, employee names, payroll or file writes."""

import re
from collections import Counter
from datetime import date, datetime, timedelta

STATES = {"Pendiente", "Aprobada", "Rechazada"}
CORE = ("id", "key", "start", "end", "area")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def index(rows, key):
    result = {item[key]: item for item in rows}
    require(len(result) == len(rows), "Duplicate key")
    return result


def day(value):
    result = date.fromisoformat(value)
    require(result.isoformat() == value, "Non-canonical date")
    return result


def neutral_roster(roster):
    """Number whole areas by their least employee key, never by the incoming order."""
    labels = {}
    for key in sorted(roster):
        labels.setdefault(roster[key][0], f"Grupo {len(labels) + 1:02d}")
    return {k: (labels[area], earned) for k, (area, earned) in roster.items()}


def validate(data, origin, approved_roster):
    require(
        data["mode"] == "on" and data["origin"] == origin and data["gate"] == "GATE OK",
        "Unverified source",
    )
    require(
        isinstance(data["closings"], list)
        and data["missing_audit"] == 0
        and data["events"] >= len(data["requests"]),
        "Missing events or changed closing contract",
    )
    staff = index(data["people"], "key")
    incoming = {k: (p["area"], p["earned"]) for k, p in staff.items()}
    require(
        bool(approved_roster)
        and (incoming == approved_roster or incoming == neutral_roster(approved_roster))
        and all(
            isinstance(k, str)
            and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}", k)
            for k in staff
        ),
        "Unexpected roster, area or entitlement",
    )
    requests = index(data["requests"], "id")
    require(0 < len(requests) <= 1000, "Table validation range exceeded")
    holidays = {day(s) for s in data["holidays"]}
    require(len(holidays) == len(data["holidays"]), "Duplicate holiday")
    closed = Counter()
    for fid, closing in index(data["closings"], "id").items():
        require(
            isinstance(fid, str) and bool(fid.strip()) and closing["key"] in staff
            and type(closing["days"]) is int and closing["days"] > 0,
            "Invalid vacation closing",
        )
        closed[closing["key"]] += closing["days"]
    used = Counter()
    statuses = Counter()
    for fid, r in requests.items():
        require(
            isinstance(fid, str)
            and re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}", fid),
            "Bad request identifier",
        )
        k = r["key"]
        require(
            k in staff and r["area"] == staff[k]["area"] and r["status"] in STATES,
            "Wrong owner, area or state",
        )
        require(
            datetime.fromisoformat(r["updated"]).tzinfo is not None,
            "Missing decision timestamp",
        )
        start, end = day(r["start"]), day(r["end"])
        require(date(2026, 12, 21) <= start <= end <= date(2027, 1, 29), "Wrong cycle")
        days = sum(
            dt.weekday() < 5 and dt not in holidays
            for dt in (start + timedelta(days=i) for i in range((end - start).days + 1))
        )
        require(
            type(r["days"]) is int
            and r["days"] > 0
            and (
                r["days"] == days
                or (
                    r["status"] == "Rechazada"
                    and r["diagnosis"] == "Cambió el calendario"
                )
            ),
            "Day mismatch",
        )
        if r["status"] == "Aprobada":
            require(r["diagnosis"] == "Viable", "Invalid approval")
            used[k] += days
        if r["status"] == "Pendiente":
            require(
                r["reason"] is None and r["diagnosis"] is None,
                "Decision on pending item",
            )
        if r["reason"] is not None:
            require(
                isinstance(r["reason"], str)
                and 1 <= len(r["reason"].strip()) <= 240
                and not re.search(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", r["reason"]),
                "Invalid reason",
            )
        statuses[r["status"]] += 1
    for k, p in staff.items():
        require(
            all(
                type(p[x]) is int and p[x] >= 0
                for x in ("earned", "approved", "balance")
            ),
            "Non-integral balance",
        )
        require(
            p["approved"] == used[k] and p["balance"] == p["earned"] - used[k] - closed[k],
            "Balance mismatch by employee",
        )
    return {
        "staff": len(staff),
        "requests": len(requests),
        "pending": statuses["Pendiente"],
        "approved": statuses["Aprobada"],
        "rejected": statuses["Rechazada"],
        "days": sum(used.values()),
        "available": sum(p["balance"] for p in staff.values()),
    }


def project(data, origin, approved_roster, target):
    """Compare both rosters to the pin before projecting SQL into Excel's vocabulary."""
    summary = validate(data, origin, approved_roster)
    require(
        target == approved_roster or target == neutral_roster(approved_roster),
        "Unexpected workbook roster",
    )
    projected = dict(data)
    for section in ("people", "requests"):
        projected[section] = [dict(r, area=target[r["key"]][0]) for r in data[section]]
    return summary, projected


def check_changes(before, after):
    old = index(before, "id")
    new = index(after, "id")
    require(old.keys() <= new.keys(), "Missing request: no implicit deletions")
    changed = len(old) != len(new)
    for fid, r in old.items():
        n = new[fid]
        require(all(r[k] == n[k] for k in CORE), "Folio was reassigned or rescheduled")
        if r["status"] != n["status"]:
            require(
                r["status"] == "Pendiente"
                and n["status"] in ("Aprobada", "Rechazada")
                and n.get("reason"),
                "Invalid transition",
            )
            changed = True
        elif "reason" in r:
            require(r["reason"] == n["reason"], "Reason changed without a decision")
    return changed


def reconcile(data, roster, rows, pending):
    staff = index(data["people"], "key")
    requests = index(data["requests"], "id")
    require(
        staff.keys() == roster.keys() and requests.keys() == rows.keys(),
        "Partial Excel projection",
    )
    require(
        pending == sum(r["status"] == "Pendiente" for r in requests.values()),
        "Dashboard count mismatch",
    )
    for k, p in staff.items():
        require(roster[k] == (p["area"], p["earned"]), "Roster changed")
    for fid, r in requests.items():
        actual = rows[fid]
        require(
            all(r[k] == actual[k] for k in (*CORE, "status", "reason")),
            "Mismatched folio or decision",
        )
        historical = (
            r["status"] == "Rechazada" and r["diagnosis"] == "Cambió el calendario"
        )
        require(actual["days"] == r["days"] or historical, "Excel workdays mismatch")
        prior = staff[r["key"]]["balance"] + (
            r["days"] if r["status"] == "Aprobada" else 0
        )
        require(actual["prior"] == prior, "Excel pre-request balance mismatch")
        if r["status"] == "Aprobada":
            require(actual["validation"] == "Viable", "Excel rejects approved request")
