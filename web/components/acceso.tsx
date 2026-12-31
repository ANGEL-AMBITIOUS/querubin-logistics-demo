"use client"

import { ChevronDown, Eye, EyeOff, LogOut } from "lucide-react"
import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent as ReactKeyboardEvent } from "react"
import { cancelarGoogle, dentro, entrar, iniciarGoogle, recibirGoogle, salir } from "../lib/portal"
import css from "./acceso.module.css"
import { nombres, useAppearance } from "./apariencia"
import type { Appearance } from "../lib/appearance"
import { Espacio } from "./espacio"

function Marca() {
  return (
    <div className="marca" data-zone="logo">
      <svg viewBox="0 0 64 64" width="36" height="36" aria-hidden="true" fill="none">
        <path d="M30 2 56 16v28l-8-8V22L30 13l-16 9v16l16 9 5-3 8 8-13 7L4 44V16z" fill="var(--action)"/>
        <path d="M22 25 30 20l9 5v6h-9l-8 5z" fill="var(--action)"/>
        <path d="M22 34h14l26 26H48z" fill="currentColor"/>
      </svg>
      <span>Querubín <em>Logistics</em></span>
    </div>
  )
}

// Carga 03. Las escalas igualan el ancho de ambos renglones, como en la maqueta aprobada.
function Identidad() {
  return (
    <svg className={css.identidad} role="img" aria-label="Querubín Logistics" viewBox="0 0 128.5 36">
      <g transform="scale(.5625)">
        <path d="m31.5 1 26.6 14.6L46.7 22 20 7.5zM16 9.7l26.6 14.6-11.1 6.2L5 15.8z" fill="#ff701e"/>
        <path d="m4 19.5 25.6 14.3v28L4 47.7zm29.5 14.3L59 19.5v13L45.2 40v7.1l-11.7 6.4z" fill="currentColor"/>
        <path d="m33.5 57.4 16.2-9.1V42l10.7-5.8v13.5L33.5 64z" fill="#ff701e"/>
      </g>
      <text transform="translate(44 17.5) scale(.95 1)">QUERUBÍN</text>
      <text transform="translate(44 32.5) scale(1.172 1)">LOGISTICS</text>
    </svg>
  )
}

function IconoModo({ modo }: { modo: Appearance }) {
  return (
    <svg viewBox="-22 -22 44 44" width="22" height="22" aria-hidden="true" fill="none"
      stroke="currentColor" strokeWidth="2.95" strokeLinecap="round" strokeLinejoin="round">
      {modo === "system" ? (
        <>
          <rect x="-18" y="-14.5" rx="4" width="36" height="24.5"/>
          <path d="M-7.5 16H7.5M0 10V16"/>
          <circle cx="0" cy="-2.2" r="6.1" strokeWidth="2.25"/>
          <path fill="currentColor" stroke="none" d="M0 -8.3a6.1 6.1 0 0 0 0 12.2Z"/>
        </>
      ) : modo === "dark" ? (
        <>
          <path d="M-12 3.5A12.2 12.2 0 0 1-4-13C-4-3 4 1 12-1A12.2 12.2 0 0 1 11.3 3.5" fill="var(--luna, none)"/>
          <path d="M-.95-9.1Q0-11 .95-9.1C2.1-3.6 3.4-2.1 8.95-.95Q10.8 0 8.95.95C3.4 2.1 2.1 3.6.95 9.1Q0 11-.95 9.1C-2.1 3.6-3.4 2.1-8.95.95Q-10.8 0-8.95-.95C-3.4-2.1-2.1-3.6-.95-9.1Z" transform="translate(10.8 -11.5) scale(.54)" fill="var(--estrella, currentColor)" stroke="none"/>
        </>
      ) : (
        <>
          <linearGradient id="horizonte-sol" x1="0" x2="0" y1="0" y2="1">
            <stop stopColor="#ffe56b"/><stop offset="1" stopColor="#ffb326"/>
          </linearGradient>
          <path d="M-10.35 3.6a10.35 10.35 0 0 1 20.7 0z" fill="var(--sol, none)"/>
          <path d="M0-11.35V-16.4M-9.45-8.1l-3.05-3.8M9.45-8.1l3.05-3.8M-14.45-.8l-4.15-1.35M14.45-.8l4.15-1.35"/>
        </>
      )}
      {modo !== "system" && <path d="M-19.2 3.6H19.2M-11.8 10H11.8M-5.2 16.4H5.2"/>}
    </svg>
  )
}

