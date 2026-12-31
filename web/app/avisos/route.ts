import { randomBytes } from 'node:crypto'
import { abrir, leerLlave, nombreCookie, sellar } from '../../lib/boveda'
import { ahora, atender, buscar, consultar, destino, galleta, nada, publicable } from '../../lib/servidor'

// Realtime exige el token de acceso en el navegador. Se entrega dentro de un Worker que la página
// no puede leer: ella recibe un pase, el servidor guarda el resto en una cookie de un solo uso.
export async function POST(request: Request) {
  return atender(request, async sesion => {
    const r = await consultar('rpc/mis_canales', sesion, AbortSignal.timeout(8000), {})
    const temas = r.ok ? await r.json() : null
    if (!Array.isArray(temas) || !temas.length || temas.some(tema => typeof tema !== 'string')) return nada(503)
    const pase = randomBytes(32)
    const canal = {
      url: `${destino().replace(/^http/, 'ws')}/realtime/v1/websocket?apikey=${publicable()}&vsn=1.0.0`,
      token: sesion.a, temas, dura: sesion.x - ahora(),
    }
    return Response.json({ pase: pase.toString('base64url'), temas },
      { headers: { 'set-cookie': galleta(nombreCookie(pase, 'avisos'), sellar(canal, pase, 'avisos'), 30) } })
  }, 300)
}

export function GET(request: Request) {
  const pase = leerLlave(new URL(request.url).searchParams.get('pase'))
  const nombre = pase && nombreCookie(pase, 'avisos')
  // El navegador fija estas cabeceras y ningún script puede cambiarlas. El modo distingue al Worker
  // de un import de texto hecho desde otro, que Safari también anuncia como "worker".
  const canal = nombre && request.headers.get('sec-fetch-site') === 'same-origin' &&
    request.headers.get('sec-fetch-dest') === 'worker' && request.headers.get('sec-fetch-mode') === 'same-origin' &&
    abrir<object>(buscar(request, nombre), pase, 'avisos')
  if (!canal) return nada(403)
  // "with" solo existe en scripts clásicos. El estándar permitiría precargar esto como módulo
  // (modulepreload as=worker) y ejecutarlo en la página; así ni siquiera compila allí.
  return new Response(`with(self)canal=${JSON.stringify(canal)};importScripts("/avisos.js")`, {
    headers: { 'content-type': 'text/javascript; charset=utf-8', 'set-cookie': galleta(nombre, '', 0) },
  })
}
