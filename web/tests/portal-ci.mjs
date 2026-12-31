// Prueba de interfaz local. Las respuestas de Auth y PostgREST son sintéticas.
import { continuidad } from './continuidad.mjs'
import { portada } from './portada.mjs'
import { sesionServidor } from './sesion-servidor.mjs'
import { chromium } from 'playwright-core'
import { abrirAcceso, abrirSupabase, asentar, correo, fixture, fugas } from './supabase-local.mjs'
import assert from 'node:assert/strict'
import {setTimeout as wait} from 'node:timers/promises'
const origin='http://127.0.0.1:3279'
async function login(page) {
  if (!await page.locator('#email').isVisible()) await page.click('#alternar-clave')
  await page.fill('#email',correo(page))
  await page.fill('#password',crypto.randomUUID())
  await page.locator('#ingresar').press('Enter')
}
async function contentWidth(page) {
  // Headed Chromium can have a classic scrollbar. Preserve the 1440 CSS pixel contract.
  const gap = await page.evaluate(()=>innerWidth-document.documentElement.clientWidth)
  assert(gap >= 0 && gap <= 24)
  await page.setViewportSize({width:1440+gap,height:900})
  await page.evaluate(()=>document.fonts.ready.then(()=>true))
  assert.equal(await page.evaluate(()=>document.documentElement.clientWidth),1440)
}

// Optional anonymous DOM snapshots for ui-gate. Capture actual interactions, not hand-built states.
async function captureState(page, name, selector) {
  if (!process.env.QL_STATE_DIR) return
  assert.equal(new URL(page.url()).origin,origin)
  await page.locator(selector).first().waitFor({state:'visible'})
  const html=await page.evaluate(()=>{
    const dom=document.documentElement.cloneNode(true)
    dom.querySelectorAll('script,link[rel=preconnect],link[rel=preload],meta[http-equiv],iframe').forEach(el=>el.remove())
    dom.querySelectorAll('[nonce]').forEach(el=>el.removeAttribute('nonce'))
    dom.querySelectorAll('input,textarea').forEach(el=>{el.removeAttribute('value');el.textContent=''})
    return '<!doctype html>'+dom.outerHTML
  })
  const {writeFile}=await import('node:fs/promises')
  await writeFile(`${process.env.QL_STATE_DIR}/${name}.html`,html,{mode:0o600})
}

async function proof(page,name,height=470) {
  if (!process.env.QL_PROOF_DIR) return
  assert.equal(new URL(page.url()).origin,origin)
  await page.screenshot({path:`${process.env.QL_PROOF_DIR}/${name}.png`,
    clip:{x:0,y:0,width:await page.evaluate(()=>document.documentElement.clientWidth),height},
    mask:[page.locator('input[type="email"]')],maskColor:'#17191c',animations:'disabled'})
}

