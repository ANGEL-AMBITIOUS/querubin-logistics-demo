import assert from 'node:assert/strict'

export function operacion({p_clave,p_fecha,p_incidencia,p_fecha_sueldo},staff,person,state) {
  const rh=person.rol==='rh'
  const p=staff.find(p=>p.emp_id===p_clave)||person
  if (!rh && p!==person) throw new Error('Acceso indebido')
  const dia=p_fecha??'2026-12-19'
  const laborable=dia==='2026-12-21'
  const al=p_fecha_sueldo??'2025-12-18'
  const ausencia=p_incidencia==='Falta'&&laborable
  return {
    fecha:dia,desde:'2026-12-06',hasta:'2026-12-26',laborable,corte:'2026-12-18',
    jornada:rh?staff.map(s=>({clave:s.emp_id,area:s.area,puesto:'Gestión',sd:578,sbc:603,
      estado:laborable?'Presente':'Descanso',turno:laborable?'08:00–16:00':'—',
      detalle:'Sin incidencias',ensayo:ausencia&&s===p?'Ausencia':'—',aplicacion:ausencia&&s===p?'Simular':'—'})):[],
    franjas:rh?[...new Set(staff.map(s=>s.area))].map(area=>{
      const baja=area===p.area&&ausencia
      return {area,minimo:1,antes:laborable?[1,2,1]:[0,0,0],despues:!laborable?[0,0,0]:baja?[0,1,1]:[1,2,1],
        variacion:baja?-1:0,margen:!laborable?null:baja?0:1,cobertura:!laborable?'Sin turno':baja?'Al mínimo':'Con margen',resultado:baja?'Revisar RH':'—'}
    }):[],
    ficha:{clave:state.otraPersona?'E404':p.emp_id,alias:p.alias,puesto:'Gestión',area:p.area,ingreso:'2023-03-14',meses:45,
      aniversario:'2024-03-14',sd:578,sd_alta:578,derecho:12,tomados:0,reservados:3,saldo:9,dias_aguinaldo:15,dias_ejercicio:365,
      dias_corte:352,dias_proyectados:365,aguinaldo_corte:8361.21,aguinaldo_proyectado:8670,fecha_sueldo:al,
      sueldo:al<'2023-03-14'?null:578,estado_sueldo:al<'2023-03-14'?'Sin relación':'Simulado',sd_idse:null},
    meses:Array.from({length:12},(_,i)=>({mes:'2026-'+String(12-i).padStart(2,'0')+'-01',recibos:0,control:'Sin recibo',origen:'Sin validar'})),
    ciclos:[{ciclo:'2026-03-14',tomados:0}],pagos:[],vacaciones:[],salarios:[],creditos:[],patronal:[],
    parametros:rh?[{clave:'Corte',fecha:'2026-12-18',concepto:'Fecha de revisión',fuente:'Ejemplo',vigencia:'2026-01-01',origen:'Parametros_Ley!C6'}]:[],
    ...(rh ? {
      hojas:[
        ["tbl_Certificados","operacion","public.tbl_certificados"],
        ["tbl_Solicitudes_Vac","personal","public.tbl_solicitudes_vac"],
        ["Inicio_RH","jornada","public.operacion_excel"],
        ["Recibo_Estado_Cuenta","expediente","public.recibos"],
        ["Pagos_RH","expediente&detalle=pagos&tabla=pagos","privado.rh_pagos"],
        ...Array.from({length:13},(_,i)=>["Hoja "+i,"general","public.resumen_rh"])
      ].map(([hoja,destino,objeto_sql],i)=>({orden:i+1,hoja,funcion:'Consulta',objeto_sql,destino})),
      controles:Array.from({length:33},(_,i)=>({referencia:'Auditoria_Control!C'+(i+8),nombre:'Control '+i,resultado:0,unidad:'Registros',clasificacion:'conciliado',libro_sha256:state.revision ?? '34cfe896ae0211803ccc5fb02a7dc67bf5ffdafb2791270237241e8b083cff6d'})),
    } : {}),
    auditoria:rh?{diff:0,estado_global:'GATE OK',recibos_recalculados:20,plantilla:0,claves:0,salarios:0,periodos:0,credito_fiscal:0,
      aprobadas:0,cobertura:0,huerfanos:0,bases_laborales:0,parametros:0,expedientes:0}:null,tarifa:[],lft:[],festivos:[]
  }
}

// Chrome puede mover el foco al botón nativo de calendario sin salir del campo.
async function probarFocoFecha(page, campo) {
  await campo.focus()
  for (let paso=0; paso<6; paso++) {
    const foco = await campo.evaluate(e=>{
      if (document.activeElement!==e) return null
      const estilo=getComputedStyle(e)
      return estilo.outlineStyle!=='none' && parseFloat(estilo.outlineWidth)>=2
    })
    if (foco===null) {
      assert.ok(paso>0, 'No se pudo enfocar la fecha')
      return
    }
    assert.ok(foco, 'Falta indicador de foco en el paso '+paso+' del calendario')
    await page.keyboard.press('Tab')
  }
  assert.fail('El calendario no libera el foco')
}

