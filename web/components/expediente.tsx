import { EnsayoCierre } from "./ensayo-cierre"
import { useState } from "react"
import { useSearchParams } from "next/navigation"
import { ReciboDetalle } from "./cola"
import type { Consulta } from "./consulta-excel"
import type { Panel } from "./panel"
import { Tabla, Documentos, dia, importe } from "./tabla-excel"
import { area, dias } from "./formato"

const documentos = {
  pagos: {
    nombre: "Pagos", vacio: "Sin depósitos documentados. Las estimaciones quincenales se muestran por separado.",
    campos: { fecha:"Fecha",folio:"Folio",bruto:"Bruto",isr:"ISR",imss:"IMSS",vivienda:"Vivienda",otros:"Otros",neto:"Neto",control:"Control" },
  },
  vacaciones: {
    nombre: "Vacaciones", vacio: "Sin constancias de disfrute. Una reserva aprobada no demuestra que se hayan tomado los días.",
    campos: { inicio:"Desde",fin:"Hasta",dias:"Días",ciclo:"Ciclo",folio:"Folio",control:"Control",nota:"Nota" },
  },
  salarios: {
    nombre: "Salarios e IDSE", vacio: "Sin movimientos salariales operados con acuse y constancia.",
    campos: { fecha:"Vigencia",motivo:"Movimiento",sd:"Salario diario",sbc:"SBC",documento:"Documento",acuse:"Acuse",
      recibido:"Sector A",resultado:"Resultado",constancia:"Constancia",folio:"Folio",control:"Control" },
  },
  creditos: {
    nombre: "Créditos", vacio: "Sin avisos conciliados de Infonavit o Fonacot. No se puede confirmar una retención.",
    campos: { instituto:"Instituto",desde:"Desde",hasta:"Hasta",tipo:"Tipo",factor:"Factor",esperado:"Esperado",retenido:"Retenido",
      diferencia:"Diferencia",aviso:"Aviso",folio:"Folio",control:"Control" },
  },
  patronal: {
    nombre: "Patronal", vacio: "Sin enteros documentados de ISN o IMSS para la empresa.",
    campos: { concepto:"Concepto",entidad:"Entidad",desde:"Desde",hasta:"Hasta",base:"Base",tasa:"Tasa",calculado:"Calculado",
      enterado:"Enterado",referencia:"Referencia",fuente:"Fuente",folio:"Folio",control:"Control" },
  },
}

function Historial({ libro, rh }: { libro: Consulta, rh: boolean }) {
  const [mes, seleccionar] = useState("")
  const solicitada = useSearchParams().get("tabla")
  const permitidas = (Object.keys(documentos) as (keyof typeof documentos)[])
    .filter(t => rh || t === "pagos" || t === "vacaciones")
  const tabla = permitidas.find(t => t === solicitada) ?? "pagos"
  function cambiar(t: keyof typeof documentos) {
    const url = new URL(window.location.href)
    url.searchParams.set("tabla", t)
    window.history.replaceState(null, "", url)
  }
  const meses = libro.meses.filter(m => !mes || m.mes === mes)
  const { nombre, vacio, campos } = documentos[tabla]
  const filas = tabla === "pagos" && mes
    ? libro.pagos.filter(p => String(p.fecha).slice(0,7) === mes.slice(0,7)) : libro[tabla]
  return (
    <>
      <section className="tarjeta">
        <div className="titulo">
          <h2>Historial mensual · MXN</h2>
          <select aria-label="Mes de pagos" value={mes} onChange={e => seleccionar(e.target.value)}>
            <option value="">Últimos 12 meses</option>
            {libro.meses.map(m=><option key={m.mes} value={m.mes}>{dia(m.mes).slice(3)}</option>)}
          </select>
        </div>
        <Tabla titulo="Pagos por mes" columnas={["Mes","Estado","Recibos","Neto","Bruto","ISR","IMSS","Vivienda","Otros","Diferencia","Días","SD IDSE","Origen"]}
          filas={meses.map(m=>[dia(m.mes).slice(3),m.control,m.recibos,importe(m.neto),importe(m.bruto),importe(m.isr),
            importe(m.imss),importe(m.vivienda),importe(m.otros),importe(m.diferencia),m.dias,importe(m.sd_idse),m.origen])} />
        <p>El guion indica un dato sin documentar. La diferencia compara los depósitos con la estimación cuando hay dos recibos en el mes del corte.</p>
      </section>
      <section className="tarjeta" id="comprobantes" tabIndex={-1} data-cierre={tabla}>
        <h2>Comprobantes · {tabla === "patronal" ? "Empresa" : libro.ficha.clave}</h2>
        <div className="opciones" role="group" aria-label="Tipo de comprobante">
          {permitidas.map(t => <button key={t} id={"tabla-"+t} aria-pressed={tabla===t}
              onClick={()=>cambiar(t)}>{documentos[t].nombre}</button>)}
        </div>
        {tabla==="pagos" && mes && <p>Mes seleccionado · {dia(mes).slice(3)}</p>}
        <Documentos titulo={nombre} campos={campos} registros={filas} vacio={vacio}/>
        {rh && <EnsayoCierre key={libro.ficha.clave+tabla} tipo={tabla} libro={libro}/>}
      </section>
    </>
  )
}

