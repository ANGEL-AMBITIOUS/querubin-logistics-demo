export type Appearance = 'system' | 'light' | 'dark'
export const appearanceKey = 'ql.appearance.v1'
export function resolveAppearance(choice: unknown, dark: boolean): 'light' | 'dark' {
  if (choice === 'dark' || choice === 'light') return choice
  return dark ? 'dark' : 'light'
}

// Fixed source only; the per-request CSP nonce comes from the existing proxy.
export const beforePaint = `(()=>{const root=document.documentElement;let mode='system';try{const value=localStorage.getItem('${appearanceKey}');if(value==='dark'||value==='light')mode=value}catch{}root.dataset.mode=mode;root.dataset.theme=mode==='system'?(window.matchMedia?.('(prefers-color-scheme: dark)').matches?'dark':'light'):mode})()`
