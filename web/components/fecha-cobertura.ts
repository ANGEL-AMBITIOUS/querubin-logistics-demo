import { calendarioLaboral, fechaCDMX } from "../lib/pulso"
import { fechaCivil } from "./vacaciones"

export function fechaCobertura(fechas: string[], seleccion: string, festivos: { fecha: string }[]) {
  const hoy = fechaCDMX()
  // Un festivo sin turno no tendrá fila de cobertura. Solo el catálogo acredita ese descanso.
  const feriados = new Set(festivos.map(d => d.fecha).filter(fechaCivil))
  const dias = [...new Set([...fechas, ...feriados])].filter(d => d !== hoy).sort()
  const fecha = dias.includes(seleccion) ? seleccion : hoy
  const opciones = dias.map(d => ({ dia: d, festivo: feriados.has(d) }))
  const { festivo, finSemana } = calendarioLaboral(fecha, festivos)
  const cierre = festivo ? "Día festivo" : finSemana ? "Fin de semana" : null
  const descanso = cierre && (fechas.length
    ? `${cierre}. Elige un día hábil para revisar la cobertura.`
    : `${cierre}. No hay fechas de cobertura disponibles.`)
  return { fecha, hoy, descanso, opciones }
}