function Perfil({ libro, datos }: { libro: Consulta, datos: Panel }) {
  const f = libro.ficha
  const [periodo, cambiar] = useState("")
  const recibos = datos.recibos.filter(r=>r.emp_id===f.clave).sort((a,b)=>a.periodo_id.localeCompare(b.periodo_id))
  const recibo = recibos.find(r=>r.periodo_id===periodo) ?? recibos.at(0)
  const certificados = datos.certificados.filter(c=>c.emp_id===f.clave)
  const solicitudes = datos.solicitudes.filter(s=>s.emp_id===f.clave)
  return (
    <>
      <section className="tarjeta">
        <div className="titulo">
          <h2>{f.alias} · {f.clave}</h2>
          <span className="etiqueta gris">{area(f.area)}</span>
        </div>
        <p>{f.puesto} · Ingreso {dia(f.ingreso)} · {f.meses} meses de antigüedad</p>
        <dl className="valores">
          <div><dt>Salario diario de alta</dt><dd>{importe(f.sd_alta)}</dd></div>
          <div><dt>Salario diario al corte</dt><dd>{importe(f.sd)}</dd></div>
          <div><dt>Salario al {dia(f.fecha_sueldo)}</dt><dd>{importe(f.sueldo)}</dd><dd className="estado-sueldo">{f.estado_sueldo}</dd></div>
          <div><dt>Salario diario IDSE</dt><dd>{importe(f.sd_idse)}</dd></div>
        </dl>
        <p>Ficha laboral de simulación. No acredita un contrato firmado.</p>
      </section>
      <section className="tarjeta">
        <h2>Vacaciones · {dias(f.saldo)} disponibles</h2>
        <p>Aniversario {dia(f.aniversario)} · {dias(f.derecho)} de derecho · {f.tomados} disfrutados · {f.reservados} reservados</p>
        <Tabla titulo="Solicitudes de la persona" columnas={["Folio","Inicio","Fin","Días","Estado","Validación"]}
          filas={solicitudes.map(s=>[s.sol_id,dia(s.inicio),dia(s.fin),s.dias,s.estado,s.validacion])} vacio="Sin solicitudes."/>
        <h3>Disfrute por ciclo</h3>
        <Tabla titulo="Desglose por ciclo laboral" columnas={["Inicio de ciclo","Días disfrutados"]}
          filas={libro.ciclos.filter(c=>c.ciclo).map(c=>[dia(c.ciclo),c.tomados ?? "Sin constancia"])} vacio="Sin ciclos registrados."/>
      </section>
      <section className="tarjeta">
        <h2>Aguinaldo · {dias(f.dias_aguinaldo)} por año</h2>
        <dl className="valores">
          <div><dt>Al corte · {dias(f.dias_corte)}</dt><dd>{importe(f.aguinaldo_corte)}</dd></div>
          <div><dt>Proyectado · {dias(f.dias_proyectados)}</dt><dd>{importe(f.aguinaldo_proyectado)}</dd></div>
        </dl>
        <p>Salario diario × días de aguinaldo × días computables ÷ {f.dias_ejercicio} días del ejercicio. La proyección incluye lo acumulado.</p>
      </section>
      <section className="tarjeta" id="recibo" tabIndex={-1}>
        <div className="titulo">
          <h2>Recibo simulado</h2>
          {recibo && <select aria-label="Quincena del expediente" value={recibo.periodo_id} onChange={e=>cambiar(e.target.value)}>
            {recibos.map(r=><option key={r.periodo_id}>{r.periodo_id}</option>)}
          </select>}
        </div>
        {recibo ? <ReciboDetalle recibo={recibo} imprimir={f.clave===datos.perfil.emp_id}/> : <p data-state="empty">Sin estimación.</p>}
      </section>
      <section className="tarjeta">
        <h2>Constancias DC-3</h2>
        <Tabla titulo="Formación de la persona" columnas={["Curso","Estado","Vigencia","Horas","Norma","Folio"]}
          filas={certificados.map(c=>[c.curso,c.alerta,dia(c.vence),c.horas,c.norma,c.folio])} vacio="Sin constancias."/>
      </section>
    </>
  )
}

export function Expediente({ libro, datos, pagos }: { libro: Consulta, datos: Panel, pagos: boolean }) {
  return pagos ? <Historial libro={libro} rh={datos.perfil.rol==="rh"}/> : <Perfil libro={libro} datos={datos}/>
}
