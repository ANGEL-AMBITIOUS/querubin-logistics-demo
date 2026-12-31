// Disposable GoTrue + PostgREST only. Never route or fulfill requests in the browser.
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { createInterface } from 'node:readline'
import { fileURLToPath } from 'node:url'

// Reuse only the disposable browser, never a BrowserContext or session across actors.
// A private pipe carries transient Docker fixture data, never command args or logs.
export async function integration(browser) {
  const qa = spawn('python3', ['-B','qa-sql/identity/verify.py','--browser'], {
    cwd:fileURLToPath(new URL('../../',import.meta.url)),
    stdio:['pipe','inherit','inherit','pipe'],timeout:360000,
  })
  const closed=new Promise((resolve,reject)=>{
    qa.once('error',reject)
    qa.once('close',code=>resolve(code))
  })
  let n=0
  try {
    const stream = createInterface({input:qa.stdio[3],crlfDelay:Infinity})
    for await (const line of stream) {
      const {stale,password}=JSON.parse(line)
      assert(n<2 && stale===(n===1) && typeof password==='string' && password.length>20)
      const result=await exercise(browser,password,stale)
      qa.stdin.write(JSON.stringify(result)+'\n')
      n++
    }
    assert.equal(await closed,0,'Docker API checks failed')
    assert.equal(n,2,'Missing live browser scenario')
  } finally {
    qa.stdin.end()
    await closed
  }
}