const modos = ["system", "light", "dark"] as const

function Horizonte() {
  const { choice, choose, dark } = useAppearance()
  const rail = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const group = rail.current
    // Touch hit-testing can redirect a tap in the gap to the closest radio.
    function guardGap(event: TouchEvent) {
      const point = event.changedTouches[0]
      if (point && !(document.elementFromPoint(point.clientX, point.clientY) instanceof HTMLInputElement)) {
        event.preventDefault()
      }
    }
    group?.addEventListener("touchend", guardGap, { passive: false })
    return () => group?.removeEventListener("touchend", guardGap)
  }, [])

  const [tip, setTip] = useState<Appearance | null>(null)
  useEffect(() => {
    if (!tip) return
    function dismiss(event: KeyboardEvent) {
      if (event.key === "Escape") setTip(null)
    }
    document.addEventListener("keydown", dismiss)
    return () => document.removeEventListener("keydown", dismiss)
  }, [tip])

  // Native arrow navigation stops at either end in WebKit.
  function navigate(event: ReactKeyboardEvent<HTMLInputElement>, focused: Appearance) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
    const step = { ArrowLeft: -1, ArrowUp: -1, ArrowRight: 1, ArrowDown: 1 }[event.key]
    if (!step) return
    event.preventDefault()
    const index = (modos.indexOf(focused) + step + modos.length) % modos.length
    rail.current?.querySelectorAll("input")[index].focus()
    choose(modos[index])
    setTip(modos[index])
  }

  return (
    <div ref={rail} id="appearance" role="radiogroup" aria-label="Apariencia" className={css.horizonte}>
      {modos.map(modo => (
        <div key={modo} className={css.segmento}
          onPointerEnter={e => { if (e.pointerType === "mouse") setTip(modo) }}
          onPointerLeave={() => setTip(null)}>
          <input type="radio" name="appearance" value={modo} aria-label={nombres[modo]}
            aria-describedby={modo === "system" ? "appearance-current" : undefined}
            checked={choice === modo} onChange={() => choose(modo)} onKeyDown={e => navigate(e, modo)}
            onFocus={e => { if (e.target.matches(":focus-visible")) setTip(modo) }}
            onBlur={() => setTip(null)} />
          <span className={css.ficha}><IconoModo modo={modo}/></span>
          {tip === modo && <span className={css.ayuda} role="tooltip">{nombres[modo]}</span>}
        </div>
      ))}
      <span id="appearance-current" className="sr-only">Ahora en modo {dark ? "oscuro" : "claro"}</span>
    </div>
  )
}

