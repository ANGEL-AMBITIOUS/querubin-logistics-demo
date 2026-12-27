import test from 'node:test'
import assert from 'node:assert/strict'
import { almacenamiento, retorno } from '../lib/sesion.ts'

function pestaña() {
  const store = new Map()
  return { getItem:k=>store.get(k)??null, setItem:(k,v)=>store.set(k,v), removeItem:k=>store.delete(k) }
}

test('recargar conserva la sesión solo en la pestaña que ingresó; salir la retira', () => {
  const tab = pestaña()
  const a = almacenamiento('p1', tab), b = almacenamiento('p2', tab)
  a.setItem('p1','sesión')
  a.setItem('p1-user','persona')
  assert.equal(b.getItem('p2'),'sesión')
  assert.equal(almacenamiento('p3',pestaña()).getItem('p3'),null)
  assert.equal(b.getItem('p2-user'),null)
  b.removeItem('p2')
  assert.equal(almacenamiento('p4',tab).getItem('p4'),null)
})

test('PKCE sobrevive al viaje a Google sin mezclar flujos ni cambiar la sesión', () => {
  const tab = pestaña()
  const a=almacenamiento('p1',tab), b=almacenamiento('p2',tab)
  a.setItem('p1-flow-abc-code-verifier','desafío')
  assert.equal(b.getItem('p2-flow-abc-code-verifier'),'desafío')
  assert.equal(b.getItem('p2-flow-xyz-code-verifier'),null)
  assert.equal(b.getItem('p2'),null)
  b.removeItem('p2-flow-abc-code-verifier')
  assert.equal(a.getItem('p1-flow-abc-code-verifier'),null)
})

test('OAuth acepta un único código y descarta enlaces ambiguos o implícitos',()=>{
  assert.deepEqual(retorno('?code=abc&sb_flow_id=123',''),{code:'abc',flowId:'123'})
  assert.equal(retorno('?vista=personal',''),null)
  for (const [q,h] of [['?code=a&code=b',''],['?error=denegado',''],['','#access_token=test'],['?code=','']]) {
    assert.equal(retorno(q,h),false)
  }
})
