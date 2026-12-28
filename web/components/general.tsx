import { useRetorno, type Retorno } from "./retorno-registro"
import { PulsoDia } from "./pulso-dia"
import { fechaCDMX, pulso } from "../lib/pulso"
import { fechaCobertura } from "./fecha-cobertura"
import { Atajos } from "./consultas"
import { ArrowUpRight, ChevronDown } from "lucide-react"
import { useState } from "react"
import { Tabla, dia } from "./tabla-excel"
import estilos from "./general.module.css"
import type { Panel } from "./datos"
import { area, dias, fecha, pesos } from "./formato"

function quincena(id: string) {
  const [anio, numero] = id.split("-Q").map(Number)
  const mes = Math.ceil(numero / 2)
  const fin = new Date(Date.UTC(anio, mes, 0))
  const rango = numero % 2 ? "1–15" : "16–" + fin.getUTCDate()
  const corto = fin.toLocaleDateString("es-MX", { month: "short", timeZone: "UTC" }).replace(".", "")
  return {
    id, mes: fin.toISOString().slice(0, 7), etiqueta: "Q" + numero + " · " + rango + " " + corto,
    proyeccion: id === "2026-Q24",
  }
}

const conceptos = [
  ["sueldo", "Sueldo"], ["aguinaldo", "Aguinaldo"], ["prima", "Prima vacacional"],
  ["isr", "ISR neto"], ["imss", "IMSS"], ["neto", "Depósito estimado"], ["vales", "Vales aparte"],
] as const

// El panel ya validó cada importe como texto decimal con dos posiciones.
function sumar(recibos: Panel["recibos"], campo: typeof conceptos[number][0]) {
  const total = recibos.reduce((suma, r) => suma + BigInt(r[campo].replace(".", "")), 0n)
  const centavos = String(total).padStart(3, "0")
  return pesos(centavos.slice(0, -2) + "." + centavos.slice(-2))
}

function Desglose({ periodo, recibos }: { periodo: ReturnType<typeof quincena>, recibos: Panel["recibos"] }) {
  const [abierto, mostrar] = useState(false)
  const id = "detalle-" + periodo.id
  return <div className={estilos.quincena}>
    <button type="button" aria-expanded={abierto} aria-controls={id} onClick={() => mostrar(!abierto)}>
      <span>{periodo.etiqueta}<small>{periodo.proyeccion ? "Proyección" : "Simulación"} · {recibos.length} {recibos.length === 1 ? "recibo" : "recibos"}</small></span>
      <strong>{sumar(recibos,"neto")}</strong>
      <ChevronDown size={17} aria-hidden/>
    </button>
    <dl id={id} hidden={!abierto}>
      {conceptos.map(([campo,nombre]) => <div key={campo}>
        <dt>{nombre}</dt><dd>{sumar(recibos,campo)}</dd>
      </div>)}
    </dl>
  </div>
}

