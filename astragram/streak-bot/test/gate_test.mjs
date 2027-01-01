// Checks the closing of AstraGram (/api/status, 'app_close' and 'app_open' of the admin's site) on a real SQLite with the
// bot's schema. No network, no secrets. usage: node astragram/streak-bot/test/gate_test.mjs
import { createHash, createHmac } from 'node:crypto';
import { readFile, writeFile, rm } from 'node:fs/promises';
import { DatabaseSync } from 'node:sqlite';

const here = new URL('./', import.meta.url);
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", "const KNOWLEDGE = '';")
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';") + '\nexport { ADMIN_ID };\n';
const copy = new URL('./worker.gate.mjs', here);
await writeFile(copy, source);
const { default: worker, ADMIN_ID } = await import(copy.href).finally(() => rm(copy));

const db = new DatabaseSync(':memory:');
db.exec(await readFile(new URL('../schema.sql', here), 'utf8'));
let broken = false;
const statement = (sql, args = []) => {
  const ready = () => { if (broken) throw new Error('D1 is down'); return db.prepare(sql); };
  // D1 numbers its parameters (?1), node:sqlite takes those by position too.
  return { bind: (...a) => statement(sql, a), first: async () => ready().get(...args) || null, all: async () => ({ results: ready().all(...args) }), run: async () => ready().run(...args) };
};
const env = { BOT_TOKEN: 'x', DB: { prepare: (sql) => statement(sql), batch: async (list) => Promise.all(list.map((s) => s.all())) } };
const sha = (text) => createHash('sha256').update(text).digest('hex');
const t = Math.floor(Date.now() / 1000);
const USER = 'a'.repeat(48), ADMIN = 'b'.repeat(48);
for (const [token, id] of [[USER, 100], [ADMIN, ADMIN_ID]]) db.prepare('INSERT INTO owners (token_hash, tg_id, name, created_at) VALUES (?, ?, ?, 0)').run(sha(token), id, 'x');

