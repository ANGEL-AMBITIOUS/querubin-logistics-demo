import { test } from 'node:test'
import assert from 'node:assert/strict'
import { evaluar } from '../components/reglas-cierre.ts'

const libro = {
  corte:'2026-12-18', ficha:{ ingreso:'2023-01-02',derecho:16 },
  festivos:[{fecha:'2026-12-17'}], pagos:[], vacaciones:[], creditos:[], salarios:[]
}
const fecha = libro.corte, periodo = {desde:'2026-12-15',hasta:fecha}
const pago = {fecha, bruto:'1000', isr:'80', imss:'19.99', otros:'0', vivienda:'0', neto:'900.01'}
const dias = {...periodo, dias:'3'}
const salario = {fecha, sd:'100', sbc:'110', documento:'Sí', recibido:fecha, resultado:'Operado', constancia:'Sí'}
const credito = {...periodo, instituto:'Infonavit', aviso:'Sí', tipo:'Cuota', factor:'100', esperado:'100', retenido:'100'}
const cargo = {...periodo, base:'10.05', tasa:'10', enterado:'1.01', soporte:'Sí'}

test('Depósito conserva centavos y distingue vivienda ausente',()=>{
  const resultado = cambio => evaluar('pagos',{...pago,...cambio},libro)
  assert.equal(resultado({}).estado,'Válido')
  assert.equal(resultado({vivienda:''}).estado,'Parcial')
  assert.match(resultado({neto:'900.02'}).detalle, /0\.01/)
  for (const bruto of ['','-12','1.222','1e3','1000000000000000']) assert.equal(resultado({bruto}).estado,'Revisar')
})
test('Disfrute excluye festivos, cruces y solapamientos',()=>{
  assert.equal(evaluar('vacaciones',dias,libro).estado,'Válido')
  for(const cambio of [{dias:'4'}, {dias:'1.5'}, {desde:'2025-12-31',hasta:'2026-01-02'}, {desde:'2026-02-30'}])
    assert.equal(evaluar('vacaciones',{...dias,...cambio},libro).estado,'Revisar')
  assert.equal(evaluar('vacaciones',dias,{...libro,vacaciones:[{inicio:fecha,fin:fecha}]}).estado,'Revisar')
})
test('El acuse solo acredita recepción. Una resolución exige constancia',()=>{
  const resultado = cambio => evaluar('salarios',{...salario,...cambio},libro).estado
  assert.equal(resultado({}),'Operado')
  assert.equal(resultado({resultado:'Rechazado'}),'Rechazado')
  assert.equal(resultado({resultado:'',constancia:'No'}),'Recibido')
  assert.equal(resultado({resultado:'',constancia:'No',recibido:''}),'Pendiente')
  assert.equal(resultado({constancia:'No'}),'Revisar')
  assert.equal(resultado({recibido:'2026-12-17'}),'Revisar')
})
test('Infonavit exige cruce con pagos completos. Fonacot concilia por aviso',()=>{
  const resultado=(cambio,pagos=[])=>evaluar('creditos',{...credito,...cambio},{...libro,pagos}).estado
  assert.equal(resultado({}),'Pendiente')
  assert.equal(resultado({},[{fecha,control:'Válido',vivienda:100}]),'Cuadra')
  assert.equal(resultado({},[{fecha,control:'Válido',vivienda:0}]),'Diferencia')
  assert.equal(resultado({},[{fecha,control:'Válido',vivienda:null}]),'Pendiente')
  assert.equal(resultado({instituto:'Fonacot'}),'Cuadra')
  assert.equal(resultado({tipo:'Suspensión'}),'Revisar')
  assert.equal(resultado({retenido:'99.99'}),'Diferencia')
})
test('Cuota patronal redondea medios centavos hacia arriba y controla vigencia y tasa',()=>{
  const resultado=cambio=>evaluar('patronal',{...cargo,...cambio},libro).estado
  assert.equal(resultado({}),'Cuadra')
  assert.equal(resultado({enterado:'1.00'}),'Diferencia')
  for (const cambio of [{tasa:'0'},{tasa:'100.01'},{hasta:'2026-12-19'},{soporte:'No'}]) assert.equal(resultado(cambio),'Revisar')
})
