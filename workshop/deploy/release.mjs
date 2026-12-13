import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
import { probe } from '../../app/smoke.mjs';
import { copySite } from '../../app/copy-site.mjs';

export const state = path.resolve(process.env.FACTORY_STATE || '.factory');
export const file = name => path.join(state, name);
export const read = name => JSON.parse(fs.readFileSync(file(name), 'utf8'));
export function save(name, value) {
  fs.writeFileSync(file(name + '.tmp'), JSON.stringify(value, null, 2));
  fs.renameSync(file(name + '.tmp'), file(name));
}
const git = (...args) => execFileSync('git', args, {cwd: process.env.REVIEW_REPO || '.'});
const tree = ref => git('rev-parse', ref + ':app').toString().trim();

export function verify(dir, release) {
  assert.match(release.head, /^[a-f0-9]{40}$/);
  assert.equal(tree(release.head), release.tree);
  const files = git('ls-tree', '-r', '--name-only', release.head + ':app').toString().trim().split('\n');
  const actual = fs.readdirSync(dir, {recursive: true}).filter(name => {
    const stat = fs.lstatSync(path.join(dir, name));
    assert(!stat.isSymbolicLink());
    return stat.isFile();
  }).map(name => name.split(path.sep).join('/'));
  assert.deepEqual(actual.sort(), files.sort(), 'Artifact file list changed');
  for (const name of files) {
    assert(fs.readFileSync(path.join(dir, name)).equals(git('show', release.head + ':app/' + name)), name);
  }
  return files;
}

export async function smoke(dir, name, url = pathToFileURL(path.join(dir, 'index.html')).href) {
  const result = await probe(url, file(name + '.png'));
  save(name + '.json', result);
  console.log(name, result);
  return result;
}

export function publish(source, release) {
  verify(source, release);
  fs.rmSync(file('production'), {recursive: true, force: true});
  copySite(source, file('production'));
  verify(file('production'), release);
}

export async function preview(head, url) {
  assert.match(head, /^[a-f0-9]{40}$/);
  fs.mkdirSync(state, {recursive: true});
  const release = {head, tree: tree(head)};
  const dir = file('preview');
  fs.rmSync(dir, {recursive: true, force: true});
  save('preview.json', {...release, pass: false});
  for (const name of git('ls-tree', '-r', '--name-only', head + ':app').toString().trim().split('\n')) {
    const dest = path.join(dir, name);
    fs.mkdirSync(path.dirname(dest), {recursive: true});
    fs.writeFileSync(dest, git('show', head + ':app/' + name));
  }
  if (url) await checkRemote(dir, release, url);
  const result = await smoke(dir, 'preview-smoke', url);
  assert(result.pass, 'Preview failed');
  save('preview.json', {...release, url, pass: true});
}

async function checkRemote(dir, release, url) {
  assert.match(url, /^https:\/\/[a-z0-9-]+\.azurestaticapps\.net\/?$/i);
  for (const name of verify(dir, release)) {
    const response = await fetch(new URL(name, url), {redirect: 'error'});
    assert(response.ok && Buffer.from(await response.arrayBuffer()).equals(fs.readFileSync(path.join(dir, name))), name);
  }
}

export function authorize(head, cloud) {
  const evidence = read('preview.json');
  assert.equal(evidence.head, head);
  assert.equal(evidence.pass, true);
  assert.equal(evidence.tree, tree('main'), 'Merged shop differs from preview');
  git('merge-base', '--is-ancestor', head, 'main');
  if (cloud) {
    assert(process.env.SWA_TOKEN && evidence.url, 'Missing SWA credentials or PR preview');
    assert.match(evidence.url, /^https:\/\/[a-z0-9-]+\.azurestaticapps\.net\/?$/i);
  }
  const policy = fs.readFileSync(process.env.DEMO_DEPLOY_POLICY || new URL('../demo/policy/deploy-policy.yml', import.meta.url), 'utf8');
  assert(/^grants: publish$/m.test(policy), 'Publication requires a human grant');
  verify(file('preview'), evidence);
  return evidence;
}

export async function promote(head, url) {
  const release = authorize(head, !!url);
  publish(file('preview'), release);
  if (url) await checkRemote(file('production'), release, url);
  assert((await smoke(file('production'), 'production-smoke', url)).pass, 'Production verification failed');
  const snapshot = file(head);
  if (!fs.existsSync(snapshot)) copySite(file('production'), snapshot);
  verify(snapshot, release);
  save('verified.json', release);
}

function accepted(ticket) {
  const comments = fs.readFileSync(ticket, 'utf8').replaceAll('\r', '').split('\n## Comments\n').at(-1);
  const review = [...comments.matchAll(/^```provenance\nactivity: review\n([\s\S]*?)^```$/gm)].at(-1)?.[1];
  assert(review && /^decision: ready-for-deploy$/m.test(review), 'No accepted review');
  const head = /^revision: ([a-f0-9]{40})$/m.exec(review)?.[1];
  assert(head, 'Missing candidate');
  return head;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [, , action, input, retries = '0'] = process.argv;
  const mode = process.env.FACTORY_MODE || 'local';
  assert(['local', 'azure'].includes(mode));
  const head = ['ticket', 'accepted'].includes(action) ? accepted(input) : input;
  if (action === 'accepted') {
    console.log(head);
  } else if (['ticket', 'deploy'].includes(action)) {
    assert(/^\d+$/.test(retries));
    for (let attempt = 0; ; attempt++) {
      try {
        if (mode === 'local') await preview(head);
        else assert(process.env.PRODUCTION_URL, 'No SWA production deployment');
        await promote(head, mode === 'azure' ? process.env.PRODUCTION_URL : undefined);
        console.log('Verified release', head, tree(head));
        break;
      } catch (error) {
        if (attempt >= Number(retries)) throw error;
      }
    }
  } else if (mode === 'azure' && action === 'preview' && process.env.PREVIEW_URL) {
    await preview(head, process.env.PREVIEW_URL);
  } else if (mode === 'azure' && action === 'authorize') {
    authorize(head, true);
  } else throw Error('Missing release inputs');
}
