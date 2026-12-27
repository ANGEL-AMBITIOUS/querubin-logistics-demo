import { useState } from "react"
import { Nueva } from "./acciones"
import { ReciboDetalle } from "./cola"
import type { Panel, Operaciones } from "./datos"
import { dias, fecha } from "./formato"

const temas = {
  saldo: "Mis vacaciones",
  solicitudes: "Mis solicitudes",
  "2026-Q23": "Recibo Q23",
  "2026-Q24": "Proyección Q24",
} as const

export function Asistente({ datos, guardar, ocupado }: Operaciones & { datos: Panel }) {
  const [tema, cambiar] = useState<keyof typeof temas>("saldo")
  const [nueva, abrir] = useState(false)
  const { propio } = datos
  const solicitudes = datos.solicitudes.filter(s => s.emp_id === propio.emp_id)
  const recibo = datos.recibos.find(r => r.emp_id === propio.emp_id && r.periodo_id === tema)
  return (
    <>
      <h1>Asistente personal</h1>
      <p>{propio.alias} · Elige qué quieres consultar de tu expediente.</p>
      <div role="group" aria-label="Consultas personales" className="segmentos">
        {(Object.keys(temas) as (keyof typeof temas)[]).map(id => (
          <button key={id} aria-pressed={tema === id} disabled={ocupado}
            onClick={() => { cambiar(id); abrir(false) }}>{temas[id]}</button>
        ))}
      </div>
      <section className="tarjeta">
        <h2>{temas[tema]}</h2>
        {tema === "saldo" ? (
          <>
            <p className="saldo">{dias(propio.saldo)} disponibles</p>
            <p>{dias(propio.aprobados)} aprobados de {propio.derecho}. Las solicitudes pendientes aún no descuentan saldo.</p>
          </>
        ) : tema === "solicitudes" ? (
          solicitudes.length ? <ul>{solicitudes.map(s => <li className="movimiento" key={s.sol_id}>
            <span>{fecha(s.inicio)} {s.inicio.slice(0,4)} – {fecha(s.fin)} {s.fin.slice(0,4)}</span>
            <strong>{dias(s.dias)} · {s.estado}</strong>
          </li>)}</ul> : <p data-state="empty">Todavía no tienes solicitudes.</p>
        ) : recibo ? <ReciboDetalle recibo={recibo} imprimir={!ocupado} /> :
          <p data-state="empty">Sin recibo para esta quincena. Consulta la otra quincena o solicita apoyo a RH.</p>}
        {(tema === "saldo" || tema === "solicitudes") && !nueva && (
          <button className="secundario" disabled={ocupado} onClick={() => abrir(true)}>Solicitar vacaciones</button>
        )}
      </section>
      {nueva && <Nueva propio={propio} guardar={guardar} ocupado={ocupado}
        cerrar={() => abrir(false)} enviada={() => { abrir(false); cambiar("solicitudes") }} />}
    </>
  )
}