async function probarRetornos(page,state) {
  const actualizar=page.getByRole('button',{name:/Actualizar datos/})
  await page.locator('#revisar-area').press('Enter')
  await page.waitForSelector('#solicitudes:focus')
  await page.selectOption('#jornada-personal','Descanso')
  await page.locator('a:has(#persona-E01)').press('Enter')
  await page.locator('#buscar-persona').waitFor({state:'detached'})
  state.otraPersona=true
  await page.goBack()
  const reintentar=page.locator('#directorio [role=alert] button')
  await reintentar.waitFor()
  assert.equal(await page.locator('#directorio [data-state=empty]').count(),0)
  state.otraPersona=false
  await reintentar.press('Enter')
  await page.waitForSelector('a:focus #persona-E01')

  const solicitud=page.locator('[data-solicitud=SE01]')
  await solicitud.press('Enter')
  const motivo='Relevo confirmado'
  await page.fill('#motivo',motivo)
  const pausa=Promise.withResolvers()
  state.esperaJornada=pausa.promise
  try {
    await actualizar.click()
    await page.waitForSelector('#directorio [data-state=loading]')
    assert.equal(await page.locator('#directorio [data-state=empty]').count(),0)
    assert.equal(await page.inputValue('#motivo'),motivo)
    assert.equal(await page.locator('#aprobar:disabled,#rechazar:disabled').count(),2)
  } finally {
    delete state.esperaJornada
    pausa.resolve()
  }
  await page.waitForSelector('#aprobar:enabled')
  assert.equal(await page.inputValue('#motivo'),motivo)
  state.resolved='SE01'
  await actualizar.click()
  await solicitud.waitFor({state:'detached'})
  await page.goBack()
  await page.waitForSelector('#area-cobertura:focus')
  assert.equal(await page.locator('#revisar-area').count(),0)
  delete state.resolved
  await actualizar.click()
  await page.waitForSelector('#revisar-area')

  for(const [seccion,area,fecha] of [['solicitudes','Sector B','2027-01-01'],['directorio','Sector C','2027-01-20']]) {
    await page.selectOption('#area-cobertura',area)
    await page.selectOption('#fecha-cobertura',fecha)
    const indicador=page.locator(`[data-zone=indicadores] a[href$="seccion=${seccion}"]`)
    await indicador.press('Enter')
    await page.waitForSelector('#'+seccion+':focus')
    await page.goBack()
    await indicador.waitFor()
    assert.equal(await page.inputValue('#area-cobertura'),area)
    assert.equal(await page.inputValue('#fecha-cobertura'),fecha)
    assert(await indicador.evaluate(el=>el===document.activeElement))
  }
}

