// Checks the admin's posts about Plus backgrounds: one that was replaced or taken off loses its button, and its button
// never touches the background that came after it. Real SQLite, Telegram is faked: no network, no secrets.
// usage: node astragram/streak-bot/test/plus_media_test.mjs
import { readFile, writeFile, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';

const here = new URL('./', import.meta.url);
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", "const KNOWLEDGE = '';")
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';")
  + '\nexport { handlePlusMediaCallback, plusRecord, deleteEverything, plusSweepPosts, ADMIN_ID };\n';
const copy = new URL('./worker.plusmedia.mjs', here);
await writeFile(copy, source);
const bot = await import(copy.href);
await rm(copy);

const db = new DatabaseSync(':memory:');
db.exec(await readFile(new URL('../schema.sql', here), 'utf8'));
const statement = (sql, args = []) => ({
  bind: (...a) => statement(sql, a),
  first: async () => db.prepare(sql).get(...args) || null,
  all: async () => ({ results: db.prepare(sql).all(...args) }),
  run: async () => ({ meta: { changes: Number(db.prepare(sql).run(...args).changes) } }),
});
const env = { BOT_TOKEN: 'x', DB: { prepare: (sql) => statement(sql), batch: async (list) => { const out = []; for (const s of list) out.push(await s.all()); return out; } } };
const posts = new Map();
let nextPost = 100, sendFails = false, editFails = false;
globalThis.fetch = async (url, init) => {
  const method = String(url).split('/').pop();
  const reply = (result) => new Response(JSON.stringify(result ? { ok: true, result } : { ok: false, error_code: 400 }));
  if (init.body instanceof FormData) {
    if (sendFails) return reply(null);
    const message_id = nextPost++;
    const post = { chat: { id: Number(init.body.get('chat_id')) }, message_id, caption: init.body.get('caption'), reply_markup: JSON.parse(init.body.get('reply_markup')) };
    posts.set(message_id, post);
    return reply({ ...post, photo: [{ file_id: `f${message_id}` }], animation: undefined });
  }
  const body = JSON.parse(init.body);
  if (method === 'editMessageCaption') {
    if (editFails) throw new Error('network');
    // As Telegram does it: an edit without reply_markup takes the buttons away.
    const post = posts.get(body.message_id);
    post.caption = body.caption; post.reply_markup = body.reply_markup;
    return reply(post);
  }
  return reply(true);
};
const t = Math.floor(Date.now() / 1000);
let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ` -> ${JSON.stringify(got)}`}`);
};
const token = (id) => String(id).padStart(48, 'a');
for (const [id, name] of [[1, 'Аня'], [2, 'Боря']]) {
  db.prepare('INSERT INTO owners (token_hash, tg_id, name, created_at, last_sync) VALUES (?, ?, ?, ?, ?)').run(createHash('sha256').update(token(id)).digest('hex'), id, name, t, t);
  await bot.plusRecord(env, { charge: `gift:${id}`, tgId: id, kind: 'gift', stars: 0, date: t });
}
const call = async (path, id, headers, body) => (await bot.default.fetch(new Request(`https://bot.test${path}`, { method: 'POST', headers: { authorization: `Bearer ${token(id)}`, ...headers }, body }), env, { waitUntil: () => {} })).status;
const path = (await readFile(new URL('../worker.js', here), 'utf8')).match(/'(\/api\/plus\/[a-z]+)'/)[1];
const upload = (id = 1) => call(path, id, { 'x-color': '1' }, new Uint8Array([0xff, 0xd8, 0xff, ...Array(20).fill(0)]));
const lit = (n) => Boolean(posts.get(n).reply_markup);
const last = (n) => posts.get(n).caption.split('\n').slice(1).join('|');
const look = (id = 1) => (JSON.parse(db.prepare('SELECT look FROM plus WHERE tg_id = ?').get(id).look || '{}').media || {}).id || null;
const press = (n, data) => bot.handlePlusMediaCallback(env, { id: 'q', data, message: posts.get(n) });

check('the first background', [await upload(), lit(100), last(100)], [200, true, '']);
const oldButton = posts.get(100).reply_markup.inline_keyboard[0][0].callback_data;
check('the second replaces it: the old post says so and has no button', [await upload(), lit(100), last(100), lit(101), last(101)], [200, false, '♻️ Заменён новым', true, '']);
check('the name stays in the post', posts.get(100).caption.split('\n')[0], '🖼 Фон профиля Plus: Аня (id 1)');

// A post from before the fix: its message is not known, its button still there.
posts.get(100).caption = '🖼 Фон профиля Plus: Аня (id 1)';
posts.get(100).reply_markup = {};
const current = look();
await press(100, oldButton);
check('an old button leaves the new background alone', [look() === current, current !== null, lit(101)], [true, true, true]);
check('and closes its own post', [lit(100), last(100)], [false, '♻️ Заменён новым']);

