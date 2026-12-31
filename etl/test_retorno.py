import unittest
from copy import deepcopy

from etl.retorno import check_changes, project, reconcile, validate


def sample():
    people = [
        {"key": f"E{i:02}", "earned": 12, "area": "A", "approved": 0, "balance": 12}
        for i in range(1, 11)
    ]
    item = {
        "id": "T-01",
        "key": "E01",
        "area": "A",
        "start": "2027-01-04",
        "end": "2027-01-05",
        "days": 2,
        "status": "Pendiente",
        "reason": None,
        "diagnosis": None,
        "updated": "2026-12-25T12:00:00+00:00",
    }
    return {
        "people": people,
        "requests": [item],
        "holidays": ["2027-01-01"],
        "mode": "on",
        "gate": "GATE OK",
        "missing_audit": 0,
        "closings": [],
        "events": 1,
        "origin": "a" * 64,
    }


class ReturnTests(unittest.TestCase):
    def setUp(self):
        self.roster = {f"E{i:02}": ("A", 12) for i in range(1, 11)}

    def test_groups_follow_first_employee_key_not_row_or_area_order(self):
        data = sample()
        data["people"][0]["area"] = data["requests"][0]["area"] = "Z"
        approved = {p["key"]: (p["area"], 12) for p in reversed(data["people"])}
        for person in data["people"]:
            person["area"] = "Grupo 01" if person["key"] == "E01" else "Grupo 02"
        data["requests"][0]["area"] = "Grupo 01"
        self.assertEqual(validate(data, "a" * 64, approved)["staff"], 10)
        _, projected = project(data, "a" * 64, approved, approved)
        self.assertEqual(projected["requests"][0]["area"], "Z")
        self.assertEqual(data["requests"][0]["area"], "Grupo 01")
        for change in ("Grupo 01", "A", "Grupo 03"):
            invalid = deepcopy(data)
            invalid["people"][2]["area"] = change
            with self.subTest(change=change), self.assertRaises(ValueError):
                validate(invalid, "a" * 64, approved)
        data["requests"][0]["area"] = "Z"
        with self.assertRaisesRegex(ValueError, "owner, area"):
            validate(data, "a" * 64, approved)

    def test_source_identity_must_not_come_from_the_incoming_projection(self):
        approved = {f"E{i:02}": ("A", 12) for i in range(1, 11)}
        for drift in (
            {"area": "B"},
            {"earned": 13, "balance": 13},
            {"key": "E01"},
            {"key": "E11"},
        ):
            incoming = sample()
            incoming["people"][-1].update(drift)
            with self.subTest(fields=list(drift)), self.assertRaises(ValueError):
                validate(incoming, "a" * 64, approved)

    def test_other_roster_is_valid_only_when_independently_approved(self):
        incoming = sample()
        incoming["people"][-1]["key"] = "E11"
        approved = {f"E{i:02}": ("A", 12) for i in range(1, 10)}
        approved["E11"] = ("A", 12)
        self.assertEqual(validate(incoming, "a" * 64, approved)["available"], 120)
        with self.assertRaises(ValueError):
            validate(incoming, "a" * 64, {})

    def test_closing_and_approval_are_counted_once_for_the_same_owner(self):
        data = sample()
        data["closings"] = [{"key": "E01", "id": "C-01", "days": 2}]
        data["people"][0]["balance"] = 10
        self.assertEqual(validate(data, "a" * 64, self.roster)["available"], 118)
        request = data["requests"][0]
        request.update(status="Aprobada", diagnosis="Viable", reason="OK")
        data["people"][0].update(balance=8, approved=2)
        self.assertEqual(validate(data, "a" * 64, self.roster)["available"], 116)
        row = dict(request, prior=10, validation="Viable")
        reconcile(data, self.roster, {request["id"]: row}, 0)
        with self.assertRaisesRegex(ValueError, "pre-request"):
            reconcile(data, self.roster, {request["id"]: dict(row, prior=12)}, 0)
        for bad in ([], data["closings"] * 2, [{"key": "E02", "id": "C-01", "days": 2}]):
            with self.assertRaises(ValueError):
                validate(dict(data, closings=bad), "a" * 64, self.roster)

    def test_balance_per_employee_and_effect_of_decision(self):
        data = sample()
        self.assertEqual(validate(data, "a" * 64, self.roster)["available"], 120)
        changed = deepcopy(data)
        changed["requests"][0].update(
            status="Aprobada", reason="OK", diagnosis="Viable"
        )
        changed["events"] += 1
        with self.assertRaises(ValueError):
            validate(changed, "a" * 64, self.roster)
        changed["people"][0].update(balance=10, approved=2)
        self.assertEqual(validate(changed, "a" * 64, self.roster)["available"], 118)
        self.assertTrue(check_changes(data["requests"], changed["requests"]))
        self.assertFalse(check_changes(changed["requests"], changed["requests"]))
        with self.assertRaises(ValueError):
            check_changes(changed["requests"], data["requests"])
        with self.assertRaises(ValueError):
            check_changes(changed["requests"], [])
        changed["people"][1]["balance"] -= 1
        changed["people"][0]["balance"] += 1
        with self.assertRaises(ValueError):
            validate(changed, "a" * 64, self.roster)

    def test_reject_drift_missing_people_duplicate_and_unsafe_text(self):
        base = sample()
        for k, v in [
            ("people", base["people"][:-1]),
            ("requests", base["requests"] * 2),
            ("origin", "b" * 64),
            ("missing_audit", 1),
            ("gate", "BLOQUEO"),
            ("holidays", ["2027-01-04"]),
            ("mode", "off"),
        ]:
            with self.subTest(k=k), self.assertRaises(ValueError):
                validate({**base, k: v}, "a" * 64, self.roster)
        for change in [
            {"key": "E00"},
            {"id": "=1+1"},
            {"days": True},
            {"days": 1},
            {"area": "B"},
            {"status": "Decidida"},
        ]:
            with self.assertRaises(ValueError):
                validate(
                    {**base, "requests": [{**base["requests"][0], **change}]},
                    "a" * 64,
                    self.roster,
                )
        with self.assertRaises(ValueError):
            check_changes(
                base["requests"], [{**base["requests"][0], "start": "2027-01-03"}]
            )
        with self.assertRaises(ValueError):
            reconcile(base, {}, {}, 0)
