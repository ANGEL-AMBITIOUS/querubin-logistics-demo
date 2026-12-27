import { createContext, useContext, useState, type ReactNode } from "react"
import { useSearchParams } from "next/navigation"
import type { Consulta } from "./consulta-excel"
import { evaluar, type Ejemplo, type TipoCierre } from "./reglas-cierre"
import estilos from "./ensayo-cierre.module.css"

type Campo = [clave: string, etiqueta: string, inicial: string, formato?: "fecha" | "entero" | string[]]
const evidencia = ["Sí","No"]
const conFecha: Campo = ["fecha","Fecha","","fecha"]
const periodo: Campo[] = [["desde","Desde","","fecha"],["hasta","Hasta","","fecha"]]
const campos: Record<TipoCierre,Campo[]> = {
  pagos: [
    conFecha, ["bruto","Bruto","1000.00"], ["isr","ISR","80.00"], ["imss","IMSS","20.00"],
    ["vivienda","Vivienda",""], ["otros","Otros descuentos","0.00"], ["neto","Depósito neto","900.00"],
  ],
  vacaciones: [...periodo, ["dias","Días disfrutados","1","entero"]],
  salarios: [
    ["fecha","Vigencia","","fecha"], ["sd","Salario diario","500.00"], ["sbc","SBC","525.00"],
    ["documento","Documento de origen","Sí",evidencia], ["recibido","Fecha del acuse","","fecha"],
    ["resultado","Resolución","",["","Operado","Rechazado"]], ["constancia","Constancia","No",evidencia],
  ],
  creditos: [
    ["instituto","Instituto","Infonavit",["Infonavit","Fonacot"]], ...periodo, ["aviso","Aviso","Sí",evidencia],
    ["tipo","Tipo","Cuota",["Cuota","Porcentaje","Factor","Suspensión"]],
    ["factor","Factor del aviso","100"], ["esperado","Esperado","100.00"], ["retenido","Retenido","100.00"],
  ],
  patronal: [
    ["concepto","Concepto","ISN",["ISN","IMSS"]], ...periodo, ["base","Base","9000.00"],
    ["tasa","Tasa del ejemplo (%)","2.50"], ["enterado","Enterado","224.99"],
    ["soporte","Entidad, referencia y fuente","Sí",evidencia],
  ],
}

const origen = {
  pagos:"Pagos_RH · K15", vacaciones:"Vacaciones_RH · G15 y H15", salarios:"Salarios_IDSE · M13",
  creditos:"Creditos_RH · L13 y M13", patronal:"Patronal_RH · K13 y M13",
}

// Al refrescar el libro se desmonta la ficha. El contexto conserva únicamente
// los valores de prueba de la pestaña actual, nunca resultados ni datos de RH.
const Ensayo = createContext<{
  cambios: Ejemplo
  editar: (clave: string, valor: string) => void
  reiniciar: () => void
  abierto: boolean
  alternar: (abrir: boolean) => void
} | null>(null)

export function EnsayoProvider({ children }: { children: ReactNode }) {
  const tabla = useSearchParams().get("tabla") ?? "pagos"
  const [anterior, guardarTabla] = useState(tabla)
  const [cambios, cambiar] = useState<Ejemplo>({})
  const [abierto, abrir] = useState(false)
  // Restablecer solo el borrador conserva el foco y el mes de la tabla.
  if (tabla !== anterior) {
    guardarTabla(tabla)
    cambiar({})
    abrir(false)
  }
  function reiniciar() { cambiar({}) }
  function alternar(abrirPanel: boolean) {
    abrir(abrirPanel)
    if (!abrirPanel) reiniciar()
  }
  function editar(clave: string, valor: string) {
    cambiar(antes=>({...antes,[clave]:valor}))
  }
  return <Ensayo.Provider value={{cambios,editar,reiniciar,abierto,alternar}}>{children}</Ensayo.Provider>
}

export function EnsayoCierre({ tipo, libro }: { tipo: TipoCierre, libro: Consulta }) {
  const contexto = useContext(Ensayo)
  if (!contexto) return null
  const { cambios, editar, reiniciar, abierto, alternar } = contexto
  const ejemplo = Object.fromEntries(campos[tipo].map(([clave,,valor,formato])=>
    [clave,formato==="fecha" && clave!=="recibido" ? libro.corte : valor]))
  const datos = {...ejemplo,...cambios}
  const { estado, detalle } = evaluar(tipo, datos, libro)
  const color = ["Válido","Operado","Cuadra"].includes(estado) ? "verde"
    : ["Diferencia","Revisar","Rechazado"].includes(estado) ? "rojo" : "ambar"

  return <details data-ensayo={tipo} className={estilos.ensayo} open={abierto}
    onToggle={e=>alternar(e.currentTarget.open)}>
    <summary>Ensayar comprobante</summary>
    <p>{origen[tipo]} · Ejemplo local{tipo!=="vacaciones" && " en MXN"}. Cambia los valores para revisar la regla del libro.</p>
    <p>Se presupone un folio único ficticio. Al cerrar o cambiar de ficha se descarta el ejemplo. Sin registro ni envío.</p>
    <div className={estilos.campos}>
      {campos[tipo].map(([clave,etiqueta,,formato])=>
        <label key={clave}>{etiqueta}
          {Array.isArray(formato) ?
            <select value={datos[clave]} onChange={e=>editar(clave,e.target.value)}>
              {formato.map(opcion=><option key={opcion} value={opcion}>{opcion || "Sin resolución"}</option>)}
            </select> : formato==="fecha" ?
            <input type="date" value={datos[clave]} min={tipo==="patronal" ? "1900-01-01" : libro.ficha.ingreso}
              max={libro.corte} onChange={e=>editar(clave,e.target.value)}/> :
            <input autoComplete="off" inputMode={formato==="entero"?"numeric":"decimal"}
              maxLength={24} value={datos[clave]} placeholder="Sin dato"
              onChange={e=>editar(clave,e.target.value.replace(",","."))}/>}
        </label>)}
    </div>
    <div className={estilos.salida}>
      <p role="status" aria-atomic="true"><span className={"etiqueta "+color}>{estado}</span> {detalle}</p>
      <button type="button" onClick={reiniciar}>Reiniciar ejemplo</button>
    </div>
  </details>
}
