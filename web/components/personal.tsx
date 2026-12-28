import { ChevronDown, Search } from "lucide-react"
import { Fragment, useState } from "react"
import { useSearchParams } from "next/navigation"
import { useDestinoLibro } from "./navegacion-libro"
import type { Operaciones } from "./datos"
import { useConsulta, type Filtros } from "./consulta-excel"
import { Enlace } from "./consultas"
import { dia, importe } from "./tabla-excel"
import { area, normalizar } from "./formato"
import { alcanceRegistro, useRetorno, type Retorno } from "./retorno-registro"
import { Cola } from "./cola"

const estados = {
  Pendiente: "Pendientes",
  Aprobada: "Aprobadas",
  Rechazada: "Rechazadas",
  Todas: "Todas",
} as const

export type MemoriaPersonal = Retorno<{
  q: string, equipo: string, turno: string, saldo: string, estado: keyof typeof estados, detalle: string
}>
type Props = Filtros & Operaciones & { memoria: MemoriaPersonal }

export function Personal(props: Props) {
  const Vista = props.datos.perfil.rol === "rh" ? PersonalRH : Directorio
  return <Vista key={alcanceRegistro(props.datos.perfil)} {...props}/>
}

function PersonalRH(props: Props) {
  const lectura = useConsulta(props.datos, { fecha: props.seleccion.fecha })
  return <Directorio {...props} lectura={lectura}/>
}

