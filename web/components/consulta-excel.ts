import { useEffect, useState } from "react"
import { getSupabase } from "../lib/supabase"
import type { Panel } from "./panel"

export type Seleccion = { clave?: string, fecha?: string, incidencia?: string, fechaSueldo?: string }
export type Filtros = {
  datos: Panel
  seleccion: Seleccion
  elegir: (cambios: Seleccion) => void
}
type Jornada = {
  clave: string, puesto: string, area: string, estado: string, turno: string, detalle: string
  ensayo: string, aplicacion: string, sd: number, sbc: number
}
type Franja = {
  area: string, minimo: number, antes: number[], despues: number[], variacion: number
  margen: number | null, cobertura: string, resultado: string
}
type Ficha = {
  clave: string, alias: string, puesto: string, area: string, ingreso: string, meses: number
  aniversario: string, sd: number, sd_alta: number, derecho: number, tomados: number
  reservados: number, saldo: number, dias_aguinaldo: number, dias_ejercicio: number
  dias_corte: number, dias_proyectados: number, aguinaldo_corte: number, aguinaldo_proyectado: number
  fecha_sueldo: string, sueldo: number | null, estado_sueldo: string, sd_idse: number | null
}
type Mes = {
  mes: string, recibos: number, bruto: number | null, isr: number | null, imss: number | null,
  vivienda: number | null, otros: number | null, neto: number | null, diferencia: number | null
  dias: number | null, sd_idse: number | null, control: string, origen: string
}
type Parametro = {
  clave: string, valor: number | null, texto: string | null, fecha: string | null
  concepto: string, fuente: string, vigencia: string, origen: string
}
export type Registro = Record<string,string | number | null>
export type Consulta = {
  corte: string, fecha: string, desde: string, hasta: string, laborable: boolean
  jornada: Jornada[], franjas: Franja[], ficha: Ficha, meses: Mes[]
  ciclos: Array<{ ciclo: string | null, tomados: number | null }>
  pagos: Registro[], vacaciones: Registro[], salarios: Registro[], creditos: Registro[], patronal: Registro[]
  hojas?: Array<{orden: number, hoja: string, funcion: string, objeto_sql: string, destino: string}>
  controles?: Array<{referencia: string, nombre: string, resultado: number, unidad: string, clasificacion: string, libro_sha256: string}>
  parametros: Parametro[], auditoria: Registro | null, festivos: Registro[], tarifa: Registro[], lft: Registro[]
}

function comprobar(x: Consulta, panel: Panel, clave: string) {
  const rh = panel.perfil.rol === "rh"
  const persona = panel.saldos.find(p => p.emp_id === clave)
  const ficha = x.ficha
  const documentos = [x.pagos, x.vacaciones, x.creditos, x.salarios]
  const restringido = [x.jornada,x.franjas,x.creditos,x.salarios,x.patronal,x.parametros,x.festivos,x.tarifa,x.lft]
  if (!persona || ficha.clave !== clave || persona.area !== ficha.area ||
      ficha.ingreso !== persona.ingreso || ficha.saldo !== persona.saldo ||
      !Number.isFinite(ficha.sd) || !Number.isFinite(ficha.aguinaldo_corte) ||
      !Array.isArray(x.meses) || x.meses.length !== 12 || new Set(x.meses.map(m=>m.mes)).size !== 12 ||
      !Array.isArray(x.ciclos) || !restringido.every(Array.isArray) ||
      documentos.some(filas => !Array.isArray(filas) || filas.some(f => f.clave !== clave)) ||
      (!rh && (clave !== panel.perfil.emp_id || restringido.some(a => a.length) || x.auditoria || x.hojas || x.controles)) ||
      (rh && (!x.auditoria || new Set(x.jornada.map(j=>j.clave)).size !== panel.saldos.length ||
        x.jornada.length !== panel.saldos.length || x.jornada.some(j =>
          !panel.saldos.some(p=>p.emp_id===j.clave && p.area===j.area))))) {
    throw new Error("La consulta no corresponde a la selección.")
  }
  return x
}

type Respuesta = {
  id: string, panel: Panel, intento: number, valor?: Consulta, jornada?: Jornada[], fallo?: string
}
export function useConsulta(datos: Panel, seleccion: Seleccion) {
  const { clave = datos.perfil.emp_id, fecha, incidencia, fechaSueldo } = seleccion
  const [respuesta, guardar] = useState<Respuesta>()
  const [intento, reintentar] = useState(0)
  const { rol, emp_id, area } = datos.perfil
  const id = JSON.stringify([rol,emp_id,area,clave,fecha,incidencia,fechaSueldo,
    datos.saldos.map(p => [p.emp_id,p.area])])
  useEffect(() => {
    const control = new AbortController()
    async function leer() {
      const lectura = { id, panel: datos, intento }
      let fallo = "No se pudo verificar el expediente. Revisa la fecha y vuelve a intentar."
      let transitorio = true
      try {
        const { data, error, status } = await getSupabase().rpc("operacion_excel", {
          p_clave: clave,
          p_fecha: fecha ?? null,
          p_incidencia: incidencia ?? null,
          p_fecha_sueldo: fechaSueldo ?? null,
        }).abortSignal(AbortSignal.any([control.signal, AbortSignal.timeout(4000)]))
        if (control.signal.aborted) return
        transitorio = Boolean(error && error.code !== "42501" && (status === 0 || status >= 500))
        if (!error && data) {
          const valor = comprobar(data, datos, clave)
          guardar({ ...lectura, valor, jornada: valor.jornada })
          return
        }
        if (error?.code === "42501") fallo = "Tu perfil no puede abrir esta consulta."
      } catch {
        // Una respuesta incompleta, tardía o de otra persona nunca reemplaza la selección.
      }
      if (!control.signal.aborted) guardar(previa => ({ ...lectura, fallo,
        jornada: transitorio && previa?.id === id ? previa.jornada : undefined,
      }))
    }
    void leer()
    return () => control.abort()
  }, [id, datos, clave, fecha, incidencia, fechaSueldo, intento])
  // Solo la jornada del mismo alcance puede mantener los filtros mientras se revalida el panel.
  const misma = respuesta?.id === id ? respuesta : undefined
  const actual = misma?.panel === datos && misma.intento === intento ? misma : undefined
  return { consulta: actual?.valor, jornada: misma?.jornada,
    fallo: actual?.fallo, repetir: () => reintentar(i => i + 1) }
}
