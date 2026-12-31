'use client'

import { Monitor, Moon, Sun } from 'lucide-react'
import { useEffect, useState } from 'react'
import { appearanceKey, resolveAppearance, type Appearance } from '../lib/appearance'

export const nombres: Record<Appearance, string> = { system: 'Automático', light: 'Claro', dark: 'Oscuro' }

function normalize(value?: string | null): Appearance {
  return value === 'light' || value === 'dark' ? value : 'system'
}

function sync(mode: Appearance) {
  const root = document.documentElement
  root.dataset.mode = mode
  root.dataset.theme = resolveAppearance(mode, !!window.matchMedia?.('(prefers-color-scheme: dark)').matches)
  return root.dataset.theme
}

export function useAppearance() {
  // Solo se monta en el navegador, tras revisar la sesión: nace con el tema que ya está a la vista.
  const [choice, setChoice] = useState(() => normalize(document.documentElement.dataset.mode))
  const [dark, setDark] = useState(() => document.documentElement.dataset.theme === 'dark')
  function reflect(mode: Appearance) {
    setChoice(mode)
    setDark(sync(mode) === 'dark')
  }
  useEffect(() => {
    const mq = window.matchMedia?.('(prefers-color-scheme: dark)')
    const apply = () => reflect(normalize(document.documentElement.dataset.mode))
    const onStorage = (event: StorageEvent) => {
      if (event.key === appearanceKey || event.key === null) reflect(normalize(event.newValue))
    }
    const frame = requestAnimationFrame(apply)
    mq?.addEventListener('change', apply)
    window.addEventListener('storage', onStorage)
    window.addEventListener('pageshow', apply)
    return () => {
      cancelAnimationFrame(frame)
      mq?.removeEventListener('change', apply)
      window.removeEventListener('storage', onStorage)
      window.removeEventListener('pageshow', apply)
    }
  }, [])
  function choose(value: string) {
    const mode = normalize(value)
    try {
      if (mode === 'system') localStorage.removeItem(appearanceKey)
      else localStorage.setItem(appearanceKey, mode)
    } catch { /* Private browsing: keep the choice for this page only. */ }
    reflect(mode)
  }
  return { choice, dark, choose }
}

export function Apariencia() {
  const { choice, dark, choose } = useAppearance()
  const Icon = choice === 'system' ? Monitor : dark ? Moon : Sun
  const current = dark ? 'oscuro' : 'claro'
  return <label className="apariencia" title={choice==='system' ? `Automático · ahora ${current}` : `Modo ${current}`}>
    <Icon size={18} aria-hidden />
    <select id="appearance" aria-label="Apariencia" aria-describedby="appearance-current" value={choice} onChange={e=>choose(e.target.value)}>
      {Object.entries(nombres).map(([modo, nombre]) => <option key={modo} value={modo}>{nombre}</option>)}
    </select>
    <span id="appearance-current" className="sr-only">Ahora en modo {current}</span>
  </label>
}
