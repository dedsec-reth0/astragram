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
  + '\nexport { handlePlusMediaCallback, plusRecord, deleteEverything, ADMIN_ID };\n';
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

console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
