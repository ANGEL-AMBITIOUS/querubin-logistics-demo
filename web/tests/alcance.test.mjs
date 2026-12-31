import test from 'node:test';
import assert from 'node:assert/strict';
import { checkScope, verifiedRows } from './alcance.mjs';

const staff = [
  { emp_id: 'A', rol: 'empleado', area: 'x' },
  { emp_id: 'B', rol: 'supervisor', area: 'x' },
  { emp_id: 'C', rol: 'supervisor', area: 'y' },
  { emp_id: 'R', rol: 'rh', area: 'z' },
];
const receipts = staff.map(({ emp_id }) => ({ emp_id, periodo_id: 1 }));
const requests = [{ emp_id: 'A', sol_id: 's1' }, { emp_id: 'C', sol_id: 's2' }];
const all = { staff, receipts, requests };
const own = { staff: [staff[0]], receipts: [receipts[0]], requests: [requests[0]] };
const team = { staff: [staff[0], staff[1]], receipts: [receipts[1]], requests: [requests[0]] };

test('employee scope requires their own receipt and rejects extra or duplicate rows', () => {
  assert.equal(checkScope('A', all, own), true);
  for (const extra of [receipts[1], receipts[0]]) {
    assert.equal(checkScope('A', all, { ...own, receipts: [receipts[0], extra] }), false);
  }
  assert.equal(checkScope('A', all, { ...own, receipts: [] }), false);
  assert.equal(checkScope('A', all, { ...own, receipts: [{ emp_id: 'A', periodo_id: 2 }] }), false);
});

test('a legacy supervisor sees only their own staff row, receipts and requests', () => {
  const ownSupervisor = {
    staff: [staff[1]],
    receipts: receipts.filter(row => row.emp_id === 'B'),
    requests: requests.filter(row => row.emp_id === 'B'),
  };
  assert.equal(checkScope('B', all, ownSupervisor), true);
  assert.equal(checkScope('B', all, team), false);
  assert.equal(checkScope('B', all, { ...ownSupervisor, receipts: [receipts[0]] }), false);
  assert.equal(checkScope('B', all, { ...ownSupervisor, requests }), false);
  assert.equal(checkScope('C', all, team), false);
});

test('HR is allowed the complete set regardless of order; unknown actors fail closed', () => {
  assert.equal(checkScope('R', all, { ...all, staff: [...staff].reverse() }), true);
  assert.equal(checkScope('R', all, own), false);
  assert.equal(checkScope('unknown', all, own), false);
});

test('a failed request or failed login is not evidence of an empty result', () => {
  assert.deepEqual(verifiedRows({ status: 200, error: null, data: [] }), []);
  for (const failure of [
    { status: 401, data: [], error: { code: 'PGRST301' } },
    { status: 200, data: null }, { status: 503, data: [] },
  ]) assert.throws(() => verifiedRows(failure));
});
