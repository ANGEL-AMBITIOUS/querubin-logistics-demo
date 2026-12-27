import { estadoRevision } from "./revision"
import { enlaceHoja } from "./navegacion-libro"
import type { Panel } from "./panel"
import type { Consulta } from "./consulta-excel"
import { Tabla, Documentos, dia, importe } from "./tabla-excel"

const controles = {
  plantilla: "Diferencia de plantilla", claves: "Identificadores omitidos o repetidos",
  salarios: "Salarios bajo el mínimo", periodos: "Quincenas inconsistentes", credito_fiscal: "Subsidio excedente",
  aprobadas: "Aprobaciones inviables", cobertura: "Cobertura insuficiente", huerfanos: "Filas sin adscripción",
  bases_laborales: "Bases laborales inconsistentes", parametros: "Parámetros divergentes", expedientes: "Constancias incompletas",
}

function Indice({ hojas }: Pick<Consulta, "hojas">) {
  if (!hojas || hojas.length !== 18 || new Set(hojas.map(h => h.hoja)).size !== hojas.length)
    return <p role="alert">Faltan hojas por identificar en el origen.</p>
  return <section className="tarjeta" id="libro" tabIndex={-1}>
    <h2>Mapa del libro · {hojas.length} hojas</h2>
    <p>Abre una hoja para consultar su función en el portal. Los registros de cierre requieren documentos.</p>
    <Tabla titulo="Hojas de Excel y destinos en Supabase" columnas={["Hoja de Excel","Consulta","Origen en Supabase"]}
      filas={hojas.map(h => {
        const href = enlaceHoja(h)
        return [<a className="enlace-hoja" key={h.hoja} href={href} onClick={e=>{
          if (e.ctrlKey || e.altKey || e.metaKey || e.shiftKey) return
          e.preventDefault()
          window.history.pushState(null,"",href)
          window.scrollTo(0,0)
        }}>{h.hoja}</a>,h.funcion,h.objeto_sql]
      })}/>
  </section>
}

export function Control({ datos, panel }: { datos: Consulta, panel: Panel }) {
  const grupos = Array.from(new Set(panel.saldos.map(s=>s.area)))
  const corte = datos.controles
  const revision = estadoRevision(corte)
  const { auditoria: a, parametros, tarifa, lft, festivos } = datos
  if (!a) return <p role="alert">Auditoría no disponible.</p>
  const diferencia = typeof a.diff === "string" && /^\d+\.\d{2}$/.test(a.diff) ? Number(a.diff) : a.diff
  const cuadra = revision === "vigente" && a.estado_global === "GATE OK" && diferencia === 0 && Number(a.recibos_recalculados) === panel.recibos.length && panel.recibos.length > 0 &&
    Object.keys(controles).every(c=>a[c] === 0)
  return (
    <>
      <section className="tarjeta">
        <div className="titulo">
          <h2>Conciliación en Supabase</h2>
          <span className={"etiqueta " + (cuadra ? "verde" : "rojo")}>{cuadra ? "Sin diferencias" : "Revisar controles"}</span>
        </div>
        {revision === "desfasada" && <p role="alert">El lote no corresponde al Excel certificado. Actualiza el lote antes del cierre.</p>}
        {revision === "incompleta" && <p role="alert">No se pudo verificar la revisión del libro. Revisa los 33 controles.</p>}
        <p>{a.recibos_recalculados} recibos recalculados · Diferencia absoluta {importe(diferencia)} MXN</p>
        <dl className="valores">
          {Object.entries(controles).map(([campo, concepto]) =>
            <div key={campo}><dt>{concepto}</dt><dd className={a[campo] === 0 ? "" : "desvio"}>{a[campo] ?? "Sin dato"}</dd></div>)}
        </dl>
      </section>
      <Indice hojas={datos.hojas}/>
      <section id="controles" tabIndex={-1} className="tarjeta">
        <h2>Auditoría del Excel al corte</h2>
        {revision !== "incompleta" && corte ? <>
          <p>Libro {corte[0].libro_sha256.slice(0,12)} · {corte.filter(c=>c.clasificacion==="revisar").length} por revisar. Los controles informativos no acreditan pagos.</p>
          <Tabla titulo="Controles al recalcular en Excel" columnas={["Control","Estado al corte","Desviación","Celda"]}
            filas={corte.map(c=>[c.nombre,c.clasificacion,c.unidad==="MXN"?importe(c.resultado):c.resultado,c.referencia])}/>
        </> : <p>Falta el comprobante completo de los controles del libro.</p>}
      </section>
      <section className="tarjeta">
        <h2>Formación por área</h2>
        <Tabla titulo="Constancias DC-3 por área" columnas={["Área","Constancias","Horas","Vencidas","Por vencer"]}
          filas={grupos.map(area=>{
            const filas=panel.certificados.filter(c=>c.area===area)
            return [area,filas.length,filas.reduce((n,c)=>n+c.horas,0),filas.filter(c=>c.restan<0).length,
              filas.filter(c=>c.restan>=0 && c.restan<=30).length]
          })}/>
      </section>
      <section id="parametros" tabIndex={-1} className="tarjeta">
        <h2>Parámetros del cálculo</h2>
        <Tabla titulo="Referencias del libro" columnas={["Concepto","Valor","Fuente","Vigencia","Celda","Clave"]}
          filas={parametros.map(p=>[p.concepto,p.valor ?? p.texto ?? dia(p.fecha),p.fuente,dia(p.vigencia),p.origen,p.clave])}/>
      </section>
      <section className="tarjeta">
        <h2>Tarifa quincenal de ISR</h2>
        <Documentos titulo="Tramos de cálculo" registros={tarifa} campos={{tramo:"Tramo",limite_inferior:"Desde",
          limite_superior:"Hasta",cuota_fija:"Cuota fija",tasa_marginal:"Tasa marginal",fuente:"Fuente"}}/>
      </section>
      <div className="grid gap-4 md:grid-cols-2">
        <section className="tarjeta">
          <h2>Vacaciones por antigüedad</h2>
          <Documentos titulo="Días de ley" registros={lft} campos={{anios_desde:"Desde (años)",anios_hasta:"Hasta (años)",dias_ley:"Días"}}/>
        </section>
        <section className="tarjeta">
          <h2>Festivos del calendario simulado</h2>
          <Documentos titulo="Festivos de la ventana" registros={festivos} campos={{fecha:"Fecha",nombre:"Motivo"}}/>
        </section>
      </div>
    </>
  )
}
