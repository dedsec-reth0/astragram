// Checks AstraGram Plus payments and gifts (how long Plus runs, who pays, who gets the Stars back) on a real SQLite with
// the bot's schema. Telegram is faked: no network, no secrets. usage: node astragram/streak-bot/test/plus_gift_test.mjs
import { readFile, writeFile, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';

const here = new URL('./', import.meta.url);
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", "const KNOWLEDGE = '';")
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';")
  + '\nexport { handlePreCheckout, handleSuccessfulPayment, siteUserAction, plusReconcile, recomputePlus, plusRow, plusState, plusRecord, cleanup, PLUS_PAYER, ADMIN_ID };\n';
const copy = new URL('./worker.plusgift.mjs', here);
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
let calls = [];
let answer = null;
globalThis.fetch = async (url, init) => {
  const method = String(url).split('/').pop(), body = JSON.parse(init.body);
  calls.push({ method, ...body });
  const special = answer && answer(method, body);
  return new Response(JSON.stringify(special || { ok: true, result: method === 'createInvoiceLink' ? 'https://t.me/$x' : { message_id: 1 } }));
};
const D = 86400;
const t = Math.floor(Date.now() / 1000);
let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${ok ? '' : ` -> ${JSON.stringify(got)}`}`);
};
const token = (id) => String(id).padStart(48, 'a');
const connect = (id, name, lang = 'ru') => {
  db.prepare('INSERT INTO owners (token_hash, tg_id, name, created_at, last_sync) VALUES (?, ?, ?, ?, ?)').run(createHash('sha256').update(token(id)).digest('hex'), id, name, t, t);
  db.prepare('INSERT INTO friend_lang (tg_id, lang) VALUES (?, ?)').run(id, lang);
};
const api = async (id, body) => {
  const res = await bot.default.fetch(new Request('https://bot.test/api/plus', { method: 'POST', headers: { authorization: `Bearer ${token(id)}` }, body: JSON.stringify(body) }), env, { waitUntil: () => {} });
  return { status: res.status, ...(await res.json()) };
};
const user = (id, name = 'Аня') => ({ id, first_name: name, language_code: 'ru' });
const pay = (from, payload, stars, charge, extra = {}) => bot.handleSuccessfulPayment(env, { from, date: t, successful_payment: { currency: 'XTR', total_amount: stars, invoice_payload: payload, telegram_payment_charge_id: charge, ...extra } });
const checkout = async (id, payload, stars) => {
  calls = [];
  await bot.handlePreCheckout(env, { id: 'q', from: user(id), currency: 'XTR', total_amount: stars, invoice_payload: payload });
  return calls[0].ok;
};
const days = async (id) => Math.round(((await bot.plusRow(env, id)).until - t) / D * 100) / 100;
const sentTo = (id) => calls.filter((c) => c.method === 'sendMessage' && c.chat_id === id).map((c) => c.text);
db.prepare("INSERT INTO kv (key, value, updated_at) VALUES ('plus_sales', '1', ?)").run(t);
connect(1, 'Аня'); connect(2, 'Боря'); connect(3, 'Вика'); connect(4, 'Гена'); connect(5, 'Dan', 'en');

// Asking and the invoice.
let r = await api(1, { giftTo: 2 });
check('can be given', [r.status, r.gift], [200, { problem: null, given: 0 }]);
check('not connected', (await api(1, { giftTo: 99 })).gift.problem.includes('не подключил'), true);
check('not to oneself', Boolean((await api(1, { giftTo: 1 })).gift.problem), true);
check('bad recipient', [(await api(1, { giftTo: 0 })).status, (await api(1, { giftTo: 'x' })).status, (await api(1, { giftTo: 1.5 })).status], [400, 400, 400]);
check('no gift forever', (await api(1, { giftTo: 2, buy: 'forever' })).status, 400);
check('no invoice for a stranger', (await api(1, { giftTo: 99, buy: 'month' })).status, 409);
calls = [];
r = await api(1, { giftTo: 2, buy: 'month' });
check('invoice', [r.link, calls[0].payload, calls[0].prices[0].amount, 'subscription_period' in calls[0]], ['https://t.me/$x', 'plusgift:month:100:2', 100, false]);
calls = [];
await api(1, { buy: 'month' });
check('an own month still renews', [calls[0].payload, calls[0].subscription_period], ['plus:month:100', 30 * D]);
check('checkout', [await checkout(1, 'plusgift:month:100:2', 100), await checkout(1, 'plusgift:month:1:2', 1), await checkout(1, 'plusgift:month:100:2', 1), await checkout(1, 'plusgift:month:100:99', 100)], [true, false, false, false]);

// A gift to someone without Plus.
calls = [];
await pay(user(1), 'plusgift:month:100:2', 100, 'g1');
check('the recipient has 30 days, the giver nothing', [await days(2), await bot.plusRow(env, 1)], [30, null]);
check('it shows at once', db.prepare('SELECT look FROM plus WHERE tg_id = 2').get().look, '{"badge":"plus"}');
check('both are told', [sentTo(2).length, sentTo(2)[0].includes('Аня'), sentTo(1).length, sentTo(1)[0].includes('Боря')], [1, true, 1, true]);
check('the giver\'s app sees it', (await api(1, { gifted: 2 })).gift, { given: 1 });
calls = [];
await pay(user(1), 'plusgift:month:100:2', 100, 'g1');
check('the same payment twice changes nothing', [await days(2), calls.length], [30, 0]);
r = await api(2, {});
check('the recipient cannot take the giver\'s Stars', [r.active, r.renews, r.refund, (await api(2, { refund: true })).status], [true, false, 0, 409]);
await pay(user(3, 'Вика'), 'plusgift:year:250:2', 250, 'g2');
check('gifts add up', await days(2), 395);
check('a gifted year takes one of the first places', (await api(3, {})).prices.yearEarly, 49);

// The refund.
r = await api(1, {});
check('the giver can refund', [r.refund, r.refundIsGift, r.active], [100, true, false]);
calls = [];
r = await api(1, { refund: true });
check('to the giver', calls.filter((c) => c.method === 'refundStarPayment').map((c) => [c.user_id, c.telegram_payment_charge_id]), [[1, 'g1']]);
check('only that gift goes', [await days(2), sentTo(2).length, r.refund], [365, 1, 0]);
await pay(user(1), 'plusgift:month:100:2', 100, 'g3');
check('once per account', (await api(1, {})).refund, 0);
await pay(user(2, 'Боря'), 'plusgift:month:100:4', 100, 'g4');
check('gifts refunded by others do not count', (await api(2, {})).refund, 100);

// A payment that came after the screen was opened is not given back instead of the one it shows.
connect(8, 'Зоя');
await pay(user(8, 'Зоя'), 'plusgift:month:100:7', 100, 'z1');
db.prepare("UPDATE plus_payments SET created_at = created_at - 60 WHERE charge_id = 'z1'").run();
const shown = await api(8, {});
const press = async (refundId) => { calls = []; await bot.siteUserAction(env, { waitUntil: () => {} }, { id: 8, ru: true }, 'plus_refund', { refundId }, t); return calls.filter((c) => c.method === 'refundStarPayment').map((c) => c.telegram_payment_charge_id); };
await pay(user(8, 'Зоя'), 'plus:year:250', 250, 'z2');
calls = [];
r = await api(8, { refund: true, refundId: shown.refundId });
check('another payment came: nothing goes back, and it says so', [shown.refund, r.status, r.message.includes('ещё одна оплата'), calls.some((c) => c.method === 'refundStarPayment')], [100, 409, true, false]);
check('the same on the site', [await press(shown.refundId), await press(undefined)], [[], []]);
check('the payment that is shown goes back', await press((await api(8, {})).refundId), ['z2']);
db.prepare('UPDATE plus_payments SET refunded = 1 WHERE refunded = 2 AND from_id = 0').run();
check('then the one before it', await press((await api(8, {})).refundId), ['z1']);

// A subscriber gets a gift: the subscription goes on, and the gift waits.
await pay(user(4, 'Гена'), 'plus:month:100', 100, 's1', { is_recurring: true, is_first_recurring: true, subscription_expiration_date: t + 30 * D });
check('gift, then a month', await days(4), 60);
r = await api(4, {});
check('the next payment is the month\'s end', [r.renews, Math.round((r.nextPayment - t) / D), Math.round((r.until - t) / D)], [true, 30, 60]);
calls = [];
await pay(user(3, 'Вика'), 'plusgift:year:250:4', 250, 'g5');
check('month, then a gift; the renewal is left alone', [await days(4), calls.some((c) => c.method === 'editUserStarSubscription'), calls.some((c) => JSON.stringify(c.reply_markup || '').includes('?s=plus'))], [425, false, true]);
const shift = (d) => db.prepare('UPDATE plus_payments SET created_at = created_at - ?1, expires_at = expires_at - ?1 WHERE tg_id = 4').run(d * D);
shift(30);
check('the renewal goes through with a gift waiting', await checkout(4, 'plus:month:100', 100), true);
await pay(user(4, 'Гена'), 'plus:month:100', 100, 's2', { is_recurring: true, subscription_expiration_date: t + 30 * D });
check('no gifted day is lost to it', await days(4), 425);
shift(40);
await bot.recomputePlus(env, 4);
check('a lapsed subscription does not count as running', [(await api(4, {})).renews, await days(4)], [false, 385]);

// Months alone, as before: the end is Telegram's.
await bot.plusRecord(env, { charge: 'm1', tgId: 3, kind: 'month', stars: 100, expires: t + 1 * D, date: t - 29 * D });
await bot.plusRecord(env, { charge: 'm2', tgId: 3, kind: 'month', stars: 100, expires: t + 31 * D, date: t, renewal: true });
check('an early renewal', await days(3), 31);
await pay(user(3, 'Вика'), 'plus:year:250', 250, 'y1');
check('a year after months', await days(3), 396);

// Forever, two years, English.
await bot.plusRecord(env, { charge: 'gift:5', tgId: 5, kind: 'gift', stars: 0, date: t });
check('forever needs no gift', Boolean((await api(1, { giftTo: 5 })).gift.problem), true);
db.prepare("DELETE FROM plus_payments WHERE tg_id = 5").run(); await bot.recomputePlus(env, 5);
answer = (method, body) => method === 'sendMessage' && body.chat_id === 5 ? { ok: false, error_code: 403 } : null;
calls = [];
await pay(user(1), 'plusgift:year:250:5', 250, 'g6');
check('English for the recipient, and the giver hears they were not told', [sentTo(5)[0].includes('You were given'), sentTo(1)[0].includes('не смог')], [true, true]);
answer = null;
for (const c of ['g7', 'g8']) await pay(user(1), 'plusgift:year:250:5', 250, c);
check('no more than two years ahead', [Boolean((await api(1, { giftTo: 5 })).gift.problem), await checkout(1, 'plusgift:month:100:5', 100)], [true, false]);

// A payment Telegram's update of which was lost, and a refund made elsewhere.
connect(6, 'Ева'); connect(7, 'Жора');
const history = [
  { id: 'l1', amount: 100, date: t - D, source: { type: 'user', user: user(6, 'Ева'), invoice_payload: 'plusgift:month:100:7' } },
  { id: 'l1', amount: 100, date: t, receiver: { type: 'user', user: user(6, 'Ева') } }];
answer = (method, body) => method === 'getStarTransactions' ? { ok: true, result: { transactions: history.slice(0, 1).slice(body.offset) } } : null;
await bot.plusReconcile(env);
check('a lost payment goes to the recipient', [await days(7), await bot.plusRow(env, 6)], [29, null]);
answer = (method, body) => method === 'getStarTransactions' ? { ok: true, result: { transactions: history.slice(body.offset) } } : null;
await bot.plusReconcile(env);
answer = null;
check('a refund elsewhere takes it back', (await bot.plusRow(env, 7)).until, 0);

// A year over a running month, written down by the hourly check before the bot's message: the month is stopped, and both hear
// of it, once.
connect(20, 'Ира'); connect(21, 'Лев'); connect(22, 'Оля');
const first = (n) => ({ is_recurring: true, is_first_recurring: true, subscription_expiration_date: t + n * D });
const stops = () => calls.filter((c) => c.method === 'editUserStarSubscription').map((c) => c.telegram_payment_charge_id);
const hourly = async () => { const work = []; await bot.default.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 9) }, env, { waitUntil: (p) => work.push(p) }); await Promise.all(work); };
const lost = (list) => { db.prepare("DELETE FROM kv WHERE key = 'plus_tx_offset'").run(); return (method, body) => method === 'getStarTransactions' ? { ok: true, result: { transactions: list.slice(body.offset) } } : null; };
await pay(user(20, 'Ира'), 'plus:month:100', 100, 'i1', first(20));
answer = lost([{ id: 'i2', amount: 250, date: t, source: { type: 'user', user: user(20, 'Ира'), invoice_payload: 'plus:year:250' } }]);
calls = [];
await hourly();
check('the month is stopped, both are told', [stops(), sentTo(20).length, sentTo(bot.ADMIN_ID).filter((x) => x.includes('12 месяцев')).length], [['i1'], 1, 1]);
answer = null; calls = [];
await pay(user(20, 'Ира'), 'plus:year:250', 250, 'i2');
check('the message that comes late says nothing more', calls.length, 0);
answer = lost([{ id: 'i3', amount: 250, date: t - 10 * D, source: { type: 'user', user: user(21, 'Лев'), invoice_payload: 'plus:year:250' } }]);
calls = [];
await hourly();
check('an old payment is written down quietly', [await days(21), sentTo(21).length], [355, 0]);

// An attempt that died after the record.
await pay(user(22, 'Оля'), 'plus:month:100', 100, 'o1', first(20));
await bot.plusRecord(env, { charge: 'o2', tgId: 22, kind: 'year', stars: 250, date: t });
answer = null; calls = [];
await pay(user(22, 'Оля'), 'plus:year:250', 250, 'o2');
check('a repeated message still stops the month', stops(), ['o1']);

// Telegram does not stop it: the server asks every hour, also after the data is deleted, and touches no other subscription.
connect(23, 'Юра');
await pay(user(23, 'Юра'), 'plus:month:100', 100, 'u1', first(20));
answer = (method) => { if (method === 'editUserStarSubscription') throw new Error('network'); return null; };
const deleted = await bot.default.fetch(new Request('https://bot.test/api/delete', { method: 'POST', headers: { authorization: `Bearer ${token(23)}` }, body: '{}' }), env, {});
check('deleted, and the app hears that Plus still renews', [await deleted.json(), db.prepare("SELECT stop_wanted FROM plus_payments WHERE charge_id = 'u1'").get().stop_wanted], [{ ok: true, renewalPending: true }, 1]);
await hourly();
await bot.plusRecord(env, { charge: 'u2', tgId: 23, kind: 'month', stars: 100, expires: t + 30 * D, date: t + 60 });
answer = null; calls = [];
await hourly();
check('the next hour it is off, the later one stays', [stops(), db.prepare("SELECT charge_id, canceled, stop_wanted FROM plus_payments WHERE tg_id = 23 ORDER BY charge_id").all().map((x) => [x.canceled, x.stop_wanted])], [['u1'], [[1, 0], [0, 0]]]);
calls = [];
await hourly();
check('and no more', stops(), []);
connect(24, 'Ян');
check('nothing to stop: nothing is said', await (await bot.default.fetch(new Request('https://bot.test/api/delete', { method: 'POST', headers: { authorization: `Bearer ${token(24)}` }, body: '{}' }), env, {})).json(), { ok: true });

// A late repeat about a refunded year does not stop the month bought after it.
connect(25, 'Зоя');
await pay(user(25, 'Зоя'), 'plus:year:250', 250, 'year251');
db.prepare("UPDATE plus_payments SET refunded = 2 WHERE charge_id = 'year251'").run();
await bot.plusRecord(env, { charge: 'year252', tgId: 25, kind: 'month', stars: 100, expires: t + 30 * D, date: t + 60 });
calls = [];
await pay(user(25, 'Зоя'), 'plus:year:250', 250, 'year251');
check('a repeat about an older year leaves the newer month', stops(), []);

// Many lost payments, a broadcast and subscriptions to stop in one run: under Telegram's 50 requests, and all are told in time.
const many = Array.from({ length: 20 }, (_, i) => ({ id: `many${i}`, amount: 250, date: t, source: { type: 'user', user: user(300 + i), invoice_payload: 'plus:year:250' } }));
for (let i = 0; i < 20; i++) {
  await bot.plusRecord(env, { charge: `manyold${i}`, tgId: 300 + i, kind: 'month', stars: 100, expires: t + 20 * D, date: t - 10 * D });
  await bot.plusRecord(env, { charge: `wanted${i}`, tgId: 400 + i, kind: 'month', stars: 100, expires: t + 20 * D, date: t - 10 * D });
  db.prepare('UPDATE plus_payments SET stop_wanted = 1 WHERE charge_id = ?').run(`wanted${i}`);
  db.prepare('INSERT INTO broadcast_queue (broadcast_id, chat_id, from_chat, msg_id, created_at) VALUES (0, ?, 1, 1, ?)').run(500 + i, t);
}
answer = lost(many);
const requests = [], thanked = new Set();
for (let i = 0; i < 6; i++) {
  calls = [];
  await hourly();
  requests.push(calls.length);
  for (const c of calls) if (c.method === 'sendMessage' && c.chat_id >= 300 && c.chat_id < 320) thanked.add(c.chat_id);
}
check('never 50 requests, nobody forgotten', [Math.max(...requests) < 50, thanked.size, db.prepare("SELECT COUNT(*) AS c FROM plus_payments WHERE charge_id LIKE 'many%' AND kind = 'year'").get().c, db.prepare("SELECT COUNT(*) AS c FROM plus_payments WHERE canceled = 0 AND (charge_id LIKE 'manyold%' OR charge_id LIKE 'wanted%')").get().c], [true, 20, 20, 0]);
answer = null;

// No full reads where an account or a broadcast is looked up.
const plan = (sql) => db.prepare(`EXPLAIN QUERY PLAN ${sql}`).all().map((x) => x.detail).join(' | ');
check('indexes', [
  `SELECT 1 FROM plus_payments WHERE ${bot.PLUS_PAYER} = ?1 AND refunded = 2`, 'DELETE FROM restore_requests WHERE owner_id = 1 OR friend_id = 1',
  'SELECT COUNT(*) FROM broadcast_queue WHERE broadcast_id = 1', 'SELECT COUNT(*) FROM feedback WHERE verified = 0 AND created_at > 1', 'DELETE FROM visual_gift_taken WHERE from_id = 1',
].map((sql) => /SCAN/.test(plan(sql))), [false, false, false, false, false]);

// Sales off: no new gifts, and the old ones run.
db.prepare("UPDATE kv SET value = '' WHERE key = 'plus_sales'").run();
check('sales off', [Boolean((await api(1, { giftTo: 6 })).gift.problem), await checkout(1, 'plusgift:month:100:6', 100), await days(2) > 0], [true, false, true]);

console.log(failed ? `\n${failed} FAILED` : '\nall passed');
process.exit(failed ? 1 : 0);
