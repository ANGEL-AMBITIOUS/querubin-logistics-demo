//! TSV sin cabecera, una sola fecha de corte, filas en cualquier orden.
//! E clave derecho saldo_sql | S clave folio estado días | C clave folio días
//! La extracción incluye solo cierres con ciclo <= corte < ciclo + 1 año.
use std::collections::{BTreeMap, HashSet};
use std::io;
use std::process::ExitCode;

type Error = (usize, &'static str);

#[derive(Default)]
struct Cuenta {
    empleado: Option<(usize, i32, i32)>,
    movimiento: usize,
    usados: i32,
}

fn dias(texto: &str, linea: usize) -> Result<i32, Error> {
    if !texto.bytes().all(|b| b.is_ascii_digit()) {
        return Err((linea, "días inválidos"));
    }
    texto.parse().map_err(|_| (linea, "días fuera de rango"))
}

fn verificar(tsv: &str) -> Result<String, Error> {
    let mut cuentas = BTreeMap::<&str, Cuenta>::new();
    let mut folios = HashSet::new();
    let mut cierres = 0;
    for (i, fila) in tsv.lines().enumerate() {
        let linea = i + 1;
        let campos: Vec<_> = fila.split('\t').collect();
        let [tipo, clave, datos @ ..] = campos.as_slice() else {
            return Err((linea, "formato inválido"));
        };
        if clave.is_empty() || !clave.bytes().all(|b| b.is_ascii_alphanumeric()) {
            return Err((linea, "clave inválida"));
        }
        let cuenta = cuentas.entry(clave).or_default();
        let (folio, descontar, cantidad) = match (*tipo, datos) {
            ("E", [derecho, saldo]) => {
                if cuenta.empleado.is_some() {
                    return Err((linea, "empleado duplicado"));
                }
                cuenta.empleado = Some((linea, dias(derecho, linea)?, dias(saldo, linea)?));
                continue;
            }
            ("S", [folio, estado, cantidad]) => {
                let descontar = match *estado {
                    "Aprobada" => true,
                    "Pendiente" | "Rechazada" => false,
                    _ => return Err((linea, "estado inválido")),
                };
                (folio, descontar, cantidad)
            }
            ("C", [folio, cantidad]) => {
                cierres += 1;
                (folio, true, cantidad)
            }
            _ => return Err((linea, "formato inválido")),
        };
        if folio.is_empty() || folio.trim() != *folio || folio.contains(char::is_control) {
            return Err((linea, "folio inválido"));
        }
        // Las solicitudes y los cierres tienen claves primarias independientes.
        if !folios.insert((*tipo, *folio)) {
            return Err((linea, "folio duplicado"));
        }
        let n = dias(cantidad, linea)?;
        if n == 0 {
            return Err((linea, "movimiento sin días"));
        }
        cuenta.movimiento = linea;
        if descontar {
            cuenta.usados = cuenta
                .usados
                .checked_add(n)
                .ok_or((linea, "desborde de días"))?;
        }
    }
    if cuentas.is_empty() {
        return Err((1, "lote vacío"));
    }
    for cuenta in cuentas.values() {
        let Some((linea, derecho, observado)) = cuenta.empleado else {
            return Err((cuenta.movimiento, "movimiento sin empleado"));
        };
        if cuenta.usados > derecho {
            return Err((linea, "el consumo excede el derecho"));
        }
        if derecho - cuenta.usados != observado {
            return Err((linea, "el saldo SQL difiere del calculado"));
        }
    }
    let empleados = cuentas.len();
    let solicitudes = folios.len() - cierres;
    Ok(format!(
        "OK empleados={empleados} solicitudes={solicitudes} cierres={cierres}"
    ))
}

fn main() -> ExitCode {
    let resultado = io::read_to_string(io::stdin())
        .map_err(|_| (1, "no se pudo leer el TSV en UTF-8"))
        .and_then(|tsv| verificar(&tsv));
    match resultado {
        Ok(resumen) => {
            println!("{resumen}");
            ExitCode::SUCCESS
        }
        Err((linea, causa)) => {
            eprintln!("Error en línea {linea} — {causa}");
            ExitCode::FAILURE
        }
    }
}
