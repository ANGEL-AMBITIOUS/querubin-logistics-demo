export type CalendarioVacaciones = { desde: string, hasta: string, festivos: string[] }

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
  ["Cobertura", "El área quedaría sin cobertura. Elige otras fechas."],
  ["El folio ya tiene resolución", "Otro responsable ya resolvió la solicitud."],
])

export function mensajeVacaciones(error: { code: string, details?: string | null, message: string }, periodo?: { inicio: string, fin: string }) {
  if (error.code === "42501") return "Tu perfil no tiene permiso para esta operación."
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
  return rechazos.get(error.message) ?? "No se autorizó el cambio. Revisa los datos."
}
