import { getSupabase } from "../lib/supabase"

import { validarPadron, fechaCDMX, vigencia } from "../lib/pulso"
import { leerVistas, type Perfil, type Vistas } from "./panel"
import { mensajeVacaciones, validarCalendario } from "./vacaciones"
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

// Una falla del calendario solo debe impedir nuevas solicitudes, no la lectura del panel.
export async function leerCalendario(signal: AbortSignal) {
  try {
    const cliente = getSupabase()
    const { data, error } = await cliente.rpc("calendario_vacaciones")
      .abortSignal(AbortSignal.any([signal, AbortSignal.timeout(4000)]))
    return error ? null : validarCalendario(data)
  } catch {
    return null
  }
}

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
  if (error) {
    const mensaje = mensajeVacaciones(error, "folio" in cambio ? undefined : cambio)
    if (mensaje) return mensaje
  }
  if (error || typeof data !== "string" || ("folio" in cambio && data !== cambio.folio)) {
    throw new Error("Sin confirmación")
  }
  return null
}
