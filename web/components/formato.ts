export const area = (texto: string) => texto
export const dias = (n: number) => n === 1 ? "1 día" : n + " días"

const corto = new Intl.DateTimeFormat("es-MX", {
  day: "numeric", month: "short", timeZone: "America/Mexico_City",
})

export function fecha(iso: string) {
  return corto.format(new Date(iso + "T12:00:00-06:00")).replace(".", "")
}

export function pesos(valor?: string) {
  if (typeof valor !== "string" || !/^-?\d+\.\d{2}$/.test(valor)) return "Sin dato"
  const [entero, centavos] = valor.split(".")
  return "$" + entero.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." + centavos
}

export function normalizar(texto: string) {
  return texto.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLocaleLowerCase("es-MX").trim()
}
