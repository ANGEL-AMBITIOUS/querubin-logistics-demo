"use client"

import { ChevronDown, Eye, EyeOff, LockKeyhole, LogOut, Mail } from "lucide-react"
import { useEffect, useState, type FormEvent } from "react"
import { getSupabase, recibirGoogle, iniciarGoogle, cancelarGoogle } from "../lib/supabase"
import { Apariencia } from "./apariencia"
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

function Ingreso({ fallo }: { fallo: boolean }) {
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
    try {
      avisar(false)
      iniciarGoogle(window.location.search === "?vista=control&seccion=libro")
      const { error } = await getSupabase().auth.signInWithOAuth({
        provider: "google", options: {
          redirectTo: window.location.origin + "/",
          scopes: "openid email profile",
          queryParams: { prompt: "select_account" },
        },
      })
      if (!error) return
    } catch {
      // Mensaje uniforme para no revelar el estado de una cuenta.
    }
    cancelarGoogle()
    cambiarError(true)
    cambiarOcupado(false)
  }

  async function entrar(evento: FormEvent<HTMLFormElement>) {
    evento.preventDefault()
    if (ocupado || !conClave) return
    const formulario = new FormData(evento.currentTarget)
    cambiarOcupado(true)
    cambiarError(false)
    try {
      const { error } = await getSupabase().auth.signInWithPassword({
        email: String(formulario.get("email")).trim(),
        password: String(formulario.get("password")),
      })
      cambiarError(Boolean(error))
    } catch {
      cambiarError(true)
    } finally {
      cambiarOcupado(false)
    }
  }

  return (
    <main className="acceso">
      <Apariencia />
      <div>
        <form method="post" onSubmit={entrar}>
          <div>
            <Marca />
            <h1>Portal de personal · Datos simulados</h1>
          </div>
          {conGoogle && (
            <>
              <button id="google" type="button" disabled={ocupado} onClick={google}>
                Continuar con Google
              </button>
              <button id="alternar-clave" type="button" aria-expanded={conClave}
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
          {interrumpido && <p role="status">No se completó el acceso con Google. Vuelve a intentarlo o usa tu contraseña.</p>}
          {error && <p role="alert" data-state="error">
            No se pudo iniciar sesión. Comprueba tu cuenta y la conexión.
          </p>}
          <div id="acceso-clave" hidden={!conClave}>
            {conClave && (
              <>
                <div>
                  <label htmlFor="email">Correo electrónico</label>
                  <div className="credencial">
                    <Mail size={17} aria-hidden />
                    <input id="email" name="email" required type="email" autoComplete="username" />
                  </div>
                </div>
                <div>
                  <label htmlFor="password">Contraseña</label>
                  <div className="credencial">
                    <LockKeyhole size={17} aria-hidden />
                    <input id="password" name="password" required type={visible ? "text" : "password"}
                      autoComplete="current-password" />
                    <button type="button" aria-label={visible ? "Ocultar contraseña" : "Mostrar contraseña"}
                      aria-controls="password" onClick={() => mostrar(!visible)}>
                      {visible ? <EyeOff size={17} aria-hidden /> : <Eye size={17} aria-hidden />}
                    </button>
                  </div>
                </div>
                <button id="ingresar" className="primario" disabled={ocupado} aria-busy={ocupado}>
                  {ocupado ? "Verificando…" : "Ingresar"}
                </button>
              </>
            )}
          </div>
        </form>
        <p>Acceso restringido · Datos de simulación</p>
      </div>
    </main>
  )
}

export function Acceso() {
  const [usuario, cambiarUsuario] = useState<string | null>()
  const [error, cambiarError] = useState("")
  const [fallo, cambiarFallo] = useState(false)
  const [cerrando, cambiarCerrando] = useState(false)

  useEffect(() => {
    let activo = true
    let salir: (() => void) | undefined
    void recibirGoogle().then(ok => {
      if (!activo) return
      cambiarFallo(!ok)
      const { data } = getSupabase().auth.onAuthStateChange((_, sesion) => {
        cambiarUsuario(sesion?.user.id ?? null)
        if (sesion) cambiarFallo(false)
        cambiarError("")
      })
      salir = () => data.subscription.unsubscribe()
    })
    return () => { activo = false; salir?.() }
  }, [])

  async function salir() {
    cambiarCerrando(true)
    try {
      const { error } = await getSupabase().auth.signOut({ scope: "local" })
      if (error) throw error
      window.history.replaceState(null, "", "/")
      cambiarUsuario(null)
    } catch {
      cambiarError("La sesión sigue activa. Vuelve a intentar salir.")
    } finally {
      cambiarCerrando(false)
    }
  }

  if (usuario === undefined) return (
    <main className="estado" data-state="loading"><p role="status">Verificando sesión…</p></main>
  )
  if (!usuario) return <Ingreso fallo={fallo} />
  return (
    <>
      {error && <p role="alert">{error}</p>}
      <Espacio key={usuario} marca={<Marca />} salida={
        <button id="salir" disabled={cerrando} onClick={salir} aria-label="Salir">
          <LogOut size={16} aria-hidden /> <span>Salir</span>
        </button>
      } />
    </>
  )
}
