import { createHash, randomBytes } from 'node:crypto'
import { abrir, nombreCookie, sellar } from '../../../lib/boveda'
import { abrirSesion, buscar, destino, fallo, galleta, guardar, ipDe, leerCuerpo, nada, pestana } from '../../../lib/servidor'

export async function POST(request: Request) {
  const llave = pestana(request), portal = request.headers.get('origin')
  if (!llave || portal?.replace(/^https?:\/\//, '') !== request.headers.get('host')) return nada(400)
  const v = randomBytes(32).toString('base64url')
  const url = destino() + '/auth/v1/authorize?' + new URLSearchParams({
    provider: 'google', redirect_to: portal + '/', scopes: 'openid email profile', prompt: 'select_account',
    code_challenge: createHash('sha256').update(v).digest('base64url'), code_challenge_method: 's256',
  })
  return Response.json({ url }, { headers: { 'set-cookie': galleta(nombreCookie(llave, 'google'), sellar({ v }, llave, 'google'), 600) } })
}

export async function PUT(request: Request) {
  const llave = pestana(request), { codigo } = await leerCuerpo(request) ?? {}
  if (!llave || typeof codigo !== 'string') return nada(400)
  const nombre = nombreCookie(llave, 'google')
  const viaje = abrir<{ v: string }>(buscar(request, nombre), llave, 'google')
  if (!viaje) return nada(401)
  let r: Response
  try {
    r = guardar(request, await abrirSesion('pkce', { auth_code: codigo, code_verifier: viaje.v }, ipDe(request)), llave)
  } catch (error) {
    r = fallo(error)
  }
  r.headers.append('set-cookie', galleta(nombre, '', 0))
  return r
}
