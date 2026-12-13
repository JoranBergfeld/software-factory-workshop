// Bundle only the browser files and ticket evidence from a successful rehearsal.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { probe } from '../../app/smoke.mjs';
import { file, read, verify } from '../deploy/release.mjs';

process.env.REVIEW_REPO ||= file('repo');
const release = read('verified.json');
verify(file('preview'), release);
verify(file('production'), release);
assert(read('fault.json').blank && read('recovery.json').pass);

const out = file('shop-workshop');
fs.mkdirSync(out);
for (const [name, source] of Object.entries({
  starter: path.resolve('app'), preview: file('preview'), faulty: file('preview'), recovered: file('production')
})) {
  const dir = path.join(out, name);
  fs.cpSync(source, dir, {
    recursive: true,
    filter: item => item === source || item === path.join(source, 'js') ||
      (/\.(html|css|js)$/.test(item) && !item.endsWith('.test.js'))
  });
  if (name === 'faulty') {
    fs.copyFileSync('workshop/operate/revisions/checkout-3.js', path.join(dir, 'js/checkout.js'));
  }
  const result = await probe(pathToFileURL(path.join(dir, 'index.html')).href);
  assert(name === 'faulty' ? result.blank && !result.pass : result.pass, name);
}
fs.mkdirSync(path.join(out, 'tickets'));
const tickets = fs.readdirSync(file('tickets')).filter(name => name.endsWith('.md'));
assert.equal(tickets.length, 3);
for (const name of tickets) {
  fs.copyFileSync(file('tickets/' + name), path.join(out, 'tickets', name.replace(/\.md$/, '.txt')));
}
for (const name of ['fault.png', 'recovery.png']) fs.copyFileSync(file(name), path.join(out, name));
fs.copyFileSync('workshop/README.md', path.join(out, 'START.txt'));
