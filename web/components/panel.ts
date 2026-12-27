export type Persona = {
  emp_id: string
  alias: string
  area: string
}

export type Perfil = Persona & { rol: "empleado" | "supervisor" | "rh" }

export type Saldo = Persona & {
  ingreso: string
  anios: number
  derecho: number
  aprobados: number
  saldo: number
}

export type Recibo = {
  emp_id: string
  periodo_id: "2026-Q23" | "2026-Q24"
  area: string
  sueldo: string
  aguinaldo: string
  prima: string
  vales: string
  gravado: string
  mensual: string
  isr_bruto: string
  subsidio: string
  isr: string
  sbc: string
  cotizados: number
  imss: string
  neto: string
}

export type Solicitud = Persona & {
  sol_id: string
  inicio: string
  fin: string
  estado: "Aprobada" | "Rechazada" | "Pendiente"
  dias: number
  validacion: string
  motivo: string | null
  actualizado: string
}

export type Certificado = Persona & {
  folio: string
  curso: string
  norma: string
  horas: number
  vence: string
  restan: number
  alerta: "Vencida" | "Por vencer" | "Vigente"
}

type Indicadores = {
  empleados: number
  deposito: string
  neto_q23: string
  neto_q24: string
  pendientes: number
  alertas: number
  horas: number | null
  actualizado: string | null
}

export type Cobertura = {
  area: string
  fecha: string
  plantilla: number
  ausentes: number
  presentes: number
  minimo: number
  margen: number
}

type Prioridad = {
  prioridad: number
  tipo: "DC-3" | "Vacaciones"
  folio: string
  emp_id: string
  area: string
  fecha: string
  detalle: string
}

export type Vistas = {
  mi_perfil: Perfil | { rol: "nomina", emp_id: null, alias: string, area: null }
  recibos: Recibo
  bases_nomina: Pick<Persona, "emp_id">
  saldos: Saldo
  solicitudes: Solicitud
  certificados: Certificado
  cobertura: Cobertura
  dias_festivos: { fecha: string }
  resumen_rh: Indicadores
  cola_rh: Prioridad
}

export class SinPerfil extends Error {}

function centavos(valor: string) {
  if (typeof valor !== "string" || !/^\d{1,15}\.\d{2}$/.test(valor)) {
    throw new Error("Importe inválido en la conciliación.")
  }
  return BigInt(valor.replace(".", ""))
}

function validarRecibos(recibos: Recibo[], personas?: Persona[], resumen?: Indicadores) {
  const areas = new Map(personas?.map(p => [p.emp_id, p.area]))
  const pares = new Map<string, Map<string, Recibo>>()
  let q23 = 0n, q24 = 0n
  for (const r of recibos) {
    const par = pares.get(r.emp_id) ?? new Map<string, Recibo>()
    if (!r.emp_id || !r.area || !["2026-Q23", "2026-Q24"].includes(r.periodo_id) ||
        par.has(r.periodo_id) || (personas && areas.get(r.emp_id) !== r.area)) {
      throw new Error("Clave, área o quincena sin correspondencia.")
    }
    // Los vales son una prestación separada y nunca aumentan el depósito.
    centavos(r.vales)
    centavos(r.sbc)
    const isr = centavos(r.isr)
    const neto = centavos(r.neto)
    if (centavos(r.isr_bruto) - centavos(r.subsidio) !== isr ||
        centavos(r.sueldo) + centavos(r.aguinaldo) + centavos(r.prima) - isr - centavos(r.imss) !== neto) {
      throw new Error("Diferencia en el ISR o el depósito.")
    }
    if (r.periodo_id === "2026-Q23") q23 += neto
    else q24 += neto
    par.set(r.periodo_id, r)
    pares.set(r.emp_id, par)
  }
  if (pares.size > 10 || (personas && pares.size !== areas.size)) throw new Error("Lote incompleto.")
  for (const par of pares.values()) {
    const a = par.get("2026-Q23"), b = par.get("2026-Q24")
    if (!a || !b || a.area !== b.area || a.mensual !== b.mensual ||
        centavos(a.gravado) + centavos(b.gravado) !== centavos(a.mensual)) {
      throw new Error("Quincenas incompatibles.")
    }
  }
  if (resumen && (centavos(resumen.neto_q23) !== q23 || centavos(resumen.neto_q24) !== q24 ||
      centavos(resumen.deposito) !== q23 + q24)) throw new Error("Resumen sin conciliar.")
  return recibos.sort((a, b) => a.emp_id.localeCompare(b.emp_id))
}

export class DetalleIncompleto extends Error {
  name = "DetalleIncompleto"
}

