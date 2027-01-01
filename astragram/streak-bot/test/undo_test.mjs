// Checks deleting messages the bot sent by mistake (bot_sent, POST /api/agent undo_*) on a real SQLite with the bot's
// schema. Telegram is faked: no network, no secrets. usage: node astragram/streak-bot/test/undo_test.mjs
import { readFile, writeFile, rm } from 'node:fs/promises';
import { DatabaseSync } from 'node:sqlite';

const here = new URL('./', import.meta.url);
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", "const KNOWLEDGE = '';")
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';")
  + '\nexport { tg, drainBroadcast, cleanup, deleteEverything, ADMIN_ID };\n';
const copy = new URL('./worker.undo.mjs', here);
await writeFile(copy, source);
const bot = await import(copy.href);
await rm(copy);

const db = new DatabaseSync(':memory:');
db.exec(await readFile(new URL('../schema.sql', here), 'utf8'));
let broken = false;
const statement = (sql, args = []) => ({
  bind: (...a) => statement(sql, a),
  first: async () => db.prepare(sql).get(...args) || null,
  all: async () => ({ results: db.prepare(sql).all(...args) }),
  run: async () => {
    if (broken && sql.includes('bot_sent')) throw new Error('D1 is down');
    const r = db.prepare(sql).run(...args);
    return { meta: { last_row_id: Number(r.lastInsertRowid) } };
  },
});
const KEY = 'k'.repeat(40);
const env = { BOT_TOKEN: 'x', SUPPORT_AGENT_KEY: KEY, DB: { prepare: (sql) => statement(sql), batch: async (list) => { const out = []; for (const s of list) out.push(await s.all()); return out; } } };
let calls = [];
let answer = null;   // (method, body) => a reply other than the usual one
let nextId = 100;
globalThis.fetch = async (url, init) => {
  const method = String(url).split('/').pop(), body = JSON.parse(init.body);
  calls.push({ method, ...body });
  const special = answer && answer(method, body);
  const usual = method === 'deleteMessages' ? true : method === 'copyMessage' ? { message_id: nextId++ }
    : { message_id: body.message_id || nextId++, date: Math.floor(Date.now() / 1000), text: body.text };
  return new Response(JSON.stringify(special || { ok: true, result: usual }));
};
const agent = async (body, key = KEY) => {
  const res = await bot.default.fetch(new Request('https://bot.test/api/agent', { method: 'POST', headers: { authorization: `Bearer ${key}` }, body: JSON.stringify(body) }), env, {});
  return { status: res.status, ...(await res.json()) };
};
const cron = async () => {
  const work = [];
  await bot.default.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 1) }, env, { waitUntil: (p) => work.push(p) });
  await Promise.all(work);
};
const t = Math.floor(Date.now() / 1000);
const count = (where = '1') => db.prepare(`SELECT COUNT(*) AS c FROM bot_sent WHERE ${where}`).get().c;
const put = (chat, id, text, ago = 60) => db.prepare('INSERT INTO bot_sent (chat_id, message_id, created_at, text) VALUES (?, ?, ?, ?)').run(chat, id, t - ago, text);
const say = (chat, text) => bot.tg(env, 'sendMessage', { chat_id: chat, text });
const deleted = () => calls.filter((c) => c.method === 'deleteMessages').map((c) => [c.chat_id, c.message_ids.length]);

