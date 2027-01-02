// Checks the admin's overview (POST /api/admin) on a real SQLite with the bot's schema: it must answer without waiting
// for GitHub. No network, no secrets. usage: node astragram/streak-bot/test/admin_test.mjs
import { createHmac } from 'node:crypto';
import { readFile, writeFile, rm } from 'node:fs/promises';
import { DatabaseSync } from 'node:sqlite';

const here = new URL('./', import.meta.url);
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", "const KNOWLEDGE = '';")
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';") + '\nexport { ADMIN_ID };\n';
const copy = new URL('./worker.admin.mjs', here);
await writeFile(copy, source);
const { default: worker, ADMIN_ID } = await import(copy.href).finally(() => rm(copy));

const db = new DatabaseSync(':memory:');
db.exec(await readFile(new URL('../schema.sql', here), 'utf8'));
const statement = (sql, args = []) => ({
  bind: (...a) => statement(sql, a),
  first: async () => db.prepare(sql).get(...args) || null,
  all: async () => ({ results: db.prepare(sql).all(...args) }),
  run: async () => db.prepare(sql).run(...args),
});
const env = { BOT_TOKEN: 'x', DB: { prepare: (sql) => statement(sql) } };
const t = Math.floor(Date.now() / 1000);
const body = `${ADMIN_ID}.${t + 3600}.1`;
const pass = `${body}.${createHmac('sha256', 'x:admin').update(body).digest('hex')}`;
db.prepare('INSERT INTO friends (tg_id, started_at, stopped) VALUES (1, ?, 0), (2, ?, 1)').run(t, t);

let github = null;   // answers GitHub's request when called
let asked = 0;
globalThis.fetch = () => { asked++; return new Promise((done) => { github = done; }); };
const releases = [{ tag_name: 'v1', name: 'AstraGram 1', published_at: new Date().toISOString(), assets: [{ name: 'a.ipa', download_count: 7 }] }];
let later = [];
const overview = async () => {
  const res = await worker.fetch(new Request('https://bot.test/api/admin', { method: 'POST', body: JSON.stringify({ action: 'overview', pass }) }), env, { waitUntil: (p) => later.push(p) });
  return res.json();
};
let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ` -> ${JSON.stringify(got)}`}`);
};
const age = () => db.prepare("UPDATE kv SET value = json_set(value, '$.at', ?) WHERE key = 'admin_releases'").run(t - 3600);

const first = await Promise.race([overview(), new Promise((done) => setTimeout(done, 2000, null))]);
check('answers while GitHub is silent', first && [first.ok, first.releases.ready, first.users.all, first.users.stopped, first.queued], [true, false, 2, 1, 0]);
github(new Response(JSON.stringify(releases)));
await Promise.all(later);
const second = await overview();
check('the numbers read meanwhile', [second.releases.ready, second.releases.downloads, second.releases.list.length], [true, 7, 1]);
check('fresh numbers are not read again', asked, 1);
age(); later = [];
check('old numbers show at once', (await overview()).releases.downloads, 7);
check('and are read again', asked, 2);
github(new Response('{}', { status: 403 }));
await Promise.all(later);
check('a refusal keeps the last numbers', (await overview()).releases.downloads, 7);

// Builds a script downloads: what all their files share is left out, what people added stays, other builds are untouched.
age(); later = [];
await overview();
const ipa = (...counts) => counts.map((n, i) => ({ name: `${i}.ipa`, download_count: n }));
const old = '2026-12-16T12:00:00Z';
github(new Response(JSON.stringify([...releases, { tag_name: 'v13.2-103854', name: 'b', published_at: old, assets: ipa(99, 110) },
  { tag_name: 'v13.2-103847', name: 'a', published_at: old, assets: ipa(95, 95) }, { tag_name: 'v13.2-103846', name: 'c', published_at: old, assets: ipa(100) }])));
await Promise.all(later);
const human = (await overview()).releases;
check('a script\'s downloads are left out', [human.downloads, human.total, human.list.map((x) => x.downloads)], [7 + 19 + 100, 4, [7, 19, 0, 100]]);
// Which AstraGram people have: from the apps' requests, by the published releases.
const { createHash } = await import('node:crypto');
age(); later = [];
await overview();
github(new Response(JSON.stringify([{ tag_name: 'v13.5-103926', name: 'AstraGram 1.0.143', published_at: old, assets: [] }, { tag_name: 'v13.5-103924', name: 'AstraGram 1.0.141', published_at: old, assets: [] },
  { tag_name: 'android', name: 'AstraGram для Android 1.0.141', published_at: old, assets: [] }])));
await Promise.all(later);
const seen = async (id, headers) => {
  const token = id.toString(16).padStart(48, '0'), hash = createHash('sha256').update(token).digest('hex');
  db.prepare('INSERT OR IGNORE INTO owners (token_hash, tg_id, name, created_at) VALUES (?, ?, ?, ?)').run(hash, id, 'x', t);
  await worker.fetch(new Request('https://bot.test/api/hello', { method: 'POST', body: '{}', headers: { authorization: `Bearer ${token}`, ...headers } }), env, {});
  const row = (await overview()).list.find((x) => x.id === id);
  return [row.version, row.old];
};
const agent = (build) => ({ 'user-agent': `AstraGram/${build} CFNetwork/3860.100.1 Darwin/25.0.0` });
check('the newest iPhone app', await seen(11, agent(103926)), ['iOS 1.0.143', false]);
check('an older one', await seen(12, agent(103924)), ['iOS 1.0.141', true]);
check('updated since', await seen(12, agent(103926)), ['iOS 1.0.143', false]);
check('the personal build', await seen(13, agent(103927)), ['iOS 1.0.143 (личная)', false]);
check('a build newer than the list', await seen(14, { 'x-astra-app': 'ios 103928' }), ['iOS 1.0.145', false]);
check('before 1.0', await seen(15, agent(103766)), ['iOS, сборка 103766', true]);
check('a container\'s own number is not taken', await seen(16, agent(3)), ['', false]);
check('Android that does not say', await seen(17, { 'user-agent': 'AstraGram-Android' }), ['Android', false]);
check('Android that does', await seen(17, { 'user-agent': 'AstraGram-Android', 'x-astra-app': 'android 1.0.139' }), ['Android 1.0.139', true]);
check('the newest Android', await seen(18, { 'x-astra-app': 'android 1.0.141' }), ['Android 1.0.141', false]);
check('made-up text is not kept', await seen(19, { 'x-astra-app': 'ios <b>1</b>' }), ['', false]);
check('a silent request forgets nothing', await seen(11, {}), ['iOS 1.0.143', false]);
const card = await (await worker.fetch(new Request('https://bot.test/api/admin', { method: 'POST', body: JSON.stringify({ action: 'user', id: 12, pass }) }), env, { waitUntil() {} })).json();
await seen(12, agent(103879));
const behind = await (await worker.fetch(new Request('https://bot.test/api/admin', { method: 'POST', body: JSON.stringify({ action: 'user', id: 12, pass }) }), env, { waitUntil() {} })).json();
check('the card says what is out', behind.apps.map((a) => [a.name, a.old, a.newest]), [['iOS 1.0.96', true, '1.0.143']]);
db.prepare("UPDATE kv SET value = json_remove(value, '$.builds') WHERE key = 'admin_releases'").run();
const before = asked;
await overview();
check('a list without builds is read again', asked, before + 1);
check('the person\'s card', card.apps.map((a) => [a.name, a.old, a.seen > 0]), [['iOS 1.0.143', false, true]]);
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