const passOf = (id) => { const body = `${id}.${t + 3600}.1`; return `${body}.${createHmac('sha256', 'x:admin').update(body).digest('hex')}`; };
const post = async (path, body, token) => {
  const res = await worker.fetch(new Request(`https://bot.test${path}`, { method: 'POST', body: JSON.stringify(body), headers: token ? { authorization: `Bearer ${token}` } : {} }), env, { waitUntil() {} });
  return { status: res.status, body: await res.json().catch(() => null) };
};
const admin = async (action, more, id = ADMIN_ID) => (await post('/api/admin', { action, pass: passOf(id), ...more })).body;
const status = async () => (await worker.fetch(new Request('https://bot.test/api/status'), env, {})).json();
const telegram = [];
globalThis.fetch = async (url, init) => { telegram.push([String(url).split('/').pop(), JSON.parse(init.body)]); return new Response('{"ok":true,"result":{}}'); };
const cron = async () => {
  const work = [];
  await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 9) }, env, { waitUntil: (p) => work.push(p) });
  await Promise.all(work);
};
let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ` -> ${JSON.stringify(got)}`}`);
};

check('open to begin with', await status(), { blocked: false });
check('open to the app', (await post('/api/hello', {}, USER)).status, 200);
check('no word, no closing', [(await admin('app_close')).ok, (await admin('app_close', { word: 'да' })).ok, await status()], [false, false, { blocked: false }]);
check('nobody else closes', [(await admin('app_close', { word: 'ЗАКРЫТЬ' }, 100)).ok, await status()], [false, { blocked: false }]);
check('the old way to close is gone', (await worker.fetch(new Request('https://bot.test/api/control', { method: 'POST', body: '{"blocked":true}' }), { ...env, APP_CONTROL_TOKEN: 'k' }, {})).status, 404);

const month = (id, charge) => db.prepare("INSERT INTO plus_payments (charge_id, tg_id, kind, stars, created_at, expires_at, first) VALUES (?, ?, 'month', 50, ?, ?, 1)").run(charge, id, t - 86400, t + 20 * 86400);
month(100, 'c1');
const closed = await admin('app_close', { word: ' закрыть ', ru: 'Всё', en: '' });
check('closed with the word', [closed.ok, closed.closed, closed.renewals], [true, true, 1]);
const said = await status();
check('what the apps get', [said.blocked, said.message, said.messageEn.length > 0, said.url, said.allow], [true, 'Всё', true, 'https://t.me/astragram_news', [sha(`astragram-gate:${ADMIN_ID}`)]]);
const paths = ['/api/sync', '/api/badge', '/api/hello', '/api/gifts', '/api/donate', '/api/plus'];
check('the server stops for everyone', await Promise.all(paths.map(async (p) => (await post(p, {}, USER)).status)), paths.map(() => 503));
check('but not for the admin', (await post('/api/hello', {}, ADMIN)).status, 200);
await cron();
check('renewals go on for a day', telegram.filter((x) => x[0] === 'editUserStarSubscription').length, 0);
db.prepare('UPDATE app_state SET updated_at = ?').run(t - 90000);
await admin('app_close', { word: 'ЗАКРЫТЬ', ru: 'Другой текст' });
check('a new text keeps the time of closing', (await admin('app')).since, t - 90000);
await cron();
check('and stop after it', telegram.filter((x) => x[0] === 'editUserStarSubscription').map((x) => x[1].is_canceled), [true]);

check('opened with one press', [(await admin('app_open')).closed, await status(), (await post('/api/hello', {}, USER)).status], [false, { blocked: false }, 200]);
await admin('app_close', { word: 'ЗАКРЫТЬ' });
check('data can still be deleted while closed', (await post('/api/delete', {}, USER)).status, 200);
// /setup: open until the bot is set up once, then only with the webhook's secret. Donation links: 30 an hour from an address.
const setup = async (headers = {}) => (await worker.fetch(new Request('https://bot.test/setup', { headers }), env, {})).status;
const before = telegram.length;
check('setup: the first time it is open', [await setup(), telegram.length > before], [200, true]);
const after = telegram.length;
check('setup: then it is closed and asks Telegram nothing', [await setup(), await setup({ 'x-telegram-bot-api-secret-token': 'no' }), telegram.length - after], [403, 403, 0]);
check('setup: the deploy has the secret', await setup({ 'x-telegram-bot-api-secret-token': sha('x:webhook').slice(0, 48) }), 200);
await admin('app_open');
const donate = async (ip) => (await worker.fetch(new Request('https://bot.test/api/donate', { method: 'POST', body: '{"stars":5}', headers: { 'cf-connecting-ip': ip } }), env, {})).status;
const asked = [];
for (let i = 0; i < 31; i++) asked.push(await donate('1.2.3.4'));
check('donate: 30 an hour, others go on', [asked.filter((x) => x !== 429).length, asked[30], await donate('1.2.3.5') !== 429], [30, 429, true]);

// What the cleanup keeps and drops.
const has = (table) => db.prepare(`SELECT COUNT(*) AS c FROM ${table}`).get().c;
const clean = async () => { const work = []; await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 8) }, env, { waitUntil: (p) => work.push(p) }); await Promise.all(work); };
db.prepare('INSERT INTO owners (token_hash, tg_id, name, created_at, last_sync) VALUES (?, 300, ?, ?, ?)').run(sha('c'.repeat(48)), 'x', t, t);
for (const [table, column, value] of [['custom_rating', 'level', 5], ['custom_profile', 'data', '{"wallet":"5"}'], ['premium_look', 'look', '{}']]) db.prepare(`INSERT INTO ${table} (tg_id, ${column}, updated_at) VALUES (300, ?, ?)`).run(value, t - 89 * 86400);
db.prepare("INSERT INTO gram_transfers (id, to_id, from_id, amount, created_at) VALUES (7, 300, 1, '5', ?)").run(t - 364 * 86400);
db.prepare('INSERT INTO visual_gift_taken (gift_row, from_id, created_at) VALUES (1, 300, ?), (2, 300, ?)').run(t, t - 31 * 86400);
const own = (await post('/api/gifts', { gramSeen: 7, check: [] }, 'c'.repeat(48))).body;
check('an own request renews what the account drew', [own.ratings[300], own.profiles[300], own.gramSeen, ...['custom_rating', 'custom_profile', 'premium_look'].map((x) => db.prepare(`SELECT updated_at FROM ${x}`).get().updated_at >= t)], [5, { wallet: '5' }, 7, true, true, true]);
await clean();
check('cleanup: the confirmed number stays with its transfers', [has('gram_seen'), has('visual_gift_taken')], [1, 1]);
db.prepare('UPDATE gram_transfers SET created_at = ?').run(t - 366 * 86400);
await clean();
check('cleanup: and goes with them', [has('gram_transfers'), has('gram_seen')], [0, 0]);

broken = true;
const down = await worker.fetch(new Request('https://bot.test/api/status'), env, {}).then((r) => r.status, () => 500);
check('a broken database never says closed', down, 500);
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
