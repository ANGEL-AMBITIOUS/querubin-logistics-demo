import { CalendarPlus, Check, X } from "lucide-react"
import { useState, type FormEvent } from "react"
import { puedeResolver, type Operaciones, type Perfil, type Saldo, type Solicitud } from "./datos"
import { dias, fecha } from "./formato"

type NuevaProps = Operaciones & {
  propio: Saldo
  cerrar: () => void
  enviada: () => void
}

export function Nueva({ propio, cerrar, enviada, guardar, ocupado }: NuevaProps) {
  const [inicio, cambiarInicio] = useState("")
  const [fin, cambiarFin] = useState("")
  const [confirmado, confirmar] = useState(false)
  const motivo = propio.anios < 1 ? "Debes cumplir un año de antigüedad."
    : propio.saldo < 1 ? "No quedan días disponibles."
      : fin && fin < inicio ? "La fecha final debe ser igual o posterior al inicio." : ""
  const bloqueado = ocupado || !inicio || !fin || Boolean(motivo) || !confirmado

  async function enviar(evento: FormEvent<HTMLFormElement>) {
    evento.preventDefault()
    if (!bloqueado && await guardar({ inicio, fin })) enviada()
  }

  return (
    <form id="nueva" className="tarjeta nueva" onSubmit={enviar}>
      <div className="encabezado">
        <h2>Solicitar mis vacaciones</h2>
        <button type="button" onClick={cerrar} disabled={ocupado} aria-label="Cerrar solicitud">
          <X size={18} aria-hidden />
        </button>
      </div>
      <p>{propio.alias} · {dias(propio.saldo)} disponibles · 21 dic 2026 al 29 ene 2027</p>
      <div className="campos">
        <label>Inicio
          <input id="inicio" type="date" required min="2026-12-21" max="2027-01-29"
            value={inicio} disabled={ocupado} onChange={(e) => { cambiarInicio(e.target.value); confirmar(false) }} />
        </label>
        <label>Fin
          <input id="fin" type="date" required min={inicio || "2026-12-21"} max="2027-01-29"
            value={fin} disabled={ocupado} onChange={(e) => { cambiarFin(e.target.value); confirmar(false) }} />
        </label>
      </div>
      {inicio && fin && !motivo && (
        <label className="confirmacion">
          <input id="confirmar" type="checkbox" required checked={confirmado} disabled={ocupado}
            onChange={e => confirmar(e.target.checked)} />
          Confirmo mi solicitud del {fecha(inicio)} {inicio.slice(0,4)} al {fecha(fin)} {fin.slice(0,4)}.
        </label>
      )}
      <div className="campos">
        <button className="primario" id="enviar" disabled={bloqueado}>
          <CalendarPlus size={16} aria-hidden /> Enviar solicitud
        </button>
      </div>
      {motivo ? <p role="alert">{motivo}</p> : (
        <p>Se validan saldo y cobertura al enviar. Se excluyen fines de semana, 25 dic y 1 ene.</p>
      )}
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
