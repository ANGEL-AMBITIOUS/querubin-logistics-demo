import type { Consulta } from "./consulta-excel"

export type TipoCierre = "pagos" | "vacaciones" | "salarios" | "creditos" | "patronal"
export type Ejemplo = Record<string,string>
type Estado = "Válido" | "Parcial" | "Cuadra" | "Diferencia" | "Operado" | "Rechazado" | "Pendiente" | "Recibido" | "Revisar"
const resultado = (estado: Estado, detalle: string) => ({estado, detalle})
const revisar = (detalle: string) => resultado("Revisar",detalle)

// La captura es texto decimal. Los importes se comparan en centavos enteros.
function unidades(valor: string, escala = 2) {
  if (!/^\d{1,15}(?:\.\d+)?$/.test(valor)) return null
  const [pesos, fraccion = ""] = valor.split(".")
  if (fraccion.length > escala) return null
  return BigInt(pesos + fraccion.padEnd(escala,"0"))
}
function mxn(n: bigint) {
  const valor = n < 0n ? -n : n
  return (n < 0n ? "−" : "") + "$" + String(valor / 100n).replace(/\B(?=(\d{3})+(?!\d))/g,",") +
    "." + String(valor % 100n).padStart(2,"0")
}
function valida(dia: string) {
  return /^\d{4}-\d{2}-\d{2}$/.test(dia) && Number.isFinite(Date.parse(dia)) &&
    new Date(dia).toISOString().slice(0,10) === dia
}

function vacaciones(d: Ejemplo, libro: Consulta) {
  const { ingreso, derecho } = libro.ficha
  const anio = Number(d.desde.slice(0,4)) - Number(d.desde.slice(5) < ingreso.slice(5))
  const aniversario = (y: number) => new Date(Date.UTC(y, Number(ingreso.slice(5,7))-1, Number(ingreso.slice(8)))).toISOString().slice(0,10)
  const ciclo = aniversario(anio)
  if (ciclo <= ingreso || d.hasta >= aniversario(anio+1)) return revisar("Elige un solo ciclo desde el primer aniversario.")
  const festivos = new Set(libro.festivos.map(f=>f.fecha))
  let habiles = 0
  const fin = Date.parse(d.hasta)
  for (let t=Date.parse(d.desde); t<=fin; t+=86400000) {
    const dia = new Date(t)
    if (dia.getUTCDay()%6 && !festivos.has(dia.toISOString().slice(0,10))) habiles++
  }
  if (!/^[1-9]\d{0,2}$/.test(d.dias) || Number(d.dias)>habiles)
    return revisar("Indica días enteros positivos. Días hábiles del intervalo según el libro · "+habiles)
  if (libro.vacaciones.some(v=>String(v.inicio)<=d.hasta && String(v.fin)>=d.desde))
    return revisar("El periodo coincide con una constancia de disfrute.")
  const tomados = libro.vacaciones.filter(v=>v.ciclo===ciclo).reduce((s,v)=>s+Number(v.dias),0)
  if (tomados+Number(d.dias)>derecho) return revisar("El disfrute superaría el derecho del ciclo.")
  return resultado("Válido","Ciclo desde "+ciclo+" · Hábiles "+habiles+" · Días de disfrute simulados "+d.dias)
}

