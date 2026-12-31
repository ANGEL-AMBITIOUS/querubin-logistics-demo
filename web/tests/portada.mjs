// Contrato del acceso aprobado el 28 dic 2026: marca Carga 03, selector Horizonte 04 y opción A.
import assert from 'node:assert/strict'

const tarjeta='[data-zone=acceso]', marca='main [role=img]', selector='#appearance'
const campo=id=>`#acceso-clave div:has(> #${id})`

async function cargarPortada(page, origin) {
  const response = await page.goto(origin, {waitUntil:'domcontentloaded'})
  assert(response?.ok(), 'sign-in document must respond successfully')
  await page.locator('#google').waitFor()
  await page.waitForFunction(() => document.fonts.status === 'loaded')
}

export async function portada(browser, origin) {
  const ctx=await browser.newContext({viewport:{width:390,height:530},locale:'es-MX',colorScheme:'light',reducedMotion:'reduce'})
  try {
    const page=await ctx.newPage()
    page.setDefaultTimeout(6000)
    const envios=[]
    page.on('request',r=>{if(r.method()!=='GET')envios.push(r.url())})
    const caja=async s=>{
      const {x,y,width,height}=await page.locator(s).boundingBox()
      return [x,y,width,height].map(Math.round)
    }
    const estilo=(s,...reglas)=>page.locator(s).evaluate((e,reglas)=>reglas.map(r=>getComputedStyle(e)[r]),reglas)
    const elegir=async modo=>{
      await page.locator(`input[name=appearance][value=${modo}]`).check()
      await page.waitForSelector(`html[data-mode=${modo}]`)
    }

    await cargarPortada(page, origin)
    const group=page.getByRole('radiogroup',{name:'Apariencia'})
    const modes=['Automático','Claro','Oscuro']
    assert.equal(await group.getByRole('radio').count(),3,'three direct choices, not a drop-down')
    for(const name of modes) {
      const radio=group.getByRole('radio',{name,exact:true})
      const {width,height}=await radio.boundingBox()
      assert(width>=44 && height>=44,`${name} tap target`)
      await radio.hover()
      const tip=page.getByRole('tooltip',{name,exact:true})
      await tip.click()
      assert(await group.getByRole('radio',{name:'Automático'}).isChecked(),'help is not a fourth hit area')
      await page.keyboard.press('Escape')
      assert.equal(await page.getByRole('tooltip').count(),0,'dismiss without moving the pointer')
    }
    await page.mouse.move(0,0)
    assert(await group.getByRole('radio',{name:'Automático'}).isChecked(),'hover must not change the mode')
    // Medidas de la maqueta en px CSS, a 390 × 530.
    assert.deepEqual(await caja('#google'),[69,257,252,44])
    assert.deepEqual(await caja(tarjeta),[16,157,358,216])
    await page.click('#alternar-clave')
    assert.deepEqual(Object.fromEntries(await Promise.all(Object.entries({
      tarjeta, marca, selector, google:'#google', correo:campo('email'), clave:campo('password'), ingresar:'#ingresar', escribir:'#email',
    }).map(async ([nombre,s])=>[nombre,await caja(s)]))),{
      tarjeta:[16,40,358,450], marca:[41,64,129,36], selector:[207,60,142,44], google:[69,140,252,44],
      correo:[41,275,308,46], clave:[41,364,308,46], ingresar:[41,426,308,44], escribir:[42,276,306,44],
    })
    assert.deepEqual(await estilo('#email','paddingLeft','paddingRight'),['13px','13px'],'a long address keeps both margins')

    // Un encabezado para lectores de pantalla y ningún rótulo repetido a la vista.
    assert.equal(await page.getByRole('img',{name:'Querubín Logistics',exact:true}).count(),1,'accessible brand name')
    const titulo=page.getByRole('heading',{level:1})
    assert.equal(await titulo.count(),1)
    assert((await titulo.boundingBox()).width<=1,'the heading is only for screen readers')
    assert.equal(await page.getByText('Acceso restringido').count(),0)
    assert.equal(await page.locator('#acceso-clave svg').count(),1,'the eye is the only icon inside the fields')

    for(const [modo,texto,fondo,letra] of [
      ['dark','Oscuro','rgb(242, 242, 239)','rgb(25, 31, 36)'],
      ['light','Claro','rgb(29, 36, 43)','rgb(255, 255, 255)'],
      ['system','Automático','rgb(29, 36, 43)','rgb(255, 255, 255)'],
    ]) {
      await elegir(modo)
      assert.equal(await group.getByRole('radio',{checked:true}).count(),1)
      assert(await group.getByRole('radio',{name:texto}).isChecked())
      assert.deepEqual(await estilo('#ingresar','backgroundColor','color'),[fondo,letra])
    }
    await page.locator('#google').focus()
    // Option+Tab includes form controls on macOS with keyboard navigation off.
    const tab=browser.browserType().name()==='webkit'?'Alt+Tab':'Tab'
    await page.keyboard.press(`Shift+${tab}`)
    assert(await group.getByRole('radio',{name:'Automático'}).evaluate(e=>e===document.activeElement))
    await page.keyboard.press('ArrowLeft')
    await page.waitForSelector('html[data-mode=dark][data-theme=dark]')
    const dark=group.getByRole('radio',{name:'Oscuro'})
    assert(await dark.evaluate(e=>e===document.activeElement && e.checked && getComputedStyle(e).outlineStyle!=='none'))
    await page.getByRole('tooltip',{name:'Oscuro'}).waitFor()
    await page.keyboard.press('Escape')
    assert(await dark.evaluate(e=>e===document.activeElement && e.checked))
    assert.equal(await page.getByRole('tooltip').count(),0)
    await page.keyboard.press('ArrowRight')
    await page.waitForSelector('html[data-mode=system]')
    await page.keyboard.press('ArrowUp')
    await page.waitForSelector('html[data-mode=dark]')
    await page.keyboard.press(tab)
    assert.equal(await page.evaluate(()=>document.activeElement.id),'google')
    // Another tab changes the selection without moving the keyboard focus here.
    const other=await ctx.newPage()
    try {
      await other.goto(origin)
      await page.getByRole('radio',{name:'Claro'}).focus()
      await other.getByRole('radio',{name:'Automático'}).check()
      await page.waitForSelector('html[data-mode=system]')
      await page.keyboard.press('ArrowRight')
      assert(await dark.isChecked(),'arrow keys start at the focused option, not the last synced value')
    } finally {await other.close()}
    // First rendered selection must match the saved mode, even before interaction.
    await page.addInitScript(()=>{
      const mirar=()=>{
        const selected=document.querySelector('#appearance :checked')
        if(selected)window.firstMode=selected.value
        else requestAnimationFrame(mirar)
      }
      requestAnimationFrame(mirar)
    })
    await page.reload()
    await page.waitForFunction(()=>window.firstMode)
    assert.equal(await page.evaluate(()=>window.firstMode),'dark')
    await page.click('#alternar-clave')
    await elegir('light')

    await page.evaluate(()=>document.fonts.ready.then(()=>true))
    assert(await page.evaluate(()=>[...document.fonts].some(f=>/IBM Plex Sans/.test(f.family)&&f.status==='loaded')),'local IBM Plex Sans did not load')
    for(const [s,peso] of [['#email','400'],['#acceso-clave label[for=email]','500'],['#ingresar','600'],[selector,'500']]) {
      const [familia,grosor]=await estilo(s,'fontFamily','fontWeight')
      assert.match(familia,/^"?IBM Plex Sans/,s)
      assert.equal(grosor,peso,s)
    }

    const clave=page.locator('#password'), ojo=page.locator('[aria-controls=password]')
    const a=await clave.boundingBox(), b=await ojo.boundingBox()
    assert(b.width>=44&&b.height>=44&&b.x-(a.x+a.width)>=8,'the eye must not cover what is typed')
    await clave.fill('clave sintética')
    assert.notEqual((await estilo(campo('password'),'outlineStyle'))[0],'none','the whole field shows the focus')
    for(const [accion,tipo,nombre] of [
      [()=>ojo.click(),'text','Ocultar contraseña'],[()=>ojo.press('Enter'),'password','Mostrar contraseña'],[()=>ojo.press('Space'),'text','Ocultar contraseña'],
    ]) {
      await accion()
      assert.deepEqual([await clave.getAttribute('type'),await ojo.getAttribute('aria-label')],[tipo,nombre])
    }
    await page.click('#alternar-clave')
    await page.click('#alternar-clave')
    assert.deepEqual([await clave.getAttribute('type'),await clave.inputValue()],['password',''],'reopening never shows a typed password')

    for(const width of [320,344,360,430,768,1440]) {
      await page.setViewportSize({width,height:844})
      const [m,s,t]=[await caja(marca),await caja(selector),await caja(tarjeta)]
      assert.deepEqual(s.slice(2),[142,44],`segmented appearance control at ${width}`)
      assert(m[0]+m[2]+8<=s[0]&&s[0]+s[2]<t[0]+t[2],`the mark touches the selector at ${width}`)
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`Horizontal overflow: sign-in ${width}`)
    }
    assert.deepEqual(envios,[],'looking at the form must not send anything')

    // Mientras espera al servidor, la tarjeta se atenúa sin cambiar de colores.
    const botones=['#google','#alternar-clave','#ingresar'], fondos=()=>Promise.all(botones.map(s=>estilo(s,'backgroundColor')))
    await page.fill('#email','demo@example.invalid')
    await clave.fill('clave sintética')
    const reposo=await fondos()
    let soltar
    await page.route('**/sesion',async r=>{await new Promise(listo=>{soltar=listo});await r.fulfill({status:401,json:{}})})
    await clave.press('Enter')
    await page.waitForSelector('#ingresar[aria-busy=true]')
    await page.waitForTimeout(200)
    for(const s of botones) {
      assert(await page.locator(s).isDisabled(),s)
      assert.equal((await estilo(s,'opacity'))[0],'0.62',s)
    }
    assert.deepEqual(await fondos(),reposo)
    soltar()
    await page.locator(`${tarjeta} [role=alert]`).waitFor()
    assert.equal(await page.inputValue('#email'),'demo@example.invalid','a rejection keeps the address')

    // Con los colores forzados de Windows un fondo no distingue al botón: lo hace su borde.
    await page.emulateMedia({forcedColors:'active'})
    assert.equal((await estilo('#ingresar','borderTopWidth'))[0],'1px')
  } finally {await ctx.close()}

  // En un teléfono el hover se queda tras tocar: ningún botón debe quedar pintado.
  const movil=await browser.newContext({viewport:{width:390,height:844},locale:'es-MX',hasTouch:true,reducedMotion:'reduce'})
  try {
    const page=await movil.newPage()
    page.setDefaultTimeout(6000)
    await cargarPortada(page, origin)
    await page.route(/\/sesion(\/google)?$/,r=>r.fulfill({status:503,json:{}}))
    const tocar=async (s,listo,fondo)=>{
      await page.tap(s)
      await page.locator(listo).waitFor()
      await page.waitForSelector(s+':enabled')
      await page.waitForTimeout(200)
      assert.deepEqual(await page.locator(s).evaluate(e=>[e.matches(':hover'),getComputedStyle(e).backgroundColor]),[true,fondo],s)
    }
    const rail=await page.locator(selector).boundingBox()
    for(const [offset,mode] of [[117,'dark'],[94,'dark'],[71,'light'],[48,'light'],[25,'system']]) {
      await page.touchscreen.tap(rail.x+offset,rail.y+22)
      assert.equal(await page.locator('#appearance :checked').inputValue(),mode,`touch at ${offset}`)
      assert.equal(await page.getByRole('tooltip').count(),0,'touch must not leave an open tooltip')
    }
    await tocar('#google','form [role=alert]','rgb(255, 255, 255)')
    await tocar('#alternar-clave','#password','rgba(0, 0, 0, 0)')
    await page.fill('#email','demo@example.invalid')
    await page.fill('#password','clave sintética')
    await tocar('#ingresar','form [role=alert]','rgb(29, 36, 43)')
  } finally {await movil.close()}
  console.log('portada ok')
}
