import { createCipheriv, createDecipheriv, createHmac, randomBytes } from 'node:crypto'

// La sesión se parte en dos: la cookie HttpOnly lleva los tokens cifrados y la pestaña conserva
// la llave. JavaScript no puede leer la cookie y la cookie no abre sin la llave, así que el
// servidor no necesita guardar ningún secreto propio.
export type Uso = 'sesion' | 'google' | 'avisos'

const derivar = (llave: Buffer, para: string) => createHmac('sha256', llave).update('ql:' + para).digest()

export function leerLlave(valor: string | null) {
  return valor && /^[\w-]{43}$/.test(valor) ? Buffer.from(valor, 'base64url') : null
}

export function nombreCookie(llave: Buffer, uso: Uso) {
  return `__Host-ql-${uso}-` + derivar(llave, 'nombre:' + uso).toString('hex').slice(0, 16)
}

export function sellar(dato: object, llave: Buffer, uso: Uso) {
  const iv = randomBytes(12)
  const cifra = createCipheriv('aes-256-gcm', derivar(llave, 'cifrado:' + uso), iv)
  const cuerpo = Buffer.concat([cifra.update(JSON.stringify(dato)), cifra.final()])
  return Buffer.concat([iv, cifra.getAuthTag(), cuerpo]).toString('base64url')
}

export function abrir<T>(sello: string | undefined, llave: Buffer, uso: Uso): T | null {
  try {
    const datos = Buffer.from(sello ?? '', 'base64url')
    const cifra = createDecipheriv('aes-256-gcm', derivar(llave, 'cifrado:' + uso), datos.subarray(0, 12), { authTagLength: 16 })
    cifra.setAuthTag(datos.subarray(12, 28))
    return JSON.parse(Buffer.concat([cifra.update(datos.subarray(28)), cifra.final()]).toString())
  } catch {
    return null
  }
}
