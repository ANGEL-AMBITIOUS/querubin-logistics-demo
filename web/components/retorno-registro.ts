import { useLayoutEffect, useRef, useState } from "react"
import type { Perfil } from "./panel"

// Keep a single return point per view in this signed-in session. Browser history
// gets an opaque marker only, never the search string or employee information.
type Entrada<T> = { id: string, alcance: string, filtros: T, foco: string }
export type Retorno<T> = {
  entrada?: Entrada<T>
  guardar: (entrada: Entrada<T>) => void
}

export function alcanceRegistro({ rol, emp_id, area }: Perfil) {
  return JSON.stringify([rol,emp_id,area])
}

export function useRetorno<T>(memoria: Retorno<T>, listo: boolean, respaldo: string, perfil: Perfil) {
  const alcance = alcanceRegistro(perfil)
  const [entrada] = useState(() => memoria.entrada?.alcance === alcance && memoria.entrada.id === window.history.state?.registro
    ? memoria.entrada : undefined)
  const restaurado = useRef(false)
  useLayoutEffect(() => {
    if (!entrada || !listo || restaurado.current) return
    restaurado.current = true
    const destino = document.getElementById(entrada.foco) ?? document.getElementById(respaldo)
    const control = destino?.closest("a") ?? destino
    control?.focus()
  }, [entrada, listo, respaldo])

  function recordar(filtros: T, foco: string) {
    const id = crypto.randomUUID()
    window.history.replaceState({ registro: id }, "")
    memoria.guardar({ id, alcance, filtros, foco })
  }
  return { anterior: entrada?.filtros, recordar }
}