let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ` -> ${JSON.stringify(got)}`}`);
};

const WRONG = 'Меню: «Навсегда» больше не продаётся.';
await say(1, WRONG); await say(1, WRONG); await say(2, WRONG); await say(3, 'Меню без ошибки, всё верно.');
await say(bot.ADMIN_ID, WRONG); await say(-100, WRONG);
await bot.tg(env, 'getChat', { chat_id: 9 });
check('people\'s messages are noted, not the admin\'s or a group\'s', count(), 4);
await bot.tg(env, 'editMessageText', { chat_id: 3, message_id: 103, text: 'Другой текст меню' });
check('an edit replaces the text', db.prepare('SELECT text FROM bot_sent WHERE chat_id = 3').all().map((r) => r.text), ['Другой текст меню']);
answer = () => ({ ok: false, error_code: 403 });
await say(4, WRONG);
answer = null;
check('an undelivered one is not noted', count('chat_id = 4'), 0);
broken = true;
check('a failed note does not break sending', (await say(5, WRONG)).ok, true);
broken = false;

put(6, 1, WRONG, 49 * 3600);
check('wrong key', (await agent({ action: 'undo_find', text: '«Навсегда»' }, 'z'.repeat(40))).status, 403);
check('too short a text', (await agent({ action: 'undo_find', text: 'Меню' })).status, 400);
check('nothing given', (await agent({ action: 'undo' })).status, 400);
const found = await agent({ action: 'undo_find', text: '«Навсегда» больше' });
check('found: count and people, none past 48 hours', [found.count, found.people], [3, 2]);
check('no texts or people in the answer', Object.keys(found).sort(), ['at', 'count', 'first', 'last', 'ok', 'people', 'status']);
check('no deletion without the count', (await agent({ action: 'undo', text: '«Навсегда» больше', at: found.at })).status, 409);
check('no deletion with another count', (await agent({ action: 'undo', text: '«Навсегда» больше', at: found.at, count: 2 })).status, 409);
check('wildcards are plain text', (await agent({ action: 'undo_find', text: '%%%%%%%%%' })).count, 0);
check('nothing is marked so far', count('doomed = 1'), 0);
check('deletion starts', (await agent({ action: 'undo', text: '«Навсегда» больше', at: found.at, count: 3 })).ok, true);
calls = [];
answer = (method, body) => method === 'deleteMessages' && body.chat_id === 2 ? { ok: false, error_code: 429 } : null;
await cron();
check('one call a chat', deleted(), [[1, 2], [2, 1]]);
let status = await agent({ action: 'undo_status' });
check('rate limited: the rest waits', [status.left, status.deleted, status.active], [1, 2, true]);
answer = null; calls = [];
await cron();
status = await agent({ action: 'undo_status' });
check('finished', [deleted(), status.left, status.deleted, status.active], [[[2, 1]], 0, 3, false]);
check('the admin is told', calls.filter((c) => c.method === 'sendMessage').map((c) => [c.chat_id === bot.ADMIN_ID, /: 3\.$/.test(c.text)]), [[true, true]]);
check('other messages stay', count('chat_id = 3'), 1);
calls = [];
await cron();
check('nothing more to do', calls.length, 0);

// A broadcast: 30 people, stopped after the first batch.
db.prepare('INSERT INTO broadcasts (id, total, created_at) VALUES (7, 30, ?)').run(t);
for (let i = 0; i < 30; i++) db.prepare('INSERT INTO broadcast_queue (broadcast_id, chat_id, from_chat, msg_id, created_at) VALUES (7, ?, 1, 1, ?)').run(1000 + i, t);
await cron();
const post = await agent({ action: 'undo_find', post: 7 });
check('copies are found by the broadcast', [post.count, (await agent({ action: 'undo_status' })).posts[0].id], [20, 7]);
await agent({ action: 'undo', post: 7, at: post.at, count: post.count });
check('the rest is not sent', db.prepare('SELECT COUNT(*) AS c FROM broadcast_queue').get().c, 0);
answer = (method, body) => method === 'deleteMessages' && body.chat_id === 1000 ? { ok: false, error_code: 400 } : null;
await cron();
answer = null;
status = await agent({ action: 'undo_status' });
check('a refusal is counted and not repeated', [status.deleted, status.failed, status.left, status.active], [19, 1, 0, false]);

for (let i = 0; i < 25; i++) for (let j = 0; j < (i ? 1 : 150); j++) put(2000 + i, 1 + j, 'Много ошибочных сообщений');
const many = await agent({ action: 'undo_find', text: 'Много ошибочных' });
await agent({ action: 'undo', text: 'Много ошибочных', at: many.at, count: many.count });
calls = [];
await cron();
check('at most 20 chats a minute and 100 messages a call', [deleted().length, Math.max(...deleted().map((d) => d[1]))], [20, 100]);
await cron();
check('all done in the next minute', [(await agent({ action: 'undo_status' })).deleted, count('doomed = 1')], [174, 0]);

// A broadcast while Telegram or the network fails: nobody is lost, and a chat that always fails does not hold up the rest.
db.prepare('DELETE FROM broadcast_queue').run();
db.prepare('INSERT INTO broadcasts (id, total, created_at) VALUES (8, 10, ?)').run(t);
for (let i = 0; i < 10; i++) db.prepare('INSERT INTO broadcast_queue (broadcast_id, chat_id, from_chat, msg_id, created_at) VALUES (8, ?, 1, 1, ?)').run(3000 + i, t);
const got = () => calls.filter((c) => c.method === 'copyMessage').map((c) => c.chat_id - 3000);
const queue = () => db.prepare('SELECT chat_id - 3000 AS c FROM broadcast_queue ORDER BY id').all().map((x) => x.c);
const result = () => { const b = db.prepare('SELECT delivered, failed, done FROM broadcasts WHERE id = 8').get(); return [b.delivered, b.failed, b.done]; };
answer = (method, body) => { if (body.chat_id === 3002) throw new Error('network'); return null; };
calls = [];
await cron();
check('a network error: counted so far, the rest waits', [got(), queue(), result()], [[0, 1, 2], [3, 4, 5, 6, 7, 8, 9, 2], [2, 0, 0]]);
await cron();
check('the others get it', [queue(), result()], [[2], [9, 0, 0]]);
answer = (method, body) => body.chat_id === 3002 ? { ok: false, error_code: 502 } : null;
for (let i = 0; i < 2; i++) await cron();
check('still trying', [queue(), result()], [[2], [9, 0, 0]]);
calls = [];
await cron();
check('five tries, and the report', [queue(), result(), calls.filter((c) => /Рассылка завершена/.test(c.text || '')).length], [[], [9, 1, 1], 1]);
answer = null;

put(3, 900, 'ещё', 60);
await bot.deleteEverything(env, 3);
check('"delete my data" takes them along', count('chat_id = 3'), 0);
put(8, 1, 'свежее', 60);
await bot.cleanup(env);
check('older than 48 hours go away', [count('chat_id = 6'), count('chat_id = 8')], [0, 1]);
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