async function exercise(browser,password,stale) {
const portal = 'http://127.0.0.1:3279'
const api = 'http://127.0.0.1:58671'
const rh = 3 // The signed fixture in qa-sql/identity/client.py assigns RH to E03.
const contexts = []
const calls = [], direct = []
let stage = 'start'
let page
async function signIn(id) {
  stage = `sign-in ${id}`
  const ctx = await browser.newContext({locale:'es-MX', viewport:{width:1440,height:900}})
  contexts.push(ctx)
  page = await ctx.newPage()
  page.setDefaultTimeout(12000)
  page.on('response', r => {
    const url = new URL(r.url())
    if (url.origin === portal && /^\/(sesion|datos)/.test(url.pathname)) calls.push([id,url.pathname,r.status()])
  })
  page.on('request', r => {if (new URL(r.url()).origin === api) direct.push(r.url())})
  const entry = await page.goto(portal+'/?vista=vacaciones')
  assert.match(entry.headers()['content-security-policy'], /connect-src 'self';/)
  await page.click('#alternar-clave')
  await page.fill('#email',`e${String(id).padStart(2,'0')}@example.test`)
  await page.fill('#password',password)
  const [sesion] = await Promise.all([
    page.waitForResponse(r => r.url() === portal + '/sesion' && r.request().method() === 'POST'),
    page.locator('#ingresar').press('Enter'),
  ])
  assert.equal(sesion.status(),204,`Sign-in failed for synthetic account ${id}`)
  await page.locator('#salir').waitFor()
  await page.locator('#solicitar').waitFor()
  assert(calls.some(([i,p,s]) => i===id && p==='/datos/panel' && s===200))
  if (!stale && id === 1 && contexts.length === 1) {
    stage = 'network loss and recovery'
    const writes = []
    page.on('request', req => {
      if (req.method() === 'POST' && /\/datos\/(solicitar|resolver)/.test(req.url())) writes.push(req.method())
    })
    const staleView = page.locator('[data-state=stale]')
    await ctx.setOffline(true)
    try {
      await page.getByRole('button',{name:/Actualizar datos/}).press('Enter')
      await staleView.waitFor()
      assert.equal(await page.locator('#solicitar:enabled').count(),0)
    } finally {
      await ctx.setOffline(false)
    }
    await staleView.getByRole('button',{name:/Reintentar/}).press('Enter')
    await staleView.waitFor({state:'detached'})
    await page.locator('#solicitar:enabled').waitFor()
    assert.equal(writes.length,0)
    console.log('QA offline: writes paused, keyboard retry restored access without a duplicate')
  }
  return page
}
async function inspectRequest(folio,status) {
  await page.getByRole('button',{name:/^Todas/}).click()
  const request=page.locator('[data-solicitud]')
  await request.waitFor()
  assert.equal(await request.count(),1)
  assert((await request.getAttribute('data-solicitud'))===folio)
  assert.match(await request.innerText(), /2 días/)
  assert((await request.innerText()).includes(status))
  await request.press('Enter')
  await page.getByText(`Folio ${folio}`,{exact:true}).waitFor()
}
async function submit(selector,rpc) {
  const response = page.waitForResponse(r=> r.url()===`${portal}/datos/${rpc}` && r.request().method()==='POST')
  await page.locator(selector).press('Enter')
  const r=await response
  assert.equal(r.status(),200)
  const id=await r.json()
  assert(typeof id==='string' && id.length>0)
  return id
}
async function approvalFlow() {
  await signIn(1)
  stage='own Infonavit retention in the matching pay period'
  await page.getByRole('link',{name:'Nómina',exact:true}).click()
  const recibo = page.locator('[data-recibo]')
  const retencion = recibo.locator('[data-infonavit]')
  assert.equal(await retencion.innerText(),'Sin registro')
  await page.getByRole('button',{name:/^Q23/}).click()
  assert.equal(await retencion.innerText(),'$21.31')
  assert.doesNotMatch(await recibo.innerText(),/\$35\.17/)
  console.log('QA INFONAVIT: own documented retention in matching period, no cross-account amount')
  await page.getByRole('link',{name:'Vacaciones',exact:true}).click()
  stage='new request'
  assert.match(await page.locator('#saldo-propio').innerText(), /10 días disponibles/)
  await page.click('#solicitar')
  await page.locator('#inicio:enabled').waitFor()
  await page.fill('#inicio','2027-01-23'); await page.fill('#fin','2027-01-24')
  assert(await page.isDisabled('#enviar'))
  assert.match(await page.locator('#ayuda-fechas').innerText(), /hábil/)
  await page.fill('#inicio','2027-01-25'); await page.fill('#fin','2027-01-26')
  await page.check('#confirmar')
  const refresh = page.waitForResponse(r=>r.url()===`${portal}/datos/panel` && r.request().method()==='GET')
  const folio=await submit('#enviar','solicitar_vacaciones')
  const {solicitudes:rows} = await (await refresh).json()
  assert.equal(rows.length,1)
  assert(rows[0].sol_id===folio && rows[0].dias===2 && rows[0].estado==='Pendiente')
  stage='pending history'
  await page.locator('.mensaje[data-state=success][role=status]').waitFor()
  assert.match(await page.locator('#saldo-propio').innerText(), /10 días disponibles/)
  await inspectRequest(folio,'Pendiente')
  assert.equal(await page.locator('#aprobar').count(),0)
  await page.click('#salir')
  await signIn(4)
  stage='separate account'
  await page.locator('[data-zone=solicitudes] [data-state=empty]').waitFor()
  assert.equal(await page.locator('[data-solicitud]').count(),0)
  assert.equal(await page.getByText(folio,{exact:false}).count(),0)
  assert.equal(await page.locator('#aprobar').count(),0)
  await page.click('#salir')
  await signIn(rh)
  stage='review pending'
  const decision=page.locator('[data-solicitud]')
  await decision.press('Enter')
  await page.getByText(`Folio ${folio}`, {exact:true}).waitFor()
  await page.fill('#motivo','Cobertura confirmada en QA local')
  stage='approve same request'
  assert((await submit('#aprobar','resolver_solicitud_vacaciones'))===folio)
  await page.locator('.mensaje[data-state=success]').waitFor()
  await page.click('#salir')
  await signIn(1)
  stage='re-open durable decision'
  assert.match(await page.locator('#saldo-propio').innerText(), /8 días disponibles/)
  await inspectRequest(folio,'Aprobada')
  for(const name of ['solicitar_vacaciones','resolver_solicitud_vacaciones']) {
    assert.equal(calls.filter(([,p])=>p===`/datos/${name}`).length,1)
  }
  await page.click('#salir')
  return {folio,logins:4,requests:1,decisions:1,days:2,status:'Aprobada'}
}

async function changedCalendar() {
  await signIn(rh)
  stage='stale decision'
  const row=page.locator('[data-solicitud]')
  await row.waitFor()
  assert.equal(await row.count(),1)
  const folio=await row.getAttribute('data-solicitud')
  await row.press('Enter')
  await page.getByText(`Folio ${folio}`,{exact:true}).waitFor()
  assert.match(await page.locator(`[data-decision="${folio}"]`).innerText(), /Cambió el calendario/)
  assert(await page.isDisabled('#rechazar'))
  await page.fill('#motivo','Solicitar un nuevo periodo por cambio de calendario')
  assert(await page.isDisabled('#aprobar'))
  assert(await page.isEnabled('#rechazar'))
  assert((await submit('#rechazar','resolver_solicitud_vacaciones'))===folio)
  await page.locator('.mensaje[data-state=success]').waitFor()
  assert.equal(calls.filter(([,p])=>p==='/datos/resolver_solicitud_vacaciones').length,1)
  await page.click('#salir')
  return {folio}
}

try {
  const result = stale ? await changedCalendar() : await approvalFlow()
  assert.deepEqual(direct, [], 'The browser called Supabase directly')
  return result
} catch (error) {
  console.error('Stage:', stage, error.name, error.stack?.split('\n').find(s=>s.includes('portal-local.mjs')))
  console.error('HTTP paths:', JSON.stringify(calls.slice(-14)))
  console.error('Visible controls:',await page?.locator('button[id],input[id]').evaluateAll(els=>els.map(x=>x.id).slice(0,18)))
  throw error
} finally {
  for (const ctx of contexts) await ctx.close()
}
}
