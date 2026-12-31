import { pedir } from "../lib/portal"

import { DetalleIncompleto, SinPerfil, validarPadron, type Lectura, type Perfil } from "./panel"
import { mensajeVacaciones, validarCalendario } from "./vacaciones"
export * from "./panel"

export async function leerPanel(signal: AbortSignal) {
  const { data, status } = await pedir<Lectura>("panel", signal)
  if (status === 403) throw new SinPerfil()
  if (status === 409) throw new DetalleIncompleto()
  if (!data) throw new Error("No se pudo leer el panel.")
  // La antigüedad se mide con el reloj de este equipo, no con el del servidor.
  const panel = { ...data, recibos: data.recibos.map(r => ({ ...r, corte: data.corte })), leido: Date.now() }
  validarPadron(panel.saldos)
  return panel
}

export type Cambio =
  | { inicio: string, fin: string }
  | { folio: string, aprobar: boolean, motivo: string }

// Devuelve el motivo del rechazo para mostrarlo junto a la decisión, o null si se guardó.
export type Operaciones = {
  guardar: (cambio: Cambio) => Promise<string | null>
  ocupado: boolean
}

// Una falla del calendario solo debe impedir nuevas solicitudes, no la lectura del panel.
export async function leerCalendario(signal: AbortSignal) {
  try {
    const { data, error } = await pedir("calendario_vacaciones", AbortSignal.any([signal, AbortSignal.timeout(4000)]), {})
    return error ? null : validarCalendario(data)
  } catch {
    return null
  }
}

export async function registrar(cambio: Cambio, titular: Perfil) {
  // A stale tab may still display another personnel assignment. Never submit its draft after reassignment.
  const { data: actual, error: errorPerfil } = await pedir<Perfil[]>("mi_perfil", AbortSignal.timeout(4000))
  if (errorPerfil || !actual || actual.length!==1 || actual[0].emp_id!==titular.emp_id ||
      actual[0].area!==titular.area || actual[0].rol!==titular.rol) {
    return "No pudimos confirmar el perfil. Vuelve a revisar antes de enviar."
  }
  const espera = AbortSignal.timeout(10000)
  const { data, error } = await ("folio" in cambio
    ? pedir("resolver_solicitud_vacaciones", espera, {
      p_sol_id: cambio.folio,
      p_aprobar: cambio.aprobar,
      p_motivo: cambio.motivo.trim(),
    })
    : pedir("solicitar_vacaciones", espera, { p_inicio: cambio.inicio, p_fin: cambio.fin }))
  if (error) {
    const mensaje = mensajeVacaciones(error, "folio" in cambio ? undefined : cambio)
    if (mensaje) return mensaje
  }
  if (error || typeof data !== "string" || ("folio" in cambio && data !== cambio.folio)) {
    throw new Error("Sin confirmación")
  }
  return null
}
