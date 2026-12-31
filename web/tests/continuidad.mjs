import assert from 'node:assert/strict'
import { abrirAcceso, asentar } from './supabase-local.mjs'

// All destinations other than the local build and the fixture are blocked by fixture().
export async function continuidad(browser, origin, fixture, login) {
  const dashboard='#titulo-solicitudes'
  async function scenario(test,role='rh') {
    const ctx=await browser.newContext({viewport:{width:1440,height:900},locale:'es-MX'})
    try {
      const {state}=await fixture(ctx)
      state.active=role
      const page=await ctx.newPage()
      page.setDefaultTimeout(13000)
      const errors=[]
      page.on('pageerror',e=>errors.push(e.name))
      page.on('console',m=>{if(m.text().includes('QA_PRIVATE_DETAIL')) errors.push('detail in console')})
      if(test===polling) {
        await page.clock.install()
        await page.route('**/avisos',r=>r.abort('connectionfailed'))
      }
      const response=await abrirAcceso(page,origin)
      assert.equal(response.headers()['cross-origin-opener-policy'],'same-origin')
      assert.equal(response.headers()['cross-origin-resource-policy'],'same-origin')
      await login(page)
      await page.waitForSelector(role==='rh' ? dashboard : 'header #appearance')
      if(test!==polling)await asentar(state)
      await test(page,ctx,state)
      assert.deepEqual(errors,[])
    } finally {await ctx.close()}
  }
  async function readFailure(page,state,status) {
    state.status=status
    const response=page.waitForResponse(r=>new URL(r.url()).pathname==='/datos/panel' && r.request().method()==='GET')
    await page.getByRole('button',{name:/Actualizar datos/}).first().click()
    const res=await response
    assert(!res.ok(),`${status}: requested failure was not delivered`)
    await page.locator(`main [role=alert][data-state=${status===503?'stale':'error'}]`).waitFor()
    assert.equal(await page.locator(dashboard).count(),0)
    assert.doesNotMatch(await page.locator('body').innerText(),/QA_PRIVATE_DETAIL/)
    if(status===503) assert.match(await page.locator('main').innerText(),/Cambios en pausa/)
    else {
      assert.equal(await page.locator('nav[aria-label=Portal]').count(),0,`${status}: previous role still visible`)
      assert.equal(await page.locator('main [role=alert][data-state=error]').count(),1,`${status}: profile not discarded`)
    }
    assert.doesNotMatch(await page.locator('header').innerText(),/Perfil \d/,`${status}: stale identity`)
    state.status=undefined
    await Promise.all([page.waitForResponse(r=>new URL(r.url()).pathname==='/datos/panel' && r.ok()),
      page.getByText('Reintentar',{exact:true}).click()])
    await page.locator(dashboard).first().waitFor()
  }
  async function signout(page,ctx,state) {
    const other=await ctx.newPage()
    await other.goto(origin)
    await other.waitForSelector('#google')
    assert.equal(await other.locator(dashboard).count(),0)
    await other.close()
    // Sin red: el servidor no se entera, pero la pestaña pierde la llave y la cookie queda inservible.
    await ctx.setOffline(true)
    await Promise.all([page.waitForEvent('requestfailed',r=>r.url()===origin+'/sesion' && r.method()==='DELETE'),page.click('#salir')])
    await page.waitForSelector('#google')
    assert.equal(await page.locator(dashboard).count(),0,'dashboard exposed after local logout')
    assert.equal(await page.locator('nav[aria-label=Portal]').count(),0)
    await ctx.setOffline(false)
    await page.reload()
    await page.waitForSelector('#google')
    assert.equal(await page.locator(dashboard).count(),0)
    assert.equal(state.logouts,undefined)
    // Con red, Supabase caído: la cookie se retira igual.
    await login(page)
    await page.waitForSelector(dashboard)
    state.dropLogout=true
    await Promise.all([page.waitForResponse(r=>r.url()===origin+'/sesion' && r.request().method()==='DELETE' && r.status()===503),page.click('#salir')])
    await page.waitForSelector('#google')
    assert.equal(state.logouts,1)
    const left=(await ctx.cookies()).filter(c=>c.name.startsWith('__Host-ql-sesion-'))
    assert.equal(left.length,1,'only the undecipherable offline cookie remains until it expires')
  }
  async function lateRead(page,ctx,state) {
    let release
    state.hang=new Promise(resolve=>{release=resolve})
    const cancelled=page.waitForEvent('requestfailed',r=>r.url()===origin+'/datos/panel')
    await page.getByRole('button',{name:/Actualizar datos/}).first().click()
    await page.locator('[data-state=stale]').waitFor({timeout:7500})
    assert.equal(await page.locator(dashboard).count(),0)
    await cancelled
    for(let n=0;n<100&&!state.cancelled;n++)await page.waitForTimeout(20)
    assert.equal(state.cancelled,true,'the portal kept reading after the browser left')
    state.hang=undefined
    release()
    await page.getByText('Reintentar',{exact:true}).click()
    await page.locator(dashboard).first().waitFor()
    assert.equal(await page.locator('main [role=alert]').count(),0)
  }
  async function lostReply(page,ctx,state) {
    state.dropCommitted=true
    await page.locator('nav[aria-label=Portal] a').filter({hasText:/^Vacaciones$/}).click()
    await page.locator('#solicitar').click()
    await page.fill('#inicio','2027-01-25')
    await page.fill('#fin','2027-01-26')
    await page.check('#confirmar')
    await page.click('#enviar')
    await page.getByText(/Sin confirmación/).first().waitFor()
    assert.equal(await page.getByText('Solicitud enviada para revisión.',{exact:true}).count(),0)
    await page.reload()
    const saved=page.locator('[data-solicitud]').filter({hasText:/25.*26/})
    await saved.first().waitFor()
    assert.equal(await saved.count(),1)
    assert.match(await saved.innerText(),/2 días[\s\S]*Pendiente/)
    assert.equal(state.send,1)
  }
  async function polling(page) {
    await page.locator('[data-state=partial]').filter({hasText:/en vivo/}).first().waitFor()
    // Both timers fire at one minute. Keep the network down until the automatic
    // reconnect actually fails, or it can remove the manual button before the click.
    const notices=r=>r.url()===origin+'/avisos' && r.method()==='POST'
    const refreshed=page.waitForResponse(r=>r.url()===origin+'/datos/panel' && r.status()===200)
    const automatic=page.waitForEvent('requestfailed',notices)
    await page.clock.fastForward(60500)
    await Promise.all([refreshed,automatic])
    await page.unroute('**/avisos')
    const connected=page.waitForResponse(r=>notices(r.request()) && r.ok())
    await Promise.all([connected,page.getByRole('button',{name:/Reconectar/}).first().click()])
    await page.locator('[data-state=partial]').filter({hasText:/en vivo/}).first().waitFor({state:'hidden'})
    await page.locator(dashboard).first().waitFor()
  }
  // Isolate the fixture's live connections; concurrency inside each scenario is intentional.
  await scenario(signout)
  await scenario(lateRead)
  await scenario(polling)
  await scenario(lostReply,'empleado')
  for (const status of [401,403,503]) await scenario((page,ctx,state)=>readFailure(page,state,status))
  console.log('privacy: 401/403/503, timeout, live fallback, recovery, lost reply, isolated tab, offline logout OK')
}
