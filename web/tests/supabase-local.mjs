// Supabase sintético en un puerto real. Lo llama el servidor del portal, igual que en producción.
// Si un navegador intenta hablarle, queda anotado como fuga y la suite falla.
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { createServer } from 'node:http'
import { createRequire } from 'node:module'
import { setTimeout as wait } from 'node:timers/promises'

const { WebSocketServer } = createRequire(import.meta.url)('next/dist/compiled/ws')
const portal='http://127.0.0.1:3279', api='http://127.0.0.1:58671'
const casos=new Map(), accesos=new Map(), renovaciones=new Map(), correos=new WeakMap()
export const fugas=[]
export const correo=page=>correos.get(page.context())

const areas = ['Grupo 03','Grupo 05','Grupo 04','Grupo 06','Grupo 07']
const staff = Array.from({length:10},(_,i)=>({emp_id:'E'+String(i+1).padStart(2,'0'),area:areas[i>>1],alias:'Perfil '+(i+1),rol:i===9?'rh':i%2?'supervisor':'empleado'}))

// Cada contexto del navegador es un caso aislado. El correo y el código de Google lo identifican.
export async function fixture(context) {
  const id=crypto.randomUUID().slice(0,8)
  const state={error:false,send:0,active:'rh',tokens:[],temas:new Map(),bitacora:[],calendar:{
    desde:'2026-12-21',hasta:'2027-01-28',festivos:['2026-12-25','2027-01-01','2027-01-22']
  }}
  const caso={id,state,paths:[],changes:[]}
  casos.set(id,caso)
  correos.set(context,`demo+${id}@example.invalid`)
  // Cada caso llega desde su propia IP: el tope de accesos no se comparte entre ellos.
  await context.setExtraHTTPHeaders({'x-real-ip':`10.0.${process.pid%200}.${casos.size&255}`})
  await context.route('**/*',route=>{
    const url=route.request().url()
    if(new URL(url).origin===portal)return route.continue()
    fugas.push(url)
    return route.abort()
  })
  await context.route(api+'/auth/v1/authorize?*',route=>{
    const q=new URL(route.request().url()).searchParams
    assert.equal(q.get('provider'),'google')
    assert.equal(q.get('redirect_to'),portal+'/')
    assert.equal(q.get('code_challenge_method'),'s256')
    state.challenge=q.get('code_challenge')
    return route.fulfill({status:302,headers:{location:`${portal}/?code=prueba-${id}`}})
  })
  return caso
}

// Test the document and usable sign-in separately from background assets and streams.
export async function abrirAcceso(page,origin) {
  const response=await page.goto(origin,{waitUntil:'commit'})
  assert(response?.ok(),'sign-in document did not load')
  await page.locator('#google').waitFor({state:'visible'})
  return response
}

// Al conectarse los avisos, el tablero vuelve a leer una vez por su cuenta. Espera esa lectura, no un
// tiempo fijo: en una máquina lenta la conexión tarda más y la lectura caía a mitad de la prueba.
export async function asentar(state) {
  const canales=state.active==='rh'?2:1, limite=performance.now()+13000
  while(state.temas.size<canales||!state.bitacora.slice(state.unido).some(x=>x.endsWith(' mi_perfil'))) {
    assert(performance.now()<limite,`avisos: canales ${state.temas.size}/${canales}, lecturas posteriores ${state.bitacora.slice(state.unido).length}`)
    await wait(50)
  }
  for(let n=-1;n!==state.bitacora.length;) {
    n=state.bitacora.length
    await wait(900)
  }
}

export function emitir(state,tema) {
  state.temas.get('realtime:'+tema).send(JSON.stringify({topic:'realtime:'+tema,event:'broadcast',ref:null,
    payload:{event:'cambio',type:'broadcast',payload:{}}}))
}

