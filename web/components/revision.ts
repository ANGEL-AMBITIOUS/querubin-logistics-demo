// Synthetic revision for this isolated demo. Never accept a live workbook here.
const certificada = '018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e'

type Control = { referencia: string, libro_sha256: string, resultado: number, clasificacion: string }

export function estadoRevision(filas?: Control[]) {
  if (!Array.isArray(filas) || filas.length !== 33 || !filas.every((c, i) =>
    c?.referencia === `Auditoria_Control!C${8+i}` && Number.isFinite(c.resultado) &&
    ['conciliado','informativo','revisar'].includes(c.clasificacion) &&
    typeof c.libro_sha256 === 'string' && /^[a-f0-9]{64}$/.test(c.libro_sha256) &&
    c.libro_sha256 === filas[0].libro_sha256)) return 'incompleta'
  if (filas[0].libro_sha256 !== certificada) return 'desfasada'
  return filas.some(c => c.clasificacion === 'revisar' || c.resultado !== 0) ? 'revisar' : 'vigente'
}
