import test from 'node:test'
import assert from 'node:assert/strict'
import { estadoRevision } from '../components/revision.ts'

const revision = '018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e'
const anterior = '34cfe896ae0211803ccc5fb02a7dc67bf5ffdafb2791270237241e8b083cff6d'
const controles = Array.from({length:33}, (_,i) => ({ referencia:`Auditoria_Control!C${8+i}`,
  resultado:0, clasificacion:i ? 'conciliado' : 'informativo', libro_sha256:revision }))
const sustituir = changes => [{ ...controles[0], ...changes }, ...controles.slice(1)]

test('same totals do not certify a different workbook, including a matching SHA prefix', () => {
  for (const libro_sha256 of [anterior, revision.slice(0,63)+'0'])
    assert.equal(estadoRevision(controles.map(c=>({...c,libro_sha256}))), 'desfasada')
})
test('missing, mixed, duplicate and non-finite controls block reconciliation', () => {
  for (const lote of [undefined, [], controles.slice(1), sustituir({libro_sha256:anterior}),
    sustituir({referencia:controles[1].referencia}), sustituir({resultado:null}), sustituir({resultado:NaN}),
    sustituir({libro_sha256:null}), sustituir({clasificacion:'otra'})])
    assert.equal(estadoRevision(lote),'incompleta')
})
test('current workbook still requires zero discrepancies and no review flags', () => {
  assert.equal(estadoRevision(controles),'vigente')
  assert.equal(estadoRevision(sustituir({resultado:0.01,clasificacion:'revisar'})),'revisar')
  assert.equal(estadoRevision(sustituir({clasificacion:'revisar'})),'revisar')
  assert.equal(estadoRevision(sustituir({resultado:1})),'revisar')
})
