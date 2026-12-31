import type { Perfil, Solicitud } from "./panel"

export type CalendarioVacaciones = { desde: string, hasta: string, festivos: string[] }

// Solo RH decide y nunca resuelve su propia solicitud.
export function puedeResolver(perfil: Perfil, fila: Solicitud) {
  return perfil.rol === "rh" && fila.estado === "Pendiente" && fila.emp_id !== perfil.emp_id
}

// Qué sigue con una solicitud pendiente, visto por quien consulta la lista.
export function seguimiento(perfil: Perfil, fila: Solicitud) {
  if (fila.estado !== "Pendiente") return null
  if (!puedeResolver(perfil, fila)) return "En revisión"
  return fila.validacion === "Viable" ? "Por resolver" : "No aprobable"
}

const noAprobable = new Map([
  ["Antigüedad", "Aún no se cumple el primer año de antigüedad."],
  ["Sin saldo", "El saldo disponible no alcanza para esas fechas."],
  ["Solapada", "Las fechas coinciden con otra solicitud aprobada o pendiente."],
  ["Cobertura", "Aprobarla dejaría al grupo sin la cobertura mínima."],
  ["Revisar fechas", "Las fechas quedan fuera del periodo disponible."],
  ["Cambió el calendario", "Cambió el calendario y los días hábiles ya no coinciden."],
])

// El diagnóstico lo calcula el servidor; aquí solo se explica por qué no se puede aprobar.
export function explicarValidacion(validacion: string) {
  if (validacion === "Viable") return null
  return noAprobable.get(validacion) ?? "La validación del servidor no permite aprobarla."
}

// Fecha civil de la operación (Ciudad de México), sin depender de la zona del navegador.
export function hoyCivil(ahora = new Date(), zona = "America/Mexico_City") {
  return new Intl.DateTimeFormat("en-CA", { timeZone: zona, year: "numeric", month: "2-digit", day: "2-digit" }).format(ahora)
}

export function avancePeriodo(inicio: string, fin: string, hoy: string) {
  if (fin < hoy) return "terminado" as const
  if (inicio < hoy) return "iniciado" as const
  return null
}

export const estados = { Pendiente: "Pendientes", Aprobada: "Aprobadas", Rechazada: "Rechazadas", Todas: "Todas" } as const
export type Estado = keyof typeof estados

export const porEstado = (filas: Solicitud[], estado: Estado) => estado === "Todas" ? filas : filas.filter(s => s.estado === estado)

export function fechaCivil(dia: unknown): dia is string {
  return typeof dia === "string" && /^\d{4}-\d{2}-\d{2}$/.test(dia) && !dia.startsWith("0000") &&
    Number.isFinite(Date.parse(dia)) && new Date(dia).toISOString().slice(0, 10) === dia
}

export function validarCalendario(dato: unknown): CalendarioVacaciones | null {
  if (!dato || typeof dato !== "object" || Array.isArray(dato)) return null
  const { desde, hasta, festivos } = dato as Partial<CalendarioVacaciones>
  if (!fechaCivil(desde) || !fechaCivil(hasta) || desde > hasta || !Array.isArray(festivos) ||
      festivos.some(dia => !fechaCivil(dia) || dia < desde || dia > hasta) ||
      new Set(festivos).size !== festivos.length) return null
  return { desde, hasta, festivos }
}

const fueraDePeriodo = "Revisa las fechas. Deben estar dentro del periodo disponible y en orden."
const sinHabiles = "El periodo debe incluir al menos un día hábil. Elige un día de lunes a viernes que no sea festivo."

const festivoUnico = "Es un día festivo. Elige un día hábil."

export function validarPeriodo(calendario: CalendarioVacaciones, inicio: string, fin: string) {
  if (!fechaCivil(inicio) || !fechaCivil(fin) || inicio < calendario.desde || fin > calendario.hasta) return fueraDePeriodo
  if (fin < inicio) return "La fecha final debe ser igual o posterior al inicio."
  const festivos = new Set(calendario.festivos)
  const ultimo = Date.parse(fin)
  // Las fechas civiles ISO se recorren en UTC, sin depender de la zona del navegador.
  for (let t = Date.parse(inicio); t <= ultimo; t += 86400000) {
    const dia = new Date(t)
    if (dia.getUTCDay() % 6 && !festivos.has(dia.toISOString().slice(0, 10))) return null
  }
  if (inicio === fin && festivos.has(inicio)) return festivoUnico
  if (!calendario.festivos.some(dia => dia >= inicio && dia <= fin)) {
    return "Es fin de semana. Incluye al menos un día hábil de lunes a viernes."
  }
  return sinHabiles
}

const rechazos = new Map([
  ["Revisar fechas", fueraDePeriodo],
  ["Antigüedad", "Aún no se cumple el primer año de antigüedad."],
  ["Sin días hábiles", sinHabiles],
  ["Sin saldo", "El saldo disponible no alcanza para esas fechas."],
  ["Solapada", "Las fechas coinciden con otra solicitud aprobada o pendiente."],
  ["Cobertura", "Esas fechas quedarían sin la cobertura mínima. Elige otras fechas."],
  ["El folio ya tiene resolución", "Otro responsable ya resolvió la solicitud."],
])

const etiquetas = ["QL_VAC_DAYS_CHANGED", "QL_VAC_RANGE", "QL_VAC_NO_WORKDAYS"]

// El texto de un error de base puede nombrar tablas o restricciones: solo salen los rechazos conocidos.
export function errorPublico(error: { code?: string, details?: string | null, message?: string } | null) {
  const { code = "", details, message = "" } = error ?? {}
  return {
    code: /^\w{5,8}$/.test(code) ? code : "",
    details: details && etiquetas.includes(details) ? details : null,
    message: rechazos.has(message) ? message : "",
  }
}

export function mensajeVacaciones(error: { code: string, details?: string | null, message: string }, periodo?: { inicio: string, fin: string }) {
  if (error.code === "42501") return "Tu perfil no tiene permiso para realizar este cambio."
  if (error.code !== "23514") return null
  if (error.details === "QL_VAC_DAYS_CHANGED") {
    return "Cambió el calendario. La solicitud queda pendiente, sin descontar días. Recházala con motivo para que se vuelva a solicitar."
  }
  if (error.details === "QL_VAC_RANGE") return fueraDePeriodo
  if (error.details === "QL_VAC_NO_WORKDAYS") {
    // A single weekday with zero working days can only be a calendar holiday.
    if (periodo && periodo.inicio === periodo.fin && fechaCivil(periodo.inicio) && new Date(periodo.inicio).getUTCDay() % 6) return festivoUnico
    return sinHabiles
  }
  // Al resolver no hay fechas que elegir: quien decide solo puede rechazar con motivo.
  if (!periodo && error.message === "Cobertura") return "Aprobarla dejaría esas fechas sin la cobertura mínima. Recházala con motivo."
  return rechazos.get(error.message) ?? "No se autorizó el cambio. Revisa los datos."
}