function ingresar(url,cuerpo,out) {
  const tipo=url.searchParams.get('grant_type')
  const caso=casos.get(tipo==='password' ? cuerpo.email?.match(/\+(\w+)@/)?.[1] :
    tipo==='pkce' ? cuerpo.auth_code?.replace('prueba-','') : renovaciones.get(cuerpo.refresh_token))
  const state=caso?.state
  if(tipo==='refresh_token'&&state) {
    state.refreshes=(state.refreshes??0)+1
    if(state.refreshStatus)return out({error_code:'qa'},state.refreshStatus)
    // Supabase acepta repetir la misma renovación durante 10 s (sessions, refresh token reuse).
    setTimeout(()=>renovaciones.delete(cuerpo.refresh_token),10000).unref()
  }
  if(tipo==='pkce'&&state)state.exchange=createHash('sha256').update(cuerpo.code_verifier).digest('base64url')===state.challenge
  if(!state||state.loginError||(tipo==='pkce'&&!state.exchange))return out({error_code:'invalid_credentials',msg:'denegado'},400)
  const access_token=crypto.randomUUID(), refresh_token=crypto.randomUUID()
  accesos.set(access_token,caso.id)
  renovaciones.set(refresh_token,caso.id)
  state.tokens.push(access_token,refresh_token)
  return out({access_token,refresh_token,expires_in:state.expiresIn??3600,token_type:'bearer',user:{id:crypto.randomUUID()}})
}

