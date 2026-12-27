import type { ReactNode } from "react"
import type { Registro } from "./consulta-excel"

const mxn = new Intl.NumberFormat("es-MX", { style: "currency", currency: "MXN" })
const tasa = new Intl.NumberFormat("es-MX", { style: "percent", maximumFractionDigits: 8 })

export const importe = (n: unknown) => typeof n === "number" && Number.isFinite(n) ? mxn.format(n) : "—"
export const dia = (iso?: string | null) => iso ? iso.split("-").reverse().join("/") : "—"

type TablaProps = {
  titulo: string
  columnas: string[]
  filas: ReactNode[][]
  vacio?: string
}

export function Tabla({ titulo, columnas, filas, vacio }: TablaProps) {
  if (!filas.length) return <p data-state="empty">{vacio ?? "Sin registros para esta selección."}</p>
  return (
    <div className="tabla" role="region" aria-label={titulo} tabIndex={0}>
      <table>
        <thead><tr>{columnas.map(c => <th key={c} scope="col">{c}</th>)}</tr></thead>
        <tbody>{filas.map((fila,i) => (
          <tr key={i}>{fila.map((v,j) => <td key={columnas[j]} className={
            typeof v === "number" || (typeof v === "string" && /^-?\$/.test(v)) ? "numero" : undefined
          }>{v ?? "—"}</td>)}</tr>
        ))}</tbody>
      </table>
    </div>
  )
}

const dinero = new Set(["bruto","isr","imss","vivienda","otros","neto","sd","sbc","esperado","retenido",
  "diferencia","base","calculado","enterado","limite_inferior","limite_superior","cuota_fija"])

function valor(campo: string, v: Registro[string]) {
  if (campo === "limite_superior" && v === null) return "Sin tope"
  if (dinero.has(campo)) return importe(v)
  if (typeof v === "number" && (campo === "tasa" || campo === "tasa_marginal")) return tasa.format(v)
  if (typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v)) return dia(v)
  return v
}

export function Documentos({ campos, registros, ...props }: Pick<TablaProps,"titulo"|"vacio"> & {
  campos: Record<string,string>, registros: Registro[]
}) {
  return <Tabla {...props} columnas={Object.values(campos)}
    filas={registros.map(fila=>Object.keys(campos).map(c => valor(c,fila[c])))} />
}
