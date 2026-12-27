import { ChevronDown, Clock3, FileCheck2, Palmtree, Printer } from "lucide-react"
import { useLayoutEffect, useRef, useState } from "react"
import { Resolver } from "./acciones"
import type { Certificado, Operaciones, Panel, Recibo, Saldo, Solicitud } from "./datos"
import { area, dias, fecha, pesos } from "./formato"

export type Seccion = "resumen" | "vacaciones" | "nomina" | "certificados"
type Caso = Solicitud | Certificado | Recibo

export function priorizar(solicitudes: Solicitud[], constancias: Certificado[]): Caso[] {
  const pendientes = solicitudes
    .filter((s) => s.estado === "Pendiente")
    .sort((a, b) => a.inicio.localeCompare(b.inicio) || a.sol_id.localeCompare(b.sol_id))
  const urgentes = constancias.filter((c) => c.restan <= 30)
  // The SQL Top 8 reflects the certified cut. Rank the complete authorized set after recalculating CDMX expiry.
  return [
    ...urgentes.filter((c) => c.restan < 0),
    ...pendientes.filter((s) => s.validacion !== "Viable"),
    ...urgentes.filter((c) => c.restan >= 0),
    ...pendientes.filter((s) => s.validacion === "Viable"),
  ].slice(0, 8)
}

export function ReciboDetalle({ recibo, imprimir = true }: { recibo: Recibo, imprimir?: boolean }) {
  return (
    <div className="detalle" data-detail data-recibo data-imprimible={imprimir || undefined}>
      <h3>Querubín Logistics · {recibo.emp_id} · {recibo.periodo_id} · MXN</h3>
      <p>{area(recibo.area)} · {recibo.periodo_id === "2026-Q24" ? "Proyección" : "Simulación"} · Sin validez fiscal ni comprobante de pago.</p>
      <dl>
        <dt>Sueldo</dt><dd>{pesos(recibo.sueldo)}</dd>
        <dt>Aguinaldo</dt><dd>{pesos(recibo.aguinaldo)}</dd>
        <dt>Prima vacacional</dt><dd>{pesos(recibo.prima)}</dd>
        <dt>ISR antes del subsidio</dt><dd>{pesos(recibo.isr_bruto)}</dd>
        <dt>Subsidio acreditado</dt><dd>{pesos(recibo.subsidio)}</dd>
        <dt>ISR retenido</dt><dd>{pesos(recibo.isr)}</dd>
        <dt>IMSS</dt><dd>{pesos(recibo.imss)}</dd>
        <dt><strong>Neto simulado</strong></dt><dd><strong>{pesos(recibo.neto)}</strong></dd>
        <dt>Vales por separado</dt><dd>{pesos(recibo.vales)}</dd>
        <dt>Base de cotización</dt><dd>{pesos(recibo.sbc)}</dd>
        <dt>Días cotizados</dt><dd>{recibo.cotizados}</dd>
        <dt>Gravado quincenal</dt><dd>{pesos(recibo.gravado)}</dd>
        <dt>Gravado mensual</dt><dd>{pesos(recibo.mensual)}</dd>
      </dl>
      {imprimir && <button className="secundario" onClick={() => window.print()}>
        <Printer size={16} aria-hidden /> Imprimir o guardar PDF
      </button>}
    </div>
  )
}

function informacion(caso: Caso) {
  if ("sol_id" in caso) {
    const pendiente = caso.estado === "Pendiente"
    const bloqueada = pendiente && caso.validacion !== "Viable"
    return {
      clave: caso.sol_id,
      icono: Palmtree,
      titulo: "Vacaciones · " + dias(caso.dias),
      etiqueta: bloqueada ? caso.validacion : caso.estado,
      color: bloqueada ? "rojo" : pendiente ? "ambar" : caso.estado === "Aprobada" ? "verde" : "gris",
      fecha: fecha(caso.inicio),
    }
  }

  if ("folio" in caso) {
    return {
      clave: caso.folio,
      icono: FileCheck2,
      titulo: "DC-3 · " + caso.curso,
      etiqueta: caso.alerta,
      color: caso.restan < 0 ? "rojo" : caso.restan <= 30 ? "ambar" : "verde",
      fecha: fecha(caso.vence),
    }
  }
  return {
    clave: caso.emp_id + caso.periodo_id,
    icono: Clock3,
    titulo: "Neto · " + pesos(caso.neto),
    etiqueta: caso.periodo_id === "2026-Q23" ? "Simulación" : "Proyección",
    color: "gris",
    fecha: caso.periodo_id.slice(-3),
  }
}

