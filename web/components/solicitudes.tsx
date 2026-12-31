import { CalendarPlus, ChevronDown } from "lucide-react"
import { useLayoutEffect, useRef, useState } from "react"
import { Nueva, Resolver } from "./acciones"
import type { Operaciones, Panel } from "./datos"
import { dias, fecha, rango } from "./formato"
import { estados, porEstado, seguimiento, type Estado } from "./vacaciones"

type Props = Operaciones & { datos: Panel }

export function Solicitudes({ datos, guardar, ocupado }: Props) {
  const { perfil, propio, saldos } = datos
  const revisor = perfil.rol === "rh"
  const [estado, cambiarEstado] = useState<Estado>("Pendiente")
  const [clave, cambiarClave] = useState("")
  const [abierta, abrir] = useState("")
  const [nueva, mostrarNueva] = useState(false)
  const titulo = useRef<HTMLHeadingElement>(null)
  const disparador = useRef<HTMLButtonElement>(null)
  const enLista = useRef(false)
  const persona = revisor && clave ? saldos.find(s => s.emp_id === clave) : undefined
  const base = persona ? datos.solicitudes.filter(s => s.emp_id === persona.emp_id) : datos.solicitudes
  const visibles = porEstado(base, estado)
  const sigue = visibles.some(s => s.sol_id === abierta)

  // Si la solicitud resuelta sale de la lista, el foco vuelve al título y no se pierde en la página.
  useLayoutEffect(() => {
    if (abierta && !sigue && enLista.current && (!document.activeElement || document.activeElement === document.body)) {
      titulo.current?.focus({ preventScroll: true })
      titulo.current?.scrollIntoView({ block: "nearest" })
    }
    if (!sigue) enLista.current = false
  }, [abierta, sigue])

  function elegir(id: Estado) {
    cambiarEstado(id)
    abrir("")
  }

  return (
    <section className="vista" aria-labelledby="titulo-solicitudes">
      <div className="encabezado">
        <div>
          <h1 id="titulo-solicitudes" ref={titulo} tabIndex={-1}>Vacaciones</h1>
          <p id="saldo-propio">{propio.alias} · {dias(propio.saldo)} disponibles</p>
        </div>
        <button id="solicitar" className="boton primario" aria-expanded={nueva} aria-controls={nueva ? "nueva" : undefined}
          disabled={ocupado} onClick={() => mostrarNueva(!nueva)}>
          <CalendarPlus size={16} aria-hidden />{nueva ? "Cerrar solicitud" : "Solicitar vacaciones"}
        </button>
      </div>
      {nueva && <Nueva propio={propio} guardar={guardar} ocupado={ocupado} cerrar={() => mostrarNueva(false)}
        enviada={() => { mostrarNueva(false); cambiarClave(""); elegir("Pendiente") }} />}
      {revisor && (
        <label className="filtros">
          <span>Persona</span>
          <select value={persona?.emp_id ?? ""} onChange={e => { cambiarClave(e.target.value); abrir("") }}>
            <option value="">Todas las personas</option>
            {saldos.map(p => <option key={p.emp_id} value={p.emp_id}>{p.alias} · {p.emp_id}</option>)}
          </select>
        </label>
      )}
      <div className="segmentos" role="group" aria-label="Estado de las solicitudes">
        {(Object.keys(estados) as Estado[]).map(id => (
          <button key={id} aria-pressed={estado === id} onClick={() => elegir(id)}>
            {estados[id]} <span className="cuenta">{porEstado(base, id).length}</span>
          </button>
        ))}
      </div>
      <div data-zone="solicitudes" className="lista"
        onFocusCapture={() => { enLista.current = true }}
        onBlurCapture={e => { if (e.relatedTarget && !e.currentTarget.contains(e.relatedTarget)) enLista.current = false }}>
        {visibles.length ? (
          <ul>{visibles.map(s => {
            const abierto = abierta === s.sol_id
            const saldo = saldos.find(p => p.emp_id === s.emp_id)
            const sigue = seguimiento(perfil, s)
            return (
              <li key={s.sol_id} onKeyDown={e => {
                if (abierto && e.key === "Escape") {
                  e.preventDefault()
                  abrir("")
                  disparador.current?.focus()
                }
              }}>
                <button className="fila" ref={abierto ? disparador : undefined} data-solicitud={s.sol_id}
                  aria-expanded={abierto} aria-controls={abierto ? "decision-" + s.sol_id : undefined}
                  onClick={() => abrir(abierto ? "" : s.sol_id)}>
                  {revisor && <span className="fila-persona"><strong>{s.alias}</strong> <span className="clave">{s.emp_id}</span></span>}
                  <span className="fila-periodo">{rango(s.inicio, s.fin, true)}</span>
                  <span className="fila-dias">{dias(s.dias)}</span>
                  <span className={"estado " + s.estado.toLowerCase()}>{(revisor ? sigue : null) ?? s.estado}</span>
                  <span className="fila-fecha">{(revisor ? null : sigue) ?? fecha(s.actualizado.slice(0, 10))}</span>
                  <ChevronDown className="flecha" size={16} aria-hidden />
                </button>
                {abierto && saldo && <Resolver fila={s} saldo={saldo} perfil={perfil} guardar={guardar} ocupado={ocupado} />}
              </li>
            )
          })}</ul>
        ) : (
          <p data-state="empty" className="vacio">
            {estado === "Pendiente" ? (revisor ? "No quedan solicitudes pendientes." : "No tienes solicitudes pendientes.")
              : "No hay solicitudes en esta selección."}
            {estado === "Todas"
              ? <button className="boton" onClick={() => mostrarNueva(true)} disabled={ocupado}>Solicitar vacaciones</button>
              : <button className="boton" onClick={() => elegir("Todas")}>Ver todas</button>}
          </p>
        )}
      </div>
    </section>
  )
}
