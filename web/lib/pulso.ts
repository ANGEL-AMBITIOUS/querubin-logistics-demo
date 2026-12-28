import type { Panel, Persona, Certificado, Solicitud } from '../components/panel'

const localDate = new Intl.DateTimeFormat('en-CA', {timeZone:'America/Mexico_City', year:'numeric', month:'2-digit', day:'2-digit'})
export function fechaCDMX(now = new Date()) {
  const fields = localDate.formatToParts(now)
  return ['year','month','day'].map(type => fields.find(f => f.type === type)!.value).join('-')
}
export function validarPadron(personas: Pick<Persona,'emp_id'>[]) {
  const ids = new Set(personas.map(p=>p.emp_id?.trim()))
  if (ids.size > 10 || ids.size !== personas.length || [...ids].some(id => !id)) {
    throw new Error('Padrón no conciliado. Revisa el máximo de diez personas y sus claves.')
  }
}
export function vigencia(c: Pick<Certificado,'vence'>, fecha: string) {
  const dias = (Date.parse(c.vence)-Date.parse(fecha))/86400000
  return Number.isInteger(dias) ? dias : null
}

type Source = Pick<Panel,'perfil'|'saldos'|'cobertura'|'solicitudes'|'certificados'|'festivos'>
export function coberturaComprobada(cobertura: Panel['cobertura'], saldos: Pick<Persona,'area'>[], fecha:string) {
  const areaSize = new Map<string, number>()
  for (const s of saldos) areaSize.set(s.area,(areaSize.get(s.area)??0)+1)
  const hoy = cobertura.filter(c=>c.fecha===fecha)
  const completo = hoy.length>0 && hoy.length===areaSize.size &&
    new Set(hoy.map(c=>c.area)).size===hoy.length && hoy.every(c=>
      c.plantilla===areaSize.get(c.area) && Number.isInteger(c.presentes) && c.presentes>=0 &&
      c.ausentes>=0 && c.presentes+c.ausentes===c.plantilla && Number.isSafeInteger(c.minimo) && c.minimo>=1 && c.margen===c.presentes-c.minimo)
  return completo ? hoy : []
}

// Una fila ausente no basta para declarar un descanso.
export function calendarioLaboral(fecha: string, festivos: readonly { fecha: string }[] = []) {
  const dia = new Date(fecha+'T00:00:00Z').getUTCDay()
  return { festivo: festivos.some(d => d.fecha === fecha), finSemana: dia === 0 || dia === 6 }
}

export function pulso(datos: Source, fecha: string) {
  const { perfil, saldos, solicitudes, certificados } = datos
  validarPadron(saldos)
  const hoy = coberturaComprobada(datos.cobertura,saldos,fecha)
  const {festivo, finSemana} = calendarioLaboral(fecha, datos.festivos)
  const completo = perfil.rol!=='empleado' && !festivo && !finSemana && hoy.length>0
  const pendientes = solicitudes.filter(s=>s.estado==='Pendiente')
  const aplica = (s: Solicitud) => s.inicio<=fecha && s.fin>=fecha
  const fuera = new Set(solicitudes.filter(s=>s.estado==='Aprobada' && aplica(s)).map(s=>s.emp_id))
  const riesgos = completo ? hoy.filter(c=>{
    const nuevas=new Set(pendientes.filter(s=>s.area===c.area && aplica(s) && !fuera.has(s.emp_id)).map(s=>s.emp_id))
    return nuevas.size>0 && nuevas.size>c.margen
  }) : []
  const plazos=certificados.map(c=>vigencia(c,fecha))
  return {
    festivo, finSemana,
    presentes:completo ? hoy.reduce((n,c)=>n+c.presentes,0) : null,
    sinMargen:completo ? hoy.filter(c=>c.margen===0).length : null,
    bajoMinimo:completo ? hoy.filter(c=>c.margen<0).length : null,
    enRiesgo:completo ? riesgos.length : null,
    areasRiesgo:riesgos.map(c=>c.area),
    pendientes:pendientes.length,
    revisables:pendientes.filter(s=>s.emp_id!==perfil.emp_id && (perfil.rol==='rh'||(perfil.rol==='supervisor' && s.area===perfil.area))).length,
    vencidas:plazos.filter(n=>n!==null && n<0).length,
    proximas:plazos.filter(n=>n!==null && n>=0 && n<=30).length,
    sinVigencia:plazos.includes(null),
  }
}