function Quincenas({ datos }: { datos: Panel }) {
  const [elegido, elegir] = useState("")
  const rh = datos.perfil.rol === "rh"
  const recibos = datos.recibos.filter(r => rh || r.emp_id === datos.perfil.emp_id)
  const periodos = Array.from(new Set(recibos.map(r => r.periodo_id))).sort().map(quincena)
  const ultimo = periodos.at(-1)
  if (!ultimo) return <section className="tarjeta"><h2>Recibos</h2><p data-state="empty">Sin recibos disponibles.</p></section>
  const [anio, mes] = ultimo.mes.split("-").map(Number)
  const meses = Array.from({ length: 12 }, (_, i) => {
    const inicio = new Date(Date.UTC(anio, mes - 1 - i, 1))
    return { id: inicio.toISOString().slice(0, 7), nombre: inicio.toLocaleDateString("es-MX", {
      month: "long", year: "numeric", timeZone: "UTC",
    }) }
  })
  const actual = meses.find(m => m.id === elegido) ?? meses[0]
  const visibles = periodos.filter(p => p.mes === actual.id)
  const delMes = recibos.filter(r => visibles.some(p => p.id === r.periodo_id))
  return (
    <section className="tarjeta pagos-mes">
      <div className="titulo">
        <h2>{rh ? "Nómina" : "Mis recibos"} · MXN</h2>
        <select id="mes-nomina" aria-label="Mes de nómina" value={actual.id} onChange={e => elegir(e.target.value)}>
          {meses.map(m => <option key={m.id} value={m.id}>{m.nombre}</option>)}
        </select>
      </div>
      {rh && delMes.length > 0 && <p className="total-mes">Neto{visibles.some(p => p.proyeccion) && " con proyección"} <strong>{sumar(delMes,"neto")}</strong></p>}
      {visibles.length ? <div className="quincenas grid gap-2" aria-live="polite">
        {visibles.map(p => <Desglose key={p.id} periodo={p} recibos={delMes.filter(r=>r.periodo_id===p.id)}/>)}
      </div> : <p role="status" data-state="empty">Sin datos de nómina para {actual.nombre}.</p>}
      {visibles.some(p => p.proyeccion) && <p className="nota">Q24 es una proyección. El neto excluye los vales y no acredita el pago.</p>}
    </section>
  )
}

export type MemoriaGeneral = Retorno<{ equipo: string, fecha: string }>

function useCobertura(datos: Panel, inicial: string | undefined, memoria: MemoriaGeneral) {
  const { anterior, recordar } = useRetorno(memoria, true, "area-cobertura", datos.perfil)
  const [equipo, elegir] = useState(anterior?.equipo ?? inicial ?? "Sector C")
  const [fechaElegida, seleccionar] = useState(anterior?.fecha ?? "")
  const areas = Array.from(new Set(datos.saldos.map(p=>p.area))).sort()
  const fechas = Array.from(new Set(datos.cobertura.map(c=>c.fecha)))
  const seleccion = areas.includes(equipo) ? equipo : areas[0]
  const calendario = fechaCobertura(fechas, fechaElegida, datos.festivos)
  function navegar(e: React.MouseEvent<HTMLAnchorElement>) {
    if (e.ctrlKey || e.metaKey || e.altKey || e.shiftKey) return
    e.preventDefault()
    recordar({ equipo: seleccion, fecha: calendario.fecha }, e.currentTarget.id)
    window.history.pushState(null, "", e.currentTarget.href)
    window.scrollTo(0,0)
  }
  return { areas, seleccion, elegir, seleccionar, calendario, navegar }
}