const pestana=(page,nombre)=>page.locator('nav[aria-label=Portal] a').filter({hasText:new RegExp('^'+nombre+'$')})
async function abrir(page,nombre,listo) {
  await pestana(page,nombre).click()
  await page.locator(listo).first().waitFor()
}
// Regresión: la superficie retirada no debe reaparecer para ningún rol.
async function sinRetirados(page,role) {
  const texto=await page.locator('body').innerText()
  assert.doesNotMatch(texto,/Vista general|\bPersonal\b|DC-3|constancia|Operación|Libro de Excel|Asistente|previstos|Pulso del día|Cobertura por área|turno|Atajos/i,`${role}: retired content visible`)
  // Ángel 30 dic: nada del almacén. Ni áreas ni sus nombres, en ningún rol.
  assert.doesNotMatch(texto,/área|Inventarios|Administraci[oó]n|Embarques|Picking|Recepci[oó]n|Surtido/i,`${role}: warehouse area visible`)
  assert.equal(await page.locator('[data-pulse],#mapa-excel,[data-zone=cadena],[data-zone=bento],[data-zone=resumen]').count(),0,`${role}: retired zone`)
}
// Recorridos de la referencia: solicitar, aprobar, rechazo por cobertura, sin autoaprobación y recibos.
async function recorridos(browser) {
  async function contexto(role,estado={}) {
    const ctx=await browser.newContext({viewport:{width:1440,height:900},locale:'es-MX',reducedMotion:'reduce'})
    const {state,paths}=await fixture(ctx)
    Object.assign(state,{active:role,...estado})
    const page=await ctx.newPage()
    page.setDefaultTimeout(8000)
    const errors=[]
    page.on('pageerror',e=>errors.push(e.name))
    await abrirAcceso(page,origin)
    const [session,initial]=await Promise.all([
      page.waitForResponse(r=>r.url()===origin+'/sesion' && r.request().method()==='POST'),
      page.waitForResponse(r=>r.url()===origin+'/datos/panel' && r.request().method()==='GET'),
      login(page),
    ])
    assert(session.ok(),`session rejected: ${session.status()}`)
    assert.equal(initial.status(),200)
    await page.locator('#titulo-solicitudes').waitFor()
    return {ctx,page,state,paths,errors}
  }

  { // La persona empleada solicita: validación, carga, rechazo del servidor, envío y regreso a la lista.
    const {ctx,page,state,errors}=await contexto('empleado')
    try {
      assert.match(await page.locator('#saldo-propio').innerText(), /9 días disponibles/)
      assert.deepEqual(await page.locator('nav[aria-label=Portal] a').allInnerTexts(),['Vacaciones','Nómina'])
      await sinRetirados(page,'empleado')
      await abrir(page,'Vacaciones','#solicitar')
      state.slowCalendar=!!process.env.QL_STATE_DIR
      const [response]=await Promise.all([
        page.waitForResponse('**/datos/calendario_vacaciones'),
        (async()=>{
          await page.locator('#solicitar').click()
          assert.equal(await page.getAttribute('#solicitar','aria-expanded'),'true')
          if(state.slowCalendar)await captureState(page,'loading','#nueva [role=status]')
        })(),
      ])
      assert.equal(response.status(),200)
      state.slowCalendar=false
      await page.locator('#inicio:enabled').waitFor()
      assert.equal(await page.getAttribute('#inicio','min'),'2026-12-21')
      assert.equal(await page.getAttribute('#fin','max'),'2027-01-28')
      assert.match(await page.locator('#nueva').innerText(),/21 dic 2026 al 28 ene 2027/)
      // Cada segmento de una fecha nativa conserva el mismo elemento activo en Chromium.
      await page.locator('#nueva [aria-label="Cerrar solicitud"]').press('Tab')
      for(const id of ['inicio','fin']) {
        const input=page.locator('#'+id)
        assert(await input.evaluate(e=>e===document.activeElement))
        for(let n=0;n<6 && await input.evaluate(e=>e===document.activeElement);n++) {
          assert(await input.evaluate(e=>getComputedStyle(e).outlineStyle!=='none' && parseFloat(getComputedStyle(e).outlineWidth)>=2))
          await page.keyboard.press('Tab')
        }
      }
      await page.fill('#inicio','2027-01-22')
      await page.fill('#fin','2027-01-22')
      assert.match(await page.locator('#ayuda-fechas').innerText(),/es un día festivo/i)
      await page.fill('#fin','2027-01-29')
      assert.match(await page.locator('#ayuda-fechas').innerText(),/fechas/i)
      await page.fill('#fin','2027-01-24')
      assert.match(await page.locator('#nueva [role=alert]').innerText(),/hábil/)
      assert.equal(await page.locator('#nueva input[aria-invalid=true][aria-describedby=ayuda-fechas]').count(),2)
      assert(await page.locator('#enviar').isDisabled())
      await captureState(page,'disabled','#enviar:disabled')
      // Un borrador nunca cruza a otro perfil tras una reasignación.
      await page.fill('#inicio','2027-01-25'); await page.fill('#fin','2027-01-26'); await page.check('#confirmar')
      state.reassigned=true
      await page.getByRole('button',{name:/Actualizar datos/}).click()
      await page.waitForFunction(()=>document.querySelector('header')?.textContent.includes('E03'))
      assert.equal(await page.locator('#nueva').count(),0,'draft crossed to another profile')
      state.reassigned=false
      await page.getByRole('button',{name:/Actualizar datos/}).click()
      await page.waitForFunction(()=>document.querySelector('header')?.textContent.includes('E01'))
      // El calendario caído solo impide solicitar.
      state.noCalendar=true
      await page.locator('#solicitar').click()
      const retry=page.getByRole('button',{name:'Reintentar calendario'})
      await retry.waitFor()
      assert(await page.locator('#enviar').isDisabled() && await page.locator('#inicio').isDisabled())
      state.noCalendar=false
      await retry.press('Enter')
      await page.locator('#inicio:enabled').waitFor()
      await page.fill('#inicio','2027-01-25'); await page.fill('#fin','2027-01-26'); await page.check('#confirmar')
      // Un rechazo del servidor aparece en la solicitud y conserva las fechas.
      state.rejection={code:'23514',details:'QL_VAC_NO_WORKDAYS',message:'Revisar fechas'}
      await page.locator('#enviar').press('Enter')
      await page.locator('#nueva [role=alert]').filter({hasText:/hábil/}).waitFor()
      assert.equal(await page.inputValue('#inicio'),'2027-01-25')
      assert.equal(state.send,1)
      state.rejection=null
      await page.locator('#confirmar').check()
      await page.locator('#enviar').press('Enter')
      await page.locator('.mensaje[data-state=success][role=status]').filter({hasText:'Solicitud enviada para revisión.'}).waitFor()
      await captureState(page,'success','.mensaje[data-state=success][role=status]')
      assert.equal(state.send,2)
      assert.equal(await page.locator('#nueva').count(),0)
      const nueva=page.locator('[data-solicitud=unico]')
      await nueva.waitFor()
      assert.match(await nueva.innerText(),/25.*26 ene.*Pendiente/s)
      assert.deepEqual(errors,[])
    } finally { await ctx.close() }
  }

  { // RH aprueba en contexto; el primer intento choca con la cobertura mínima del servidor.
    const {ctx,page,state,errors}=await contexto('rh')
    try {
      const persona=page.getByRole('combobox',{name:'Persona',exact:true})
      await persona.selectOption('E01')
      assert.equal(await page.locator('[data-solicitud]').count(),1)
      await page.locator('[data-solicitud=SE01]').press('Enter')
      await page.locator('[data-solicitud=SE01][aria-expanded=true]').waitFor()
      await page.fill('#motivo','Cobertura revisada')
      state.rejection={code:'23514',details:null,message:'Cobertura'}
      await page.locator('#aprobar').press('Enter')
      const aviso=page.locator('[data-decision=SE01] [role=alert]')
      await aviso.filter({hasText:/cobertura mínima/i}).waitFor()
      assert.equal(await page.inputValue('#motivo'),'Cobertura revisada')
      assert.equal(state.resolved,undefined)
      assert.equal(await page.locator('main > [role=alert]').count(),0,'the coverage rule is not a panel')
      state.rejection=null
      await page.locator('#aprobar').press('Enter')
      await page.locator('.mensaje[data-state=success]').filter({hasText:'Solicitud aprobada.'}).waitFor()
      assert.equal(state.resolved,'SE01')
      assert.equal(await page.locator('[data-solicitud=SE01]').count(),0,'resolved request left Pendientes')
      await page.getByRole('button',{name:/^Aprobadas/}).click()
      await page.locator('[data-solicitud=SE01]').waitFor()
      // Su propia solicitud nunca muestra decisiones.
      await page.getByRole('button',{name:/^Pendientes/}).click()
      await persona.selectOption('')
      await page.locator('[data-solicitud=SE10]').click()
      assert.match(await page.locator('[data-decision=SE10]').innerText(),/corresponde a otro responsable/)
      assert.equal(await page.locator('[data-decision=SE10] #aprobar').count(),0)
      assert.deepEqual(errors,[])
    } finally { await ctx.close() }
  }

  { // Ante el rechazo de cobertura, RH puede resolver en contra con motivo.
    const {ctx,page,state,errors}=await contexto('rh')
    try {
      await abrir(page,'Vacaciones','[data-solicitud]')
      await page.locator('[data-solicitud=SE01]').press('Enter')
      await page.fill('#motivo','Sin cobertura mínima esas fechas')
      state.rejection={code:'23514',details:null,message:'Cobertura'}
      await page.locator('#aprobar').press('Enter')
      await page.locator('[data-decision=SE01] [role=alert]').waitFor()
      state.rejection=null
      const [lectura]=await Promise.all([
        page.waitForResponse(r=>r.url()===origin+'/datos/panel'&&r.status()===200),
        page.locator('#rechazar').press('Enter'),
      ])
      assert.equal((await lectura.json()).solicitudes.find(s=>s.sol_id==='SE01').estado,'Rechazada')
      await page.getByText('Solicitud rechazada.',{exact:true}).waitFor()
      assert.equal(await page.locator('[data-solicitud=SE01]').count(),0)
      await page.getByRole('button',{name:/^Rechazadas/}).click()
      await page.locator('[data-solicitud=SE01]').press('Enter')
      assert.match(await page.locator('[data-decision=SE01]').innerText(),/Sin cobertura mínima esas fechas/)
      await sinRetirados(page,'rh-decision')
      assert.equal(await page.locator('#aprobar,#rechazar').count(),0)
      assert.deepEqual(errors,[])
    } finally { await ctx.close() }
  }

  { // Una identidad histórica de supervisión se comporta como la persona empleada.
    const {ctx,page,state,paths,errors}=await contexto('supervisor',{propiaPendiente:true})
    try {
      assert.deepEqual(await page.locator('[data-solicitud]').evaluateAll(f=>f.map(x=>x.dataset.solicitud)),['SE02'])
      assert.equal(await page.getByLabel('Persona',{exact:true}).count(),0)
      await page.locator('[data-solicitud=SE02]').press('Enter')
      assert.equal(await page.locator('#aprobar,#rechazar').count(),0)
      assert(!paths.includes('resolver_solicitud_vacaciones'))
      state.propiaPendiente=false
      await page.getByRole('button',{name:/Actualizar datos/}).click()
      await page.locator('[data-zone=solicitudes] [data-state=empty]').waitFor()
      await captureState(page,'empty','[data-zone=solicitudes] [data-state=empty]')
      await abrir(page,'Nómina','[data-recibo]')
      assert.match(await page.locator('[data-recibo]').innerText(),/E02/)
      assert.equal(await page.locator('[type=search]').count(),0)
      assert.deepEqual(errors,[])
    } finally { await ctx.close() }
  }

  { // Recibo propio visible e imprimible; un recibo ajeno nunca llega a la pantalla.
    const {ctx,page,state,errors}=await contexto('empleado')
    try {
      await abrir(page,'Nómina','[data-recibo]')
      assert.match(await page.locator('[data-recibo]').innerText(),/E01.*Proyección/s)
      await sinRetirados(page,'empleado-recibo')
      const retencion = page.locator('[data-recibo] [data-infonavit]')
      assert.equal(await retencion.innerText(), 'Sin registro')
      await page.getByRole('button',{name:/^Q23/}).press('Enter')
      assert.match(await page.locator('[data-recibo]').innerText(),/E01.*Simulación/s)
      assert.equal(await retencion.innerText(), '$21.36')
      assert.equal(await page.locator('[data-recibo] dd.neto').innerText(), '$11,876.00')
      await captureState(page,'nomina-propia','[data-recibo]')
      await page.emulateMedia({media:'print'})
      const print=await page.locator('body').innerText()
      assert(print.includes('E01')&&!print.includes('Vista general')&&!print.includes('E02'))
      await page.emulateMedia({media:'screen'})
      assert.equal(await page.locator('[type=search], select[aria-label=Persona]').count(),0,'no selector of other people')
      state.febrero=true
      await page.getByRole('button',{name:/Actualizar datos/}).click()
      await page.locator('[data-recibo] h2').filter({hasText:'2028-Q04'}).waitFor()
      const opciones = page.getByRole('group',{name:'Quincena'}).getByRole('button')
      assert.equal(await opciones.count(),2)
      assert.match(await opciones.first().innerText(),/Q03.*1–15 feb 2028/s)
      assert.match(await opciones.last().innerText(),/Q04.*16–29 feb 2028/s)
      assert.equal(await opciones.last().getAttribute('aria-pressed'),'true')
      assert.equal(await retencion.innerText(),'Sin registro')
      state.reciboAjeno=true
      await page.getByRole('button',{name:/Actualizar datos/}).click()
      await page.locator('main [role=alert][data-state=error]').waitFor()
      assert.equal(await page.locator('[data-recibo]').count(),0)
      assert.doesNotMatch(await page.locator('body').innerText(),/E02/)
      assert.deepEqual(errors,[])
    } finally { await ctx.close() }
  }
  console.log('recorridos: empleado solicita, RH aprueba, cobertura al decidir, sin autoaprobación, recibo ajeno denegado OK')
}

