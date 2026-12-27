// Only compare the public keys needed by the probe, including multiplicity.
function sameKeys(expected, actual, fields) {
  if (actual.length !== expected.length) return false;
  const keys = rows => rows.map(row => JSON.stringify(fields.map(k => row[k]))).sort();
  const seen = keys(actual);
  return keys(expected).every((key, i) => key === seen[i]);
}

export function checkScope(id, reference, visible) {
  const actor = reference.staff.find(row => row.emp_id === id);
  if (!actor || !['empleado', 'supervisor', 'rh'].includes(actor.rol)) return false;
  const hr = actor.rol === 'rh';
  const staff = reference.staff.filter(row => hr || row.emp_id === id ||
    (actor.rol === 'supervisor' && row.area === actor.area));
  const receipts = reference.receipts.filter(row => hr || row.emp_id === id);
  const requests = reference.requests.filter(row => staff.some(p => p.emp_id === row.emp_id));
  return receipts.some(row => row.emp_id === id) &&
    sameKeys(staff, visible.staff, ['emp_id', 'rol', 'area']) &&
    sameKeys(receipts, visible.receipts, ['emp_id', 'periodo_id']) &&
    sameKeys(requests, visible.requests, ['emp_id', 'sol_id']);
}

export function verifiedRows(result) {
  if (result.error || result.status !== 200 || !Array.isArray(result.data)) {
    throw new Error('Invalid API response');
  }
  return result.data;
}
