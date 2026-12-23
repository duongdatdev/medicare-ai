// Lists every controller route and the e2e suites (other than the RBAC sweep) that call it.
// Exit 1 if a route has no functional test. Run: node test/e2e/route-coverage.mjs
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

const src = new URL('../../src/', import.meta.url).pathname;
const e2e = new URL('./', import.meta.url).pathname;
const controllers = readdirSync(src, { recursive: true }).filter((file) => file.endsWith('.controller.ts'));
const routes = [];
for (const file of controllers) {
  const code = readFileSync(join(src, file), 'utf8');
  const prefix = code.match(/@Controller\('([^']*)'\)/)?.[1] ?? '';
  for (const [, method, path = ''] of code.matchAll(/@(Get|Post|Put|Patch|Delete)\((?:'([^']*)')?\)/g)) {
    routes.push({ method: method.toUpperCase(), path: `/${[prefix, path].filter(Boolean).join('/')}` });
  }
}
const suites = readdirSync(e2e).filter((file) => file.endsWith('.e2e.mjs') && file !== 'rbac.e2e.mjs')
  .map((file) => ({ file, code: readFileSync(join(e2e, file), 'utf8') + readFileSync(join(e2e, 'fixtures.mjs'), 'utf8') }));

let missing = 0;
for (const route of routes) {
  // '/doctor/appointment/:id' → match the literal '/doctor/appointment/' followed by an interpolation, a digit or the end of the string.
  const literal = route.path.replace(/:\w+.*$/, '');
  const pattern = new RegExp(`['\`]${literal.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}${route.path.includes(':') ? '(\\$\\{|\\d)' : `(['\`?]|\\$\\{)`}`);
  const hits = suites.filter((suite) => pattern.test(suite.code)).map((suite) => suite.file);
  if (!hits.length) missing += 1;
  console.log(`${hits.length ? '✔' : '✖'} ${route.method.padEnd(6)} ${route.path.padEnd(42)} ${hits.join(', ')}`);
}
console.log(`\n${routes.length - missing}/${routes.length} routes have a functional e2e test`);
process.exit(missing ? 1 : 0);
