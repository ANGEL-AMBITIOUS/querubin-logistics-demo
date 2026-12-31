import type { Metadata } from "next"
import { headers } from "next/headers"
import { beforePaint } from "../lib/appearance"
import { connection } from "next/server"
import "@fontsource-variable/inter"
import "./globals.css"

export const metadata: Metadata = {
  title: "Querubín Logistics · Portal de personal",
  description: "Vacaciones y recibos de nómina de Querubín Logistics.",
  robots: { index: false, follow: false },
}

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  await connection()
  const nonce = (await headers()).get("x-nonce") ?? undefined
  return (
    <html lang="es-MX" suppressHydrationWarning>
      <head>
        <meta name="color-scheme" content="light dark" />
        <script nonce={nonce} dangerouslySetInnerHTML={{__html:beforePaint}} />
      </head>
      <body className="tabular-nums">{children}</body>
    </html>
  )
}
