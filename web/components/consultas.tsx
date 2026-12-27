import { CalendarClock, ClipboardCheck, Contact, Wallet } from "lucide-react"
import { useSearchParams } from "next/navigation"
import { type ReactNode, useEffect } from "react"
import { type Consulta, type Filtros, useConsulta } from "./consulta-excel"
import { useDestinoLibro } from "./navegacion-libro"
import { Control } from "./control"
import { EnsayoProvider } from "./ensayo-cierre"
import { Expediente } from "./expediente"
import { area } from "./formato"
import { dia, Tabla } from "./tabla-excel"

const secciones = {
  jornada: ["Jornada y turnos", CalendarClock],
  expediente: ["Expediente", Contact],
  "expediente&detalle=pagos": ["Pagos y cierres", Wallet],
  control: ["Auditoría", ClipboardCheck],
} as const
export type VistaExcel = "jornada" | "expediente" | "control"

export function Enlace({ ruta, activo, preparar, children }: {
  ruta: keyof typeof secciones, activo?: boolean, preparar?: () => void, children: ReactNode
}) {
  const href = "?vista=" + ruta
  return <a href={href} aria-current={activo ? "page" : undefined} onClick={e => {
    if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return
    e.preventDefault()
    preparar?.()
    if (!activo) window.history.pushState(null, "", href)
  }}>{children}</a>
}

export function Atajos({ rh, actual, preparar }: {
  rh: boolean, actual?: keyof typeof secciones, preparar?: () => void
}) {
  return <nav className="atajos" aria-label="Consultas del libro">
    {(Object.keys(secciones) as (keyof typeof secciones)[])
      .filter(k=>rh || k.startsWith("expediente")).map(k=>{
        const [nombre, Icono] = secciones[k]
        return <Enlace key={k} ruta={k} activo={actual===k} preparar={preparar}>
          <Icono aria-hidden size={17}/>{nombre}
        </Enlace>
      })}
  </nav>
}

function Jornada({ libro, datos }: { libro: Consulta, datos: Filtros["datos"] }) {
  const { jornada, franjas, laborable } = libro
  const ocupacion = jornada.filter(j=>j.estado==="Presente" || j.estado==="Cambio de turno").length
  const afectado = jornada.find(j=>j.aplicacion!=="—")
  return <>
    <section id="turnos" tabIndex={-1} className="tarjeta">
      <div className="titulo">
        <h2>Cobertura por área</h2>
        <span className="etiqueta gris">{laborable ? ocupacion+" de "+jornada.length+" en turno" : "Día no laborable"}</span>
      </div>
      {afectado && <p role="status">{afectado.clave} · {area(afectado.area)} · {afectado.aplicacion==="Bloqueado"
        ? "Ensayo bloqueado por su estado actual. Elige otra persona o fecha." : "Turno simulado · "+afectado.ensayo}</p>}
      <Tabla titulo="Presencia antes y después de la incidencia"
        columnas={["Área","Cobertura","Decisión","Mínimo","08–12 h","12–16 h","16–20 h","Variación","Margen"]}
        filas={franjas.map(f=>[
          area(f.area),
          <span key="cobertura" className={"etiqueta "+(f.cobertura==="Insuficiente"?"rojo":f.cobertura==="Al mínimo"?"ambar":f.cobertura==="Con margen"?"verde":"gris")}>{f.cobertura}</span>,
          f.resultado, f.minimo, ...f.antes.map((n,i)=>n===f.despues[i]?n:n+" → "+f.despues[i]),f.variacion,f.margen,
        ])}/>
      <p>La flecha muestra el cambio de personas por franja. El margen compara el turno común de 12 a 16 h con el mínimo del área.</p>
    </section>
    <section id="asistencia" tabIndex={-1} className="tarjeta">
      <h2>Asistencia · {dia(libro.fecha)}</h2>
      <Tabla titulo="Jornada del personal" columnas={["Persona","Estado","Horario","Área","Puesto","Detalle","Ensayo","Aplicación"]}
        filas={jornada.map(j=>[j.clave+" · "+datos.saldos.find(s=>s.emp_id===j.clave)?.alias,
          j.estado,j.turno,area(j.area),j.puesto,j.detalle,j.ensayo,j.aplicacion])}/>
    </section>
  </>
}

