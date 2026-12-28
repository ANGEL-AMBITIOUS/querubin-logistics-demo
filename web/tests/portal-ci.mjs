// Prueba de interfaz local. Las respuestas de Auth y PostgREST son sintéticas.
import { chromium } from 'playwright-core'
import {operacion, probarExcel} from './operacion-excel.mjs'
import assert from 'node:assert/strict'
import {setTimeout as wait} from 'node:timers/promises'
const origin='http://127.0.0.1:3279'
async function fixture(context) {
  const paths = []
  const state = {error:false,send:0,active:'rh',calendar:{
    desde:'2026-12-21',hasta:'2027-01-28',festivos:['2026-12-25','2027-01-01','2027-01-22']
  }}
  const areas = ['Sector C','Sector E','Sector D','Sector B','Sector A']
  const staff = Array.from({length:10},(_,i)=>({emp_id:'E'+String(i+1).padStart(2,'0'),area:areas[i>>1],alias:'Perfil '+(i+1),rol:i===9?'rh':i%2?'supervisor':'empleado'}))
  const changes=[]
  // Respuesta local de Realtime v2. Solo se simula el protocolo de suscripción.
  await context.routeWebSocket('ws://127.0.0.1:58671/**', ws=>{
    ws.onMessage(message=>{
      const [join,ref,topic,event]=JSON.parse(message)
      if (!['phx_join','phx_leave','heartbeat'].includes(event)) return
      const reply=status=>ws.send(JSON.stringify([join,ref,topic,'phx_reply',{status,response:{}}]))
      if (state.hold && event==='phx_join' && topic==='realtime:rh') {
        state.release=()=>reply('ok')
      } else reply('ok')
    })
  })
  await context.route('**/*', route => {
    const destino = new URL(route.request().url())
    return destino.origin === origin ? route.continue() : route.abort()
  })
  await context.route('http://127.0.0.1:58671/**',async route=>{
    const url=new URL(route.request().url()), q = new URL(route.request().frame().url()).searchParams
    const role=q.get('rol')||state.active
    const person = role==='nomina'?{rol:role,emp_id:null,alias:'Nómina',area:null}:staff.find(x=>x.rol===role && (!state.reassigned || x.emp_id==='E03'))
    const out = async (json,status=200) => route.fulfill({status,json,headers:{'Access-Control-Allow-Origin':origin,'Access-Control-Allow-Headers':'*','Access-Control-Allow-Methods':'*'}}).catch(()=>{})
    if(url.pathname==='/auth/v1/authorize') {
      const redirect=url.searchParams.get('redirect_to')
      state.challenge = url.searchParams.get('provider')==='google' && redirect===origin+'/' &&
        !!url.searchParams.get('code_challenge') && url.searchParams.get('code_challenge_method')==='s256'
      return route.fulfill({status:302,headers:{location:origin+'/?code=prueba'}})
    }
    if(url.pathname.includes('/auth/v1/token')) {
      if(url.searchParams.get('grant_type')==='pkce') {
        const data=route.request().postDataJSON()
        state.exchange=!!data?.code_verifier && data.auth_code==='prueba'
      }
      if(state.loginError)return out({message:'denegado'},400)
      return out({access_token:crypto.randomUUID(),refresh_token:crypto.randomUUID(),expires_in:3600,token_type:'bearer',user:{id:crypto.randomUUID(),app_metadata:{}}})
    }
    if(url.pathname.includes('/auth/v1/logout'))return out({})
    const name = url.pathname.split('/').at(-1)
    paths.push(name)
    if(name==='operacion_excel'){
      if(state.esperaJornada)await state.esperaJornada
      return out(operacion(route.request().postDataJSON(),staff,person,state))
    }
    if(name==='mi_perfil'){
      if(q.get('estado')==='loading')await wait(4500)
      if(state.error ||q.get('estado')==='error')return out([])
      return out([person])
    }
    if(name==='calendario_vacaciones'){
      if(state.slowCalendar)await wait(1400)
      assert.deepEqual(route.request().postDataJSON(),{})
      if(state.noCalendar)return out({message:'Calendario no disponible'},503)
      return out(state.calendar)
    }
    if(name==='resolver_solicitud_vacaciones'){
      const body=route.request().postDataJSON()
      assert.equal(role,'supervisor')
      assert.equal(body.p_sol_id,'SE01')
      assert.deepEqual(Object.keys(body).sort(),['p_aprobar','p_motivo','p_sol_id'])
      if(state.rejection)return out(state.rejection,400)
      state.resolutionCount=(state.resolutionCount??0)+1
      state.resolved=body.p_sol_id
      return out(body.p_sol_id)
    }
    if(name==='solicitar_vacaciones'){
      state.send++
      const post=route.request().postDataJSON()
      assert.deepEqual(Object.keys(post).sort(),['p_fin','p_inicio'])
      if(state.rejection)return out(state.rejection,400)
      // Independent expectation: Monday and Tuesday, neither a holiday in this fixture.
      assert.deepEqual(post, {p_inicio:'2027-01-25',p_fin:'2027-01-26'})
      changes.push({...person,sol_id:'unico',dias:2,estado:'Pendiente',inicio:post.p_inicio,fin:post.p_fin,validacion:'Viable',actualizado:'2027-01-25'})
      return out('unico')
    }
    const people=staff.filter(p=>role==='rh'||(role==='supervisor'?p.area===person.area:p.emp_id===person.emp_id))
    const receipts=staff.filter(p=>['rh','nomina'].includes(role)||person.emp_id===p.emp_id)
      .flatMap(({emp_id,area})=>['2026-Q23','2026-Q24'].map(periodo_id=>({
        emp_id,area,periodo_id,neto:periodo_id==='2026-Q23'?'11876.00':'21845.00',sueldo:'12256.00',isr:'180.00',imss:'200.00',sbc:'1396.00',
        aguinaldo:periodo_id==='2026-Q23'?'0.00':'9769.00',prima:periodo_id==='2026-Q23'?'0.00':'200.00',vales:'533.00',gravado:'1000.00',mensual:'2000.00',isr_bruto:'200.00',subsidio:'20.00',cotizados:12,
      })))
    const data={
      saldos:people.map(p=>state.dailyReview && p.emp_id===person.emp_id
        ? {...p,derecho:0,aprobados:0,saldo:0,ingreso:'2026-11-02',anios:0}
        : {...p,derecho:12,aprobados:3,saldo:9,ingreso:'2023-03-14',anios:3}),
      solicitudes: [...people.map((p,i)=>({...p,estado:['Pendiente','Aprobada','Rechazada'][i%3],inicio:'2027-01-20',fin:'2027-01-21',dias:2,sol_id:'S'+p.emp_id,actualizado:'2026-12-15',validacion:'Viable'})),...changes],
      certificados:people.map((p,i)=>({...p,folio:'F'+p.emp_id,curso:'Prevención de incendios',norma:'DC-3',alerta:'Vencida',horas:12,vence:'2026-11-30',restan:-19+i})),
      cobertura:[...new Set(people.map(p=>p.area))].map(area=>({area,fecha:'2027-01-20',plantilla:2,ausentes:1,presentes:1,minimo:1,margen:0})),
      resumen_rh:[{empleados:10,horas:120,alertas:10,pendientes:4,actualizado:'2026-12-15',deposito:"337210.00",neto_q23:'118760.00',neto_q24:'218450.00'}],
      dias_festivos:state.dailyReview?[]:[{fecha:new Intl.DateTimeFormat('en-CA',{timeZone:'America/Mexico_City'}).format(new Date())},
        {fecha:'2026-12-25'},{fecha:'2027-01-01'}],
      cola_rh:[],mis_canales:state.noChannels ? [] : role==='nomina' ? ['nomina'] : ['emp:'+person.emp_id,
        ...(role==='rh'?['rh']:role==='supervisor'?['area:'+person.area]:[])],
      recibos:state.partial?receipts.slice(1):receipts
    }
    if(state.resolved)for(const row of data.solicitudes)if(row.sol_id===state.resolved){
      row.estado='Aprobada'
      data.resumen_rh[0].pendientes--
    }
    if (state.dailyReview) {
      data.cobertura=data.cobertura.slice(1).map(row=>({...row,ausentes:0,presentes:2,margen:1}))
      data.cola_rh=data.certificados.slice(0,8).map(c=>({tipo:'DC-3',folio:c.folio}))
      const urgent=data.certificados.at(-1)
      urgent.curso='Vigencia prioritaria'
      urgent.vence='2024-01-01'
    }
    if(name==='bases_nomina'){
      assert.equal(person.rol,'nomina')
      assert.equal(url.searchParams.get('select'),'emp_id')
      return out(staff.map(p=>({emp_id:p.emp_id})))
    }
    if(name===state.incomplete)return out([])
    if(!Object.hasOwn(data,name))return out({},404)
    return out(data[name])
  })
  return {paths,state}
}
async function login(page) {
  if (!await page.locator('#email').isVisible()) await page.click('#alternar-clave')
  await page.fill('#email','demo@example.invalid')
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
    mask:[page.locator('.barra > span:first-child'), page.locator('input[type="email"]'),page.locator('.titulo p')],maskColor:'#17191c',animations:'disabled'})
}

