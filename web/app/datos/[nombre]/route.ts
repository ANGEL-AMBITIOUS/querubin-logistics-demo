import { corteUnico, DetalleIncompleto, leerVistas, perfilUnico, SinPerfil, type Vistas } from '../../../components/panel'
import { errorPublico } from '../../../components/vacaciones'
import { atender, consultar, leerCuerpo, nada } from '../../../lib/servidor'

type Contexto = { params: Promise<{ nombre: string }> }

// El navegador no elige tablas, columnas ni filtros: solo estas lecturas y operaciones existen.
const columnas: Record<keyof Vistas, string> = {
  mi_perfil: 'emp_id,alias,area,rol',
  saldos: 'emp_id,alias,area,anios,derecho,aprobados,saldo',
  solicitudes: 'sol_id,emp_id,alias,area,inicio,fin,estado,dias,validacion,motivo,actualizado',
  recibos: 'emp_id,periodo_id,area,sueldo,aguinaldo,prima,vales,gravado,mensual,isr_bruto,subsidio,isr,sbc,cotizados,imss,neto',
  creditos_nomina: 'emp_id,desde,hasta,tipo,retenido',
  resumen_rh: 'empleados,deposito,neto_q23,neto_q24,pendientes,actualizado',
}
const operaciones: Record<string, string[]> = {
  calendario_vacaciones: [],
  solicitar_vacaciones: ['p_inicio', 'p_fin'],
  resolver_solicitud_vacaciones: ['p_sol_id', 'p_aprobar', 'p_motivo'],
}

export async function GET(request: Request, { params }: Contexto) {
  const { nombre } = await params
  if (nombre !== 'panel' && nombre !== 'mi_perfil') return nada(404)
  return atender(request, async sesion => {
    const signal = AbortSignal.any([request.signal, AbortSignal.timeout(8000)])
    async function leer<T extends keyof Vistas>(vista: T, empId?: string): Promise<Vistas[T][]> {
      const filtro = empId ? `&emp_id=eq.${encodeURIComponent(empId)}` : ''
      const r = await consultar(`${vista}?select=${columnas[vista]}${filtro}`, sesion, signal)
      if (r.status === 401 || r.status === 403) throw new SinPerfil()
      if (!r.ok) throw new Error('No se pudo leer la vista.')
      return r.json()
    }
    try {
      if (nombre !== 'panel') return Response.json([perfilUnico(await leer(nombre))])
      const panel = await leerVistas(leer)
      const fecha = await consultar('parametros_ley?select=fecha&clave=eq.Corte', sesion, signal)
      if (fecha.status === 401 || fecha.status === 403) throw new SinPerfil()
      if (!fecha.ok) throw new Error('No se pudo leer el corte.')
      const corte = corteUnico(await fecha.json())
      return Response.json({ ...panel, corte })
    } catch (error) {
      if (error instanceof SinPerfil) return nada(403)
      if (error instanceof DetalleIncompleto) return nada(409)
      throw error
    }
  })
}

export async function POST(request: Request, { params }: Contexto) {
  const { nombre } = await params
  const cuerpo = await leerCuerpo(request)
  if (!Object.hasOwn(operaciones, nombre)) return nada(404)
  if (!cuerpo) return nada(400)
  return atender(request, async sesion => {
    // Sin request.signal: una escritura puede haberse aplicado aunque el navegador ya no espere.
    const signal = AbortSignal.timeout(9000)
    if (nombre === 'resolver_solicitud_vacaciones') {
      const r = await consultar(`mi_perfil?select=${columnas.mi_perfil}`, sesion, signal)
      if (!r.ok) return nada(r.status === 401 || r.status === 403 ? 403 : 502)
      try {
        if (perfilUnico(await r.json()).rol !== 'rh') return nada(403)
      } catch (error) {
        if (error instanceof SinPerfil) return nada(403)
        throw error
      }
    }
    const r = await consultar('rpc/' + nombre, sesion, signal,
      Object.fromEntries(operaciones[nombre].map(clave => [clave, cuerpo[clave]])))
    const dato = await r.json()
    return r.ok ? Response.json(dato) : Response.json(errorPublico(dato), { status: r.status === 401 ? 403 : r.status })
  })
}
