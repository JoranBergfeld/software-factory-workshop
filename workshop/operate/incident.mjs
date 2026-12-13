import fs from 'node:fs';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { file, read, save, verify, publish, smoke } from '../deploy/release.mjs';

process.env.REVIEW_REPO ||= file("repo");
const hosted = process.env.FACTORY_TRACKER === 'github';
const release = read('verified.json');
const {head} = release;
assert.match(head, /^[a-f0-9]{40}$/);
const event = 'checkout-3-' + head;
const tracker = (...args) => execFileSync('bash', ['workshop/tracker/tracker.sh', ...args], {
  env: {...process.env, TRACKER_DIR: file('tickets'), WORKSHOP_CONFIG: file('config.yml')},
  encoding: 'utf8'
}).trim();
const gh = (...args) => execFileSync('gh', ['issue', ...args], {encoding: 'utf8'}).trim();

function issue(title, body, labels) {
  title += ' [' + event + ']';
  if (hosted) {
    const issues = JSON.parse(gh('list', '--state', 'all', '--limit', '1000', '--json', 'number,title'));
    const existing = issues.find(item => item.title === title);
    if (existing) return String(existing.number);
    return gh('create', '--title', title, '--body', body, '--label', labels.join(',')).split('/').pop();
  }
  const found = tracker('list').split('\n').find(line => line.endsWith(title));
  if (found) return found.split(' ')[0];
  fs.writeFileSync(file('ticket.md'), '---\ntitle: ' + title + '\n---\n\n' + body + '\n');
  const id = tracker('import', file('ticket.md'));
  tracker('set-labels', id, ...labels);
  return id;
}

async function operate() {
  const title = 'Two products blank checkout';
  const record = event + '.json';
  if (fs.existsSync(file(record))) return console.log(read(record));
  verify(file('production'), release);
  fs.copyFileSync(new URL('./revisions/checkout-3.js', import.meta.url), file('production/js/checkout.js'));
  const failure = await smoke(file('production'), 'fault');
  assert(!failure.pass, 'Fault did not reproduce');
  let label = 'ready-for-investigation';
  const id = issue(title, 'Release ' + head + '\n\n' + JSON.stringify(failure), ['incident', label]);
  function transition(next) {
    if (hosted) gh('edit', id, '--remove-label', label, '--add-label', next);
    else tracker('set-labels', id, 'incident', next);
    label = next;
  }
  function comment(body) {
    if (hosted) gh('comment', id, '--body', body);
    else execFileSync('bash', ['workshop/tracker/tracker.sh', 'comment', id, 'operate'], {
      env: {...process.env, TRACKER_DIR: file('tickets'), WORKSHOP_CONFIG: file('config.yml')}, input: body + '\n'
    });
  }
  try {
    assert(failure.blank && !failure.summary && failure.errors.some(error =>
      error.includes('Pricing a basket with more than one product is not implemented.')), 'Inconclusive diagnosis');
    verify(file(head), release);
    transition('rollback-proposed');
    const policy = fs.readFileSync(process.env.DEMO_ROLLBACK_POLICY ||
      new URL('../demo/policy/rollback-policy.yml', import.meta.url), 'utf8');
    assert(/^auto-rollback: blank-checkout on shop$/m.test(policy), 'Rollback requires approval');
    transition('rollback-approved');
    publish(file(head), release);
    transition('rolled-back');
    const recovery = await smoke(file('production'), 'recovery');
    assert(recovery.pass, 'Recovery probe failed');
    transition('recovered');
    const followUp = issue('Prevent blank checkout for two products',
      'Incident #' + id + ' on ' + head + '. Add the goggles and hiking boots. Assert checkout shows $130 before publishing.',
      ['needs-triage']);
    comment('Restored and verified ' + head + '. Prevention #' + followUp);
    transition('follow-up-filed');
    save(record, {incident: id, prevention: followUp, head});
    console.log(read(record));
  } catch (error) {
    comment('What happened: ' + error.message + '\nWhat was tried: ' + label +
      ' for ' + head + '\nDecision needed: inspect the screenshots and verify checkout before resuming.');
    transition('escalate to human');
    throw error;
  }
}

fs.mkdirSync(file('.operate-lock'));
try { await operate(); }
finally { fs.rmdirSync(file('.operate-lock')); }
