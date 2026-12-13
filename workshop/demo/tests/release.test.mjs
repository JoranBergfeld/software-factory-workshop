import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {execFileSync} from 'node:child_process';

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'shop-release-'));
process.env.FACTORY_STATE = tmp;
process.env.REVIEW_REPO = path.join(tmp, 'repo');
const {file, read, save, preview, promote, authorize, verify} = await import('../../deploy/release.mjs');
const git = (...args) => execFileSync('git', args, {cwd: file('repo'), encoding: 'utf8'}).trim();
const trigger = () => execFileSync(process.execPath, ['workshop/operate/incident.mjs'], {stdio: 'pipe'});
const tickets = () => fs.readdirSync(file('tickets')).map(name => fs.readFileSync(file('tickets/' + name), 'utf8'));

test('release gates and browser recovery', async t => {
  t.after(() => fs.rmSync(tmp, {recursive: true, force: true}));
  fs.mkdirSync(file('repo'));
  git('init', '-q', '-b', 'main');
  git('config', 'user.email', 'workshop@example.invalid');
  git('config', 'user.name', 'Workshop');
  git('config', 'core.autocrlf', 'false');
  fs.cpSync('app', file('repo/app'), {recursive: true});
  git('add', 'app');
  git('commit', '-qm', 'shop');
  const base = git('rev-parse', 'HEAD');
  git('apply', path.resolve('workshop/demo/tests/recorded/price.patch'));
  git('add', '.');
  git('commit', '-qm', 'price sort');
  const head = git('rev-parse', 'HEAD');
  const validate = () => execFileSync(process.execPath,
    ['workshop/build/implementation/checks/validate.mjs', file('repo'), base, 'HEAD'], {stdio: 'pipe'});
  validate();
  fs.writeFileSync(file('repo/policy.yml'), 'grant: yes');
  git('add', '.');
  git('commit', '-qm', 'policy edit');
  assert.throws(validate);
  git('revert', '--no-edit', 'HEAD');
  git('rm', 'app/js/catalog.test.js');
  git('commit', '-qm', 'delete test');
  assert.throws(() => execFileSync(process.execPath, ['workshop/build/implementation/checks/validate.mjs',
    file('repo'), 'HEAD^', 'HEAD'], {stdio: 'pipe'}));
  git('revert', '--no-edit', 'HEAD');
  assert.throws(() => authorize(head), /ENOENT/);
  await preview(head);
  const evidence = read('preview.json');
  assert.throws(() => authorize(base));
  save('preview.json', {...evidence, pass: false});
  assert.throws(() => authorize(head));
  save('preview.json', evidence);
  delete process.env.SWA_TOKEN;
  assert.throws(() => authorize(head, true));
  process.env.SWA_TOKEN = 'dummy';
  assert.throws(() => authorize(head, true));
  fs.appendFileSync(file('preview/index.html'), 'tampered');
  assert.throws(() => authorize(head));
  fs.copyFileSync(file('repo/app/index.html'), file('preview/index.html'));
  fs.appendFileSync(file('repo/app/styles.css'), '/* changed */');
  git('commit', '-qam', 'other shop');
  assert.throws(() => authorize(head), /Merged shop/);
  git('revert', '--no-edit', 'HEAD');
  assert(!fs.existsSync(file('production')));
  await promote(head);
  trigger();
  assert(read('fault.json').blank);
  assert(read('recovery.json').pass);
  verify(file('production'), evidence);
  assert.match(fs.readFileSync(file('production/index.html'), 'utf8'), /id="sort"/);
  trigger();
  assert.equal(tickets().length, 2);
  assert(tickets().some(ticket => ticket.includes('needs-triage') && ticket.includes('Incident #1')));
  assert(tickets().some(ticket => ticket.includes('follow-up-filed') && ticket.includes('Prevention #2')));

  for (const reason of ['policy', 'damaged snapshot']) {
    git('commit', '--allow-empty', '-qm', reason);
    const next = git('rev-parse', 'HEAD');
    await preview(next);
    await promote(next);
    if (reason === 'policy') {
      process.env.DEMO_ROLLBACK_POLICY = file('denied');
      fs.writeFileSync(file('denied'), '# no grants');
    } else {
      delete process.env.DEMO_ROLLBACK_POLICY;
      fs.appendFileSync(file(next + '/index.html'), 'damaged');
    }
    assert.throws(trigger);
    assert(tickets().at(-1).includes('escalate to human'));
    assert.equal(tickets().filter(ticket => ticket.includes('needs-triage')).length, 1);
  }
  fs.copyFileSync('workshop/operate/revisions/checkout-3.js', file('repo/app/js/checkout.js'));
  git('commit', '-qam', 'broken');
  const broken = git('rev-parse', 'HEAD');
  await assert.rejects(preview(broken), /Preview failed/);
  assert.throws(() => authorize(broken));
});