async function reviewRegressions(browser) {
  const failures=[]
  for (const role of ['rh','supervisor','empleado']) {
    const ctx=await browser.newContext({viewport:{width:1440,height:900},locale:'es-MX',reducedMotion:'reduce'})
    try {
      const {state}=await fixture(ctx)
      state.active=role
      state.dailyReview=role==='rh'
      const page=await ctx.newPage()
      page.setDefaultTimeout(6000)
      await page.goto(origin+'/?vista=operacion')
      await page.click('#alternar-clave'); await login(page)
      await page.locator('[data-zone=cadena]').waitFor()
      state.slowCalendar=!!process.env.QL_STATE_DIR && role==='empleado'
      // Losing focus between keydown and activation can leave the form closed.
      // Test click, RPC and rendered result; keyboard activation is covered below.
      const button=page.locator('#solicitar:enabled')
      const [response]=await Promise.all([
        page.waitForResponse('**/rpc/calendario_vacaciones'),
        (async()=>{
          await button.click()
          assert.equal(await button.getAttribute('aria-expanded'),'true',`${role}: form did not open`)
          if(state.slowCalendar)await captureState(page,'loading','#nueva [role=status]')
        })(),
      ])
      assert.equal(response.status(),200,`${role}: calendar request failed`)
      state.slowCalendar=false
      await page.locator('#inicio:enabled').waitFor()
      assert.equal(await page.getAttribute('#inicio','max'),'2027-01-28')
      assert.equal(await page.getAttribute('#fin','max'),'2027-01-28')
      assert.equal(await page.getAttribute('#inicio','min'),'2026-12-21')
      assert.match(await page.locator('#nueva').innerText(),/21 dic 2026 al 28 ene 2027/)
      assert.match(await page.locator('#ayuda-fechas').innerText(),role==='rh' ? /un año de antigüedad/i : /22 ene/)
      if(role==='empleado') {
        // Cada segmento de una fecha nativa conserva el mismo elemento activo en Chromium.
        await page.locator('#nueva [aria-label="Cerrar solicitud"]').press('Tab')
        for(const id of ['inicio','fin']) {
          const input=page.locator('#'+id)
          assert(await input.evaluate(e=>e===document.activeElement))
          for(let n=0;n<6 && await input.evaluate(e=>e===document.activeElement);n++) {
            assert(await input.evaluate(e=>getComputedStyle(e).outlineStyle!=='none' && parseFloat(getComputedStyle(e).outlineWidth)>=2))
            await page.keyboard.press('Tab')
          }
          assert(await input.evaluate(e=>e!==document.activeElement))
        }
      }
      await page.fill('#inicio','2027-01-22')
      await page.fill('#fin','2027-01-22')
      assert.match(await page.locator('#ayuda-fechas').innerText(),/es un día festivo/i)
      await page.fill('#fin','2027-01-29')
      assert.match(await page.locator('#ayuda-fechas').innerText(),/fechas/i)
      assert.doesNotMatch(await page.locator('#ayuda-fechas').innerText(),/festivo/i)
      await page.fill('#fin','2027-01-24')
      assert.match(await page.locator('#nueva [role=alert]').innerText(),/hábil/)
      assert.equal(await page.locator('#nueva input[aria-invalid=true][aria-describedby=ayuda-fechas]').count(),2)
      assert.equal(await page.locator('#confirmar').count(),0)
      assert(await page.locator('#enviar').isDisabled())
      assert.equal(state.send,0)
      if(role==='rh') {
        await page.fill('#fin','2027-01-25')
        assert.match(await page.locator('#ayuda-fechas').innerText(),/un año de antigüedad/i)
        assert(await page.locator('#enviar').isDisabled())
        assert.equal(await page.locator('#confirmar').count(),0)
      }
      if(role==='empleado')await captureState(page,'disabled','#enviar:disabled')
      await page.locator('#nueva [aria-label="Cerrar solicitud"]').press('Enter')
      if(role==='rh') {
        await page.locator('select[aria-label="Día de cobertura"]').selectOption('2027-01-20')
        if(!/sin confirmar|incompleta/i.test(await page.locator('[data-zone=resumen]').innerText())) failures.push('partial area coverage')
        if(!/Vigencia prioritaria/.test(await page.locator('[data-drill]').first().innerText())) failures.push('expired priority outside stale Top 8')
        await page.selectOption('[aria-label="Quincena de nómina"]','2026-Q23')
        if(!/Q23/.test(await page.locator('[data-pulse]').innerText())) failures.push('Q23 pulse points to Q24')
      }
      if(role==='supervisor') {
        await page.locator('.decision button.primario').press('Enter')
        await page.locator('[data-solicitud]').press('Enter')
        await page.fill('#motivo','Cobertura revisada')
        state.rejection={code:'23514',details:'QL_VAC_RANGE',message:'Sin días hábiles'}
        await page.locator('#aprobar').press('Enter')
        await page.locator('.mensaje[role=alert]').filter({hasText:/fechas/i}).waitFor()
        await page.locator('#aprobar:enabled').waitFor()
        assert.equal(await page.inputValue('#motivo'),'Cobertura revisada')
        assert.equal(state.resolved,undefined)
        state.rejection=null
        await page.locator('#aprobar').press('Enter')
        await page.locator('[data-zone=cola] [data-state=empty]').waitFor()
        await captureState(page,'empty','[data-zone=cola] [data-state=empty]')
        if(state.resolutionCount!==1 || !await page.locator('#titulo-cola').evaluate(e=>document.activeElement===e)) failures.push('last decision focus')
      }
      if(role==='empleado') {
        await page.click('#solicitar'); await page.fill('#inicio','2027-01-25'); await page.fill('#fin','2027-01-26'); await page.check('#confirmar')
        assert(await page.locator('#enviar').isEnabled())
        state.reassigned=true
        await page.getByRole('button',{name:/Actualizar datos/}).click()
        await page.waitForFunction(()=>document.querySelector('header')?.textContent.includes('E03'))
        if(await page.locator('#nueva').count() || state.send)failures.push('draft crossed to another profile')
        await page.click('#solicitar'); await page.fill('#inicio','2027-01-25'); await page.fill('#fin','2027-01-26'); await page.check('#confirmar')
        state.reassigned=false
        await page.locator('#enviar').press('Enter')
        await page.waitForFunction(()=>document.querySelector('header')?.textContent.includes('E01'))
        assert.equal(state.send,0,'A stale draft must not reach the write RPC')
        assert.equal(await page.locator('#nueva').count(),0)

      }
    } finally { await ctx.close() }
  }
  console.log('review findings reproduced:',failures.join(' | ')||'none')
  assert.deepEqual(failures,[])
}

