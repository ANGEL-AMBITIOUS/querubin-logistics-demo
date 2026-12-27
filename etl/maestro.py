"""Salida por lote desde las cuatro tablas del libro certificado."""

import hashlib
import io
import json
from datetime import date, timedelta
from decimal import Decimal
from decimal import Decimal as D
from fractions import Fraction
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZipFile

from openpyxl import load_workbook
from openpyxl.utils import get_column_letter, range_boundaries

ET = ElementTree
NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
REL = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"
CAMPOS = (
    "sueldo",
    "aguinaldo",
    "prima",
    "vales",
    "gravado",
    "mensual",
    "isr_bruto",
    "subsidio",
    "isr",
    "sbc",
    "imss",
    "neto",
)


TABLAS = [
    {
        "name": "tbl_Empleados",
        "csv": "csv/empleados.csv",
        "minRows": 10,
        "maxRows": 10,
        "pk": "emp_id",
    },
    {
        "name": "tbl_Nomina_Quincenal",
        "csv": "csv/nomina.csv",
        "minRows": 20,
        "maxRows": 20,
        "pk": ["emp_id", "periodo_id"],
    },
    {
        "name": "tbl_Solicitudes_Vac",
        "csv": "csv/solicitudes.csv",
        "minRows": 12,
        "maxRows": 15,
        "pk": "sol_id",
    },
    {
        "name": "tbl_Certificados",
        "csv": "csv/certificados.csv",
        "minRows": 12,
        "maxRows": 15,
        "pk": "folio",
    },
]


def decimal_excel(texto):
    """Reconocer la serialización XML del mismo número de Excel sin usar float.

    Para importes normales se comparan en enteros las dos mantisas binarias
    de 53 bits. No hay épsilon financiero y nunca se redondea a centavos aquí.
    """
    raw = D(texto)
    if not raw.is_finite() or abs(raw) > D("1e15"):
        raise ValueError("Número fuera del dominio de nómina")
    if not raw or len(raw.as_tuple().digits) <= 15:
        return raw
    candidate = D(format(raw, ".15g"))
    exact = Fraction(abs(raw))
    exponent = exact.numerator.bit_length() - exact.denominator.bit_length()
    if exact < Fraction(2) ** exponent:
        exponent -= 1
    unit = Fraction(2) ** (exponent - 52)
    if round(exact / unit) == round(Fraction(abs(candidate)) / unit):
        return candidate
    return raw


def leer_celda(celda, textos):
    tipo = celda.get("t", "n")
    if tipo == "inlineStr":
        return "".join(t.text or "" for t in celda.iter(NS + "t"))
    valor = celda.findtext(NS + "v")
    if valor in (None, ""):
        return None
    if tipo == "s":
        return textos[int(valor)]
    if tipo == "n":
        return decimal_excel(valor)
    if tipo == "e":
        raise ValueError(f"Error de fórmula en {celda.get('r')}")
    return valor


def leer_hoja(archivo, ruta, textos):
    raiz = ET.fromstring(archivo.read(ruta))
    datos = {}
    formulas = set()
    for celda in raiz.iter(NS + "c"):
        clave = celda.attrib["r"]
        if clave in datos:
            raise ValueError(f"Celda repetida en {ruta} {clave}")
        if celda.find(NS + "f") is not None:
            formulas.add(clave)
        datos[clave] = leer_celda(celda, textos)
    return datos, formulas


def claves(rows, fields):
    seen = set()
    for row in rows:
        key = tuple(row[f] for f in fields)
        if not all(key) or key in seen:
            raise ValueError("Clave nula o duplicada")
        seen.add(key)
    return seen


def exact(field, value):
    if value is None:
        raise ValueError(f"Falta {field}")
    if field in {"ingreso", "inicio", "fin", "vence"}:
        if int(value) != value:
            raise ValueError("Fecha no entera")
        return (date(1899, 12, 30) + timedelta(days=int(value))).isoformat()
    if field in (*CAMPOS, "sd"):
        if value != value.quantize(Decimal("0.01")):
            raise ValueError("No se permiten fracciones de centavo")
        return format(value, ".2f")
    if field == "factor":
        return format(value, ".10f")
    if isinstance(value, Decimal):
        if value != int(value):
            raise ValueError(f"No es entero {field}")
        return str(int(value))
    if value.startswith(("=", "+", "-", "@")):
        raise ValueError("Texto no exportable a CSV")
    return value


