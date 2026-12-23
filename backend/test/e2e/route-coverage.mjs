// Lists every controller route and the e2e suites (other than the RBAC sweep) that called it,
// matching method and path from the request log written by client.mjs during `npm run test:e2e`.
// Exit 1 if a route has no functional test. Run: npm run test:e2e && npm run test:routes
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { requestLog } from './client.mjs';

const src = fileURLToPath(new URL('../../src/', import.meta.url));
if (!existsSync(requestLog)) {
  console.error('No request log; run `npm run test:e2e` first.');
  process.exit(1);
}
const calls = readFileSync(requestLog, 'utf8').split('\n').filter(Boolean).map((line) => line.split('\t'))
  .filter(([suite]) => suite !== 'rbac.e2e.mjs');

const routes = [];
for (const file of readdirSync(src, { recursive: true }).filter((name) => name.endsWith('.controller.ts'))) {
  const code = readFileSync(join(src, file), 'utf8');
  const prefix = code.match(/@Controller\('([^']*)'\)/)?.[1] ?? '';
  for (const [, method, path = ''] of code.matchAll(/@(Get|Post|Put|Patch|Delete)\((?:'([^']*)')?\)/g)) {
    routes.push({ method: method.toUpperCase(), path: `/${[prefix, path].filter(Boolean).join('/')}` });
  }
}

let missing = 0;
for (const route of routes) {
  // '/doctor/appointment/:id' → ^/doctor/appointment/[^/]+$
  const pattern = new RegExp(`^${route.path.split('/').map((part) => (part.startsWith(':') ? '[^/]+' : part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))).join('/')}/?$`);
  const hits = [...new Set(calls.filter(([, method, path]) => method === route.method && pattern.test(path)).map(([suite]) => suite))];
  if (!hits.length) missing += 1;
  console.log(`${hits.length ? '✔' : '✖'} ${route.method.padEnd(6)} ${route.path.padEnd(42)} ${hits.join(', ')}`);
}
console.log(`\n${routes.length - missing}/${routes.length} routes have a functional e2e test`);
process.exit(missing ? 1 : 0);
