import { execFileSync } from 'node:child_process';

const [repo, base, head] = process.argv.slice(2);
const diff = (...options) => execFileSync('git', ['diff', '--no-renames', '-z', ...options, base, head],
  {cwd: repo, encoding: 'utf8'}).split('\0').filter(Boolean);

for (const path of diff('--name-only')) {
  if (process.env.DEMO_CATALOG_ONLY === '1' && path.startsWith('app/js/') &&
      !/^app\/js\/(catalog(\.test)?|main)\.js$/.test(path)) {
    throw Error('Outside the catalog: ' + path);
  }
  if (!/^(app\/(index\.html|styles\.css|js\/[\w.-]+\.js)|e2e\/[\w.-]+\.spec\.ts)$/.test(path)) {
    console.error('Outside the shop and tests:', path);
    process.exit(1);
  }
}
if (diff('--raw').some(line => /^:\d+ (120000|160000)/.test(line))) {
  throw Error('Links and submodules are outside the shop');
}
if (!diff('--name-only', '--diff-filter=AM').some(path =>
  /^(app\/js\/[\w.-]+\.test\.js|e2e\/[\w.-]+\.spec\.ts)$/.test(path))) {
  console.error('Build needs a shop test in app/js/*.test.js or e2e/*.spec.ts');
  process.exit(1);
}