def read_tables(blob):
    contract = {"tables": TABLAS}
    workbook = load_workbook(io.BytesIO(blob), data_only=True)
    if workbook.epoch.date() != date(1899, 12, 30):
        raise ValueError("Calendario de Excel no admitido")
    for sheet in workbook:
        for tag in sheet.tables:
            if tag not in {x["name"] for x in TABLAS}:
                extra = sheet.tables[tag]
                for row in list(sheet[extra.ref])[1:]:
                    if any(c.value is not None for c in row):
                        raise ValueError(
                            "La tabla adicional requiere revisión antes de importar"
                        )
    result = {}
    with ZipFile(io.BytesIO(blob)) as package:
        strings = ElementTree.fromstring(package.read("xl/sharedStrings.xml"))
        shared = [
            "".join(t.text or "" for t in it.iter(NS + "t"))
            for it in strings.iter(NS + "si")
        ]
        rels = ElementTree.fromstring(package.read("xl/_rels/workbook.xml.rels"))
        paths = {r.get("Id"): r.get("Target") for r in rels}
        sheets = ElementTree.fromstring(package.read("xl/workbook.xml"))
        names = {s.get("name"): paths[s.attrib[REL]] for s in sheets.iter(NS + "sheet")}
        for spec in contract["tables"]:
            name = spec["name"]
            table = workbook[name].tables[name]
            first, header, last, end = range_boundaries(table.ref)
            xml = names[name]
            values, _ = leer_hoja(
                package, xml.lstrip("/") if xml.startswith("/") else "xl/" + xml, shared
            )
            columns = [get_column_letter(c) for c in range(first, last + 1)]
            fields = [values[f"{c}{header}"] for c in columns]
            if fields != table.column_names or len(set(fields)) != len(fields):
                raise ValueError(f"Encabezados incorrectos en {name}")
            rows = [
                {
                    field: exact(field, values[f"{c}{index}"])
                    for c, field in zip(columns, fields, strict=True)
                }
                for index in range(header + 1, end + 1)
            ]
            if not spec["minRows"] <= len(rows) <= spec["maxRows"]:
                raise ValueError("Número de filas fuera del contrato")
            pk = spec["pk"]
            claves(rows, [pk] if isinstance(pk, str) else pk)
            result[Path(spec["csv"]).stem] = rows
    roster = {r["emp_id"]: r["area"] for r in result["empleados"]}
    for records in result.values():
        if any(roster.get(r["emp_id"]) != r["area"] for r in records):
            raise ValueError("Empleado sin adscripción coincidente")
    return result


def conciliar(recibos, observados):
    """Contrasta cada concepto por titular y periodo. La diferencia no se compensa."""
    pk = ["emp_id", "periodo_id"]
    if not recibos or claves(recibos, pk) != claves(observados, pk):
        raise ValueError("Faltan recibos o el conjunto de claves cambió")
    valores = {(r["emp_id"], r["periodo_id"]): r for r in observados}
    for row in recibos:
        real = valores[row["emp_id"], row["periodo_id"]]
        for campo in CAMPOS:
            a, b = (D(str(r[campo])) for r in (row, real))
            if (
                not a.is_finite()
                or not b.is_finite()
                or a != b
                or a.quantize(D(".01")) != a
            ):
                raise ValueError("Importe incompatible en " + campo)
    return len(recibos) * len(CAMPOS)


def verificar(ruta, huella, lectura=None):
    blob = ruta.read_bytes()
    if hashlib.sha256(blob).hexdigest() != huella:
        raise ValueError("Versión del libro distinta")
    datos = read_tables(blob)
    n = len(datos["empleados"])
    if len(datos["nomina"]) != 2 * n:
        raise ValueError("Se requieren dos quincenas por persona")
    periodos = {r["periodo_id"] for r in datos["nomina"]}
    if len(periodos) != 2:
        raise ValueError("Periodos incompatibles")
    res = {"sha256": huella, "filas": {k: len(t) for k, t in datos.items()}}
    if lectura is not None:
        observados = json.loads(lectura.read_text(), parse_float=D)
        res["importes_conciliados"] = conciliar(datos["nomina"], observados)
    return res


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(
        description="Comprobar un maestro de demostración ya recalculado en Microsoft Excel."
    )
    parser.add_argument("libro", type=Path)
    parser.add_argument("--sha256", required=True)
    parser.add_argument(
        "--recibos", type=Path, help="Lectura privada JSON de la vista de recibos de RH"
    )
    args = parser.parse_args()
    print(json.dumps(verificar(args.libro, args.sha256, args.recibos)))
