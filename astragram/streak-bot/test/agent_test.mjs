// Checks POST /api/agent (Claude answering clients who asked for a human) on a real SQLite with the bot's schema.
// Telegram is faked: no network, no secrets. usage: node astragram/streak-bot/test/agent_test.mjs
import { readFile, writeFile, rm } from 'node:fs/promises';
import { DatabaseSync } from 'node:sqlite';

const here = new URL('./', import.meta.url);
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", "const KNOWLEDGE = '';")
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';");
const copy = new URL('./worker.agent.mjs', here);
await writeFile(copy, source);
const worker = (await import(copy.href)).default;
await rm(copy);

const db = new DatabaseSync(':memory:');
db.exec(await readFile(new URL('../schema.sql', here), 'utf8'));
const statement = (sql, args = []) => ({
  bind: (...a) => statement(sql, a),
  first: async () => db.prepare(sql).get(...args) || null,
  all: async () => ({ results: db.prepare(sql).all(...args) }),
  run: async () => db.prepare(sql).run(...args),
});
const KEY = 'k'.repeat(40);
const env = { BOT_TOKEN: 'x', SUPPORT_AGENT_KEY: KEY, DB: { prepare: (sql) => statement(sql) } };
let sent = [];
let fail = false;
globalThis.fetch = async (url, init) => {
  sent.push({ method: String(url).split('/').pop(), ...JSON.parse(init.body) });
  return new Response(JSON.stringify(fail ? { ok: false } : { ok: true, result: { message_id: 500 + sent.length } }));
};
const call = async (body, key = KEY, e = env) => {
  const res = await worker.fetch(new Request('https://bot.test/api/agent', { method: 'POST', headers: { authorization: `Bearer ${key}` }, body: JSON.stringify(body) }), e, {});
  return { status: res.status, ...(await res.json()) };
};
const t = Math.floor(Date.now() / 1000);
const log = (id, handed, ago = 60, q = '', a = '') => db.prepare('INSERT INTO ai_log (user_id, name, question, answer, handed_off, created_at) VALUES (?, ?, ?, ?, ?, ?)').run(id, `User${id}`, q, a, handed, t - ago);

let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ` -> ${JSON.stringify(got)}`}`);
};

log(1, 0, 300, 'вопрос', 'ответ'); log(1, 2, 200);          // asked for a human
log(2, 1, 400, 'ошибка', '');                               // the AI passed it on
log(3, 2); log(3, 3, 30, '', 'ответил сам');                // the developer answered
log(4, 0, 60, 'вопрос', 'ответ');                           // the AI was enough
log(5, 2, 8 * 86400);                                       // too long ago
log(6, 2); db.prepare('INSERT INTO kv (key, value, updated_at) VALUES (?, ?, ?)').run('live:6', String(t + 3600), t);
log(7, 2); db.prepare("INSERT INTO bot_bans (tg_id, kind, until, created_at) VALUES (7, 'ban', 0, ?)").run(t);

check('no secret: no route', (await call({ action: 'waiting' }, KEY, { ...env, SUPPORT_AGENT_KEY: '' })).status, 404);
check('short secret: no route', (await call({ action: 'waiting' }, 'abc', { ...env, SUPPORT_AGENT_KEY: 'abc' })).status, 404);
check('wrong key', (await call({ action: 'waiting' }, 'z'.repeat(40))).status, 403);
check('only unanswered clients, longest wait first', (await call({ action: 'waiting' })).list.map((c) => c.id), [2, 1]);
check('the conversation', (await call({ action: 'dialog', id: 1 })).messages.map((m) => m.by), ['me', 'ai', 'note']);
check('no conversation of a client who is not waiting', (await call({ action: 'dialog', id: 4 })).status, 409);
check('no message to a client who is not waiting', (await call({ action: 'reply', id: 4, text: 'привет' })).status, 409);
check('no empty answer', (await call({ action: 'reply', id: 1, text: ' ' })).status, 400);
check('nothing sent so far', sent.length, 0);
fail = true;
check('not delivered', (await call({ action: 'reply', id: 1, text: 'Ответ' })).status, 502);
check('and still waiting', (await call({ action: 'waiting' })).list.length, 2);
fail = false; sent = [];
check('answered', (await call({ action: 'reply', id: 1, text: 'Ответ' })).ok, true);
check('to the client', [sent[0].chat_id, /ИИ-помощник/.test(sent[0].text), sent[0].text.endsWith('Ответ')], [1, true, true]);
check('and to the admin', [sent.length, sent[1].chat_id !== 1, sent[1].text.includes('Ответ')], [2, true, true]);
check('a reply to that note reaches the client', db.prepare('SELECT user_id FROM support').all().map((r) => r.user_id), [1]);
check('no longer waiting', (await call({ action: 'waiting' })).list.map((c) => c.id), [2]);
check('no second answer', (await call({ action: 'reply', id: 1, text: 'Ещё' })).status, 409);
log(1, 2, 0);
check('asks again: waiting again', (await call({ action: 'waiting' })).list.map((c) => c.id), [2, 1]);
check('the answer is in the conversation', (await call({ action: 'dialog', id: 1 })).messages.map((m) => m.by), ['me', 'ai', 'note', 'ai', 'note']);
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
