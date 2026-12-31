import { abrirSesion, atender, destino, fallo, guardar, ipDe, leerCuerpo, nada, pestana, publicable, vaciar } from '../../lib/servidor'

export async function POST(request: Request) {
  const llave = pestana(request), { correo, clave } = await leerCuerpo(request) ?? {}
  if (!llave || typeof correo !== 'string' || typeof clave !== 'string') return nada(400)
  try {
    return guardar(request, await abrirSesion('password', { email: correo, password: clave }, ipDe(request)), llave)
  } catch (error) {
    return fallo(error)
  }
}

export async function DELETE(request: Request) {
  const r = await atender(request, async sesion => {
    const cierre = await fetch(`${destino()}/auth/v1/logout?scope=local`, {
      method: 'POST', headers: { apikey: publicable(), authorization: 'Bearer ' + sesion.a },
      cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(8000),
    }).catch(() => null)
    // 401, 403 y 404: Supabase ya no reconoce la sesión, que es lo que se pidió.
    return nada(cierre && (cierre.ok || [401, 403, 404].includes(cierre.status)) ? 204 : 503)
  })
  const vacia = vaciar(request)
  if (vacia) r.headers.append('set-cookie', vacia)
  return r
}