const nombres = {
  resumen: "Prioridades",
  vacaciones: "Solicitudes de vacaciones",
  certificados: "Constancias DC-3",
  nomina: "Recibos quincenales",
}

type ColaProps = Operaciones & {
  seccion: Seccion
  datos: Panel
  casos: Caso[]
  saldos: Saldo[]
}

export function Cola({ seccion, datos, casos, saldos, guardar, ocupado }: ColaProps) {
  const [abierta, abrir] = useState("")
  const disparador = useRef<HTMLButtonElement>(null)
  const titulo = useRef<HTMLHeadingElement>(null)
  const focoEnDetalle = useRef(false)
  const sigueAbierta = casos.some(caso=>informacion(caso).clave===abierta)
  useLayoutEffect(()=>{
    if (abierta && !sigueAbierta && focoEnDetalle.current && document.activeElement===document.body) {
      titulo.current?.focus({preventScroll:true})
      titulo.current?.scrollIntoView({block:'nearest'})
    }
    if (!sigueAbierta) focoEnDetalle.current=false
  },[abierta,sigueAbierta])
  return (
    <section data-zone="cola" className="tarjeta lista">
      <div className="encabezado">
        <h2 ref={titulo} id="titulo-cola" tabIndex={-1}>{nombres[seccion]}</h2>
        <span className="contador">{casos.length}</span>
      </div>
      {seccion === "resumen" && (
        <p className="nota">Hasta ocho asuntos, por urgencia y fecha.</p>
      )}
      {!casos.length && (
        <p className="vacio" data-state="empty">Sin registros en esta selección. Consulta las demás secciones.</p>
      )}
      <ul>
        {casos.map((caso) => {
          const persona = saldos.find((p) => p.emp_id === caso.emp_id)
          const info = informacion(caso)
          const mostrar = abierta === info.clave
          const solicitud = "sol_id" in caso ? caso : null

          return (
            <li key={info.clave} onFocusCapture={()=>{focoEnDetalle.current=true}}
              onBlurCapture={e=>{if(e.relatedTarget && !e.currentTarget.contains(e.relatedTarget)) focoEnDetalle.current=false}}
              onKeyDown={e=>{
              if (mostrar && e.key === "Escape") {
                e.preventDefault()
                abrir("")
                disparador.current?.focus()
              }
            }}>
              <button className="fila" ref={mostrar ? disparador : undefined} aria-expanded={mostrar}
                data-drill data-solicitud={solicitud?.sol_id} data-empleado={caso.emp_id}
                data-inicio={solicitud?.inicio} data-estado={solicitud?.estado}
                onClick={() => abrir(mostrar ? "" : info.clave)}>
                <info.icono size={18} aria-hidden className="icono-fila" />
                <span className="concepto">
                  <strong>{info.titulo}</strong>
                  <span>{persona?.alias ?? caso.emp_id} · {area(caso.area)}</span>
                </span>
                <span className={"etiqueta " + info.color}>{info.etiqueta}</span>
                <span className="fecha">{info.fecha}</span>
                <ChevronDown className="flecha" size={17} aria-hidden />
              </button>
              {mostrar && solicitud && persona && (
                <Resolver fila={solicitud} saldo={persona} perfil={datos.perfil}
                  guardar={guardar} ocupado={ocupado} />
              )}
              {mostrar && "folio" in caso && (
                <div className="detalle" data-detail>
                  <strong>Constancia {caso.folio} · {caso.horas} h</strong>
                  <p>{caso.norma} · {caso.curso}</p>
                  <p>{caso.restan < 0 ? "Venció el " : "Vence el "}
                    {fecha(caso.vence)} {caso.vence.slice(0, 4)}</p>
                </div>
              )}
              {mostrar && "neto" in caso && <ReciboDetalle recibo={caso} imprimir={!ocupado && caso.emp_id === datos.perfil.emp_id} />}
            </li>
          )
        })}
      </ul>
    </section>
  )
}
