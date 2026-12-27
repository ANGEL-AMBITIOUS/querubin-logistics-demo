import unittest
from copy import deepcopy
from decimal import Decimal as D

from etl.maestro import CAMPOS, conciliar, exact


class Pruebas(unittest.TestCase):
    def setUp(self):
        self.x = [
            dict(emp_id="A", periodo_id=k, **dict.fromkeys(CAMPOS, "1.00"))
            for k in ["Q1", "Q2"]
        ]

    def test_paridad_y_orden(self):
        self.assertEqual(conciliar(self.x, self.x[::-1]), 24)

    def test_divergencia_compensada(self):
        y = deepcopy(self.x)
        y[0]["neto"] = "1.01"
        y[1]["neto"] = "0.99"
        with self.assertRaises(ValueError):
            conciliar(self.x, y)
        self.assertEqual(conciliar(self.x, self.x), 24)

    def test_rechazos(self):
        for y in [
            self.x[:1],
            [self.x[1]] * 2,
            [],
            [self.x[0], dict(self.x[1], emp_id="B")],
        ]:
            with self.assertRaises(ValueError):
                conciliar(self.x, y)

    def test_formatos(self):
        with self.assertRaises(ValueError):
            exact("isr", D("1.001"))
        with self.assertRaises(ValueError):
            exact("alias", "=1")
        with self.assertRaises(ValueError):
            exact("ingreso", D("13.5"))
