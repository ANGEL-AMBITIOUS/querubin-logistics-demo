import { Search } from "lucide-react"
import { useState } from "react"
import type { Recibo } from "./datos"
import { area, normalizar, pesos } from "./formato"
import { ReciboDetalle } from "./cola"

export function Nomina({ recibos, actualizar }: { recibos: Recibo[], actualizar: () => void }) {
  const [q, buscar] = useState("")
  const [periodo, elegir] = useState("2026-Q23")
  const [abierto, abrir] = useState("")
  const visibles = recibos.filter(r => r.periodo_id === periodo &&
    normalizar(r.emp_id + " " + r.area).includes(normalizar(q)))

  return (
    <>
      <h1>Recibos de nómina</h1>
      <p>Consulta por clave · Diciembre de 2026 · MXN · Sin pagos reales</p>
      <div className="filtros">
        <label className="busqueda">
          <Search size={16} aria-hidden />
          <input type="search" placeholder="Buscar por clave o área" aria-label="Buscar por clave o área"
            value={q} onChange={e => { buscar(e.target.value); abrir("") }} />
        </label>
        <select aria-label="Quincena de nómina" value={periodo} onChange={e => { elegir(e.target.value); abrir("") }}>
          <option value="2026-Q23">Q23 · Simulación</option>
          <option value="2026-Q24">Q24 · Proyección</option>
        </select>
        <button disabled={!q} onClick={() => buscar("")}>Limpiar</button>
      </div>
      <section className="tarjeta lista">
        <h2>{periodo === "2026-Q23" ? "1–15 dic · Simulación" : "16–31 dic · Proyección"} · {visibles.length}</h2>
        {!visibles.length && <p className="vacio" data-state="empty">{q ? "Sin coincidencias. Limpia la búsqueda." :
          "Sin recibos disponibles."} {!q && <button onClick={actualizar}>Actualizar</button>}</p>}
        <ul>
          {visibles.map(r => <li key={r.emp_id}>
            <button className="recibo" aria-expanded={abierto === r.emp_id} data-drill
              onClick={() => abrir(abierto === r.emp_id ? "" : r.emp_id)}>
              <span>{r.emp_id} · {area(r.area)}</span>
              <strong>{pesos(r.neto)}</strong>
              <span>{abierto === r.emp_id ? "Cerrar" : "Desglose"}</span>
            </button>
            {abierto === r.emp_id && <ReciboDetalle recibo={r} imprimir={false} />}
          </li>)}
        </ul>
      </section>
    </>
  )
}
