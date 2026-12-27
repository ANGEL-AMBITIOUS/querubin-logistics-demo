import { getSupabase } from "../lib/supabase"

import { validarPadron, fechaCDMX, vigencia } from "../lib/pulso"
import { leerVistas, type Perfil, type Vistas } from "./panel"
export * from "./panel"

export async function leerPanel(signal: AbortSignal) {
  const cliente = getSupabase()
  async function leer<T extends keyof Vistas>(vista: T): Promise<Vistas[T][]> {
    const columnas = vista === "bases_nomina" ? "emp_id" : vista === "dias_festivos" ? "fecha" : "*"
    const { data, error } = await cliente.from(vista).select(columnas).abortSignal(signal)
    if (error || !data) throw new Error("No se pudo leer la vista.")
    return data as unknown as Vistas[T][]
  }

  const panel = await leerVistas(leer)
  if (panel.modo !== "personal") return panel
  validarPadron(panel.saldos)
  // Check the database snapshot before converting its date-relative display to today's CDMX date.
  const hoy = fechaCDMX(new Date(panel.leido))
  const certificados = panel.certificados.map(c => {
    const restan = vigencia(c,hoy)
    if (restan === null) throw new Error("Fecha de vigencia inválida.")
    const alerta: typeof c.alerta = restan < 0 ? "Vencida" : restan <= 30 ? "Por vencer" : "Vigente"
    return {...c, restan, alerta}
  }).sort((a,b)=>a.restan-b.restan)
  return {...panel, certificados}
}

export type Cambio =
  | { inicio: string, fin: string }
  | { folio: string, aprobar: boolean, motivo: string }

export type Operaciones = {
  guardar: (cambio: Cambio) => Promise<boolean>
  ocupado: boolean
}

const rechazos = new Map([
  ["Revisar fechas", "Selecciona fechas del 21 dic 2026 al 29 ene 2027."],
  ["Antigüedad", "Aún no se cumple el primer año de antigüedad."],
  ["Sin días hábiles", "El periodo debe incluir al menos un día hábil."],
  ["Sin saldo", "El saldo disponible no alcanza para esas fechas."],
  ["Solapada", "Las fechas coinciden con otra solicitud aprobada o pendiente."],
  ["Cobertura", "El área quedaría sin cobertura. Elige otras fechas."],
  ["El folio ya tiene resolución", "Otro responsable ya resolvió la solicitud."],
])

export async function registrar(cambio: Cambio, titular: Perfil) {
  const cliente = getSupabase()
  // A stale tab may still display another personnel assignment. Never submit its draft after reassignment.
  const { data: actual, error: errorPerfil } = await cliente.from("mi_perfil").select("emp_id,area,rol").abortSignal(AbortSignal.timeout(4000))
  if (errorPerfil || !actual || actual.length!==1 || actual[0].emp_id!==titular.emp_id ||
      actual[0].area!==titular.area || actual[0].rol!==titular.rol) {
    return "No pudimos confirmar el perfil. Vuelve a revisar antes de enviar."
  }
  const operacion = "folio" in cambio
    ? cliente.rpc("resolver_solicitud_vacaciones", {
      p_sol_id: cambio.folio,
      p_aprobar: cambio.aprobar,
      p_motivo: cambio.motivo.trim(),
    })
    : cliente.rpc("solicitar_vacaciones", { p_inicio: cambio.inicio, p_fin: cambio.fin })

  const { data, error } = await operacion.abortSignal(AbortSignal.timeout(10000))
  if (error?.code === "42501") return "Tu perfil no tiene permiso para esta operación."
  if (error?.code === "23514") {
    return rechazos.get(error.message) ?? "No se autorizó el cambio. Revisa los datos."
  }
  if (error || typeof data !== "string" || ("folio" in cambio && data !== cambio.folio)) {
    throw new Error("Sin confirmación")
  }
  return null
}