function CoberturaArea({ datos, filtros }: { datos: Panel, filtros: ReturnType<typeof useCobertura> }) {
  const { cobertura, solicitudes, certificados } = datos
  const { areas, seleccion, elegir, seleccionar, calendario, navegar } = filtros
  const { fecha: fechaActiva, hoy, descanso, opciones } = calendario
  const filas = cobertura.filter(c=>c.area===seleccion && c.fecha===fechaActiva)
  const c = filas[0]
  const pendientes = solicitudes.filter(s=>s.area===seleccion && s.estado==="Pendiente")
  const bloqueadas = pendientes.filter(s=>s.validacion!=="Viable").length
  const alertas = certificados.filter(a=>a.area===seleccion && a.restan<=30).length
  const consistente = filas.length===1 && c.plantilla === datos.saldos.filter(p=>p.area===seleccion).length &&
    c.plantilla===c.presentes+c.ausentes && c.margen===c.presentes-c.minimo
  return <section className="tarjeta cobertura-area">
    <div className="titulo">
      <h2>Cobertura por área</h2>
      <div className={estilos.filtros}>
        <label>Área
          <select id="area-cobertura" value={seleccion} onChange={e=>elegir(e.target.value)}>
            {areas.map(a=><option key={a} value={a}>{area(a)}</option>)}
          </select>
        </label>
        <label>Fecha
          <select id="fecha-cobertura" value={fechaActiva} disabled={!opciones.length} onChange={e=>seleccionar(e.target.value)}>
            <option value={hoy}>Hoy · {dia(hoy)}</option>
            {opciones.map(({ dia: d, festivo }) => <option key={d} value={d}>{dia(d)}{festivo && " · Festivo"}</option>)}
          </select>
        </label>
        {fechaActiva !== hoy && <button type="button" onClick={() => {
          seleccionar("")
          document.getElementById("fecha-cobertura")?.focus()
        }}>Hoy</button>}
      </div>
    </div>
    <div id="resumen-cobertura" aria-live="polite">
      {descanso ? <p className="nota">{descanso}</p> : consistente ? <>
        <dl className={estilos.metricas}>
          {Object.entries({
            Plantilla:c.plantilla, Ausentes:c.ausentes, Presentes:c.presentes, Mínimo:c.minimo, Margen:c.margen,
            Pendientes:pendientes.length, Bloqueadas:bloqueadas, "Alertas DC-3":alertas,
          }).map(([nombre,n])=><div key={nombre}><dt>{nombre}</dt><dd>{n}</dd></div>)}
        </dl>
        <p className={c.margen<=0 ? "riesgo" : "bien"}>
          {c.margen<=0 ? `Sin margen para otra ausencia en ${area(seleccion)} el ${dia(fechaActiva)}.` : `Margen en ${area(seleccion)} el ${dia(fechaActiva)}. Verifica todo el intervalo antes de aprobar.`}
        </p>
      </> : <p role="alert">Cobertura sin confirmar. Revisa el área y el día antes de decidir.</p>}
    </div>
    <div id="pendientes-area" className={estilos.pendientes}>
      <div className="titulo">
        <h3>Pendientes de {area(seleccion)} · Todas las fechas</h3>
        {pendientes.length>0 && <a href={"?vista=personal&seccion=solicitudes&area="+encodeURIComponent(seleccion)}
          id="revisar-area" onClick={navegar}>Revisar solicitudes</a>}
      </div>
      <Tabla titulo="Folios pendientes del área" columnas={["Folio","Persona","Inicio","Fin","Días","Saldo previo","Validación"]}
        filas={pendientes.map(p=>[p.sol_id,p.emp_id+" · "+p.alias,dia(p.inicio),dia(p.fin),p.dias,
          datos.saldos.find(s=>s.emp_id===p.emp_id)?.saldo,
          <span key="validacion" className={"etiqueta "+(p.validacion==="Viable"?"verde":"rojo")}>{p.validacion}</span>])}
        vacio="Sin solicitudes pendientes en esta área."/>
    </div>
  </section>
}

function coberturaPrioritaria(datos: Panel, fecha: string, riesgos: string[]) {
  const corte = datos.cobertura.filter(c => c.fecha === fecha)
  return corte.find(c => c.margen < 0)?.area ?? riesgos[0] ?? corte.find(c => c.margen === 0)?.area
}