await press(101, posts.get(101).reply_markup.inline_keyboard[0][0].callback_data);
check('the live button takes the background off', [look(), lit(101), last(101)], [null, false, '🗑 Снят']);
check('a new one after that leaves the closed post alone', [await upload(), last(101), lit(102)], [200, '🗑 Снят', true]);

sendFails = true;
const before = look();
check('a failed upload changes nothing', [await upload(), look() === before, lit(102)], [502, true, true]);
sendFails = false; editFails = true;
check('a failed edit does not fail the upload', [await upload(), look() !== before], [200, true]);
editFails = false;

check('the owner takes it off', [await call('/api/plus', 1, {}, JSON.stringify({ look: {}, media: false })), look(), lit(103), last(103)], [200, null, false, '✖️ Убран владельцем']);
await upload(2);
check('deleting the data closes the post too', [lit(104), await bot.deleteEverything(env, 2), lit(104), last(104)], [true, undefined, false, '✖️ Убран владельцем']);

// The posts from before the fix: a group where the bot wrote several, seen only by forwarding them.
const BOT = { id: 42 }, GROUP = -1001, feed = new Map(), copies = new Set();
env.BOT_TOKEN = '42:x';
db.prepare("INSERT OR REPLACE INTO kv (key, value, updated_at) VALUES ('inbox', ?, ?)").run(JSON.stringify({ chat: GROUP, donate: 7, support: 8, bug: 9, idea: 10 }), t);
db.exec("DELETE FROM plus_media");
const put = (n, caption, unique, sender = BOT, date = t) => feed.set(n, { caption, photo: [{ file_id: `s${n}`, file_unique_id: `small${n}` }, { file_id: `f${n}`, file_unique_id: unique }], forward_origin: { type: 'user', sender_user: sender, date }, button: true });
const cap = (id) => `🖼 Фон профиля Plus: Аня (id ${id})`;
put(20, cap(1), 'old', BOT, 1798000000);          // older than backgrounds: the look ends with it
put(21, cap(1), 'u21');                           // replaced
put(22, cap(1), 'u22');                           // the one on the profile
put(23, cap(1), 'u23', { id: 5 });                // the same words, but a person's
put(24, `${cap(1)}\n♻️ Заменён новым`, 'u24');     // closed already
put(25, cap(3), 'u25');                           // no background any more
for (let n = 30; n < 50; n++) put(n, 'привет', `x${n}`);
db.prepare("INSERT INTO plus_media (tg_id, id, file_id) VALUES (1, ?, 'cur')").run('c'.repeat(32));
let limited = true, sent = 0;
globalThis.fetch = async (url, init) => {
  const method = String(url).split('/').pop(), b = JSON.parse(init.body);
  const reply = (result, code = 400) => new Response(JSON.stringify(result ? { ok: true, result } : { ok: false, error_code: code }));
  if (method === 'sendMessage') { sent++; return reply({ message_id: 52 }); }
  if (method === 'forwardMessage') {
    if (limited && b.message_id === 22) { limited = false; return reply(null, 429); }
    const m = feed.get(b.message_id);
    if (!m) return reply(null);
    copies.add(1000 + b.message_id);
    return reply({ ...m, message_id: 1000 + b.message_id });
  }
  if (method === 'deleteMessages') { b.message_ids.forEach((n) => copies.delete(n)); return reply(true); }
  if (method === 'getFile') return reply({ file_unique_id: b.file_id === 'cur' ? 'u22' : '?' });
  if (method === 'editMessageCaption') { const m = feed.get(b.message_id); m.caption = b.caption; m.button = false; }
  return reply(true);
};
const sweep = () => JSON.parse(db.prepare("SELECT value FROM kv WHERE key = 'plus_posts'").get().value);
let runs = 0;
do { await bot.plusSweepPosts(env); runs++; } while (!sweep().done && runs < 20);
check('old posts: the look ends, in steps', [sweep().done, runs, sweep().closed, sweep().kept, sent], [true, 4, 3, 1, 1]);
check('the replaced and the gone ones are closed', [feed.get(21).button, feed.get(21).caption.endsWith('♻️ Заменён новым'), feed.get(25).button, feed.get(25).caption.endsWith('нет в профиле')], [false, true, false, true]);
check('the live one, a person\'s message and everything else stay', [22, 23, 24, 35].map((n) => feed.get(n).button), [true, true, true, true]);
check('the live one is noted for later', { ...db.prepare('SELECT chat_id, message_id FROM plus_media WHERE tg_id = 1').get() }, { chat_id: GROUP, message_id: 22 });
check('no copy is left with the admin', copies.size, 0);
await bot.plusSweepPosts(env);
check('only once', sent, 1);

console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
