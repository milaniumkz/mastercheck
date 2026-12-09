import assert from 'node:assert/strict';
import fs from 'node:fs';
const d = JSON.parse(fs.readFileSync(new URL('../contracts/openapi.json',import.meta.url), 'utf8'));
function checkRefs(o) {
  if (typeof o !== 'object' || o === null) return;
  if (o.$ref?.startsWith('#/')) {
    const x = o.$ref.slice(2).split('/').reduce((n,k)=>n?.[k],d);
    assert.ok(x, 'Broken ref '+o.$ref);
  }
  Object.values(o).forEach(checkRefs);
}
checkRefs(d);
const ids = new Set();
for (const [p,methods] of Object.entries(d.paths)) {
  for(const [verb,o] of Object.entries(methods)) {
    assert.ok(!ids.has(o.operationId),'Duplicate operation '+o.operationId);
    ids.add(o.operationId);
    for (const [,name] of p.matchAll(/\{([^}]+)\}/g)) {
      assert.ok(o.parameters?.some(x=>x.name===name && x.in==='path' && x.required),p);
    }
    assert.ok(o.responses,p+verb);
  }
}
const ops = d.paths;
for (const path of [
  '/jobs/{id}/acceptances','/payout-requests','/admin/refunds',
  '/jobs/{id}/payment-intents','/jobs/{id}/inspections'
]) assert.ok(ops[path].post.parameters.some(x=>x.$ref?.endsWith('IdempotencyKey')));
assert.equal(d.components.schemas.Acceptance.properties.confirmed.const,true);
assert.equal(d.components.schemas.Money.properties.amountTiyn.type,'integer');
assert.ok(!JSON.stringify(d.servers).includes('https://'));
console.log(`Контракт: ${ids.size} операций, ссылки и финансовые инварианты проверены`);