export function Consultas({ datos, seleccion, elegir, vista }: Filtros & {vista: VistaExcel}) {
  const pagos = useSearchParams().get("detalle") === "pagos" && vista === "expediente"
  const actual = pagos ? "expediente&detalle=pagos" : vista
  const rh = datos.perfil.rol==="rh"
  const { consulta: libro, fallo, repetir } = useConsulta(datos, seleccion)
  const seccion = useSearchParams().get("seccion")
  useDestinoLibro(Boolean(libro), ["turnos", "asistencia", "parametros", "libro", "controles", "recibo", "comprobantes", "contrato"])
  useEffect(()=>{ if (!seccion) document.getElementById("titulo-consulta")?.focus() }, [actual,seccion])
  const contenido = fallo ? <div className="mensaje" data-consulta="error" role="alert">
        {fallo}<button onClick={repetir}>Volver a consultar</button>
      </div> : !libro ? <p data-state="loading" role="status">Consultando el libro…</p>
      : vista==="control" ? <Control datos={libro} panel={datos}/>
      : vista==="jornada" ? <Jornada libro={libro} datos={datos}/>
      : <Expediente libro={libro} datos={datos} pagos={pagos}/>
  return (
    <div className="consultas">
      <Atajos rh={rh} actual={actual}/>
      <section id={vista==="expediente" && !pagos ? "contrato" : undefined} tabIndex={-1} className="tarjeta">
        <div className="titulo">
          <h1 id="titulo-consulta" tabIndex={-1}>{secciones[actual][0]}</h1>
          {libro && <p>Corte · {dia(libro.corte)}</p>}
        </div>
        {vista!=="control" && <div className="seleccion-excel">
          {vista==="jornada" && <label>Día de operación
            <input type="date" id="dia-turno" min={libro?.desde} max={libro?.hasta}
              value={seleccion.fecha ?? libro?.fecha ?? ""} onChange={e=>{
                if (e.target.validity.valid) elegir({ fecha: e.target.value || undefined })
              }}/>
          </label>}
          {rh ? <label>Persona
            <select id="persona-excel" value={seleccion.clave ?? datos.perfil.emp_id}
              onChange={e=>elegir({ clave: e.target.value })}>
              {datos.saldos.map(s=><option key={s.emp_id} value={s.emp_id}>{s.emp_id} · {s.alias}</option>)}
            </select>
          </label> : <p>{datos.perfil.alias} · {datos.perfil.emp_id}</p>}
          {vista==="jornada" && <label>Simular incidencia
            <select id="incidencia" value={seleccion.incidencia ?? ""} onChange={e=>elegir({ incidencia: e.target.value || undefined })}>
              <option value="">Sin cambios</option>
              {["Permiso","Cita médica","Falta","Turno inicial","Turno final"].map(t=><option key={t}>{t}</option>)}
            </select>
          </label>}
          {vista==="expediente" && !pagos && <label>Consultar salario a fecha
            <input type="date" id="fecha-sueldo" value={seleccion.fechaSueldo ?? libro?.ficha.fecha_sueldo ?? ""}
              onChange={e=>elegir({ fechaSueldo: e.target.value || undefined })}/>
          </label>}
          <button onClick={()=>elegir({fecha:undefined,fechaSueldo:undefined,incidencia:undefined,clave:undefined})}>Restablecer</button>
        </div>}
        {vista==="jornada" && libro && <p>Del {dia(libro.desde)} al {dia(libro.hasta)} · El ensayo no guarda incidencias ni modifica la nómina.</p>}
      </section>
      {pagos && rh ? <EnsayoProvider key={seleccion.clave ?? datos.perfil.emp_id}>
        {contenido}
      </EnsayoProvider> : contenido}
    </div>
  )
}