function Directorio({ datos, ocupado, guardar, elegir, lectura, memoria }: Props & { lectura?: ReturnType<typeof useConsulta> }) {
  const listo = !lectura || Boolean(lectura.consulta)
  useDestinoLibro(listo || Boolean(lectura?.fallo), ["solicitudes","directorio"])
  const { anterior, recordar } = useRetorno(memoria, listo, "buscar-persona", datos.perfil)
  const [detalle, mostrar] = useState(anterior?.detalle ?? "")
  const [q, buscar] = useState(anterior?.q ?? "")
  const arranque = useSearchParams().get("area")
  const [equipo, cambiarEquipo] = useState(() => anterior?.equipo ?? datos.saldos.find(p=>p.area===arranque)?.area ?? "")
  const [turno, cambiarTurno] = useState(anterior?.turno ?? "")
  const [saldo, filtrar] = useState(anterior?.saldo ?? "")
  const [estado, cambiar] = useState<keyof typeof estados>(anterior?.estado ?? "Pendiente")
  const equipos = Array.from(new Set(datos.saldos.map(s => s.area)))
  const jornada = new Map(lectura?.jornada?.map(j => [j.clave, j]))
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
    mostrar("")
    buscar("")
    cambiarEquipo("")
    cambiarTurno("")
    filtrar("")
    cambiar("Pendiente")
    document.getElementById("buscar-persona")?.focus()
  }

  return (
    <div className="personal-rh">
      <section id="directorio" tabIndex={-1}>
        <div className="registro-titulo flex items-center justify-between gap-2">
          <div>
            <h1>Personal <span aria-live="polite">{personas.length}</span></h1>
            <p>Datos simulados{lectura?.consulta && ` · Jornada del ${dia(lectura.consulta.fecha)}`}</p>
          </div>
          <a href="#solicitudes" className="ir-cola">Solicitudes <ChevronDown size={16} aria-hidden /></a>
        </div>
        <div className="buscadores grid gap-2" role="search" aria-label="Filtros del directorio">
          <label className="busqueda">
            <Search size={16} aria-hidden />
            <input id="buscar-persona" type="search" maxLength={64} placeholder="Nombre, clave o área"
              title={buscarPor} aria-label={buscarPor} value={q} onChange={e => buscar(e.target.value)} />
          </label>
          <select aria-label="Filtrar por área" value={equipo} onChange={e => cambiarEquipo(e.target.value)}>
            <option value="">Todas las áreas</option>
            {equipos.map(a => <option key={a} value={a}>{area(a)}</option>)}
          </select>
          {lectura && <select aria-label="Filtrar por jornada" id="jornada-personal" value={turno}
            onChange={e=>cambiarTurno(e.target.value)}>
            <option value="">Toda la jornada</option>
            {["Presente","Cambio de turno","Por confirmar","Vacaciones","Permiso","Descanso"].map(t=>
              <option key={t} value={t}>{t}</option>)}
          </select>}
          <select aria-label="Saldo de vacaciones" value={saldo} onChange={e => filtrar(e.target.value)}>
            <option value="">Todo saldo</option><option value="con">Con saldo</option><option value="sin">Sin saldo</option>
          </select>
          <button onClick={limpiar} disabled={!q && !equipo && !saldo && !turno && estado === "Pendiente"}
            title="Restablecer la búsqueda, el área, el saldo y las solicitudes pendientes">Restablecer</button>
        </div>
        {lectura?.fallo ? <div className="mensaje" data-state="error" role="alert">
          {lectura.fallo}<button onClick={() => {
            document.getElementById("buscar-persona")?.focus()
            lectura.repetir()
          }}>Volver a consultar</button>
        </div> : lectura && !lectura.consulta && <p role="status" data-state="loading">Consultando la jornada…</p>}
        {personas.length ? (
          <div className="tabla directorio-tabla" role="region" aria-label="Personal y saldos de vacaciones" tabIndex={0}>
            <table>
              <thead><tr>
                <th scope="col">Persona</th><th scope="col" className="ancha">Área</th>
                {lectura && <>
                  <th scope="col" className="amplia">Puesto</th><th scope="col" className="ancha">Turno</th>
                  <th scope="col">Estado</th>
                </>}
                <th scope="col" className="numero amplia">Derecho</th>
                <th scope="col" className="numero ancha">Aprobados</th>
                <th scope="col" className="numero"><span className="ancha">Disponibles</span><span className="movil">Saldo</span></th><th scope="col"><span className="sr-only">Detalle</span></th>
              </tr></thead>
              <tbody>{personas.map(p => {
                const j = lectura?.fallo ? undefined : jornada.get(p.emp_id)
                const abierto = detalle === p.emp_id
                const id = `saldo-${p.emp_id}`
                return <Fragment key={p.emp_id}>
                  <tr className={abierto ? "seleccion" : undefined}>
                    <td><div className="identidad">
                      <span className="clave">{p.emp_id}</span>
                      {lectura || p.emp_id === datos.perfil.emp_id
                        ? <Enlace ruta="expediente" preparar={() => {
                          recordar({ q, equipo, turno, saldo, estado, detalle }, `persona-${p.emp_id}`)
                          elegir({ clave: p.emp_id })
                        }}>
                            <span id={`persona-${p.emp_id}`}><span className="sr-only">Expediente de </span>{p.alias}</span>
                          </Enlace>
                        : <strong>{p.alias}</strong>}
                      <span className="movil">{area(p.area)}</span>
                    </div></td>
                    <td className="ancha">{area(p.area)}</td>
                    {lectura && <>
                      <td className="amplia">{j?.puesto ?? "—"}</td><td className="ancha">{j?.turno ?? "—"}</td>
                      <td><span className={"etiqueta " + (j?.estado === "Presente" ? "verde" :
                        j?.estado === "Por confirmar" || j?.estado === "Cambio de turno" ? "ambar" : "gris")}>{j?.estado ?? "—"}</span></td>
                    </>}
                    <td className="numero amplia">{p.derecho}</td>
                    <td className="numero ancha">{p.aprobados}</td>
                    <td className="numero"><strong>{p.saldo} {p.saldo === 1 ? "día" : "días"}</strong></td>
                    <td><button type="button" className="desplegar" aria-controls={id} aria-expanded={abierto}
                      aria-label={`Detalle de ${p.alias}`} onClick={() => mostrar(abierto ? "" : p.emp_id)}
                      onKeyDown={e => { if (e.key === "Escape") mostrar("") }}><ChevronDown size={16} aria-hidden /></button></td>
                  </tr>
                  <tr hidden={!abierto} id={id} className="detalle-saldo"><td colSpan={lectura ? 9 : 6}>
                    <dl>
                      <div><dt>Ingreso</dt><dd>{dia(p.ingreso)}</dd></div>
                      <div className="compacta"><dt>Derecho</dt><dd>{p.derecho} días</dd></div>
                      <div className="movil"><dt>Aprobados</dt><dd>{p.aprobados} días</dd></div>
                      {lectura && <>
                        <div className="compacta"><dt>Puesto</dt><dd>{j?.puesto ?? "—"}</dd></div>
                        <div className="movil"><dt>Turno</dt><dd>{j?.turno ?? "—"}</dd></div>
                        <div><dt>Salario diario · MXN</dt><dd>{importe(j?.sd)}</dd></div>
                        <div><dt><abbr title="Salario base de cotización">SBC</abbr> · MXN</dt><dd>{importe(j?.sbc)}</dd></div>
                      </>}
                    </dl>
                  </td></tr>
                </Fragment>
              })}</tbody>
            </table>
          </div>
        ) : listo && <p role="status" data-state="empty" className="vacio">Sin coincidencias. Restablece los filtros para consultar todo el personal autorizado.</p>}
      </section>

      <div id="solicitudes" tabIndex={-1} className="segmentos" role="group" aria-label="Estado de las solicitudes">
        {(Object.keys(estados) as (keyof typeof estados)[]).map(id => (
          <button key={id} aria-pressed={estado === id} onClick={() => cambiar(id)}>{estados[id]}</button>
        ))}
      </div>
      <Cola datos={datos} seccion="vacaciones" saldos={personas} casos={solicitudes}
        ocupado={ocupado || !listo} guardar={guardar} />
    </div>
  )
}
