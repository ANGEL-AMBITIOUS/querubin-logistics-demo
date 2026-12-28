import { AlertTriangle, ArrowRight, CalendarDays, CircleHelp } from 'lucide-react'
import type { Panel } from './panel'
import { area, dias, fecha as mostrarFecha } from './formato'
import { fechaCDMX, pulso } from '../lib/pulso'
import type { Seccion } from './cola'

export function PulsoDia({datos, abrir, periodo='2026-Q24', resumen}: {datos: Panel, resumen?: ReturnType<typeof pulso>, abrir?: (s: Seccion)=>void, periodo?: string}) {
  const fecha = fechaCDMX()
  const p = resumen ?? pulso(datos,fecha)
  const personal = datos.perfil.rol === 'empleado'
  const descanso = p.festivo || p.finSemana
  const falta = !personal && !descanso && p.presentes === null
  const peligro = Boolean(p.bajoMinimo || p.enRiesgo)
  const Icon = falta ? CircleHelp : peligro ? AlertTriangle : CalendarDays
  const decision = personal ? `${dias(datos.propio.saldo)} disponibles` :
    p.festivo ? 'Día festivo' : p.finSemana ? 'Fin de semana' : falta ? 'Cobertura de hoy sin confirmar' :
    `${p.presentes} de ${datos.saldos.length} previstos hoy`
  const mensaje = personal ? 'Tu saldo y tus solicitudes' :
    descanso ? 'El calendario no programa cobertura hoy.' : falta ? 'Falta el corte del día. Confirma la cobertura antes de aprobar.' :
    p.bajoMinimo ? `${p.bajoMinimo} ${p.bajoMinimo===1?'área por debajo':'áreas por debajo'} del mínimo.` :
    p.enRiesgo ? `Aprobar todas las pendientes de hoy dejaría sin cobertura mínima a ${p.areasRiesgo.map(area).join(', ')}.` :
    p.sinMargen ? `${p.sinMargen} ${p.sinMargen===1?'área sin margen':'áreas sin margen'} para otra ausencia.` : 'Cobertura prevista según vacaciones aprobadas, no asistencia registrada.'
  const payroll = datos.recibos.filter(r=>r.periodo_id===periodo).length
  const section: Seccion = p.enRiesgo || p.revisables ? 'vacaciones' : p.vencidas ? 'certificados' : p.pendientes ? 'vacaciones' : p.proximas ? 'certificados' : 'nomina'
  const cta = section==='vacaciones'?'Ver solicitudes':section==='certificados'?'Ver constancias':'Consultar recibos'
  const go = () => {
    if (abrir) return abrir(section)
    const url=new URL(window.location.href)
    url.search=''
    url.searchParams.set('vista','operacion')
    url.searchParams.set('seccion',section)
    if (section!=='nomina') url.searchParams.set('pulso','1')
    window.history.pushState(null,'',url)
  }
  if (resumen) {
    const areas = datos.cobertura.filter(c => c.fecha === fecha && (p.bajoMinimo ? c.margen < 0 : c.margen === 0))
      .map(c => area(c.area)).join(', ')
    const alerta = p.bajoMinimo ? `Por debajo del mínimo: ${areas}.` :
      !p.enRiesgo && p.sinMargen ? `Sin margen para otra ausencia: ${areas}.` : mensaje
    return <section data-pulse className="corte-dia" aria-label="Pulso del día">
      <div>
        <h2>{p.presentes === null ? decision : `${p.presentes} previstos hoy`} <span>{mostrarFecha(fecha)} · CDMX · Datos simulados</span></h2>
        <p className={peligro ? 'pulso-peligro' : falta || p.sinMargen ? 'riesgo' : undefined}>
          <Icon aria-hidden size={16}/>{alerta}
        </p>
      </div>
      <button type="button" className="primario" onClick={go}>{cta}<ArrowRight size={16} aria-hidden/></button>
    </section>
  }
  return <section data-pulse className="pulso" aria-label="Pulso del día">
    <div className="pulso-lead">
      <Icon aria-hidden size={21}/><div><h2>Pulso del día · {mostrarFecha(fecha)} · CDMX</h2>
      <strong>{decision}</strong><p className={peligro?'pulso-peligro':falta||p.sinMargen?'riesgo':undefined}>{mensaje}</p></div>
    </div>
    <div className="pulso-medidas">
      <span><b>{p.pendientes}</b> {p.pendientes===1?'pendiente':'pendientes'}{!personal && ` · ${p.revisables} por revisar`}</span>
      <span>{p.sinVigencia ? 'DC-3 sin confirmar' : <><b>{p.vencidas}</b> DC-3 vencidas · {p.proximas} a 30 días</>}</span>
      <span><b>{payroll}</b> {payroll===1?'recibo':'recibos'} · {periodo==='2026-Q23' ? 'Q23 simulada' : 'Q24 proyectada'}</span>
    </div>
    <button type="button" className={abrir?'pulso-link':'primario'} onClick={go}>{cta}<ArrowRight size={16} aria-hidden/></button>
  </section>
}
