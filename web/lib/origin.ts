export function apiOrigin(value: string | undefined): string {
  if (value === 'http://127.0.0.1:58671') return value
  if (value && /^https:\/\/[a-z0-9]{20}\.supabase\.co$/.test(value)) return value
  throw new Error('Origen de datos sin configurar o no permitido.')
}