export function General({ datos, memoria }: { datos: Panel, memoria: MemoriaGeneral }) {
  const { perfil, saldos, solicitudes, certificados } = datos
  const areas = new Set(saldos.map(s => s.area)).size
  const pendientes = solicitudes.filter(s => s.estado === "Pendiente").length
  const [verAlertas, cambiarAlertas] = useState(false)
  const alertas = certificados.filter(c => c.restan <= 30)
  const vencidas = alertas.filter(c => c.restan < 0).length
  const global = perfil.rol === "rh"
  const fechaHoy = fechaCDMX()
  const hoy = pulso(datos, fechaHoy)
  const atencion = hoy.presentes === null ? undefined :
    coberturaPrioritaria(datos, fechaHoy, hoy.areasRiesgo)
  const filtros = useCobertura(datos, atencion, memoria)
  const indicadores = [
    { nombre: "Personal", valor: saldos.length, detalle: global ? areas + " áreas" : area(perfil.area), ruta: "?vista=personal&seccion=directorio" },
    { nombre: "Pendientes", valor: pendientes, detalle: perfil.rol === "empleado" ? "Vacaciones" : hoy.revisables + " por revisar", ruta: "?vista=personal&seccion=solicitudes" },
    { nombre: "Alertas DC-3", valor: alertas.length, detalle: hoy.sinVigencia ? "Sin confirmar" : `${vencidas} vencidas · ${alertas.length-vencidas} por vencer` },
  ]
  const movimientos = [...solicitudes].sort((a, b) => b.actualizado.localeCompare(a.actualizado))

  return (
    <div className="general registro-general">
      <h1 className="sr-only">Vista general</h1>
      <PulsoDia datos={datos} resumen={hoy}/>
      <div className="cifras grid grid-cols-3" data-zone="indicadores">
        {indicadores.map(({ nombre, valor, detalle, ruta }) => {
          const contenido = <><strong>{valor}</strong><span>{nombre}<small>{detalle}</small></span></>
          if (!global) return <div key={nombre}>{contenido}</div>
          return ruta ? <a key={nombre} href={ruta} id={`indicador-${nombre}`}
            onClick={filtros.navegar}><span className="sr-only">Abrir </span>{contenido}<ArrowUpRight size={16} aria-hidden /></a>
            : <button key={nombre} type="button" aria-expanded={verAlertas} aria-controls="alertas-formacion"
                onClick={()=>cambiarAlertas(!verAlertas)}
                onKeyDown={e=>{if (e.key === "Escape") cambiarAlertas(false)}}>
                <span className="sr-only">Ver alertas de formación: </span>{contenido}<ChevronDown size={16} aria-hidden />
              </button>
        })}
      </div>

      {global && <section className="tarjeta" id="alertas-formacion" hidden={!verAlertas}>
        <h2>Formación · {certificados.length} constancias · {certificados.reduce((n,c)=>n+c.horas,0)} horas</h2>
        <Tabla titulo="Constancias vencidas y próximas a vencer" columnas={["Folio","Persona","Área","Curso","Vencimiento","Alerta"]}
          filas={alertas.map(c=>[c.folio,c.alias,area(c.area),c.curso,dia(c.vence),
            <span key="estado" className={"etiqueta "+(c.restan<0?"rojo":"ambar")}>{c.alerta}</span>])}
          vacio="Sin constancias vencidas ni próximas a vencer en 30 días."/>
      </section>}

      <div className="paneles grid items-start gap-3">
        <section className="tarjeta historial">
          <h2>Historial de vacaciones · {movimientos.length}</h2>
          {movimientos.length ? (
            <div className="tabla" role="region" aria-label="Historial de vacaciones" tabIndex={0}>
              <table>
                <thead><tr><th>Persona</th><th className="hist-area">Área</th><th className="hist-periodo">Periodo</th><th className="numero">Días</th><th>Estado</th></tr></thead>
                <tbody>
                  {movimientos.map(s => <tr key={s.sol_id}>
                    <td><strong>{s.alias}</strong> <span className="clave">{s.emp_id}</span>
                      <small className="hist-complemento">{area(s.area)}</small>
                      <small className="hist-fechas">{dia(s.inicio)} – {dia(s.fin)}</small></td>
                    <td className="hist-area">{area(s.area)}</td>
                    <td className="hist-periodo">{fecha(s.inicio)} {s.inicio.slice(0,4)} – {fecha(s.fin)} {s.fin.slice(0,4)}</td>
                    <td className="numero">{dias(s.dias)}</td>
                    <td><span className={"etiqueta " + (s.estado === "Aprobada" ? "verde" : s.estado === "Pendiente" ? "ambar" : "rojo")}>{s.estado}</span></td>
                  </tr>)}
                </tbody>
              </table>
            </div>
          ) : <p data-state="empty">No hay solicitudes. Abre Operación para solicitar vacaciones.</p>}
        </section>
        <div className="apoyo grid gap-3">
          {global && <CoberturaArea datos={datos} filtros={filtros}/>}
          <Quincenas datos={datos}/>
          <Atajos rh={global}/>
        </div>
      </div>
    </div>
  )
}
