export const dias = (n: number) => n === 1 ? "1 día" : n + " días"

const corto = new Intl.DateTimeFormat("es-MX", {
  day: "numeric", month: "short", timeZone: "America/Mexico_City",
})

export function fecha(iso: string) {
  return corto.format(new Date(iso + "T12:00:00-06:00")).replace(".", "")
}

// Un intervalo del mismo mes se lee de corrido: «20–21 ene».
export function rango(inicio: string, fin: string, anio = false) {
  const [a, b] = [fecha(inicio), fecha(fin)]
  if (inicio === fin) return anio ? `${a} ${inicio.slice(0, 4)}` : a
  if (inicio.slice(0, 4) !== fin.slice(0, 4)) return `${a} ${inicio.slice(0, 4)} – ${b} ${fin.slice(0, 4)}`
  const texto = inicio.slice(0, 7) === fin.slice(0, 7) ? a.split(" ")[0] + "–" + b : a + " – " + b
  return anio ? texto + " " + fin.slice(0, 4) : texto
}

export function pesos(valor?: string | null) {
  if (typeof valor !== "string" || !/^-?\d+\.\d{2}$/.test(valor)) return "Sin dato"
  const [entero, centavos] = valor.split(".")
  return "$" + entero.replace(/\B(?=(\d{3})+(?!\d))/g, ",") + "." + centavos
}

// Los importes llegan como texto decimal: se suman en centavos para no perder precisión.
export function normalizar(texto: string) {
  return texto.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLocaleLowerCase("es-MX").trim()
}

const localDate = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Mexico_City", year: "numeric", month: "2-digit", day: "2-digit" })
export function fechaCDMX(now = new Date()) {
  const fields = localDate.formatToParts(now)
  return ["year", "month", "day"].map(type => fields.find(f => f.type === type)!.value).join("-")
}
