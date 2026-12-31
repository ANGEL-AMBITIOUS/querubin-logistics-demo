import { ChevronDown, Printer, Search } from "lucide-react"
import { useState } from "react"
import { periodosDe, quincena, reciboDe, type Perfil, type Recibo, type Saldo } from "./datos"
import { normalizar, pesos, rango } from "./formato"

type Props = { perfil: Perfil, recibos: Recibo[], saldos: Saldo[], ocupado: boolean }

export function ReciboDetalle({ recibo, imprimir }: { recibo: Recibo, imprimir: boolean }) {
  const credito = recibo.infonavit
  return (
    <div className="recibo" data-detail data-recibo data-imprimible={imprimir || undefined}>
      <h2>Querubín Logistics · {recibo.emp_id} · {recibo.periodo_id} · MXN</h2>
      <p>{quincena(recibo.periodo_id, recibo.corte).tipo} · Sin validez fiscal ni comprobante de pago.</p>
      <dl>
        <dt>Sueldo</dt><dd>{pesos(recibo.sueldo)}</dd>
        <dt>Aguinaldo</dt><dd>{pesos(recibo.aguinaldo)}</dd>
        <dt>Prima vacacional</dt><dd>{pesos(recibo.prima)}</dd>
        <dt>ISR antes del subsidio</dt><dd>{pesos(recibo.isr_bruto)}</dd>
        <dt>Subsidio acreditado</dt><dd>{pesos(recibo.subsidio)}</dd>
        <dt>ISR retenido</dt><dd>{pesos(recibo.isr)}</dd>
        <dt>IMSS</dt><dd>{pesos(recibo.imss)}</dd>
        <dt className="neto">Neto simulado</dt><dd className="neto">{pesos(recibo.neto)}</dd>
        <dt>Vales por separado</dt><dd>{pesos(recibo.vales)}</dd>
        <dt>Retención INFONAVIT</dt>
        <dd data-infonavit className="max-w-36 font-medium">{credito?.estado === "documentado" ? pesos(credito.retenido)
          : credito?.estado === "suspendido" ? "Suspendida por aviso"
          : credito?.estado === "sin-desglose" ? "Sin desglose quincenal"
          : "Sin registro"}</dd>
        <dt>Base de cotización</dt><dd>{pesos(recibo.sbc)}</dd>
        <dt>Días cotizados</dt><dd>{recibo.cotizados}</dd>
        <dt>Gravado quincenal</dt><dd>{pesos(recibo.gravado)}</dd>
        <dt>Gravado mensual</dt><dd>{pesos(recibo.mensual)}</dd>
      </dl>
      {credito?.estado === "documentado" && <p>La retención INFONAVIT registrada por RH no se descuenta del neto simulado.</p>}
      {imprimir && <button className="boton" onClick={() => window.print()}>
        <Printer size={16} aria-hidden /> Imprimir o guardar PDF
      </button>}
    </div>
  )
}

export function Nomina({ perfil, recibos, saldos, ocupado }: Props) {
  const [elegido, elegir] = useState<string>()
  const periodos = periodosDe(recibos)
  const periodo = (periodos.find(p => p.id === elegido) ?? periodos.at(-1))?.id
  return (
    <section className="vista" aria-labelledby="titulo-nomina">
      <div className="encabezado">
        <div>
          <h1 id="titulo-nomina">Nómina</h1>
          <p>MXN · Simulación sin pagos reales</p>
        </div>
      </div>
      {periodo && <div className="segmentos" role="group" aria-label="Quincena">
        {periodos.map(p => (
          <button key={p.id} aria-pressed={periodo === p.id} onClick={() => elegir(p.id)}>
            {p.corto} <span className="cuenta">{rango(p.desde, p.hasta, true)}</span>
          </button>
        ))}
      </div>}
      {!periodo ? <p data-state="empty" className="vacio">No hay recibos disponibles. Actualiza los datos o consulta a RH.</p>
        : perfil.rol === "rh"
        ? <Recibos perfil={perfil} recibos={recibos} saldos={saldos} periodo={periodo} ocupado={ocupado} />
        : <Propio perfil={perfil} recibos={recibos} periodo={periodo} ocupado={ocupado} />}
    </section>
  )
}

function Propio({ perfil, recibos, periodo, ocupado }: Omit<Props, "saldos"> & { periodo: Recibo["periodo_id"] }) {
  const visto = reciboDe(perfil, recibos, perfil.emp_id, periodo)
  if (visto.estado === "denegado") return <p role="alert" className="vacio">Solo puedes consultar tus propios recibos.</p>
  if (visto.estado === "sin-dato") return <p data-state="empty" className="vacio">Sin recibo para esta quincena. Consulta la otra quincena.</p>
  return <ReciboDetalle recibo={visto.recibo} imprimir={!ocupado && visto.recibo.emp_id === perfil.emp_id} />
}

function Recibos({ perfil, recibos, saldos, periodo, ocupado }: Props & { periodo: Recibo["periodo_id"] }) {
  const [q, buscar] = useState("")
  const [abierto, abrir] = useState("")
  const nombres = new Map(saldos.map(s => [s.emp_id, s.alias]))
  const termino = normalizar(q)
  const filas = recibos.filter(r => r.periodo_id === periodo &&
    normalizar([r.emp_id, nombres.get(r.emp_id) ?? ""].join(" ")).includes(termino))
  return (
    <>
      <div className="filtros" role="search" aria-label="Buscar recibos">
        <label className="busqueda">
          <Search size={16} aria-hidden />
          <input type="search" placeholder="Clave o nombre" aria-label="Buscar por clave o nombre"
            value={q} onChange={e => { buscar(e.target.value); abrir("") }} />
        </label>
        <button className="boton" disabled={!q} onClick={() => buscar("")}>Limpiar</button>
      </div>
      <div className="lista">
        {filas.length ? (
          <ul>{filas.map(r => {
            const abiertoAqui = abierto === r.emp_id
            const nombre = nombres.get(r.emp_id)
            return (
              <li key={r.emp_id}>
                <button className="fila fila-recibo" aria-expanded={abiertoAqui} data-drill
                  onClick={() => abrir(abiertoAqui ? "" : r.emp_id)}>
                  <span className="fila-persona">{nombre ? <><strong>{nombre}</strong> <span className="clave">{r.emp_id}</span></> : <strong>{r.emp_id}</strong>}</span>
                  <span className="fila-neto">{pesos(r.neto)}</span>
                  <ChevronDown className="flecha" size={16} aria-hidden />
                </button>
                {abiertoAqui && <ReciboDetalle recibo={r} imprimir={!ocupado && r.emp_id === perfil.emp_id} />}
              </li>
            )
          })}</ul>
        ) : (
          <p data-state="empty" className="vacio">Sin coincidencias.
            <button className="boton" onClick={() => buscar("")}>Limpiar búsqueda</button></p>
        )}
      </div>
    </>
  )
}