function Ingreso({ fallo, alEntrar }: { fallo: boolean, alEntrar: () => void }) {
  const [ocupado, cambiarOcupado] = useState(false)
  const [error, cambiarError] = useState(fallo)
  const [visible, mostrar] = useState(false)
  const conGoogle = process.env.NEXT_PUBLIC_GOOGLE_AUTH === "1"
  const [conClave, mostrarClave] = useState(!conGoogle)

  const [interrumpido, avisar] = useState(false)
  useEffect(() => {
    // Atrás puede restaurar la pestaña desde caché o volver a montar el formulario.
    function volver() {
      if (!cancelarGoogle()) return
      cambiarOcupado(false)
      avisar(true)
    }
    volver()
    window.addEventListener("pageshow", volver)
    return () => window.removeEventListener("pageshow", volver)
  }, [])

  async function google() {
    if (ocupado) return
    cambiarOcupado(true)
    cambiarError(false)
    avisar(false)
    try {
      await iniciarGoogle(window.location.search === "?vista=control&seccion=libro")
    } catch {
      // Mensaje uniforme para no revelar el estado de una cuenta.
      cancelarGoogle()
      cambiarError(true)
      cambiarOcupado(false)
    }
  }

  async function enviar(evento: FormEvent<HTMLFormElement>) {
    evento.preventDefault()
    if (ocupado || !conClave) return
    const formulario = new FormData(evento.currentTarget)
    cambiarOcupado(true)
    cambiarError(false)
    if (await entrar(String(formulario.get("email")).trim(), String(formulario.get("password")))) return alEntrar()
    cambiarError(true)
    cambiarOcupado(false)
  }

  return (
    <main className={css.acceso}>
      <div className={css.tarjeta} data-zone="acceso">
        <h1 className="sr-only">Portal de personal · Datos simulados</h1>
        <div className={css.cabecera}>
          <Identidad />
          <Horizonte />
        </div>
        <form method="post" onSubmit={enviar}>
          {conGoogle && (
            <>
              <button id="google" className={css.google} type="button" disabled={ocupado} onClick={google}>
                Continuar con Google
              </button>
              <button id="alternar-clave" className={css.alternar} type="button" aria-expanded={conClave}
                aria-controls="acceso-clave" disabled={ocupado} onClick={() => {
                  avisar(false)
                  mostrarClave(!conClave)
                  mostrar(false)
                  cambiarError(false)
                }}>
                Acceso con contraseña <ChevronDown size={16} aria-hidden />
              </button>
            </>
          )}
          {interrumpido && <p role="status" className={css.aviso}>No se completó el acceso con Google. Vuelve a intentarlo o usa tu contraseña.</p>}
          {error && <p role="alert" data-state="error" className={css.aviso}>
            No se pudo iniciar sesión. Comprueba tu cuenta y la conexión.
          </p>}
          <div id="acceso-clave" className={css.clave} hidden={!conClave}>
            {conClave && (
              <>
                <div>
                  <label htmlFor="email">Correo electrónico</label>
                  <div className={css.campo}>
                    <input id="email" name="email" required type="email" autoComplete="username" />
                  </div>
                </div>
                <div>
                  <label htmlFor="password">Contraseña</label>
                  <div className={css.campo}>
                    <input id="password" name="password" required type={visible ? "text" : "password"}
                      autoComplete="current-password" />
                    <button type="button" className={css.ojo} aria-label={visible ? "Ocultar contraseña" : "Mostrar contraseña"}
                      aria-controls="password" onClick={() => mostrar(!visible)}>
                      {visible ? <EyeOff size={20} strokeWidth={1.7} aria-hidden /> : <Eye size={20} strokeWidth={1.7} aria-hidden />}
                    </button>
                  </div>
                </div>
                <button id="ingresar" className={css.ingresar} disabled={ocupado} aria-busy={ocupado}>
                  {ocupado ? "Verificando…" : "Ingresar"}
                </button>
              </>
            )}
          </div>
        </form>
      </div>
    </main>
  )
}

export function Acceso() {
  const [activa, cambiarActiva] = useState<boolean>()
  const [fallo, cambiarFallo] = useState(false)

  useEffect(() => {
    let montado = true
    const cerrar = () => cambiarActiva(false)
    void recibirGoogle().then(ok => {
      if (!montado) return
      cambiarFallo(!ok)
      cambiarActiva(dentro())
    })
    window.addEventListener("ql-salida", cerrar)
    return () => {
      montado = false
      window.removeEventListener("ql-salida", cerrar)
    }
  }, [])

  function cambiar(sesion: boolean) {
    cambiarFallo(false)
    cambiarActiva(sesion)
  }

  if (activa === undefined) return (
    <main className="estado" data-state="loading"><p role="status">Verificando sesión…</p></main>
  )
  if (!activa) return <Ingreso fallo={fallo} alEntrar={() => cambiar(true)} />
  return (
    <Espacio marca={<Marca />} salida={
      <button id="salir" onClick={() => {
        salir()
        window.history.replaceState(null, "", "/")
        cambiar(false)
      }} aria-label="Salir">
        <LogOut size={16} aria-hidden /> <span>Salir</span>
      </button>
    } />
  )
}
