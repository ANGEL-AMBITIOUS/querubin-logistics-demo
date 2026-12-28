import "./registro.css"
import { RefreshCw, X } from "lucide-react"
import { useCallback, useEffect, useRef, useState, type ReactNode } from "react"
import type { RealtimeChannel } from "@supabase/supabase-js"
import { getSupabase } from "../lib/supabase"
import { DetalleIncompleto, leerPanel, registrar, SinPerfil, type Cambio, type Lectura } from "./datos"
import { Apariencia } from "./apariencia"
import { Tablero } from "./tablero"

import { useSearchParams } from "next/navigation"
import { Consultas, Atajos, type VistaExcel } from "./consultas"
import type { Seleccion } from "./consulta-excel"
import { General, type MemoriaGeneral } from "./general"
import { Personal, type MemoriaPersonal } from "./personal"
import { Nomina } from "./nomina"
import { Asistente } from "./asistente"

const vistas = { general: "Vista general", personal: "Personal", operacion: "Operación", asistente: "Asistente" }

type Aviso = {
  texto: string
  error: boolean
}

export function Espacio({ marca, salida }: { marca: ReactNode, salida: ReactNode }) {
  const ruta = useSearchParams().get("vista")
  const [personal, recordarPersonal] = useState<MemoriaPersonal["entrada"]>()
  const [general, recordarGeneral] = useState<MemoriaGeneral["entrada"]>()
  const [datos, guardarDatos] = useState<Lectura>()
  const [fallo, guardarFallo] = useState("")
  const [aviso, guardarAviso] = useState<Aviso>()
  const [ocupado, cambiarOcupado] = useState(false)
  const [respaldo, usarRespaldo] = useState(false)
  const [seleccion, seleccionar] = useState<Seleccion>({})
  const [intento, cambiarIntento] = useState(0)
  const [edad, actualizarEdad] = useState(0)
  const consulta = useRef<AbortController | null>(null)
  const escribiendo = useRef(false)
  const activo = useRef(false)
  const identidad = useRef("")

  const actualizar = useCallback(async () => {
    if (consulta.current || escribiendo.current || !activo.current) return
    const control = new AbortController()
    consulta.current = control
    try {
      const signal = AbortSignal.any([control.signal, AbortSignal.timeout(4000)])
      const resultado = await leerPanel(signal)
      if (control.signal.aborted) return
      const alcance = JSON.stringify([resultado.perfil.rol,resultado.perfil.emp_id,resultado.perfil.area])
      if (identidad.current && identidad.current !== alcance) {
        seleccionar({})
        recordarPersonal(undefined)
        recordarGeneral(undefined)
        guardarAviso(undefined)
      }
      identidad.current = alcance
      guardarDatos(resultado)
      actualizarEdad(0)
      guardarFallo("")
    } catch (error) {
      if (control.signal.aborted) return
      control.abort()
      if (error instanceof SinPerfil) {
        recordarPersonal(undefined)
        recordarGeneral(undefined)
        guardarDatos(undefined)
        guardarFallo("No hay un perfil autorizado. Solicita acceso a Recursos Humanos.")
      } else if (error instanceof DetalleIncompleto) {
        guardarFallo("Las solicitudes o constancias no coinciden con el resumen de RH.")
      } else {
        guardarFallo("No pudimos actualizar los datos. Comprueba tu conexión.")
      }
    } finally {
      if (consulta.current === control) consulta.current = null
    }
  }, [guardarAviso, seleccionar, recordarPersonal, recordarGeneral])

  useEffect(() => {
    activo.current = true
    function sincronizar() {
      if (!document.hidden) void actualizar()
    }
    sincronizar()
    const reloj = window.setInterval(sincronizar, 60000)
    document.addEventListener("visibilitychange", sincronizar)
    return () => {
      activo.current = false
      clearInterval(reloj)
      consulta.current?.abort()
      consulta.current = null
      document.removeEventListener("visibilitychange", sincronizar)
    }
  }, [actualizar])

  const { emp_id, area, rol } = datos?.perfil ?? {}
  useEffect(() => {
    if (!rol || (rol !== "nomina" && (!emp_id || !area))) return
    const cliente = getSupabase()
    const canales: RealtimeChannel[] = []
    const control = new AbortController()
    let espera: number | undefined
    function aviso() {
      if (control.signal.aborted || document.hidden) return
      window.clearTimeout(espera)
      espera = window.setTimeout(() => {
        if (consulta.current || escribiendo.current) aviso()
        else void actualizar()
      }, 550)
    }
    function degradar() {
      if (!control.signal.aborted) usarRespaldo(true)
    }
    const limite = window.setTimeout(degradar, 15000)
    async function conectar() {
      const { data, error } = await cliente.rpc("mis_canales").abortSignal(control.signal)
      if (control.signal.aborted) return
      const temas = new Set<string>(rol === "nomina" ? ["nomina"] : [`emp:${emp_id}`])
      if (rol === "rh") temas.add("rh")
      if (rol === "supervisor") temas.add(`area:${area}`)
      if (error || !Array.isArray(data) || new Set(data).size !== temas.size ||
          data.some(tema => !temas.has(tema))) return degradar()
      await cliente.realtime.setAuth()
      if (control.signal.aborted) return
      const activos = new Set<string>()
      for (const tema of temas) {
        const canal = cliente.channel(tema, { config: { private: true } })
        canales.push(canal)
        canal.on("broadcast", { event: "cambio" }, aviso)
          .subscribe(estado => {
            if (control.signal.aborted) return
            if (estado !== "SUBSCRIBED") {
              activos.delete(tema)
              degradar()
            } else {
              activos.add(tema)
              if (activos.size === temas.size) {
                window.clearTimeout(limite)
                usarRespaldo(false)
                aviso()
              }
            }
          })
      }
    }
    // El SDK reintenta el socket. El sondeo periódico sigue funcionando aparte.
    void conectar().catch(degradar)
    return () => {
      control.abort()
      window.clearTimeout(espera)
      window.clearTimeout(limite)
      for (const canal of canales) void cliente.removeChannel(canal)
    }
  }, [actualizar, emp_id, area, rol, intento])

  useEffect(() => {
    if (!datos) return
    function contar() {
      if (datos) actualizarEdad(Math.floor((Date.now() - datos.leido) / 1000))
    }
    const reloj = window.setInterval(contar, 1000)
    document.addEventListener("visibilitychange", contar)
    return () => {
      clearInterval(reloj)
      document.removeEventListener("visibilitychange", contar)
    }
  }, [datos])

  const desactualizado = Boolean(fallo) || edad > 70

  async function guardar(cambio: Cambio) {
    if (datos?.modo !== "personal" || desactualizado || escribiendo.current) return false
    escribiendo.current = true
    consulta.current?.abort()
    consulta.current = null
    cambiarOcupado(true)
    guardarAviso(undefined)
    try {
      const error = await registrar(cambio, datos.perfil)
      const exito = "folio" in cambio
        ? cambio.aprobar ? "Solicitud aprobada." : "Solicitud rechazada."
        : "Solicitud enviada para revisión."
      guardarAviso({ error: Boolean(error), texto: error ?? exito })
      return !error
    } catch {
      guardarAviso({ error: true, texto: "Sin confirmación. Revisa el historial antes de reenviar." })
      return false
    } finally {
      escribiendo.current = false
      await actualizar()
      cambiarOcupado(false)
    }
  }

  const elegir = (cambios: Seleccion) => seleccionar(actual => ({...actual,...cambios}))
  const extra: VistaExcel | null = ruta === "expediente" || (rol === "rh" && (ruta === "jornada" || ruta === "control")) ? ruta : null
  const vista = extra ?? (ruta && Object.hasOwn(vistas, ruta) ? ruta : rol === "empleado" ? "operacion" : "general")
  const operacion = vista === "operacion" && datos?.modo === "personal"
  const permisos = { guardar, ocupado: ocupado || desactualizado }
  const refrescar = (
    <button className="actualizar" onClick={actualizar} title="Actualizar datos">
      <span className="sr-only">Actualizar datos. </span><RefreshCw aria-hidden size={14} />{desactualizado ? "Sin dato fresco" : "Actualizado hace " + edad + " s"}
    </button>
  )
  const registro = datos?.modo !== "nomina" && (vista === "personal" || vista === "general")
  const navegacion = datos?.modo === "personal" && (
    <nav className="navegacion" aria-label="Portal">
      {Object.entries(vistas).map(([id, etiqueta]) => (
        <a key={id} href={"?vista=" + id} aria-label={registro ? etiqueta : undefined} aria-current={vista === id ? "page" : undefined}
          onClick={e => {
            if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return
            e.preventDefault()
            if (vista !== id) window.history.pushState(null, "", "?vista=" + id)
          }}>{registro && id === "general" ? <><span className="nav-amplia">Vista general</span><span className="nav-breve">General</span></> : etiqueta}</a>
      ))}
      {datos.perfil.rol === "rh" && (
        <a id="mapa-excel" aria-label="Libro de Excel" href="?vista=control&seccion=libro"
          aria-current={vista==="control" ? "page" : undefined}
          onClick={e=>{
            if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return
            e.preventDefault()
            const href = e.currentTarget.search
            if (window.location.search !== href) window.history.pushState(null,"",href)
            else document.getElementById("libro")?.focus()
          }}>{registro ? <>Libro<span className="nav-amplia"> de Excel</span></> : "Libro de Excel"}</a>
      )}
    </nav>
  )
  return (
    <>
      <header className={registro ? "registro" : operacion ? "compacto" : "portal"} data-zone={operacion ? "topnav" : "cabecera"}>
        <div className="barra mx-auto max-w-7xl">
          <span className="hidden md:block">
            {datos?.modo === "personal" ? datos.perfil.alias + " · " + datos.perfil.emp_id : datos?.perfil.alias}
          </span>
          {marca}
          {registro && navegacion}
          <div className="herramientas"><Apariencia />{salida}</div>
        </div>
      </header>
      {!registro && navegacion}
      <main key={JSON.stringify([rol,emp_id,area])} data-zone="page" className={`mx-auto max-w-7xl px-4 py-4 sm:px-6${registro ? " registro-hoja" : ""}`}>
        {desactualizado && (
          <div data-state={datos ? "stale" : "error"} className="mensaje" role="alert">
            {fallo || "La consulta venció."} {datos && "Cambios en pausa hasta actualizar."}
            <button onClick={actualizar}><RefreshCw size={15} aria-hidden /> Reintentar</button>
          </div>
        )}
        {respaldo && !desactualizado && datos && (
          <div data-state="partial" className="mensaje riesgo" role="status">
            {registro ? "Sin avisos en vivo. Actualización cada 60 s con esta pestaña visible." :
              "Avisos en vivo interrumpidos. Consultamos los datos cada 60 segundos mientras esta pestaña esté visible."}
            <button onClick={() => cambiarIntento(n => n + 1)}>{registro ? "Reconectar" : "Reconectar avisos"}</button>
          </div>
        )}
        {!datos && !fallo && (
          <div data-state="loading" role="status" aria-busy="true" className="estado">
            Consultando tu expediente…
          </div>
        )}
        {aviso && datos?.modo === "personal" && (
          <div className="mensaje" role={aviso.error ? "alert" : "status"}
            data-state={aviso.error ? "error" : "success"}>
            {aviso.texto}
            <button onClick={() => guardarAviso(undefined)} aria-label="Cerrar aviso"><X size={16} aria-hidden /></button>
          </div>
        )}
        {datos?.modo === "nomina" && !desactualizado && (
          <Nomina recibos={datos.recibos} actualizar={actualizar} />
        )}
        {datos?.modo === "personal" && !desactualizado && <>
          {extra && <Consultas datos={datos} seleccion={seleccion} elegir={elegir} vista={extra}/>}
          {vista === "general" && <General datos={datos} memoria={{ entrada: general, guardar: recordarGeneral }} />}
          {vista === "personal" && <Personal datos={datos} seleccion={seleccion} elegir={elegir}
            memoria={{ entrada: personal, guardar: recordarPersonal }} {...permisos} />}
          {operacion && <Tablero datos={datos} {...permisos} refrescar={refrescar} />}
          {vista === "asistente" && <><Asistente datos={datos} {...permisos} /><div className="mt-4"><Atajos rh={false} preparar={()=>seleccionar({})}/></div></>}
        </>}
        {datos && (
          <footer className="pie">
            <p role={!operacion && !desactualizado ? "status" : undefined}
              data-state={!operacion && !desactualizado ? "success" : undefined}>Base de demostración: 18 dic 2026 · CDMX · Datos simulados · Sin pagos reales</p>
            {!operacion && refrescar}
          </footer>
        )}
      </main>
    </>
  )
}