export async function probarExcel(page,state) {
  assert.equal(await page.locator('footer [role="status"][data-state="success"]').count(),1)
  const desglose=page.locator('button[aria-controls="detalle-2026-Q24"]')
  await desglose.click()
  assert.match(await page.locator('#detalle-2026-Q24').innerText(),/218,450\.00/)
  assert.match(await page.locator('#detalle-2026-Q24').innerText(),/5,330\.00/)
  await desglose.click()
  await page.selectOption('#area-cobertura','Sector C')
  const day = page.locator('#fecha-cobertura')
  if(await day.inputValue()!=='2027-01-20') {
    assert.match(await page.locator('#resumen-cobertura').innerText(),/festivo/i)
    await day.selectOption('2027-01-20')
  }
  assert.deepEqual(await page.locator('#resumen-cobertura dd').allInnerTexts().then(xs=>xs.slice(0,5)),['2','1','1','1','0'])
  await probarRetornos(page,state)
  const mapa=page.locator('#mapa-excel')
  assert.equal(await mapa.count(),1)
  for(const [nombre,id] of [
    ['tbl_Solicitudes_Vac','solicitudes'],['Inicio_RH','asistencia'],
    ['Recibo_Estado_Cuenta','recibo'],['Pagos_RH','comprobantes']
  ]){
    await mapa.click()
    await page.waitForSelector('#libro:focus',{timeout:3500})
    await page.getByRole('link',{name:nombre,exact:true}).click()
    await page.waitForSelector('#'+id+':focus',{timeout:3500})
  }
  await page.locator('nav[aria-label=Portal] a[href="?vista=personal"]').click()
  await page.waitForSelector('#jornada-personal')
  await page.waitForSelector('.personal-rh [data-state=loading]',{state:'detached'})
  await page.selectOption('#jornada-personal','Presente')
  assert.equal(await page.locator('.personal-rh tbody tr').count(),0)
  await page.selectOption('#jornada-personal','Descanso')
  assert.equal(await page.locator('.directorio-tabla tbody tr:not(.detalle-saldo)').count(),10)
  assert.equal(await page.locator('.detalle-saldo:visible').count(),0)
  await page.locator('nav[aria-label=Portal] a[href="?vista=general"]').click()
  await page.selectOption('#mes-nomina','2026-11')
  assert.equal(await page.locator('.quincenas').count(),0)
  await page.selectOption('#mes-nomina','2026-12')
  assert.equal(await page.locator('.quincenas > div').count(),2)
  await page.locator('a[href="?vista=jornada"]').press('Enter')
  await page.waitForSelector('#dia-turno')
  await probarFocoFecha(page,page.locator('#dia-turno'))
  await page.fill('#dia-turno','2026-12-21')
  await page.selectOption('#persona-excel','E02')
  await page.selectOption('#incidencia','Falta')
  await page.getByText('Revisar RH',{exact:true}).first().waitFor()
  assert.equal(state.send,0)
  await page.locator('a[href="?vista=expediente"]').click()
  await page.waitForSelector('#fecha-sueldo')
  assert.equal(await page.inputValue('#persona-excel'),'E02')
  await page.fill('#fecha-sueldo','2020-01-01')
  await page.getByText('Sin relación',{exact:true}).first().waitFor()
  assert.equal(await page.locator('dl.valores > div > :not(dt,dd)').count(),0)
  assert.match(await page.locator('dl.valores dd').filter({hasText:'Sin relación'}).innerText(), /Sin relación/)
  await page.locator('a[href="?vista=expediente&detalle=pagos"]').click()
  for (const detalle of ['pagos','vacaciones','salarios','creditos','patronal']) {
    await page.locator('#tabla-'+detalle).click()
    await page.locator('[data-cierre="'+detalle+'"] [data-state="empty"]').waitFor()
  }
  await page.locator('[data-ensayo="patronal"] summary').click()
  await probarFocoFecha(page,page.locator('[data-ensayo="patronal"] input[type="date"]').first())
  const estado=page.locator('[data-ensayo="patronal"] [role=status]')
  assert.match(await estado.innerText(),/Diferencia/)
  await page.locator('[data-ensayo="patronal"]').getByLabel('Enterado').fill('225.00')
  assert.match(await estado.innerText(),/Cuadra/)
  await page.locator('#tabla-pagos').click()
  await page.locator('#tabla-patronal').click()
  await page.locator('[data-ensayo="patronal"] summary').click()
  assert.match(await estado.innerText(),/Diferencia/)
  state.otraPersona=true
  await page.selectOption('#persona-excel','E01')
  await page.waitForSelector('[data-consulta="error"]')
  assert.equal(await page.locator('[data-cierre]').count(),0)
  state.otraPersona=false
  await page.getByText('Volver a consultar',{exact:true}).click()
  await page.waitForSelector('[data-cierre]')
  await page.locator('a[href="?vista=control"]').click()
  await page.getByText('Fecha de revisión',{exact:true}).first().waitFor()
  assert.equal(await page.getByRole('alert').filter({hasText:'El lote no corresponde al Excel certificado'}).count(),1,'A previous workbook must be flagged even when all controls agree')
  assert.equal(await page.getByText('Sin diferencias',{exact:true}).count(),0)
  assert.equal(await page.getByText('Revisar controles',{exact:true}).count(),1)
  const actual = page.viewportSize()
  for (const width of [390,768,1024,1280,1440]) {
    await page.setViewportSize({width, height:900})
    const warning = page.getByRole('alert').filter({hasText:'El lote no corresponde'})
    assert.ok(await warning.isVisible())
    assert.ok(await warning.evaluate(el=>el.scrollWidth<=el.clientWidth && el.getBoundingClientRect().right<=innerWidth))
    if (process.env.QL_SCREEN_DIR && (width===1440 || width===390)) {
      await warning.locator('..').screenshot({path:`${process.env.QL_SCREEN_DIR}/aviso-${width}.png`})
    }
  }
  await page.setViewportSize(actual)
  state.revision='018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e'
  await page.locator('#libro .enlace-hoja').first().click()
  await page.locator('#certificados[aria-pressed=true]').waitFor()
  await page.goBack()
  await page.getByText('Fecha de revisión',{exact:true}).first().waitFor({timeout:6500})
  await page.getByText('Sin diferencias',{exact:true}).waitFor({timeout:6500})
  assert.equal(await page.getByRole('alert').filter({hasText:'El lote no corresponde'}).count(),0)
  assert.equal(await page.locator('#libro .enlace-hoja').count(),18)
  assert.equal(await page.getByText(/^Auditoria_Control!C[0-9]+$/).count(),33)
  await page.locator('#libro .enlace-hoja').first().click()
  await page.locator('#certificados[aria-pressed=true]').waitFor()
  assert.equal(state.send,0)
}