async function exercise() {
const browser=await chromium.launch({channel: process.platform === 'linux' && process.arch === 'arm64' ? undefined : 'chrome',headless:true})
try{
 await reviewRegressions(browser)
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
    await page.selectOption('#appearance','light')
    await page.reload()
    await page.waitForSelector('#google')
    assert.equal(await page.locator('html').getAttribute('data-theme'),'light')
    await page.selectOption('#appearance','system')
    await page.waitForSelector('html[data-theme=dark]')
    await page.emulateMedia({colorScheme:'light'})
    await page.waitForSelector('html[data-theme=light]')
    await proof(page,'login-claro',900)
  }
  assert.equal(await page.locator('#email').isVisible(),false)
  assert.equal(await page.getAttribute('#alternar-clave','aria-expanded'),'false')
  if (role==='rh') {
    const google = page.getByRole('button',{name:'Continuar con Google'})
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
    await page.waitForSelector('[data-zone=indicadores]')
    assert.equal(state.challenge,true)
    assert.equal(state.exchange,true)
    assert.equal(page.url(),origin+'/')
    await page.locator('nav a[href="?vista=personal"]').press('Enter')
    await page.locator('#buscar-persona').waitFor()
    await page.goBack({waitUntil:'commit'})
    assert.equal(page.url(),origin+'/')
    await page.locator('[data-zone=indicadores]').waitFor({timeout:4000})
    assert.equal(await page.locator('#buscar-persona').count(),0)
    assert(await page.evaluate(()=>![...Object.keys(localStorage),...Object.keys(sessionStorage)].some(k=>k.includes('code-verifier')||k.startsWith('rh-'))))
    await page.reload()
    await page.waitForSelector('[data-zone=indicadores]', {timeout: 5000})
    assert(await page.locator('#salir').isVisible())
    assert.equal(await page.locator('#google').count(),0)
    assert(await page.evaluate(()=>!Object.keys(localStorage).includes('ql-session-v1')))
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
    await page.goto(origin+'/?vista=control&seccion=libro')
    await google.click()
    await page.waitForSelector('#libro:focus',{timeout:8000})
    assert.equal(page.url(),origin+'/?vista=control&seccion=libro')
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
    await login(page)
    await page.waitForSelector('form [role="alert"]')
    state.loginError=false
  }
  const began=Date.now()
  await login(page)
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
  if(role==='rh'){
    assert.equal(await page.locator('[data-pulse]').count(),1,'Daily snapshot missing')
    assert.equal(await page.locator('[data-pulse]').getAttribute('aria-label'),'Pulso del día')
    assert.match(await page.locator('[data-pulse] h2').innerText(),/^Día festivo/)
    assert.doesNotMatch(await page.locator('main').innerText(),/cobertura (de hoy )?sin confirmar/i)
    assert.match(await page.locator('main').innerText(),/datos simulados/i)
    const coverage = page.locator('#resumen-cobertura')
    assert.equal(await coverage.locator('[role="alert"]').count(),0,'A known holiday is not missing coverage')
    assert.match(await coverage.innerText(), /festivo/i)
    const day = page.locator('#fecha-cobertura')
    const holiday = await day.inputValue()
    await day.selectOption(holiday==='2026-12-25'?'2027-01-01':'2026-12-25')
    assert.match(await coverage.innerText(),/día festivo/i)
    assert.equal(await coverage.getByRole('alert').count(),0)
    await day.selectOption('2027-01-20')
    assert.equal(await coverage.locator('dl').count(),1)
    assert.doesNotMatch(await coverage.innerText(),/festivo|sin confirmar/i)
    await page.getByRole('button',{name:'Hoy',exact:true}).press('Enter')
    assert.equal(await day.inputValue(),holiday)
    assert(await day.evaluate(el=>el===document.activeElement))
    assert.match(await coverage.innerText(),/festivo/i)
    for (const [width,height] of [[756,469],[390,844]]) {
      await page.setViewportSize({width,height})
      assert(await page.locator('[data-pulse]').evaluate(el=>el.getBoundingClientRect().bottom<=innerHeight),'Pulse must be fully visible before scrolling')
    }
    await page.setViewportSize({width:1440,height:900})
    await contentWidth(page)
    await proof(page,'pulso-claro',455)
    await page.selectOption('#appearance','dark')
    await page.waitForSelector('html[data-theme=dark]')
    await proof(page,'pulso-oscuro',455)
    await page.selectOption('#appearance','light')
    await page.waitForSelector('html[data-theme=light]')
    const strip=page.locator('[data-zone=indicadores]')
    assert.deepEqual(await strip.locator('strong').allInnerTexts(),['10','4','10'])
    assert((await strip.boundingBox()).height<=72)
    assert((await page.locator('header').boundingBox()).height<=64)
    assert(await page.locator('.historial tbody tr').first().evaluate(el=>el.getBoundingClientRect().top<innerHeight*.45))
    assert.match(await page.locator('.pagos-mes').innerText(), /337,210\.00/)
    await page.locator('nav a[href="?vista=personal"]').press('Enter')
    await page.waitForSelector('#buscar-persona')
    await contentWidth(page)
    assert.equal(await page.locator('.buscadores input,.buscadores select').count(),4)
    const table=page.locator('.directorio-tabla')
    assert(await table.evaluate(el=>el.scrollWidth<=el.clientWidth))
    const rows=table.locator('tbody tr:not(.detalle-saldo)')
    assert((await rows.first().boundingBox()).height<=44)
    assert((await rows.evaluateAll(items=>items.filter(el=>el.getBoundingClientRect().bottom<=innerHeight).length))>=8)
    await page.setViewportSize({width:320,height:700})
    assert(await page.locator('#buscar-persona').evaluate(el=>el.getBoundingClientRect().top-document.querySelector('.ir-cola').getBoundingClientRect().bottom>=8))
    assert(await table.evaluate(el=>el.scrollWidth<=el.clientWidth))
    await page.setViewportSize({width:1440,height:900})
    await page.fill('#buscar-persona','e01')
    assert.equal(await rows.count(),1)
    assert.equal(await page.locator('[data-solicitud]').count(),1)
    await page.getByText('Aprobadas',{exact:true}).click()
    assert.equal(await page.locator('[data-solicitud]').count(),0)
    await page.getByText('Restablecer').click()
    assert.equal(await rows.count(),10)
    await page.goBack()
    await page.waitForSelector('[data-zone=indicadores]')
    for (const vista of ['certificados','solicitudes']) {
      state.incomplete=vista
      await page.getByRole('button',{name:/Actualizar datos/}).click()
      await page.waitForSelector('[data-state=stale]',{timeout:4000})
      assert.equal(await page.locator('[data-zone=indicadores]').count(),0)
      assert.match(await page.locator('[data-state=stale]').innerText(),/no coinciden/)
      // Do not clear the failure until the retry control actually has keyboard focus.
      const retry=page.getByText('Reintentar',{exact:true})
      await retry.focus()
      assert(await retry.evaluate(e=>e===document.activeElement))
      state.incomplete=null
      await page.keyboard.press('Enter')
      await page.waitForSelector('[data-zone=indicadores]')
    }
    await probarExcel(page,state)
    await page.click('#salir')
    state.noChannels=true
    await login(page)
    const parcial=page.locator('[data-state=partial]')
    await parcial.waitFor({timeout:4000})
    assert.match(await parcial.innerText(),/60 s(?:egundos)?/)
    assert.equal(await page.locator('[data-zone=indicadores]').count(),1)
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
  if(role!=='rh')assert.equal(await page.locator('#mapa-excel').count(),0)
  if(role==='nomina'){
    for(let n=0;n<50&&!paths.includes('mis_canales');n++)await wait(20)
    assert.deepEqual([...new Set(paths)].sort(),['bases_nomina','mi_perfil','mis_canales','recibos'])
    assert.equal(await page.locator('[data-drill]').count(),10)
    await page.fill('[type=search]','e02')
    await page.selectOption('select[aria-label="Quincena de nómina"]','2026-Q24')
    await page.locator('[data-drill]').press('Enter')
    assert.match(await page.locator('[data-recibo]').innerText(),/Proyección/)
    assert.equal(await page.locator('#solicitar, [data-recibo] button, nav').count(),0)
    state.partial=true
    await page.getByRole("button",{name:/Actualizar datos/}).click()
    await page.waitForSelector('[data-state=stale]')
    assert.equal(await page.locator('[data-recibo]').count(),0)
    state.partial=false
    await page.getByText('Reintentar').click()
    await page.waitForSelector('[data-drill]')
    assert.equal(await page.locator('[data-drill]').count(),10)
    await page.fill('[type=search]','e02')
    await page.selectOption('select[aria-label="Quincena de nómina"]','2026-Q24')
    await page.locator('[data-drill]').press('Enter')
    await page.waitForSelector('[data-recibo]')
    state.error=true
    await page.getByRole("button",{name:/Actualizar datos/}).click()
    await page.waitForSelector('[data-state=error]')
    assert.equal(await page.locator('[data-recibo]').count(),0)
  }
  if(role==='supervisor'){
    await page.locator('a[href="?vista=operacion"]').click()
    await page.waitForSelector('[data-zone="cadena"]')
    const summary = page.locator('[data-zone=resumen]')
    const day = summary.locator('select[aria-label="Día de cobertura"]')
    const holiday = await day.inputValue()
    assert.match(await summary.locator('p').first().innerText(),/día festivo/i)
    await day.selectOption('2027-01-20')
    assert.match(await summary.locator('p').first().innerText(),/Cobertura prevista por área/)
    assert.doesNotMatch((await summary.locator('p').allInnerTexts()).join(' '),/festivo|sin confirmar/i)
    await page.getByRole('button',{name:'Hoy',exact:true}).press('Enter')
    assert.equal(await day.inputValue(),holiday)
    assert(await day.evaluate(el=>el===document.activeElement))
    assert.match(await summary.locator('p').first().innerText(),/día festivo/i)
    await contentWidth(page)
    await proof(page,'operacion',570)
    await page.getByRole('button',{name:/Revisar/}).click()
    assert.equal(await page.locator('[data-solicitud]').count(),1)
    assert.equal(await page.evaluate(()=>document.activeElement.id),'titulo-cola')
    await page.locator('[data-solicitud]').press('Enter')
    await page.waitForSelector('li:has([data-solicitud][aria-expanded="true"]) #aprobar')
    assert(await page.locator('#aprobar').isDisabled())
    await page.fill('#motivo','Cobertura revisada')
    const before=await page.evaluate(()=>performance.timeOrigin)
    await page.selectOption('#appearance','dark')
    await page.waitForSelector('html[data-theme=dark]')
    assert.equal(await page.inputValue('#motivo'),'Cobertura revisada')
    assert.equal(await page.evaluate(()=>performance.timeOrigin),before)
    await page.setViewportSize({width:390,height:844})
    assert.equal(await page.locator('.icono-fila').first().isVisible(),true)
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true)
    await page.evaluate(()=>window.scrollTo(0,0))
    await proof(page,'operacion-movil',830)
    await page.setViewportSize({width:1440,height:900})
    await page.selectOption('#appearance','system')
    assert(await page.locator('#aprobar').isEnabled())
  }
  if(role==='empleado'){
    await page.locator('a[href="?vista=asistente"]').press('Enter')
    await page.getByText('Proyección Q24',{exact:true}).press('Enter')
    await page.waitForSelector('[data-recibo]')
    await page.emulateMedia({media:'print'})
    const print=await page.locator('body').innerText()
    assert(print.includes('E01')&&!print.includes('Personal')&&!print.includes('E02')&&!print.includes('Q23'))
    await page.emulateMedia({media:'screen'})
    await page.getByText('Mis vacaciones',{exact:true}).press('Enter')
    state.noCalendar=true
    await page.getByText('Solicitar vacaciones',{exact:true}).press('Enter')
    const retry=page.getByRole('button',{name:'Reintentar calendario'})
    await retry.waitFor()
    assert.match(await page.locator('#nueva [role=alert]').innerText(),/calendario/i)
    assert(await page.locator('#enviar').isDisabled() && await page.locator('#inicio').isDisabled())
    assert.equal(await page.locator('.saldo').innerText(),'9 días disponibles')
    assert(await page.getByRole('button',{name:'Mis solicitudes'}).isEnabled())
    const calendar=state.calendar
    state.noCalendar=false
    state.calendar={...calendar,hasta:'2027-02-29'}
    await Promise.all([page.waitForResponse('**/rpc/calendario_vacaciones'),retry.press('Enter')])
    await retry.waitFor()
    assert(await page.locator('#enviar').isDisabled() && await page.locator('#fin').isDisabled())
    state.calendar=calendar
    await retry.press('Enter')
    await page.locator('#inicio:enabled').waitFor()
    await page.fill('#inicio','2027-01-28')
    await page.fill('#fin','2027-01-29')
    assert.match(await page.locator('#nueva [role=alert]').innerText(),/fechas/i)
    assert(await page.locator('#enviar').isDisabled() && state.send===0)
    await page.fill('#inicio','2027-01-25')
    await page.fill('#fin','2027-01-25')
    assert(await page.locator('#enviar').isDisabled()&&state.send===0)
    await page.check('#confirmar')
    await page.fill('#fin','2027-01-26')
    assert(await page.locator('#enviar').isDisabled()&&state.send===0)
    assert.equal(await page.getAttribute('#fin','min'),'2027-01-25')
    await page.locator('#confirmar').press('Space')
    state.rejection={code:'23514',details:'QL_VAC_NO_WORKDAYS',message:'Revisar fechas'}
    state.noCalendar=true
    await page.locator('#enviar').press('Enter')
    await page.locator('.mensaje[role=alert]').filter({hasText:/hábil/}).waitFor()
    await retry.waitFor()
    assert.equal(await page.inputValue('#inicio'),'2027-01-25')
    assert.equal(await page.inputValue('#fin'),'2027-01-26')
    assert.equal(await page.locator('.saldo').innerText(),'9 días disponibles')
    assert(await page.locator('#enviar').isDisabled() && state.send===1)
    state.rejection=null
    state.noCalendar=false
    await retry.press('Enter')
    await page.locator('#confirmar').waitFor()
    assert(!await page.locator('#confirmar').isChecked())
    await page.locator('#confirmar').press('Space')
    await page.keyboard.press('Tab')
    assert.equal(await page.evaluate(()=>document.activeElement.id),'enviar')
    await page.keyboard.press('Enter')
    await page.locator('.mensaje[data-state=success][role=status]').filter({hasText:'Solicitud enviada para revisión.'}).waitFor()
    await captureState(page,'success','.mensaje[data-state=success][role=status]')
    await page.getByRole('heading',{name:'Mis solicitudes'}).waitFor()
    assert.equal(state.send,2)
    const enviada=page.locator('li.movimiento').filter({hasText:/25.*26/})
    await enviada.waitFor({timeout:4000})
    assert.equal(await enviada.locator('strong').innerText(),'2 días · Pendiente')
    assert.equal(await page.locator('#nueva').count(),0)
  }
  await page.click('#salir')
  await page.waitForSelector('#google')
  assert.equal(await page.locator('#email').isVisible(),false)
  assert.equal(await page.getAttribute('#alternar-clave','aria-expanded'),'false')
  assert.deepEqual(errors,[])
  console.log(role,'ok')
  await ctx.close()
 }
}finally{await browser.close()}
}

await exercise()
