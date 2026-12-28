import { useLayoutEffect, useState, type ReactNode } from "react"
import { CalendarPlus, FileCheck2, Search, Users, Wallet } from "lucide-react"
import { Nueva } from "./acciones"
import { Cola, priorizar, type Seccion } from "./cola"
import { puedeResolver, type Operaciones, type Panel } from "./datos"
import { area, dias, normalizar, pesos } from "./formato"
import { PulsoDia } from "./pulso-dia"
import { Resumen } from "./resumen"

const secciones = {
  resumen: "Resumen",
  vacaciones: "Vacaciones",
  nomina: "Nómina",
  certificados: "DC-3",
} as const

type TableroProps = Operaciones & {
  datos: Panel
  refrescar: ReactNode
}

export function Tablero(props: TableroProps) {
  const { datos, ocupado, guardar, refrescar } = props
  const { perfil, propio, resumen } = datos
  const [q, buscar] = useState(() => new URLSearchParams(window.location.search).get("q") ?? "")
  const [equipo, elegir] = useState("")
  const [seccion, cambiar] = useState<Seccion>(() => {
    const inicial = new URLSearchParams(window.location.search).get("seccion")
    return inicial === "vacaciones" || inicial === "nomina" || inicial === "certificados" ? inicial : "resumen"
  })
  const [asignadas, asignar] = useState(false)
  const [desdePulso, filtrarPulso] = useState(() => new URLSearchParams(window.location.search).get("pulso") === "1" && (seccion === "vacaciones" || seccion === "certificados"))
  const [nueva, abrir] = useState(false)
  const [periodo, cambiarPeriodo] = useState("2026-Q24")
  const equipos = Array.from(new Set(datos.saldos.map((s) => s.area)))
  const filtro = normalizar(q)
  const saldos = datos.saldos.filter((p) => (!equipo || equipo === p.area) &&
    normalizar([p.alias, p.emp_id, p.area].join(" ")).includes(filtro))
  const ids = new Set(saldos.map((s) => s.emp_id))
  const numeroAreas = new Set(saldos.map((p) => p.area)).size
  const cobertura = datos.cobertura.filter((c) => saldos.some((p) => p.area === c.area))
  const solicitudes = datos.solicitudes.filter((s) => ids.has(s.emp_id))
  const certificados = datos.certificados.filter((c) => ids.has(c.emp_id))
  const recibos = datos.recibos.filter((r) => ids.has(r.emp_id) && r.periodo_id === periodo)
  const pendientes = solicitudes.filter(s => puedeResolver(perfil, s))
  const alerta = certificados.filter((c) => c.restan <= 30)
  const vencidas = alerta.filter((c) => c.restan < 0).length
  const revisar = perfil.rol !== "empleado" && pendientes.length > 0 && !nueva
  const casos = {
    resumen: priorizar(solicitudes, certificados),
    vacaciones: asignadas ? pendientes : desdePulso ? solicitudes.filter(s => s.estado === "Pendiente") : solicitudes,
    certificados: desdePulso ? alerta : certificados,
    nomina: recibos,
  }
  const todos = !equipo && !q
  const neto = periodo === "2026-Q24" ? resumen?.neto_q24 : resumen?.neto_q23
  const individual = recibos.length === 1 ? recibos[0] : undefined
  const rol = { rh: "Recursos humanos", supervisor: "Supervisión", empleado: "Personal" }[perfil.rol]
  const tarjeta = "tarjeta"

  function limpiar() {
    buscar("")
    elegir("")
    const url = new URL(window.location.href)
    url.searchParams.delete("q")
    window.history.replaceState(null, "", url)
  }

  // Enfocar antes de pintar. Posponerlo al siguiente cuadro podía quitarle
  // el foco al folio cuando el supervisor ya había pulsado Enter.
  const [navegacion, navegar] = useState(() => seccion === "resumen" ? 0 : 1)
  useLayoutEffect(() => {
    if (!navegacion) return
    const titulo = document.getElementById("titulo-cola")
    titulo?.focus({ preventScroll: true })
    titulo?.scrollIntoView({ block: "nearest" })
  }, [navegacion])

  function verSeccion(id: Seccion, soloAsignadas = false, soloAlertas = false) {
    filtrarPulso(soloAlertas && id !== "nomina")
    if (desdePulso && !soloAlertas) {
      const destino = new URL(window.location.href)
      destino.searchParams.delete("pulso")
      destino.searchParams.set("seccion", id)
      window.history.replaceState(null,"",destino)
    }
    asignar(soloAsignadas)
    cambiar(id)
    navegar(n => n + 1)
  }

  function enviada() {
    abrir(false)
    limpiar()
    verSeccion("vacaciones")
  }

  return (
    <>
      <div className="titulo">
        <div>
          <h1>{perfil.rol === "empleado" ? "Mi expediente" : "Panel de personal"}</h1>
          <p role="status" data-state={!saldos.length || ocupado ? undefined : "success"}>
            {rol} · {perfil.alias} · {area(perfil.area)}
          </p>
        </div>
        {refrescar}
      </div>
      <div className="filtros">
        <label className="busqueda">
          <Search size={16} aria-hidden />
          <input type="search" placeholder="Buscar persona o área" aria-label="Buscar persona o área"
            value={q} onChange={(e) => buscar(e.target.value)} />
        </label>
        {equipos.length > 1 && (
          <select aria-label="Filtrar por área" value={equipo} onChange={(e) => elegir(e.target.value)}>
            <option value="">Todas las áreas</option>
            {equipos.map((a) => <option key={a} value={a}>{area(a)}</option>)}
          </select>
        )}
        <select aria-label="Quincena de nómina" value={periodo} onChange={(e) => cambiarPeriodo(e.target.value)}>
          <option value="2026-Q23">Q23 · Simulación</option>
          <option value="2026-Q24">Q24 · Proyección</option>
        </select>
        <button onClick={limpiar} id="limpiar" disabled={todos} data-state={todos ? "disabled" : undefined}>
          Limpiar
        </button>
      </div>
      <div className="decision" data-zone="decision">
        <div>
          <strong>{!saldos.length ? "Sin coincidencias"
            : perfil.rol === "empleado" ? dias(propio.saldo) + " de vacaciones disponibles"
              : pendientes.length === 1 ? "1 solicitud por revisar" : pendientes.length + " solicitudes por revisar"}</strong>
          <p>Base de demostración: 18 dic 2026 · CDMX · MXN</p>
        </div>
        <div className="acciones">
          <button id="solicitar" className={revisar ? "personal" : "primario"}
            aria-expanded={nueva} disabled={ocupado} onClick={() => abrir(!nueva)}>
            <CalendarPlus size={17} aria-hidden />
            {nueva ? "Cerrar solicitud" : revisar ? "Mis vacaciones" : "Solicitar vacaciones"}
          </button>
          {revisar && (
            <button className="primario" onClick={() => verSeccion("vacaciones", true)}>
              Revisar<span className="hidden sm:inline">solicitudes</span>
            </button>
          )}
        </div>
      </div>
      {nueva && <Nueva propio={propio} cerrar={() => abrir(false)} enviada={enviada}
        ocupado={ocupado} guardar={guardar} />}
      {!saldos.length ? (
        <div className="tarjeta vacio" data-state="empty">
          <h2>No hay personas que coincidan con los filtros.</h2>
          <button onClick={limpiar}>Mostrar todos los registros autorizados</button>
        </div>
      ) : (
        <>
          <div data-zone="cadena" className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <div className={tarjeta}>
              <span><Users aria-hidden size={16} /> Personal</span>
              <strong>{saldos.length}</strong>
              <p>{numeroAreas} {numeroAreas === 1 ? "área" : "áreas"}</p>
            </div>
            <div className={tarjeta}>
              <span><Wallet aria-hidden size={16} /> {todos && resumen ? "Neto total" : individual ? "Neto" : "Recibos"}</span>
              <strong>{todos && resumen ? pesos(neto) : individual ? pesos(individual.neto) : recibos.length}</strong>
              <p>{periodo} · {periodo === "2026-Q24" ? "Proyección" : "Simulación"}</p>
            </div>
            <div className={tarjeta}>
              <span><CalendarPlus aria-hidden size={16} /> Vacaciones</span>
              <strong>{saldos.reduce((total, s) => total + s.aprobados, 0)}</strong><p>Días aprobados</p>
            </div>
            <div className={tarjeta}>
              <span><FileCheck2 aria-hidden size={16} /> Alertas DC-3</span>
              <strong>{alerta.length}</strong><p>Vencidas o a 30 días</p>
            </div>
          </div>
          {todos && !nueva && <PulsoDia datos={datos} periodo={periodo} abrir={id=>verSeccion(id, false, true)}/>}
          <nav aria-label="Secciones" className="segmentos">
            {(Object.keys(secciones) as Seccion[]).map((id) => (
              <button key={id} id={id} aria-pressed={seccion === id} onClick={() => verSeccion(id)}>
                {secciones[id]}
              </button>
            ))}
          </nav>
          {desdePulso && <div className="mensaje">
            {seccion === "vacaciones" ? "Solo solicitudes pendientes" : "Solo constancias vencidas o a 30 días"}
            <button onClick={()=>verSeccion(seccion)}>Quitar filtro</button>
          </div>}
          {asignadas && <div className="mensaje">Solo pendientes que puedes resolver
            <button onClick={() => verSeccion("vacaciones")}>Ver todas</button>
          </div>}
          <div data-zone="bento" className="grid gap-4 lg:grid-cols-[35fr_65fr]">
            <Resumen cobertura={cobertura} festivos={datos.festivos} propio={propio} plantilla={datos.saldos.filter(p=>saldos.some(s=>s.area===p.area))} />
            <Cola key={seccion} datos={datos} saldos={saldos} seccion={seccion}
              casos={casos[seccion]} ocupado={ocupado} guardar={guardar} />
            <section className={tarjeta}>
              <h2>Nómina · {periodo} · {periodo === "2026-Q24" ? "Proyección" : "Simulación"}</h2>
              <p className="nota">{perfil.rol !== "rh" ? "Solo tus recibos." : "Recibos de la selección."}</p>
              <p>{periodo === "2026-Q24" ? "Incluye aguinaldo y prima cuando corresponda." : "Primera quincena de diciembre."}</p>
              <button className="secundario" onClick={() => verSeccion("nomina")}>Consultar nómina</button>
            </section>
            <section className={tarjeta}>
              <h2>Capacitación</h2>
              <p className="nota">{certificados.length} {certificados.length === 1 ? "constancia" : "constancias"} · {certificados.reduce((t, c) => t + c.horas, 0)} horas</p>
              <p>{vencidas} {vencidas === 1 ? "vencida" : "vencidas"} · {alerta.length - vencidas} por vencer</p>
              <button className="secundario" onClick={() => verSeccion("certificados")}>Ver constancias</button>
            </section>
          </div>
        </>
      )}
    </>
  )
}
