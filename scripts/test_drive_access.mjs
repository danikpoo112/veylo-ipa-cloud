// Node 22.15+ with type stripping. Exercise the Edge handler without network or secrets.
import { registerHooks } from 'node:module';
import { test } from 'node:test';
import assert from 'node:assert/strict';

let handler, role;
const reads = [];
globalThis.Deno = {
  serve(fn) { handler = fn; },
  env: { get(name) { reads.push(name); return undefined; } },
};
globalThis.mockAdmin = {
  auth: { getUser: async () => ({ data: { user: { id: 'test' } } }) },
  from(table) {
    assert.equal(table, 'catalog_admins');
    return {
      select() { return this; },
      eq(column, value) {
        assert.deepEqual([column, value], ['user_id', 'test']);
        return this;
      },
      maybeSingle: async () => ({ data: role ? { role } : null }),
    };
  },
};
registerHooks({
  resolve(specifier, context, next) {
    if (specifier.startsWith('npm:@supabase/supabase-js@')) {
      return { shortCircuit: true, url: 'data:text/javascript,export const createClient=()=>globalThis.mockAdmin' };
    }
    return next(specifier, context);
  },
});
await import('../supabase/functions/veylo-catalog-admin/index.ts');

for (const [identity, expected] of [['guest',401], [null,403], ['reviewer',403], ['owner',503], ['editor',503]]) {
  test('Drive access: ' + (identity || 'regular user'), async () => {
    role = identity;
    reads.length = 0;
    const response = await handler(new Request('https://example.test/', {
      method: 'POST',
      headers: identity === 'guest' ? {} : {Authorization: 'Bearer test'},
      body: JSON.stringify({action: 'list-drive-ipas'}),
    }));
    assert.equal(response.status, expected);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.equal(reads.length, expected === 503 ? 2 : 0);
    const payload = await response.json();
    assert.equal(payload.ok, false);
    assert.ok(!('files' in payload));
    if (expected === 503) assert.equal(payload.code, 'drive_not_configured');
  });
}
