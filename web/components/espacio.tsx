import "./tablero.css"
import { RefreshCw, X } from "lucide-react"
import { useCallback, useEffect, useRef, useState, type MouseEvent, type ReactNode } from "react"
import { useSearchParams } from "next/navigation"
import { abrirAvisos } from "../lib/portal"
import { DetalleIncompleto, leerPanel, registrar, SinPerfil, vistasPara, type Cambio, type Lectura, type Vista } from "./datos"
import { Apariencia } from "./apariencia"
import { Solicitudes } from "./solicitudes"
import { Nomina } from "./nomina"

export function Espacio({ marca, salida }: { marca: ReactNode, salida: ReactNode }) {
  const ruta = useSearchParams().get("vista")
  const [datos, guardarDatos] = useState<Lectura>()
  const [fallo, guardarFallo] = useState("")
  const [aviso, guardarAviso] = useState("")
  const [ocupado, cambiarOcupado] = useState(false)
  const [respaldo, usarRespaldo] = useState(false)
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
      if (identidad.current && identidad.current !== alcance) guardarAviso("")
      identidad.current = alcance
      guardarDatos(resultado)
      actualizarEdad(0)
      guardarFallo("")
    } catch (error) {
      if (control.signal.aborted) return
      control.abort()
      if (error instanceof SinPerfil) {
        identidad.current = ""
        guardarAviso("")
        guardarDatos(undefined)
        guardarFallo("No hay un perfil autorizado. Solicita acceso a Recursos Humanos.")
      } else if (error instanceof DetalleIncompleto) {
        guardarFallo("Las solicitudes no coinciden con el resumen de RH.")
      } else {
        guardarFallo("No pudimos actualizar los datos. Comprueba tu conexión.")
      }
    } finally {
      if (consulta.current === control) consulta.current = null
    }
  }, [guardarAviso])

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
    if (!rol || !emp_id || !area) return
    const control = new AbortController()
    let espera: number | undefined, relevo: number | undefined, worker: Worker | undefined
    const reconectar = () => cambiarIntento(n => n + 1)
    function aviso() {
      if (control.signal.aborted || document.hidden) return
      window.clearTimeout(espera)
      espera = window.setTimeout(() => {
        if (consulta.current || escribiendo.current) aviso()
        else void actualizar()
      }, 550)
    }
    function degradar() {
      if (control.signal.aborted) return
      usarRespaldo(true)
      relevo ??= window.setInterval(() => { if (!document.hidden) reconectar() }, 60000)
    }
    const limite = window.setTimeout(degradar, 15000)
    async function conectar() {
      const canal = await abrirAvisos(control.signal)
      if (control.signal.aborted) return
      const temas = new Set<string>([`emp:${emp_id}`])
      if (rol === "rh") temas.add("rh")
      if (canal?.temas.length !== temas.size || canal.temas.some(tema => !temas.has(tema))) return degradar()
      // El Worker guarda el token y solo responde con palabras. Esta página no puede leerlo.
      worker = new Worker("/avisos?pase=" + canal.pase)
      worker.onerror = degradar
      worker.onmessage = ({ data }) => {
        if (data === "cambio") aviso()
        else if (data === "renovar") reconectar()
        else if (data === "listo") {
          window.clearTimeout(limite)
          usarRespaldo(false)
          aviso()
        } else degradar()
      }
    }
    // Se reintenta cada minuto. El sondeo periódico sigue funcionando aparte.
    void conectar().catch(degradar)
    return () => {
      control.abort()
      window.clearTimeout(espera)
      window.clearTimeout(limite)
      window.clearInterval(relevo)
      worker?.terminate()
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

  // Devuelve el motivo de un rechazo para mostrarlo junto a la decisión; el éxito se anuncia arriba.
  async function guardar(cambio: Cambio) {
    if (!datos || desactualizado || escribiendo.current) return "Espera a que se actualicen los datos y vuelve a intentarlo."
    escribiendo.current = true
    consulta.current?.abort()
    consulta.current = null
    cambiarOcupado(true)
    guardarAviso("")
    const alcance = identidad.current
    let error: string | null
    try {
      error = await registrar(cambio, datos.perfil)
    } catch {
      error = "Sin confirmación. Revisa tus solicitudes antes de reenviar."
    }
    escribiendo.current = false
    await actualizar()
    cambiarOcupado(false)
    if (!error && identidad.current === alcance) {
      guardarAviso("folio" in cambio ? cambio.aprobar ? "Solicitud aprobada." : "Solicitud rechazada." : "Solicitud enviada para revisión.")
    }
    return error
  }

  const pestanas = datos ? vistasPara(datos.perfil.rol) : []
  const permitida = pestanas.some(p => p.id === ruta)
  const vista: Vista | undefined = permitida ? ruta as Vista : pestanas[0]?.id
  // Un enlace antiguo o ajeno al rol abre la vista inicial con la dirección limpia.
  useEffect(() => {
    if (datos && ruta !== null && !permitida) window.history.replaceState(null, "", "/")
  }, [datos, ruta, permitida])

  function navegar(evento: MouseEvent<HTMLAnchorElement>, id: Vista) {
    if (evento.metaKey || evento.ctrlKey || evento.shiftKey || evento.altKey) return
    evento.preventDefault()
    if (vista !== id || ruta !== id) {
      guardarAviso("")
      window.history.pushState(null, "", "?vista=" + id)
      window.scrollTo(0, 0)
    }
  }

  const refrescar = (
    <button className="actualizar" onClick={actualizar} title="Actualizar datos">
      <span className="sr-only">Actualizar datos. </span><RefreshCw aria-hidden size={14} />{desactualizado ? "Sin dato fresco" : "Actualizado hace " + edad + " s"}
    </button>
  )
  const operar = { guardar, ocupado: ocupado || desactualizado }
  return (
    <div className="ql-tablero">
      <header data-zone="topnav" className="cabecera">
        <div className="barra">
          {marca}
          {!desactualizado && pestanas.length > 1 && (
            <nav aria-label="Portal" className="navegacion">
              {pestanas.map(p => (
                <a key={p.id} href={"?vista=" + p.id} aria-current={vista === p.id ? "page" : undefined}
                  onClick={e => navegar(e, p.id)}>{p.nombre}</a>
              ))}
            </nav>
          )}
          <div className="herramientas">
            {!desactualizado && datos && <span className="quien">
              {datos.perfil.alias} · {datos.perfil.emp_id}
            </span>}
            <Apariencia />
            {salida}
          </div>
        </div>
      </header>
      <main key={JSON.stringify([rol,emp_id,area])} data-zone="page" className="pagina mx-auto max-w-7xl px-4 pt-3 pb-5 sm:px-6">
        {desactualizado && (
          <div data-state={datos ? "stale" : "error"} className="mensaje" role="alert">
            <span>{fallo || "La consulta venció."} {datos && "Cambios en pausa hasta actualizar."}</span>
            <button className="boton" onClick={actualizar}><RefreshCw size={15} aria-hidden /> Reintentar</button>
          </div>
        )}
        {respaldo && !desactualizado && datos && (
          <div data-state="partial" className="mensaje" role="status">
            <span>Sin avisos en vivo. Actualización cada 60 s con esta pestaña visible.</span>
            <button className="enlace" onClick={() => cambiarIntento(n => n + 1)}>Reconectar</button>
          </div>
        )}
        {!datos && !fallo && (
          <div data-state="loading" role="status" aria-busy="true" className="cargando">Consultando tus datos…</div>
        )}
        {aviso && !desactualizado && datos && (
          <div className="mensaje" role="status" data-state="success">
            <span>{aviso}</span>
            <button className="cerrar" onClick={() => guardarAviso("")} aria-label="Cerrar aviso"><X size={16} aria-hidden /></button>
          </div>
        )}
        {datos && !desactualizado && vista === "vacaciones" && <Solicitudes datos={datos} {...operar} />}
        {datos && !desactualizado && vista === "nomina" && (
          <Nomina perfil={datos.perfil} recibos={datos.recibos} saldos={datos.saldos} ocupado={operar.ocupado} />
        )}
        {datos && (
          <footer className="pie">
            <p role={!desactualizado ? "status" : undefined} data-state={!desactualizado ? "success" : undefined}>
              Corte: <time dateTime={datos.corte}>{datos.corte.split("-").reverse().join("/")}</time> · CDMX · Datos simulados · Sin pagos reales
            </p>
            {refrescar}
          </footer>
        )}
      </main>
    </div>
  )
}
