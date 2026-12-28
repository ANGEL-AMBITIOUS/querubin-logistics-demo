import { CalendarPlus, Check, X } from "lucide-react"
import { useEffect, useState, type FormEvent } from "react"
import { leerCalendario, puedeResolver, type Operaciones, type Perfil, type Saldo, type Solicitud } from "./datos"
import { dias, fecha } from "./formato"
import { validarPeriodo, type CalendarioVacaciones } from "./vacaciones"

const fechaCompleta = (dia: string) => `${fecha(dia)} ${dia.slice(0, 4)}`

type NuevaProps = Operaciones & {
  propio: Saldo
  cerrar: () => void
  enviada: () => void
}

export function Nueva({ propio, cerrar, enviada, guardar, ocupado }: NuevaProps) {
  const [inicio, cambiarInicio] = useState("")
  const [fin, cambiarFin] = useState("")
  const [confirmado, confirmar] = useState(false)
  const [calendario, cambiarCalendario] = useState<CalendarioVacaciones | null>()
  const [intento, cambiarIntento] = useState(0)

  useEffect(() => {
    const control = new AbortController()
    void leerCalendario(control.signal).then(resultado => {
      if (!control.signal.aborted) cambiarCalendario(resultado)
    })
    return () => control.abort()
  }, [intento])

  function reintentar() {
    confirmar(false)
    cambiarCalendario(undefined)
    cambiarIntento(n => n + 1)
  }

  const errorFechas = calendario && inicio && fin && validarPeriodo(calendario, inicio, fin)
  const impedimento = propio.anios < 1 ? "Debes cumplir un año de antigüedad."
    : propio.saldo < 1 ? "No quedan días disponibles." : null
  const motivo = errorFechas || impedimento
  const bloqueado = ocupado || !calendario || !inicio || !fin || Boolean(motivo) || !confirmado
  const minimoFin = calendario && inicio >= calendario.desde && inicio <= calendario.hasta ? inicio : calendario?.desde

  async function enviar(evento: FormEvent<HTMLFormElement>) {
    evento.preventDefault()
    if (bloqueado) return
    if (await guardar({ inicio, fin })) enviada()
    else reintentar()
  }

  return (
    <form id="nueva" className="tarjeta nueva" onSubmit={enviar}>
      <div className="encabezado">
        <h2>Solicitar mis vacaciones</h2>
        <button type="button" onClick={cerrar} disabled={ocupado} aria-label="Cerrar solicitud">
          <X size={18} aria-hidden />
        </button>
      </div>
      <p>{propio.alias} · {dias(propio.saldo)} disponibles
        {calendario && ` · ${fechaCompleta(calendario.desde)} al ${fechaCompleta(calendario.hasta)}`}
      </p>
      {calendario === undefined && <p role="status" data-state="loading">Consultando calendario…</p>}
      {calendario === null && <div className="campos" data-state="error">
        <p role="alert">No pudimos verificar el calendario. Puedes seguir consultando tu saldo y tus solicitudes.</p>
        <button type="button" onClick={reintentar} disabled={ocupado}>Reintentar calendario</button>
      </div>}
      <div className="campos">
        <label>Inicio
          <input id="inicio" type="date" required min={calendario?.desde} max={calendario?.hasta}
            aria-invalid={Boolean(errorFechas)} aria-describedby={calendario ? "ayuda-fechas" : undefined}
            value={inicio} disabled={ocupado || !calendario} onChange={(e) => { cambiarInicio(e.target.value); confirmar(false) }} />
        </label>
        <label>Fin
          <input id="fin" type="date" required min={minimoFin} max={calendario?.hasta}
            aria-invalid={Boolean(errorFechas)} aria-describedby={calendario ? "ayuda-fechas" : undefined}
            value={fin} disabled={ocupado || !calendario} onChange={(e) => { cambiarFin(e.target.value); confirmar(false) }} />
        </label>
      </div>
      {calendario && inicio && fin && !motivo && (
        <label className="confirmacion">
          <input id="confirmar" type="checkbox" required checked={confirmado} disabled={ocupado}
            onChange={e => confirmar(e.target.checked)} />
          Confirmo mi solicitud del {fechaCompleta(inicio)} al {fechaCompleta(fin)}.
        </label>
      )}
      <div className="campos">
        <button className="primario" id="enviar" disabled={bloqueado}>
          <CalendarPlus size={16} aria-hidden /> Enviar solicitud
        </button>
      </div>
      {calendario && (motivo ? <p id="ayuda-fechas" role="alert">{motivo}</p> : (
        <p id="ayuda-fechas">Se validan saldo y cobertura al enviar. Se excluyen los fines de semana
          {calendario.festivos.length > 0 && ` y los festivos: ${calendario.festivos.map(fecha).join(", ")}`}.
        </p>
      ))}
    </form>
  )
}

type ResolverProps = Operaciones & {
  fila: Solicitud
  perfil: Perfil
  saldo: Saldo
}

export function Resolver({ fila, perfil, saldo, ocupado, guardar }: ResolverProps) {
  const [motivo, cambiarMotivo] = useState("")
  const pendiente = fila.estado === "Pendiente"
  const permitido = puedeResolver(perfil, fila)
  const bloqueado = ocupado || !motivo.trim()
  const viable = fila.validacion === "Viable"

  function resolver(aprobar: boolean) {
    if (!bloqueado && (!aprobar || viable)) {
      void guardar({ folio: fila.sol_id, aprobar, motivo })
    }
  }

  return (
    <div className="detalle" data-detail>
      <strong>{fecha(fila.inicio)} al {fecha(fila.fin)} · {dias(fila.dias)} {fila.dias === 1 ? "hábil" : "hábiles"}</strong>
      <p>Saldo actual de {dias(saldo.saldo)} · {dias(saldo.aprobados)} aprobados</p>
      <p>Folio {fila.sol_id}</p>
      {fila.motivo && <p>Motivo de la decisión · {fila.motivo}</p>}
      {pendiente && <p className={viable ? "bien" : "riesgo"}>Validación · {fila.validacion}</p>}
      {pendiente && !permitido && <p>La decisión corresponde a otro responsable.</p>}
      {pendiente && permitido && (
        <div className="resolucion">
          <label>Motivo de la decisión (obligatorio)
            <input id="motivo" required maxLength={240} value={motivo}
              onChange={(evento) => cambiarMotivo(evento.target.value)} />
          </label>
          <button id="rechazar" disabled={bloqueado} onClick={() => resolver(false)}>
            <X size={15} aria-hidden /> Rechazar
          </button>
          <button id="aprobar" className="primario" onClick={() => resolver(true)}
            disabled={bloqueado || !viable}>
            <Check size={15} aria-hidden /> Aprobar
          </button>
        </div>
      )}
    </div>
  )
}