async function responder(req,res) {
  const url=new URL(req.url,api)
  const out=(json,status=200)=>{
    if(!res.destroyed)res.writeHead(status,{'content-type':'application/json'}).end(JSON.stringify(json))
  }
  if(req.headers.origin||req.headers['sec-fetch-site'])fugas.push(url.pathname)
  let texto=''
  for await(const parte of req)texto+=parte
  const cuerpo=texto?JSON.parse(texto):undefined
  if(url.pathname==='/auth/v1/token')return ingresar(url,cuerpo,out)
  const token=req.headers.authorization?.slice(7)
  const caso=casos.get(accesos.get(token))
  if(!caso)return out({code:'PGRST301',message:'JWT'},401)
  const {state,paths,changes}=caso
  state.bitacora.push(`${Date.now()%1e6} ${url.pathname.split('/').at(-1)}`)
  if(url.pathname==='/auth/v1/logout') {
    state.logouts=(state.logouts??0)+1
    if(state.dropLogout)return req.socket.destroy()
    accesos.delete(token)
    return out(null)
  }
  const role=state.active
  const person=role==='nomina'?{rol:role,emp_id:null,alias:'Nómina',area:null}:staff.find(x=>x.rol===role && (!state.reassigned || x.emp_id==='E03'))
  const name = url.pathname.split('/').at(-1)
  paths.push(name)
  if(name==='parametros_ley'){
    assert.equal(url.searchParams.get('select'),'fecha')
    assert.equal(url.searchParams.get('clave'),'eq.Corte')
    return out([{fecha:'2026-12-18'}])
  }
  if(name==='mi_perfil'){
    if(state.status)return out({message:'QA_PRIVATE_DETAIL'},state.status)
    if(state.hang){
      res.on('close',()=>{state.cancelled=!res.writableEnded})
      await state.hang
    }
    if(state.error)return out([])
    return out([person])
  }
  if(name==='calendario_vacaciones'){
    if(state.slowCalendar)await wait(1400)
    assert.deepEqual(cuerpo,{})
    if(state.noCalendar)return out({message:'Calendario no disponible'},503)
    return out(state.calendar)
  }
  if(name==='resolver_solicitud_vacaciones'){
    const body=cuerpo
    assert(['supervisor','rh'].includes(role))
    assert.equal(body.p_sol_id,'SE01')
    assert.deepEqual(Object.keys(body).sort(),['p_aprobar','p_motivo','p_sol_id'])
    if(state.rejection)return out(state.rejection,400)
    state.resolutionCount=(state.resolutionCount??0)+1
    assert.equal(typeof body.p_aprobar,'boolean')
    assert(body.p_motivo.trim())
    state.resolved=body.p_sol_id
    state.decision=body.p_aprobar?'Aprobada':'Rechazada'
    state.motivo=body.p_motivo
    return out(body.p_sol_id)
  }
  if(name==='solicitar_vacaciones'){
    state.send++
    const post=cuerpo
    assert.deepEqual(Object.keys(post).sort(),['p_fin','p_inicio'])
    if(state.rejection)return out(state.rejection,400)
    // Independent expectation: Monday and Tuesday, neither a holiday in this fixture.
    assert.deepEqual(post, {p_inicio:'2027-01-25',p_fin:'2027-01-26'})
    changes.push({...person,sol_id:'unico',dias:2,estado:'Pendiente',inicio:post.p_inicio,fin:post.p_fin,validacion:'Viable',actualizado:'2027-01-25'})
    if(state.dropCommitted) return req.socket.destroy()
    return out('unico')
  }
  const people=staff.filter(p=>role==='rh'||(role==='supervisor'?p.area===person.area:p.emp_id===person.emp_id))
  // reciboAjeno: una política defectuosa enviaría el recibo de otra persona.
  const receipts=staff.filter(p=>['rh','nomina'].includes(role)||person.emp_id===p.emp_id||(state.reciboAjeno&&p.emp_id==='E02'))
    .flatMap(({emp_id,area})=>['2026-Q23','2026-Q24'].map(periodo_id=>({
      emp_id,area,periodo_id:state.febrero?(periodo_id==='2026-Q23'?'2028-Q03':'2028-Q04'):periodo_id,
      neto:periodo_id==='2026-Q23'?'11876.00':'21845.00',sueldo:'12256.00',isr:'180.00',imss:'200.00',sbc:'1396.00',
      aguinaldo:periodo_id==='2026-Q23'?'0.00':'9769.00',prima:periodo_id==='2026-Q23'?'0.00':'200.00',vales:'533.00',gravado:'1000.00',mensual:'2000.00',isr_bruto:'200.00',subsidio:'20.00',cotizados:12,
    })))
  const data={
    saldos:people.map(p=>({...p,derecho:12,aprobados:3,saldo:9,anios:3})),
    solicitudes: [...people.map((p,i)=>({...p,estado:state.propiaPendiente&&p.emp_id===person.emp_id?'Pendiente':['Pendiente','Aprobada','Rechazada'][i%3],
      inicio:'2027-01-20',fin:'2027-01-21',dias:2,sol_id:'S'+p.emp_id,actualizado:'2026-12-15',validacion:'Viable'})),...changes],
    resumen_rh:[{empleados:10,pendientes:4,actualizado:'2026-12-15',deposito:"337210.00",neto_q23:'118760.00',neto_q24:'218450.00'}],
    mis_canales:state.noChannels ? [] : role==='nomina' ? ['nomina'] : ['emp:'+person.emp_id,
      ...(role==='rh'?['rh']:[])],
    recibos:state.partial?receipts.slice(1):receipts,
    creditos_nomina:[{emp_id:'E01',desde:'2026-12-01',hasta:'2026-12-15',tipo:'Cuota',retenido:'21.36'}],
  }
  if(state.resolved)for(const row of data.solicitudes)if(row.sol_id===state.resolved){
    row.estado=state.decision
    row.motivo=state.motivo
    data.resumen_rh[0].pendientes--
  }
  if (['saldos','solicitudes','recibos','creditos_nomina'].includes(name)) {
    const columnas=url.searchParams.get('select')?.split(',')
    assert(columnas?.includes('emp_id') && !columnas.includes('*') && !columnas.includes('ingreso'))
    const scope=url.searchParams.get('emp_id')
    assert.equal(scope, role==='rh' ? null : 'eq.'+person.emp_id)
    if(scope && !(state.reciboAjeno && name==='recibos')) data[name]=data[name].filter(row=>row.emp_id===person.emp_id)
    data[name]=data[name].map(fila=>Object.fromEntries(columnas.map(k=>[k,fila[k]])))
  }
  if(name==='creditos_nomina')assert.equal(url.searchParams.get('select'),'emp_id,desde,hasta,tipo,retenido')
  if(name==='resumen_rh')assert.equal(url.searchParams.get('select'),'empleados,deposito,neto_q23,neto_q24,pendientes,actualizado')
  if(name===state.incomplete)return out([])
  if(!Object.hasOwn(data,name))return out({},404)
  return out(data[name])
}

function escuchar(ws) {
  ws.on('message',dato=>{
    const {topic,event,ref,join_ref,payload}=JSON.parse(dato)
    const reply=status=>ws.send(JSON.stringify({topic,event:'phx_reply',ref,join_ref,payload:{status,response:{}}}))
    if(event==='heartbeat')return reply('ok')
    const state=casos.get(accesos.get(payload.access_token))?.state
    if(event!=='phx_join'||!state||!payload.config.private)return reply('error')
    state.temas.set(topic,ws)
    state.unido=state.bitacora.length
    if(state.hold&&topic==='realtime:rh')state.release=()=>reply('ok')
    else reply('ok')
  })
}

export async function abrirSupabase() {
  const server=createServer((req,res)=>responder(req,res).catch(error=>{
    fugas.push('fixture: '+error.message)
    req.socket.destroy()
  }))
  const wss=new WebSocketServer({server})
  wss.on('connection',escuchar)
  await new Promise(resolve=>server.listen(58671,'127.0.0.1',resolve))
  return ()=>new Promise(resolve=>{
    for(const ws of wss.clients)ws.terminate()
    server.close(resolve)
    server.closeAllConnections()
  })
}
