export type Persona = {
  emp_id: string
  alias: string
  area: string
}

export type Perfil = Persona & { rol: "empleado" | "supervisor" | "rh" }

export type Saldo = Persona & {
  anios: number
  derecho: number
  aprobados: number
  saldo: number
}

type Infonavit = { estado: "documentado", retenido: string } | { estado: "suspendido" | "sin-desglose" }
type CreditoNomina = { emp_id: string, desde: string, hasta: string, tipo: string, retenido: string }

export type Recibo = {
  corte?: string
  emp_id: string
  periodo_id: string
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
  infonavit?: Infonavit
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

type Indicadores = {
  empleados: number
  deposito: string
  neto_q23: string
  neto_q24: string
  pendientes: number
  actualizado: string | null
}

export type Vistas = {
  mi_perfil: Perfil
  recibos: Recibo
  creditos_nomina: CreditoNomina
  saldos: Saldo
  solicitudes: Solicitud
  resumen_rh: Indicadores
}

export class SinPerfil extends Error {}

const pestanas = [
  { id: "vacaciones", nombre: "Vacaciones" },
  { id: "nomina", nombre: "Nómina" },
] as const
export type Vista = typeof pestanas[number]["id"]

const rolVigente = (rol: string) => ["rh", "supervisor", "empleado"].includes(rol)

export function vistasPara(rol: string) {
  return rolVigente(rol) ? pestanas : []
}

export function perfilUnico(filas: Perfil[]) {
  const perfil = filas[0]
  if (filas.length !== 1 || !perfil?.emp_id || !perfil.area || !rolVigente(perfil.rol)) throw new SinPerfil()
  return perfil
}

// La base ya restringe los recibos; aquí solo se evita mostrar uno ajeno si llegara a la página.
export function reciboDe(perfil: Pick<Perfil, "rol" | "emp_id">, recibos: Recibo[], clave: string, periodo: string) {
  if (!rolVigente(perfil.rol) || (perfil.rol !== "rh" && clave !== perfil.emp_id)) return { estado: "denegado" as const }
  const recibo = recibos.find(r => r.emp_id === clave && r.periodo_id === periodo)
  return recibo ? { estado: "visible" as const, recibo } : { estado: "sin-dato" as const }
}

export function validarPadron(personas: Pick<Persona, "emp_id">[]) {
  const ids = new Set(personas.map(p => p.emp_id?.trim()))
  if (ids.size > 10 || ids.size !== personas.length || [...ids].some(id => !id)) {
    throw new Error("Padrón no conciliado. Revisa el máximo de diez personas y sus claves.")
  }
}

function centavos(valor: string) {
  if (typeof valor !== "string" || !/^\d{1,15}\.\d{2}$/.test(valor)) {
    throw new Error("Importe inválido en la conciliación.")
  }
  return BigInt(valor.replace(".", ""))
}

export function corteUnico(rows: { fecha: string }[]) {
  const fecha = rows[0]?.fecha
  if (rows.length !== 1 || typeof fecha !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(fecha) ||
      !Number.isFinite(Date.parse(fecha)) || new Date(fecha).toISOString().slice(0, 10) !== fecha) {
    throw new DetalleIncompleto()
  }
  return fecha
}

export function quincena(id: string, corte?: string) {
  if (!/^[1-9]\d{3}-Q(0[1-9]|1\d|2[0-4])$/.test(id)) throw new Error("Identificador de quincena inválido.")
  const [anio, corto] = id.split("-")
  const numero = Number(corto.slice(1))
  const mes = Math.ceil(numero / 2)
  const prefijo = `${anio}-${String(mes).padStart(2, "0")}-`
  const primera = numero % 2 === 1
  const desde = prefijo + (primera ? "01" : "16")
  const hasta = primera ? prefijo + "15" : new Date(Date.UTC(Number(anio), mes, 0)).toISOString().slice(0, 10)
  return { id, corto, desde, hasta, tipo: !corte ? "Sin corte documentado" : hasta > corte ? "Proyección" : "Simulación" }
}

export function periodosDe(recibos: Recibo[]) {
  return [...new Set(recibos.map(r => r.periodo_id))].sort().map(id => quincena(id))
}

function conInfonavit(recibo: Recibo, creditos: CreditoNomina[]): Recibo {
  const { desde, hasta } = quincena(recibo.periodo_id)
  const vigentes = creditos.filter(c => c.emp_id === recibo.emp_id && c.desde <= hasta && c.hasta >= desde)
  if (!vigentes.length) return recibo
  const [credito] = vigentes
  // Sin un único documento que cubra exactamente el periodo, no repartir ni sumar importes.
  if (vigentes.length !== 1 || credito.desde !== desde || credito.hasta !== hasta) {
    return { ...recibo, infonavit: { estado: "sin-desglose" } }
  }
  const monto = centavos(credito.retenido)
  if (credito.tipo === "Suspensión") {
    if (monto !== 0n) throw new Error("Retención incompatible con la suspensión.")
    return { ...recibo, infonavit: { estado: "suspendido" } }
  }
  if (!["Cuota", "Porcentaje", "Factor"].includes(credito.tipo)) throw new Error("Modalidad de retención inválida.")
  return { ...recibo, infonavit: { estado: "documentado", retenido: credito.retenido } }
}

function validarRecibos(recibos: Recibo[], personas: Persona[], resumen?: Indicadores) {
  const periodos = periodosDe(recibos)
  const [primera, segunda] = periodos
  if (periodos.length !== 2 || primera.desde.slice(0, 7) !== segunda.desde.slice(0, 7)) {
    throw new Error("Se requieren ambas quincenas del mismo mes.")
  }
  const areas = new Map(personas.map(p => [p.emp_id, p.area]))
  const pares = new Map<string, Map<string, Recibo>>()
  let ordinaria = 0n, cierre = 0n
  for (const r of recibos) {
    const par = pares.get(r.emp_id) ?? new Map<string, Recibo>()
    if (!r.emp_id || !r.area || par.has(r.periodo_id) || areas.get(r.emp_id) !== r.area) {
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
    if (r.periodo_id === primera.id) ordinaria += neto
    else cierre += neto
    par.set(r.periodo_id, r)
    pares.set(r.emp_id, par)
  }
  if (pares.size > 10 || pares.size !== areas.size) throw new Error("Lote incompleto.")
  for (const par of pares.values()) {
    const a = par.get(primera.id), b = par.get(segunda.id)
    if (!a || !b || a.area !== b.area || a.mensual !== b.mensual ||
        centavos(a.gravado) + centavos(b.gravado) !== centavos(a.mensual)) {
      throw new Error("Quincenas incompatibles.")
    }
  }
  // Los alias históricos de resumen_rh corresponden a Qordinaria y Qextra del corte.
  if (resumen && (centavos(resumen.neto_q23) !== ordinaria || centavos(resumen.neto_q24) !== cierre ||
      centavos(resumen.deposito) !== ordinaria + cierre)) throw new Error("Resumen sin conciliar.")
  return recibos.sort((a, b) => a.emp_id.localeCompare(b.emp_id))
}

export class DetalleIncompleto extends Error {
  name = "DetalleIncompleto"
}

// resumen_rh se obtiene en paralelo. Descarta también cortes mezclados si una
// solicitud cambió entre lecturas. SQL devuelve NULL para MAX sin filas.
function validarActividad(resumen: Indicadores, saldos: Saldo[], solicitudes: Solicitud[]) {
  const areas = new Map(saldos.map(s => [s.emp_id, s.area]))
  const folios = new Set<string>()
  let pendientes = 0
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
  if (resumen.pendientes !== pendientes || resumen.actualizado !== actualizado) throw new DetalleIncompleto()
}

export async function leerVistas(
  leer: <T extends keyof Vistas>(vista: T, empId?: string) => Promise<Vistas[T][]>
) {
  const perfil = perfilUnico(await leer("mi_perfil"))
  const rh = perfil.rol === "rh"
  const titular = rh ? undefined : perfil.emp_id
  const [saldos, recibos, solicitudes, resumen, creditos] = await Promise.all([
    leer("saldos", titular),
    leer("recibos", titular),
    leer("solicitudes", titular),
    rh ? leer("resumen_rh") : [],
    leer("creditos_nomina", titular),
  ])
  // RLS define el alcance. Si las vistas no concuerdan, descartar la lectura completa.
  const autorizado = (p: Pick<Persona, "area" | "emp_id">) => rh || (p.area === perfil.area && p.emp_id === perfil.emp_id)
  if (saldos.some(p => !autorizado(p)) || solicitudes.some(p => !autorizado(p)) || recibos.some(r => !autorizado(r)) ||
      creditos.some(c => !saldos.some(s => s.emp_id === c.emp_id))) {
    throw new SinPerfil()
  }
  validarRecibos(recibos, rh ? saldos : [perfil], rh ? resumen[0] : undefined)
  saldos.sort((a, b) => a.emp_id.localeCompare(b.emp_id))
  const propio = saldos.find((s) => s.emp_id === perfil.emp_id)
  if (!propio || saldos.some(s => !Number.isInteger(s.saldo)) ||
      new Set(saldos.map(s => s.emp_id)).size !== saldos.length || (rh && (resumen.length !== 1 || resumen[0].empleados !== saldos.length))) {
    throw new Error("El perfil y los saldos no coinciden.")
  }

  if (rh) validarActividad(resumen[0], saldos, solicitudes)
  solicitudes.sort((a, b) => {
    const pendiente = Number(b.estado === "Pendiente") - Number(a.estado === "Pendiente")
    return pendiente || b.actualizado.localeCompare(a.actualizado)
  })
  return {
    modo: "personal" as const, perfil, propio, saldos, recibos: recibos.map(r => conInfonavit(r, creditos)), solicitudes, leido: Date.now(),
  }
}

export type Lectura = Awaited<ReturnType<typeof leerVistas>> & { corte: string }
export type Panel = Lectura