export function evaluar(tipo: TipoCierre, d: Ejemplo, libro: Consulta) {
  const individual = tipo === "pagos" || tipo === "salarios"
  const desde = individual ? d.fecha : d.desde
  const hasta = individual ? d.fecha : d.hasta
  const minimo = tipo === "patronal" ? "1900-01-01" : libro.ficha.ingreso
  if (!valida(desde) || !valida(hasta) || desde<minimo || hasta<desde || hasta>libro.corte)
    return revisar("Usa fechas en orden entre "+minimo+" y "+libro.corte+".")
  const dinero = "Usa importes no negativos en MXN con un máximo de dos decimales."
  if (tipo === "vacaciones") return vacaciones(d,libro)
  if (tipo === "pagos") {
    const bruto=unidades(d.bruto), isr=unidades(d.isr), imss=unidades(d.imss), otros=unidades(d.otros), neto=unidades(d.neto)
    const vivienda=d.vivienda==="" ? 0n : unidades(d.vivienda)
    if (bruto===null || isr===null || imss===null || otros===null || neto===null || vivienda===null) return revisar(dinero)
    const esperado = bruto-isr-imss-otros-vivienda
    if (esperado!==neto) return revisar("Neto calculado "+mxn(esperado)+" · Diferencia frente al depósito "+mxn(esperado-neto))
    return d.vivienda==="" ? resultado("Parcial","Falta confirmar vivienda. Escribe 0 si el aviso acredita cero.")
      : resultado("Válido","Neto calculado "+mxn(esperado)+" · Diferencia $0.00")
  }
  if (tipo === "salarios") {
    if (!(unidades(d.sd) && unidades(d.sbc))) return revisar("El salario diario y el SBC deben ser positivos, con hasta dos decimales.")
    if (libro.salarios.some(s=>s.fecha===desde)) return revisar("Ya hay un movimiento en esa fecha.")
    if (d.documento!=="Sí") return revisar("Falta el documento de origen.")
    if (!d.recibido && !d.resultado && d.constancia==="No") return resultado("Pendiente","Falta acuse de recepción.")
    if (!valida(d.recibido) || d.recibido<desde || d.recibido>libro.corte) return revisar("El acuse debe estar entre la vigencia y el corte.")
    if (!d.resultado && d.constancia==="No") return resultado("Recibido","El acuse acredita recepción. Falta la resolución.")
    if (d.constancia!=="Sí" || !d.resultado) return revisar("Se requieren resolución y constancia juntas.")
    return d.resultado==="Operado" ? resultado("Operado","El ejemplo tiene acuse y constancia de operación.")
      : resultado("Rechazado","La resolución rechaza el movimiento. Conserva el salario anterior.")
  }
  if (tipo === "creditos") {
    const esperado = unidades(d.esperado), retenido = unidades(d.retenido), factor=unidades(d.factor,8)
    if (esperado===null || retenido===null) return revisar(dinero)
    if (d.aviso!=="Sí") return revisar("Falta el aviso del instituto.")
    if (libro.creditos.some(c=>c.instituto===d.instituto && String(c.desde)<=hasta && String(c.hasta)>=desde))
      return revisar("Hay otro aviso del mismo instituto en el periodo.")
    if (d.tipo==="Suspensión" ? (esperado!==0n || (d.factor!=="" && factor!==0n)) : !factor)
      return revisar("En suspensión usa factor e importe esperado en cero. En los demás casos el factor debe ser positivo.")
    if (retenido!==esperado) return resultado("Diferencia","Retenido menos esperado · "+mxn(retenido-esperado))
    if (d.instituto==="Infonavit") {
      const pagos=libro.pagos.filter(p=>p.control==="Válido" && String(p.fecha)>=desde && String(p.fecha)<=hasta)
      let vivienda=0n
      for (const p of pagos) {
        const importe=unidades(String(p.vivienda))
        if (importe===null) return resultado("Pendiente","Falta un importe de vivienda verificable en los depósitos.")
        vivienda+=importe
      }
      if (!pagos.length) return resultado("Pendiente","Faltan depósitos documentados para comprobar vivienda.")
      if (vivienda!==retenido) return resultado("Diferencia","Vivienda menos retención · "+mxn(vivienda-retenido))
    }
    return resultado("Cuadra","Retención conciliada · "+mxn(retenido))
  }
  const base=unidades(d.base), tasa=unidades(d.tasa,8), enterado=unidades(d.enterado)
  if (!base || enterado===null) return revisar("Indica una base positiva y un entero no negativo con hasta dos decimales.")
  if (!tasa || tasa>10000000000n) return revisar("Usa un porcentaje mayor que 0 y hasta 100, con hasta ocho decimales.")
  if (d.soporte!=="Sí") return revisar("Faltan entidad, referencia o fuente del cargo.")
  // Tasa porcentual a 8 decimales. ROUND positivo como Excel y numeric, al medio centavo hacia arriba.
  const calculado=(base*tasa+5000000000n)/10000000000n
  return resultado(calculado===enterado ? "Cuadra" : "Diferencia",
    "Calculado "+mxn(calculado)+" · Enterado menos calculado "+mxn(enterado-calculado))
}
