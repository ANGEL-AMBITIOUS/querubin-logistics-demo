// Corre dentro de un Worker. A la página solo le envía palabras, nunca el token.
const { url, token, temas, dura } = self.canal
const socket = new WebSocket(url)
const pendientes = new Set()
let ref = 0, latido = ""

function enviar(topic, event, payload) {
  const id = String(++ref)
  socket.send(JSON.stringify({ topic, event, payload, ref: id, join_ref: event === "phx_join" ? id : null }))
  return id
}

function terminar(motivo) {
  self.postMessage(motivo)
  self.close()
}

socket.onopen = () => {
  for (const tema of temas) pendientes.add(enviar("realtime:" + tema, "phx_join", { access_token: token, config: {
    private: true, broadcast: { ack: false, self: false }, presence: { enabled: false }, postgres_changes: [],
  } }))
}
socket.onclose = () => terminar("caido")
socket.onmessage = ({ data }) => {
  const { event, payload, ref: id } = JSON.parse(data)
  if (event === "phx_reply" && id === latido) latido = ""
  else if (event === "phx_reply" && pendientes.delete(id)) {
    if (payload.status !== "ok") terminar("caido")
    else if (!pendientes.size) self.postMessage("listo")
  } else if (event === "broadcast" && payload.event === "cambio") self.postMessage("cambio")
  else if (event === "phx_error" || event === "phx_close" || (event === "system" && payload.status === "error")) terminar("caido")
}
setInterval(() => {
  if (latido) terminar("caido")
  else if (socket.readyState === WebSocket.OPEN) latido = enviar("phoenix", "heartbeat", {})
}, 25000)
// Un minuto antes de vencer se pide un relevo con token nuevo.
setTimeout(() => terminar("renovar"), Math.max(dura - 60, 1) * 1000)
