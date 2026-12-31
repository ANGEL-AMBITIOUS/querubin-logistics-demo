import {test} from 'node:test'
import assert from 'node:assert/strict'
import {resolveAppearance} from '../lib/appearance.ts'
import {fechaCDMX} from '../components/formato.ts'
import {validarPadron} from '../components/panel.ts'

const fecha = '2026-12-24'
const equipo = [{emp_id:'A',area:'Patio'},{emp_id:'B',area:'Patio'}]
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
