use std::io::Write;
use std::process::{Command, Output, Stdio};

fn ejecutar(tsv: &str) -> Output {
    let mut hijo = Command::new(env!("CARGO_BIN_EXE_control-saldos"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    hijo.stdin
        .take()
        .unwrap()
        .write_all(tsv.as_bytes())
        .unwrap();
    hijo.wait_with_output().unwrap()
}

fn rechaza(tsv: &str, causa: &str) {
    let salida = ejecutar(tsv);
    assert_eq!(salida.status.code(), Some(1), "{tsv}");
    assert!(salida.stdout.is_empty());
    let error = String::from_utf8(salida.stderr).unwrap();
    assert!(error.contains(causa), "{tsv} -> {error}");
}

#[test]
fn reconstruye_por_persona_sin_depender_del_orden() {
    let tsv = "C\tQ1\tV-1\t2\n\
               S\tQ1\tS-1\tAprobada\t3\n\
               E\tQ2\t0\t0\n\
               S\tQ2\tS-2\tRechazada\t4\n\
               S\tQ1\tS-3\tPendiente\t5\n\
               E\tQ1\t12\t7\n";
    let salida = ejecutar(tsv);
    assert!(salida.status.success(), "{salida:?}");
    assert_eq!(salida.stdout, b"OK empleados=2 solicitudes=3 cierres=1\n");
    assert!(salida.stderr.is_empty());
}

#[test]
fn una_diferencia_no_se_compensa_con_otra_persona_y_se_recupera() {
    rechaza("E\tQ1\t3\t2\nE\tQ2\t3\t3\nC\tQ2\tV\t1", "línea 1");
    assert!(ejecutar("E\tQ1\t3\t3\nE\tQ2\t3\t2\nC\tQ2\tV\t1")
        .status
        .success());
}

#[test]
fn rechaza_claves_repetidas_y_movimientos_sin_titular() {
    rechaza("E\tQ1\t1\t1\nE\tQ1\t1\t1", "duplicado");
    rechaza("E\tQ1\t2\t0\nC\tQ1\tV\t1\nC\tQ1\tV\t1", "duplicado");
    rechaza(
        "E\tQ1\t2\t2\nE\tQ2\t3\t3\nS\tQ1\tP\tPendiente\t1\nS\tQ2\tP\tRechazada\t2",
        "duplicado",
    );
    rechaza("E\tQ1\t2\t2\nC\tQ2\tV\t1", "sin empleado");
    rechaza("E\tQ1\t2\t2\nS\tQ2\tP\tPendiente\t1", "sin empleado");
}

#[test]
fn bloquea_formatos_ambiguos_y_estados_ajenos_al_contrato() {
    rechaza("", "vacío");
    rechaza("E\tA-1\t3\t3", "clave");
    rechaza("E\tQ1\t3\t3\t4", "formato");
    rechaza("E\tQ1\t3\t3\nS\tQ1\tX\tCancelada\t1", "estado");
    rechaza("E\tQ1\t3\t2\nC\tQ1\t \t1", "folio");
    for dias in ["0", "-1", "+1", "1.5", "2147483648"] {
        rechaza(&format!("E\tQ1\t3\t3\nS\tQ1\tX\tRechazada\t{dias}"), "días");
    }
}

#[test]
fn conserva_el_limite_entero_y_no_admite_sobregiros_ni_desbordes() {
    let lleno = "E\tQ1\t2147483647\t0\nC\tQ1\tV\t2147483647";
    assert!(ejecutar(lleno).status.success());
    rechaza(&format!("{lleno}\nS\tQ1\tX\tAprobada\t1"), "desborde");
    rechaza("E\tQ1\t1\t0\nC\tQ1\tV\t2", "excede");
}