// resumen_rh se obtiene en paralelo. Descarta también cortes mezclados si una
// solicitud cambió entre lecturas. SQL devuelve NULL para SUM y MAX sin filas.
function validarActividad(resumen: Indicadores, saldos: Saldo[], solicitudes: Solicitud[], certificados: Certificado[]) {
  const areas = new Map(saldos.map(s => [s.emp_id, s.area]))
  const folios = new Set<string>()
  let pendientes = 0, alertas = 0, horas = 0
  let actualizado: string | null = null
  for (const s of solicitudes) {
    if (!s.sol_id?.trim() || folios.has(s.sol_id) || areas.get(s.emp_id) !== s.area ||
        !["Aprobada","Rechazada","Pendiente"].includes(s.estado) || !Number.isFinite(Date.parse(s.actualizado))) {
      throw new DetalleIncompleto()
    }
    folios.add(s.sol_id)
    if (s.estado === "Pendiente") pendientes++
    // Ambas vistas de PostgREST devuelven timestamptz en la misma zona.
    if (!actualizado || Date.parse(s.actualizado) > Date.parse(actualizado)) actualizado = s.actualizado
  }
  folios.clear()
  for (const c of certificados) {
    if (!c.folio?.trim() || folios.has(c.folio) || areas.get(c.emp_id) !== c.area ||
        !Number.isSafeInteger(c.horas) || c.horas <= 0 || !Number.isInteger(c.restan) ||
        c.alerta !== (c.restan < 0 ? "Vencida" : c.restan <= 30 ? "Por vencer" : "Vigente")) {
      throw new DetalleIncompleto()
    }
    folios.add(c.folio)
    horas += c.horas
    if (c.alerta !== "Vigente") alertas++
  }
  if (resumen.pendientes !== pendientes || resumen.alertas !== alertas ||
      resumen.horas !== (certificados.length ? horas : null) || resumen.actualizado !== actualizado) {
    throw new DetalleIncompleto()
  }
}

export function puedeResolver(perfil: Perfil, fila: Solicitud) {
  return fila.estado === "Pendiente" && fila.emp_id !== perfil.emp_id && (
    perfil.rol === "rh" || (perfil.rol === "supervisor" && perfil.area === fila.area)
  )
}

export async function leerVistas(
  leer: <T extends keyof Vistas>(vista: T) => Promise<Vistas[T][]>
) {
  const perfiles = await leer("mi_perfil")
  if (perfiles.length !== 1) throw new SinPerfil()
  const perfil = perfiles[0]
  if (perfil.rol === "nomina") {
    if (perfil.emp_id !== null || perfil.area !== null) throw new SinPerfil()
    // Fetch authorized IDs only. Nine full pairs can also mean one employee is entirely missing.
    const [filas, bases] = await Promise.all([leer("recibos"), leer("bases_nomina")])
    const claves = new Set(bases.map(b => b.emp_id))
    if (!claves.size || claves.size > 10 || claves.size !== bases.length ||
        bases.some(b => !b.emp_id?.trim()) || filas.length !== claves.size * 2 ||
        filas.some(r => !claves.has(r.emp_id))) throw new Error("Lote incompleto.")
    const recibos = validarRecibos(filas)
    return { modo: "nomina" as const, perfil, recibos, leido: Date.now() }
  }
  if (!perfil.emp_id || !perfil.area || !["rh", "supervisor", "empleado"].includes(perfil.rol)) {
    throw new SinPerfil()
  }
  const rh = perfil.rol === "rh"
  const [saldos, recibos, solicitudes, certificados, cobertura, festivos, resumen, cola] = await Promise.all([
    leer("saldos"),
    leer("recibos"),
    leer("solicitudes"),
    leer("certificados"),
    perfil.rol === "empleado" ? [] : leer("cobertura"),
    perfil.rol === "empleado" ? [] : leer("dias_festivos"),
    rh ? leer("resumen_rh") : [],
    rh ? leer("cola_rh") : [],
  ])
  // RLS define el alcance. Si las vistas no concuerdan, descartar la lectura completa.
  const autorizado = (p: Persona) => rh || (p.area === perfil.area &&
    (perfil.rol === "supervisor" || p.emp_id === perfil.emp_id))
  if (saldos.some(p => !autorizado(p)) || solicitudes.some(p => !autorizado(p)) ||
      certificados.some(p => !autorizado(p)) || cobertura.some(c => !rh && c.area !== perfil.area) ||
      recibos.some(r => !rh && (r.emp_id !== perfil.emp_id || r.area !== perfil.area))) {
    throw new SinPerfil()
  }
  validarRecibos(recibos, rh ? saldos : [perfil], rh ? resumen[0] : undefined)
  saldos.sort((a, b) => a.emp_id.localeCompare(b.emp_id))
  const propio = saldos.find((s) => s.emp_id === perfil.emp_id)
  if (!propio || saldos.some(s => !Number.isInteger(s.saldo)) ||
      new Set(saldos.map(s => s.emp_id)).size !== saldos.length || (rh && (resumen.length !== 1 || resumen[0].empleados !== saldos.length))) {
    throw new Error("El perfil y los saldos no coinciden.")
  }

  if (rh) validarActividad(resumen[0], saldos, solicitudes, certificados)
  solicitudes.sort((a, b) => {
    const pendiente = Number(b.estado === "Pendiente") - Number(a.estado === "Pendiente")
    return pendiente || b.actualizado.localeCompare(a.actualizado)
  })
  certificados.sort((a, b) => a.restan - b.restan)
  cobertura.sort((a, b) => a.fecha.localeCompare(b.fecha) || a.area.localeCompare(b.area, "es-MX"))
  return {
    modo: "personal" as const, perfil, propio, saldos, recibos, solicitudes, certificados, cobertura,
    festivos, resumen: resumen.at(0), cola, leido: Date.now(),
  }
}

export type Lectura = Awaited<ReturnType<typeof leerVistas>>
export type Panel = Extract<Lectura, { modo: "personal" }>
