import { coberturaComprobada } from "../lib/pulso"
import { fechaCobertura } from "./fecha-cobertura"
import { useState } from "react"
import { BarChart, Bar, XAxis, YAxis, ResponsiveContainer, LabelList } from "recharts"
import type { Cobertura, Panel, Saldo } from "./datos"
import { area, dias, fecha } from "./formato"

type Medida = { nombre: string, valor: number, resto: number }

function Grafica({ medidas }: { medidas: Medida[] }) {
  return (
    <div aria-hidden="true" className="grafica">
      <ResponsiveContainer width="100%" height="100%" initialDimension={{ width: 260, height: 224 }}>
        <BarChart data={medidas} layout="vertical" barSize={18} accessibilityLayer={false}
          margin={{ left: 0, right: 12, top: 0, bottom: 0 }}>
          <XAxis type="number" hide allowDecimals={false} domain={[0, "dataMax"]} />
          <YAxis type="category" dataKey="nombre" width={106} axisLine={false}
            tickLine={false} tick={{ fontSize: 12, fill: "var(--ink)" }} />
          <Bar stackId="cantidad" dataKey="valor" fill="var(--bar)" isAnimationActive={false}>
            <LabelList dataKey="valor" fill="var(--bar-text)" fontSize={12} position="center" />
          </Bar>
          <Bar stackId="cantidad" dataKey="resto" fill="var(--line)" isAnimationActive={false} />
        </BarChart>
      </ResponsiveContainer>
    </div>
  )
}

export function Resumen({ cobertura, propio, plantilla, festivos }: {
  cobertura: Cobertura[], propio: Saldo, plantilla: Saldo[], festivos: Panel["festivos"]
}) {
  const [dia, seleccionar] = useState("")
  const fechas = Array.from(new Set(cobertura.map((c) => c.fecha)))
  const { fecha: elegida, hoy: actual, descanso, opciones } = fechaCobertura(fechas, dia, festivos)
  const hoy = coberturaComprobada(cobertura,plantilla,elegida)
  const medidas = hoy.map((p) => ({
    nombre: area(p.area), valor: p.presentes, resto: p.ausentes,
  }))
  const observadas = hoy.filter((c) => c.margen <= 0)

  return (
    <section data-zone="resumen" className="tarjeta resumen">
      {fechas.length > 0 && (
        <>
          <div className="encabezado flex-wrap">
            <h2>Cobertura</h2>
            <div className="flex min-w-0 items-center gap-2">
              <select id="dia-operacion" aria-label="Día de cobertura" value={elegida} onChange={e => seleccionar(e.target.value)}>
                <option value={actual}>Hoy · {fecha(actual)}</option>
                {opciones.map(({ dia, festivo }) => <option key={dia} value={dia}>{fecha(dia)}{festivo && " · Festivo"}</option>)}
              </select>
              {elegida !== actual && <button type="button" onClick={() => {
                seleccionar("")
                document.getElementById("dia-operacion")?.focus()
              }}>Hoy</button>}
            </div>
          </div>
          {descanso ? <p className="nota">{descanso}</p> : !hoy.length ? <p className="riesgo">Cobertura sin confirmar. Revisa la fecha y las áreas antes de decidir.</p> : <>
          <p className="nota">Cobertura prevista por área</p>
          {medidas.length > 1 && <Grafica medidas={medidas} />}
          <ul className={medidas.length > 1 ? "sr-only" : "my-4"}>
            {hoy.map((c) => <li key={c.area}>{area(c.area)} · {c.presentes} de {c.plantilla} previstos · mínimo {c.minimo}</li>)}
          </ul>
          <p className={observadas.length ? "riesgo" : "bien"}>
            {observadas.length
              ? "Sin margen para otra ausencia en " + observadas.map((c) => area(c.area)).join(", ") + "."
              : "Hay margen para otra ausencia por área."}
          </p>
          </>}
          <hr />
        </>
      )}
      <h2>Mis vacaciones</h2>
      <p className="nota">{propio.alias} · {area(propio.area)}</p>
      <p className="saldo">{dias(propio.saldo)} disponibles</p>
      <p>{dias(propio.aprobados)} aprobados de {propio.derecho}</p>
      <p>{propio.anios} {propio.anios === 1 ? "año" : "años"} de antigüedad al corte</p>
    </section>
  )
}
