import { useLayoutEffect, useRef } from "react"
import { useSearchParams } from "next/navigation"
import type { Consulta } from "./consulta-excel"

// La vista y la tabla proceden del catálogo de Supabase. El ancla solo existe en el portal.
export function enlaceHoja(h: NonNullable<Consulta["hojas"]>[number]) {
  const secciones: Record<string, string> = {
    Recibo_Estado_Cuenta: "recibo", Inicio_RH: "asistencia", Dashboard_Turnos: "turnos",
    tbl_Empleados: "directorio", tbl_Solicitudes_Vac: "solicitudes",
    tbl_Nomina_Quincenal: "nomina", tbl_Certificados: "certificados",
    Auditoria_Control: "controles", Resumen_Laboral: "contrato",
  }
  const params = new URLSearchParams("vista=" + h.destino)
  const destino = params.has("tabla") ? "comprobantes" : secciones[h.hoja]
  if (destino) params.set("seccion", destino)
  return "?" + params.toString()
}

// Espera al bloque de la hoja. Un refresco de datos no debe robar el foco al usuario.
export function useDestinoLibro(listo: boolean, permitidas: readonly string[]) {
  const parte = useSearchParams().get("seccion")
  const destino = parte && permitidas.includes(parte) ? parte : null
  const anterior = useRef<string | null>(null)
  useLayoutEffect(() => {
    if (!destino) { anterior.current = null; return }
    if (!listo || anterior.current === destino) return
    const panel = document.getElementById(destino)
    if (!panel) return
    anterior.current = destino
    panel.focus({ preventScroll: true })
    panel.scrollIntoView({ block: "start" })
  }, [listo,destino])
}
