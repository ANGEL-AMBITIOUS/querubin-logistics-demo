// Cada carga mantiene su propio canal de eventos. La sesión y PKCE pertenecen
// solo a esta pestaña; los datos de las vistas se vuelven a pedir con RLS.
export function almacenamiento(id: string, tab: Pick<Storage, "getItem" | "setItem" | "removeItem">) {
  const memoria = new Map<string, string>()
  function nombre(k: string) {
    if (k === id) return "ql-session-v1"
    if (k.startsWith(id + "-") && k.endsWith("-code-verifier")) return "ql-oauth" + k.slice(id.length)
    return null
  }
  return {
    getItem(k: string) {
      const clave = nombre(k)
      return clave ? tab.getItem(clave) : memoria.get(k) ?? null
    },
    setItem(k: string, v: string) {
      const clave = nombre(k)
      if (clave) tab.setItem(clave, v)
      else memoria.set(k, v)
    },
    removeItem(k: string) {
      const clave = nombre(k)
      if (clave) tab.removeItem(clave)
      else memoria.delete(k)
    },
  }
}

export function retorno(query: string, hash: string) {
  const p = new URLSearchParams(query)
  if (p.has("error") || /(?:^#|&)(?:access_token|refresh_token|error)=/.test(hash)) return false
  if (!p.has("code")) return null
  const code = p.get("code")
  if (p.getAll("code").length !== 1 || p.getAll("sb_flow_id").length > 1 || !code || code.length > 1024) return false
  return { code, flowId: p.get("sb_flow_id") ?? undefined }
}