// Share a browser only within one flow. Shut down streams and fixture connections before the next.
async function isolated(label, run, useFixture=true) {
  const browser=await chromium.launch({channel: process.platform === 'linux' && process.arch === 'arm64' ? undefined : 'chrome',headless:true})
  let closeFixture
  try {
    if (useFixture) closeFixture=await abrirSupabase()
    await run(browser)
    assert.deepEqual(fugas,[],'the browser reached Supabase directly')
    console.log('Passed:',label)
  } finally {
    try { await browser.close() } finally { await closeFixture?.() }
  }
}

async function profiles(browser) {
 for(const role of ['rh','empleado','nomina','supervisor']){
  const ctx=await browser.newContext({viewport:{width:1440,height:900},reducedMotion:'reduce',locale:'es-MX'})
  const {paths,state}=await fixture(ctx)
  state.active=role
  const page=await ctx.newPage()
  page.setDefaultTimeout(15000)
  const errors = []
  page.on('pageerror',e=>errors.push(e.name))
  const response = await page.goto(origin)
  assert.equal(response.status(),200)
  assert.match(response.headers()['cache-control'],/no-store/)
  assert.equal(response.headers()['x-frame-options'],'DENY')
  assert.match(response.headers()['content-security-policy'], /'nonce-/)
  await page.waitForSelector('#google')
  assert.equal(await page.locator('#appearance').count(),1,'Missing appearance on the sign-in screen')
  if (role==='rh') {
    await page.emulateMedia({colorScheme:'dark'})
    await page.waitForSelector('html[data-theme=dark]')
    await proof(page,'login-oscuro',900)
    await page.getByRole('radio',{name:'Claro',exact:true}).check()
    await page.reload()
    await page.waitForSelector('#google')
    assert.equal(await page.locator('html').getAttribute('data-theme'),'light')
    await page.getByRole('radio',{name:'Automático',exact:true}).check()
    await page.waitForSelector('html[data-theme=dark]')
    await page.emulateMedia({colorScheme:'light'})
    await page.waitForSelector('html[data-theme=light]')
    await proof(page,'login-claro',900)
  }
  assert.equal(await page.locator('#email').isVisible(),false)
  assert.equal(await page.getAttribute('#alternar-clave','aria-expanded'),'false')
  if (role==='rh') {
    const google = page.getByRole('button',{name:'Continuar con Google'})
    await page.evaluate(()=>sessionStorage.setItem('ql-session-v1','tokens de la versión anterior'))
    assert(await google.isVisible())
    assert((await google.boundingBox()).height >= 44)
    await page.locator('#alternar-clave').press('Enter')
    assert(await page.locator('#email').isVisible())
    await page.locator('#alternar-clave').press('Space')
    assert.equal(await page.locator('#email').isVisible(),false)
    await page.route('**/auth/v1/authorize?*', route => route.fulfill({
      contentType:'text/html',body:'<h1>Selector simulado</h1>'
    }), {times:1})
    await google.press('Enter')
    await page.getByText('Selector simulado').waitFor()
    await page.goBack()
    await page.locator('#google:enabled').waitFor()
    await page.getByRole('status').filter({hasText:/no se completó/i}).waitFor()
    assert.equal(await page.locator('#salir').count(),0)
    await google.click()
    await page.waitForSelector('#salir')
    await page.waitForSelector('#titulo-solicitudes')
    assert.match(state.challenge,/^[\w-]{43}$/)
    assert.equal(state.exchange,true)
    assert.equal(page.url(),origin+'/')
    await abrir(page,'Nómina','[data-drill]')
    await page.goBack({waitUntil:'commit'})
    assert.equal(page.url(),origin+'/')
    await page.locator('#titulo-solicitudes').waitFor({timeout:4000})
    assert(await page.evaluate(()=>![...Object.keys(localStorage),...Object.keys(sessionStorage)].some(k=>k.includes('code-verifier')||k.startsWith('rh-'))))
    await page.reload()
    await page.waitForSelector('#titulo-solicitudes', {timeout: 5000})
    assert(await page.locator('#salir').isVisible())
    assert.equal(await page.locator('#google').count(),0)
    assert.deepEqual(await page.evaluate(()=>[Object.keys(sessionStorage),document.cookie]),[['ql-llave'],''])
    const other = await ctx.newPage()
    await other.goto(origin)
    await other.waitForSelector('#google')
    assert.equal(await other.locator('#salir').count(),0)
    await other.close()
    await page.click('#salir')
    await page.waitForSelector('#google')
    await page.reload()
    await page.waitForSelector('#google')
    assert.equal(await page.locator('#salir').count(),0)
    // Un enlace antiguo al libro ya no existe: el acceso con Google termina en Vacaciones.
    await abrirAcceso(page,origin+'/?vista=personal')
    const [exchange,landing]=await Promise.all([
      page.waitForResponse(r=>r.url()===origin+'/sesion/google' && r.request().method()==='PUT'),
      page.waitForResponse(r=>r.url()===origin+'/datos/panel' && r.request().method()==='GET'),
      google.click(),
    ])
    assert.equal(exchange.status(),204)
    assert.equal(landing.status(),200)
    await page.waitForSelector('#titulo-solicitudes',{timeout:8000})
    assert.equal(page.url(),origin+'/')
    assert.equal(await page.evaluate(()=>sessionStorage.getItem('ql-mapa')),null)
    await page.click('#salir')
    await page.goto(origin+'/?error=access_denied')
    await captureState(page,'error','form [role=alert]')
    await page.waitForSelector('form [role="alert"]')
    assert.equal(page.url(),origin+'/')
    await page.goto(origin)
    await page.click('#alternar-clave')
    await page.locator('#email').focus()
    await page.keyboard.press('Tab')
    assert.equal(await page.evaluate(()=>document.activeElement.id),'password')
    await page.keyboard.press('Tab')
    await page.keyboard.press('Space')
    assert.equal(await page.getAttribute('#password','type'),'text')
    await page.keyboard.press('Enter')
    assert.equal(await page.getAttribute('#password','type'),'password')
    state.loginError=true
    // El rechazo termina solo: no deja la solicitud abierta hasta su tiempo límite.
    await Promise.all([page.waitForEvent('requestfinished',{predicate:r=>r.url()===origin+'/sesion',timeout:3000}),login(page)])
    await page.waitForSelector('form [role="alert"]')
    state.loginError=false
  }
  const began=Date.now()
  await login(page)
  if(role==='nomina'){
    await page.getByRole('alert').filter({hasText:/No hay un perfil autorizado/}).waitFor()
    assert.deepEqual([...new Set(paths)],['mi_perfil'])
    assert.equal(await page.locator('nav[aria-label=Portal],[data-recibo],#solicitar').count(),0)
    await page.click('#salir')
    await page.waitForSelector('#google')
    await ctx.close()
    continue
  }
  await page.waitForSelector('[data-state="success"]')
  console.log('fixture response ms',role,Date.now()-began)
  for (const [width,height] of [[320,700],[390,844],[430,932],[768,1024],[1440,900]]) {
    await page.setViewportSize({width,height})
    await page.evaluate(()=>document.fonts.ready.then(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))))
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`Horizontal overflow: ${role} ${width}`)
    assert(await page.locator('#salir').isVisible(),`Unreachable logout: ${role} ${width}`)
    if (width===390) {
      for (const mode of ['dark','light','system']) {
        await page.selectOption('#appearance',mode)
        const effective=mode==='system'?await page.evaluate(()=>matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light'):mode
        await page.waitForSelector(`html[data-theme=${effective}]`)
      }
    }
  }
  assert(await page.evaluate(()=>![...Object.keys(localStorage),...Object.keys(sessionStorage)].some(k=>k.includes('auth-token'))))
  assert.equal(await page.locator('#appearance').count(),1)
  await sinRetirados(page,role)
  if(role!=='nomina'){
    await page.locator('footer time[datetime="2026-12-18"]').waitFor()
    // Ni la vista ni el servidor vuelven a leer lo retirado.
    for(let n=0;n<50&&!paths.includes('mis_canales');n++)await wait(20)
    assert.deepEqual([...new Set(paths)].sort(),['mi_perfil','mis_canales','parametros_ley','creditos_nomina','recibos','saldos','solicitudes',...(role==='rh'?['resumen_rh']:[])].sort())
  }
  if(role==='rh'){
    await contentWidth(page)
    assert((await page.locator('header').boundingBox()).height<=64)
    assert.deepEqual(await page.locator('nav[aria-label=Portal] a').allInnerTexts(),['Vacaciones','Nómina'])
    assert(await page.locator('[data-solicitud]').first().evaluate(el=>el.getBoundingClientRect().top<innerHeight*.45))
    await captureState(page,'vacaciones-rh','[data-solicitud]')
    await proof(page,'vacaciones-rh',900)
    await page.setViewportSize({width:390,height:844})
    const mobileDecisions = await page.locator('[data-solicitud] .estado:visible').allTextContents()
    assert(mobileDecisions.includes('Por resolver'), 'RH can find requests it can resolve on mobile')
    assert(mobileDecisions.includes('En revisión'), 'RH can distinguish pending requests it cannot self-approve')
    await proof(page,'vacaciones-rh-movil',844)
    await contentWidth(page)
    await abrir(page,'Nómina','[data-drill]')
    assert.equal(await page.locator('[data-drill]').count(),10)
    await page.getByRole('searchbox').fill('e05')
    await page.locator('[data-drill]').press('Enter')
    assert.match(await page.locator('[data-recibo]').innerText(),/E05.*Proyección/s)
    await sinRetirados(page,'rh-recibo')
    // impeccable detect, 30 dic: h1 «Nómina» seguía de h3 en el recibo. El recibo es la sección de la página.
    assert.equal(await page.locator('[data-recibo] h3').count(),0,'rh-recibo: heading level skipped')
    assert.equal(await page.locator('[data-recibo] h2').count(),1,'rh-recibo: statement heading missing')
    await captureState(page,'nomina-rh','[data-recibo]')
    assert.equal(await page.locator('[data-recibo] button').count(),0)
    await abrir(page,'Vacaciones','#solicitar')
    await asentar(state)
    state.incomplete='solicitudes'
    await page.getByRole('button',{name:/Actualizar datos/}).click()
    await page.waitForSelector('[data-state=stale]',{timeout:4000})
    assert.equal(await page.locator('#titulo-solicitudes').count(),0)
    assert.match(await page.locator('[data-state=stale]').innerText(),/no coinciden/)
    await captureState(page,'error-tablero','[data-state=stale]')
    // Do not clear the failure until the retry control actually has keyboard focus.
    const retry=page.getByText('Reintentar',{exact:true})
    await retry.focus()
    assert(await retry.evaluate(e=>e===document.activeElement))
    state.incomplete=null
    await page.keyboard.press('Enter')
    await page.waitForSelector('#titulo-solicitudes')
    await page.click('#salir')
    state.noChannels=true
    await login(page)
    const parcial=page.locator('[data-state=partial]')
    await parcial.waitFor({timeout:4000})
    assert.match(await parcial.innerText(),/60 s(?:egundos)?/)
    assert.equal(await page.locator('#titulo-solicitudes').count(),1)
    state.noChannels=false
    state.hold=true
    await parcial.getByRole('button',{name:'Reconectar',exact:true}).press('Enter')
    for(let i=0; i<100 && !state.release; i++)await wait(20)
    assert.equal(typeof state.release,'function')
    assert(await parcial.isVisible())
    state.release()
    await parcial.waitFor({state:'detached',timeout:4000})
    assert.equal(state.send,0)
  }
  if(role==='empleado'){
    await pestana(page,'Vacaciones').press('Enter')
    await page.locator('#solicitar').waitFor()
    assert.equal(await page.locator('[data-solicitud]').count(),1)
    await contentWidth(page)
    await proof(page,'vacaciones',570)
  }
  await page.click('#salir')
  await page.waitForSelector('#google')
  assert.equal(await page.locator('#email').isVisible(),false)
  assert.equal(await page.getAttribute('#alternar-clave','aria-expanded'),'false')
  assert.deepEqual(errors,[])
  console.log(role,'ok')
  await ctx.close()
 }
}

await isolated('sign-in',browser=>portada(browser,origin))
await isolated('privacy',browser=>continuidad(browser,origin,fixture,login))
await isolated('server session',browser=>sesionServidor(browser,origin,login))
await isolated('leave and payroll',recorridos)
await isolated('profiles',profiles)
if (process.env.QL_REAL_API==='1') {
  const {integration}=await import('./portal-local.mjs')
  await isolated('real local API',integration,false)
}
