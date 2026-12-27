import {test} from 'node:test'
import assert from 'node:assert/strict'
import {resolveAppearance} from '../lib/appearance.ts'
import {fechaCDMX,pulso,validarPadron} from '../lib/pulso.ts'

const fecha = '2026-12-24'
const equipo = [{emp_id:'A',area:'Patio'},{emp_id:'B',area:'Patio'}]
const fila = {area:'Patio',fecha,plantilla:2,presentes:1,ausentes:1,minimo:1,margen:0}
const caso = {sol_id:'V1',emp_id:'B',area:'Patio',inicio:fecha,fin:fecha,estado:'Pendiente',validacion:'Viable'}
const base = {perfil:{...equipo[0],rol:'rh'},saldos:equipo,cobertura:[fila],solicitudes:[caso],certificados:[],recibos:[]}
test('manual mode takes precedence, system and invalid choices follow the device',()=>{
 for (const dark of [false,true]) {
  assert.equal(resolveAppearance('light',dark),'light');assert.equal(resolveAppearance('dark',dark),'dark')
  for(const x of ['system','bad',null])assert.equal(resolveAppearance(x,dark),dark?'dark':'light')
 }
})
test('CDMX before and after midnight independent of browser locale',()=>{
 assert.equal(fechaCDMX(new Date('2026-12-25T05:59:59Z')),fecha)
 assert.equal(fechaCDMX(new Date('2026-12-25T06:00:00Z')),'2026-12-25')
})
test('up to ten distinct employee keys, no artificial minimum',()=>{
 const ten=Array.from({length:10},(_,i)=>({emp_id:`P${i}`}));assert.doesNotThrow(()=>validarPadron(ten));assert.doesNotThrow(()=>validarPadron(equipo));assert.throws(()=>validarPadron([...ten,{emp_id:'X'}]));assert.throws(()=>validarPadron([...equipo,equipo[1]]))
})
test('a missing or incomplete day is unknown, not yesterday, not zero',()=>{
 assert.equal(pulso(base,'2026-12-25').presentes,null)
 assert.equal(pulso({...base,saldos:[...equipo,{emp_id:'C',area:'Muelle'}]},fecha).presentes,null)
 assert.equal(pulso({...base,cobertura:[fila,fila]},fecha).presentes,null)
})
test('pending leave never reduces confirmed availability or counts twice',()=>{
 const p=pulso({...base,solicitudes:[caso,{...caso,sol_id:'V2'}]},fecha)
 assert.equal(p.presentes,1);assert.equal(p.sinMargen,1);assert.equal(p.enRiesgo,1);assert.equal(p.pendientes,2)
})
test('never imply employee or self-approval permissions',()=>{
 const p=pulso({...base,perfil:{...equipo[1],rol:'empleado'},saldos:[equipo[1]],cobertura:[]},fecha)
 assert.equal(p.revisables,0);assert.equal(p.presentes,null);assert.equal(p.pendientes,1)
 assert.equal(pulso({...base,perfil:{...equipo[1],rol:'supervisor'}},fecha).revisables,0)
})
test('overlapping leave already approved does not remove the same person twice',()=>{
 const p=pulso({...base,solicitudes:[caso,{...caso,sol_id:'V3',estado:'Aprobada'}]},fecha)
 assert.equal(p.enRiesgo,0)
})
test('DC-3 date window uses real due dates rather than cached days',()=>{
 const p=pulso({...base,certificados:['2026-12-23','2026-12-24','2027-01-23','2027-01-24'].map(vence=>({vence,restan:99}))},fecha)
 assert.equal(p.vencidas,1);assert.equal(p.proximas,2)
})
test('a partial coverage row cannot yield a safe operating margin',()=>{
  const invalid={...fila,minimo:-1,margen:2}
  assert.equal(pulso({...base,cobertura:[invalid]},fecha).presentes,null)
  assert.equal(pulso({...base,cobertura:[{...fila,minimo:0,margen:1}]},fecha).presentes,null)
  assert.equal(pulso({...base,cobertura:[{...fila,ausentes:2}]},fecha).sinMargen,null)
})

test('a confirmed holiday is not a missing coverage row or a claim of attendance',()=>{
 const holiday='2026-12-25'
 const day={...base,cobertura:[],festivos:[{fecha:holiday}]}
 assert.equal(pulso(day,holiday).festivo,true)
 assert.equal(pulso(day,holiday).presentes,null)
 assert.equal(pulso(day,holiday).pendientes,1)
 assert.equal(pulso(day,fecha).festivo,false)
 assert.equal(pulso(day,fecha).presentes,null)
 assert.equal(pulso({...day,festivos:[]},holiday).festivo,false)
 assert.equal(pulso({...base,festivos:day.festivos},fecha).presentes,1)
})

test('weekends are calendar closures, not missing shifts',()=>{
 const p=pulso({...base,festivos:[],cobertura:[]},'2026-12-26')
 assert.equal(p.finSemana,true)
 assert.equal(p.festivo,false)
 assert.equal(p.presentes,null)
})
