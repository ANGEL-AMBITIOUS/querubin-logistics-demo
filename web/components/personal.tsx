import { Search } from "lucide-react"
import { useState } from "react"
import { useSearchParams } from "next/navigation"
import { useDestinoLibro } from "./navegacion-libro"
import type { Operaciones } from "./datos"
import { useConsulta, type Filtros } from "./consulta-excel"
import { Enlace } from "./consultas"
import { dia, importe } from "./tabla-excel"
import { area, normalizar } from "./formato"
import { Cola } from "./cola"

const estados = {
  Pendiente: "Pendientes",
  Aprobada: "Aprobadas",
  Rechazada: "Rechazadas",
  Todas: "Todas",
} as const

type Props = Filtros & Operaciones

export function Personal(props: Props) {
  return props.datos.perfil.rol === "rh" ? <PersonalRH {...props}/> : <Directorio {...props}/>
}

function PersonalRH(props: Props) {
  const lectura = useConsulta(props.datos, { fecha: props.seleccion.fecha })
  return <Directorio {...props} lectura={lectura}/>
}

function Directorio({ datos, ocupado, guardar, elegir, lectura }: Props & { lectura?: ReturnType<typeof useConsulta> }) {
  const [q, buscar] = useState("")
  const arranque = useSearchParams().get("area")
  const [equipo, cambiarEquipo] = useState(() => datos.saldos.find(p=>p.area===arranque)?.area ?? "")
  const [turno, cambiarTurno] = useState("")
  useDestinoLibro(!lectura || Boolean(lectura.consulta), ["solicitudes","directorio"])
  const [saldo, filtrar] = useState("")
  const [estado, cambiar] = useState<keyof typeof estados>("Pendiente")
  const equipos = Array.from(new Set(datos.saldos.map(s => s.area)))
  const jornada = new Map(lectura?.consulta?.jornada.map(j => [j.clave, j]))
  const buscarPor = lectura ? "Buscar por nombre, clave, área, puesto, turno o estado" : "Buscar por nombre, clave o área"
  const termino = normalizar(q)
  const personas = datos.saldos.filter(p => {
    const j = jornada.get(p.emp_id)
    return (!equipo || equipo === p.area)
      && (!turno || j?.estado === turno)
      && (!saldo || (saldo === "con" ? p.saldo > 0 : p.saldo <= 0))
      && normalizar([p.emp_id, p.alias, p.area, j?.puesto, j?.turno, j?.estado].join(" ")).includes(termino)
  })
  const ids = new Set(personas.map(p => p.emp_id))
  const solicitudes = datos.solicitudes.filter(s => ids.has(s.emp_id) && (estado === "Todas" || s.estado === estado))

  function limpiar() {
    buscar("")
    cambiarEquipo("")
    cambiarTurno("")
    filtrar("")
    cambiar("Pendiente")
    document.getElementById("buscar-persona")?.focus()
  }

  return (
    <div className="personal-rh">
      <div className="tarjeta filtros">
        <label className="busqueda">
          <Search size={16} aria-hidden />
          <input id="buscar-persona" type="search" maxLength={64} placeholder={buscarPor}
            aria-label={buscarPor} value={q} onChange={e => buscar(e.target.value)} />
        </label>
        <select aria-label="Filtrar por área" value={equipo} onChange={e => cambiarEquipo(e.target.value)}>
          <option value="">Todas las áreas</option>
          {equipos.map(a => <option key={a} value={a}>{area(a)}</option>)}
        </select>
        <select aria-label="Saldo de vacaciones" value={saldo} onChange={e => filtrar(e.target.value)}>
          <option value="">Todo saldo</option><option value="con">Con saldo</option><option value="sin">Sin saldo</option>
        </select>
      </div>

      <section id="directorio" tabIndex={-1} className="tarjeta">
        <div className="encabezado">
          <div>
            <h1>Personal · {personas.length}</h1>
            {lectura?.consulta && <p>Jornada del {dia(lectura.consulta.fecha)} · Salarios en MXN</p>}
          </div>
          {lectura && <select aria-label="Filtrar por jornada" id="jornada-personal" value={turno}
            onChange={e=>cambiarTurno(e.target.value)}>
            <option value="">Toda la jornada</option>
            {["Presente","Cambio de turno","Por confirmar","Vacaciones","Permiso","Descanso"].map(t=>
              <option key={t} value={t}>{t}</option>)}
          </select>}
          <button onClick={limpiar} disabled={!q && !equipo && !saldo && !turno && estado === "Pendiente"}
            title="Restablecer la búsqueda, el área, el saldo y las solicitudes pendientes">Restablecer</button>
        </div>
        {lectura?.fallo ? <div className="mensaje" role="alert">
          {lectura.fallo}<button onClick={lectura.repetir}>Volver a consultar</button>
        </div> : lectura && !lectura.consulta && <p role="status" data-state="loading">Consultando la jornada…</p>}
        {personas.length ? (
          <div className="tabla" role="region" aria-label="Personal y saldos de vacaciones" tabIndex={0}>
            <table>
              <thead><tr>
                <th>Persona</th><th>Área</th>
                {lectura && <><th>Puesto</th><th>Turno</th><th>Estado</th>
                  <th className="numero">Salario diario</th><th className="numero"><abbr title="Salario base de cotización">SBC</abbr></th></>}
                <th>Ingreso</th><th className="numero">Derecho</th>
                <th className="numero">Aprobados</th><th className="numero">Disponibles</th>
              </tr></thead>
              <tbody>{personas.map(p => {
                const j = jornada.get(p.emp_id)
                return <tr key={p.emp_id}>
                <td><div className="persona">
                  <span className="avatar" aria-hidden>{p.alias.split(/\s+/).slice(0, 2).map(t => t[0]).join("")}</span>
                  <div>{lectura || p.emp_id === datos.perfil.emp_id
                    ? <Enlace ruta="expediente" preparar={() => elegir({ clave: p.emp_id })}>
                        <span className="sr-only">Expediente de </span>{p.alias}
                      </Enlace>
                    : <strong>{p.alias}</strong>}<p>{p.emp_id}</p></div>
                </div></td>
                <td><span className="etiqueta gris">{area(p.area)}</span></td>
                {lectura && <>
                  <td>{j?.puesto ?? "—"}</td><td>{j?.turno ?? "—"}</td>
                  <td><span className={"etiqueta " + (j?.estado==="Presente" ? "verde" :
                    j?.estado==="Por confirmar" || j?.estado==="Cambio de turno" ? "ambar" : "gris")}>{j?.estado ?? "—"}</span></td>
                  <td className="numero">{importe(j?.sd)}</td><td className="numero">{importe(j?.sbc)}</td>
                </>}
                <td>{dia(p.ingreso)}</td>
                <td className="numero">{p.derecho}</td>
                <td className="numero">{p.aprobados}</td>
                <td className="numero"><strong>{p.saldo} {p.saldo === 1 ? "día" : "días"}</strong></td>
              </tr>})}</tbody>
            </table>
          </div>
        ) : <p data-state="empty" className="vacio">Sin coincidencias. Restablece los filtros para consultar todo el personal autorizado.</p>}
      </section>

      <div id="solicitudes" tabIndex={-1} className="segmentos" role="group" aria-label="Estado de las solicitudes">
        {(Object.keys(estados) as (keyof typeof estados)[]).map(id => (
          <button key={id} aria-pressed={estado === id} onClick={() => cambiar(id)}>{estados[id]}</button>
        ))}
      </div>
      <Cola datos={datos} seccion="vacaciones" saldos={personas} casos={solicitudes}
        ocupado={ocupado} guardar={guardar} />
    </div>
  )
}
