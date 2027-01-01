// Polyfills for the parts of the Workers runtime the bot uses, then the scenarios.
function call(req) {
  print('@@' + JSON.stringify(req));
  return JSON.parse(readline());
}
globalThis.TextEncoder = class {
  encode(s) {
    const bytes = [];
    for (const ch of unescape(encodeURIComponent(s))) bytes.push(ch.charCodeAt(0));
    return new Uint8Array(bytes);
  }
};
const fakeCrypto = { getRandomValues: (a) => a.fill(7), subtle: { digest: async (_alg, data) => {
  const hex = call({ op: 'sha256', bytes: Array.from(data) });
  const out = new Uint8Array(32);
  for (let i = 0; i < 32; i++) out[i] = parseInt(hex.substr(i * 2, 2), 16);
  return out.buffer;
},
  importKey: async (_f, keyBytes) => Array.from(keyBytes),
  sign: async (_alg, key, data) => new Uint8Array(call({ op: 'hmac', key, bytes: Array.from(data) })).buffer,
} };
Object.defineProperty(globalThis, 'crypto', { value: fakeCrypto, configurable: true, writable: true });   // Node's own is read-only
globalThis.URLSearchParams = class {
  constructor(s) {
    this.list = s.split('&').filter(Boolean).map((p) => {
      const i = p.indexOf('=');
      const dec = (x) => decodeURIComponent(x.replace(/\+/g, ' '));
      return i < 0 ? [dec(p), ''] : [dec(p.slice(0, i)), dec(p.slice(i + 1))];
    });
  }
  get(k) { const e = this.list.find((x) => x[0] === k); return e ? e[1] : null; }
  [Symbol.iterator]() { return this.list[Symbol.iterator](); }
};
globalThis.URL = class {
  constructor(u) {
    const m = u.match(/^(https?:\/\/[^/]+)(\/[^?]*)?/);
    this.origin = m[1];
    this.pathname = m[2] || '/';
  }
};
globalThis.Response = class {
  constructor(body, init = {}) {
    this.body = body;
    this.status = init.status || 200;
    this.headers = init.headers || {};
  }
};
// What a file's request to Telegram is built through: here the parts written, joined.
globalThis.FixedLengthStream = class {
  constructor(length) {
    const bytes = [];
    this.readable = { length, bytes, text: () => decodeURIComponent(escape(String.fromCharCode(...bytes))) };
    this.writable = { getWriter: () => ({ write: async (part) => { bytes.push(...part); }, close: async () => { bytes.closed = true; }, releaseLock: () => {} }) };
  }
};
globalThis.btoa = globalThis.btoa || ((s) => s);
const sent = [];
let nextMessageId = 1000;
// A chat whose copyMessage answers 429 (Telegram's rate limit), for the broadcast drain.
let rateLimitedChat = null;
// The bot's Stars history (getStarTransactions), oldest first.
let starHistory = [];
globalThis.fetch = async (url, init) => {
  if (url.startsWith('https://api.github.com/')) {
    const week = new Date(Date.now() - 86400000).toISOString(), old = '2025-01-01T00:00:00Z';
    return { ok: true, json: async () => (url.includes('page=1') ? [
      { tag_name: 'v13.2.2', name: 'AstraGram 1.0.2', published_at: week, assets: [{ name: 'a.ipa', download_count: 7 }, { name: 'x.txt', download_count: 99 }] },
      { tag_name: 'v13.2.1', name: 'AstraGram 1.0.1', published_at: old, assets: [{ name: 'a.ipa', download_count: 5 }] },
      { tag_name: 'v13.2.0', draft: true, name: 'draft', published_at: week, assets: [] },
    ] : []) };
  }
  if (init.body && init.body.text) {   // a file (tgFile): its fields by name, the file as {name, data}
    await new Promise((done) => { let n = 0; const tick = () => (init.body.bytes.closed || ++n > 50 ? done() : Promise.resolve().then(tick)); tick(); });
    const raw = init.body.text(), form = { whole: init.body.bytes.length === init.body.length };
    for (const part of raw.split('--' + init.headers['content-type'].split('boundary=')[1]).slice(1, -1)) {
      const [head, ...data] = part.split('\r\n\r\n'), name = head.match(/ name="([^"]*)"/)[1], file = head.match(/filename="([^"]*)"/);
      form[name] = file ? { name: file[1], data: data.join('\r\n\r\n').slice(0, -2) } : data.join('\r\n\r\n').slice(0, -2);
    }
    sent.push({ method: url.split('/').pop(), ...form });
    return { json: async () => ({ ok: true, result: { message_id: nextMessageId++ } }) };
  }
  const body = JSON.parse(init.body);
  if (url.endsWith('/getChat')) return { json: async () => ({ ok: true, result: { id: body.chat_id, first_name: 'Из', last_name: 'Телеграма', username: 'tg' + body.chat_id } }) };
  sent.push({ method: url.split('/').pop(), ...body });
  if (url.endsWith('/getStarTransactions')) return { json: async () => ({ ok: true, result: { transactions: starHistory.slice(body.offset, body.offset + body.limit) } }) };
  if (url.endsWith('/createInvoiceLink')) return { json: async () => ({ ok: true, result: 'https://t.me/$invoice' }) };
  if (url.endsWith('/createForumTopic')) return { json: async () => ({ ok: true, result: { message_thread_id: 500 + sent.length } }) };
  if (url.endsWith('/copyMessage') && body.chat_id === rateLimitedChat) return { json: async () => ({ ok: false, error_code: 429 }) };
  if (url.endsWith('/copyMessage')) return { json: async () => ({ ok: true, result: { message_id: nextMessageId++ } }) };
  if (url.endsWith('/sendMessage') || url.endsWith('/forwardMessage')) return { json: async () => ({ ok: true, result: { message_id: nextMessageId++ } }) };
  return { json: async () => ({ ok: true, result: {} }) };
};
// Trips to the database and the statements in them.
let trips = 0, statements = 0;
function counted(n, req) {
  trips++;
  statements += n;
  return call(req);
}
function statement(sql, args) {
  return {
    sql, args,
    bind: (...a) => statement(sql, a),
    first: async () => counted(1, { op: 'first', sql, args }),
    all: async () => counted(1, { op: 'all', sql, args }),
    run: async () => counted(1, { op: 'run', sql, args }),
  };
}
const env = { BOT_TOKEN: 'x', DB: {
  prepare: (sql) => statement(sql, []),
  batch: async (list) => counted(list.length, { op: 'batch', statements: list.map((s) => ({ sql: s.sql, args: s.args })) }),
} };

import worker from './worker.mjs';

const TOKENS = { A: 'a'.repeat(48), B: 'b'.repeat(48), C: 'c'.repeat(48) };
async function sync(device, body) {
  call({ op: 'reset' });
  const request = {
    url: 'https://bot.example/api/sync', method: 'POST',
    headers: { get: (k) => (k === 'authorization' ? 'Bearer ' + TOKENS[device] : null) },
    json: async () => body,
  };
  const response = await worker.fetch(request, env);
  return { status: response.status, body: JSON.parse(response.body) };
}
const pair = (friend, startDay) => ({ friend, count: 1, mine: 3, theirs: 3, todayDone: true, restoresLeft: 5, lostCount: 0, day: 20420, ...(startDay === undefined ? {} : { startDay }) });
const q = (sql, args = []) => call({ op: 'query', sql, args });
let failures = 0;
function check(name, actual, expected) {
  const a = JSON.stringify(actual), e = JSON.stringify(expected);
  if (a === e) print('ok   ' + name);
  else { failures++; print('FAIL ' + name + '\n     got      ' + a + '\n     expected ' + e); }
}
const friends = (rows) => rows.map((r) => r.friend_id).sort((x, y) => x - y);
const streaks = (r) => (r.body.streaks || []).map((s) => s.friend + ':' + s.startDay).sort();

(async () => {
  // 1. An old (version 1) phone: its numbers go in, no shared list.
  let r = await sync('A', { pairs: [pair(1)] });
  check('v1 sync accepted', r.status, 200);
  check('v1 reply has no list', r.body.streaks, undefined);
  check('v1 pair stored', friends(q('SELECT friend_id FROM pairs')), [1]);

  // 2. The phone updates: its streaks become the account's list.
  r = await sync('A', { v: 2, pairs: [pair(1, 20400), pair(2, 20405)] });
  check('phone v2 list', streaks(r), ['1:20400', '2:20405']);

  // 3. The simulator starts a streak with 3: it gets the phone's streaks too; the phone's numbers stay.
  r = await sync('B', { v: 2, starts: [{ friend: 3, startDay: 20410 }], pairs: [pair(3, 20410)] });
  check('second device gets every streak', streaks(r), ['1:20400', '2:20405', '3:20410']);
  check('second device keeps the phone numbers', friends(q('SELECT friend_id FROM pairs')), [1, 2, 3]);

  // 4. The phone turns 2 off.
  r = await sync('A', { v: 2, stops: [2], pairs: [pair(1, 20400), pair(3, 20410)] });
  check('stop reported', r.body.stopped, [2]);
  check('stopped streak left the list', streaks(r), ['1:20400', '3:20410']);
  check('stopped numbers removed', friends(q('SELECT friend_id FROM pairs')), [1, 3]);

  // 5. The simulator has not heard: its stale copy of 2 does not bring it back.
  r = await sync('B', { v: 2, pairs: [pair(1, 20400), pair(2, 20405), pair(3, 20410)] });
  check('stale copy stays off', streaks(r), ['1:20400', '3:20410']);
  check('stale copy told to stop', r.body.stopped, [2]);
  check('stale numbers not stored', friends(q('SELECT friend_id FROM pairs')), [1, 3]);

  // 6. Starting 2 again (on any device) brings it back with its new start day.
  r = await sync('B', { v: 2, starts: [{ friend: 2, startDay: 20420 }], pairs: [pair(2, 20420)] });
  check('restart', streaks(r), ['1:20400', '2:20420', '3:20410']);
  check('restart clears the stop', r.body.stopped, []);

  // 7. A pair keeps the list's start day: the first device to report it decides.
  r = await sync('A', { v: 2, pairs: [pair(1, 20399)] });
  check('start day not overwritten by a pair', streaks(r).filter((s) => s.startsWith('1:')), ['1:20400']);

  // 7b. A device with less history counts a shorter streak the same day: the longer one stays; a new day takes the new.
  await sync('A', { v: 2, pairs: [{ ...pair(1, 20400), count: 12, mine: 1, theirs: 0, todayDone: false, day: 20421 }] });
  await sync('B', { v: 2, pairs: [{ ...pair(1, 20400), count: 2, mine: 0, theirs: 3, todayDone: false, day: 20421 }] });
  let row = q('SELECT count, mine, theirs, today_done FROM pairs WHERE owner_id = 100 AND friend_id = 1')[0];
  check('same day keeps longer streak and most messages', [row.count, row.mine, row.theirs, row.today_done], [12, 1, 3, 0]);
  await sync('B', { v: 2, pairs: [{ ...pair(1, 20400), count: 0, mine: 0, theirs: 0, todayDone: false, day: 20422 }] });
  row = q('SELECT count, mine, theirs, day FROM pairs WHERE owner_id = 100 AND friend_id = 1')[0];
  check('new day takes new numbers', [row.count, row.mine, row.theirs, row.day], [0, 0, 0, 20422]);

  // 8. Another account sees nothing of this one; own ID and junk are ignored.
  r = await sync('C', { v: 2, starts: [{ friend: 200, startDay: 1 }, { friend: 'x', startDay: 1 }], stops: [-5], pairs: [] });
  check('other account isolated', streaks(r), []);

  // 9. An old app syncing again only trims the numbers, never the list.
  q('UPDATE pairs SET updated_at = updated_at - 10');
  r = await sync('A', { pairs: [pair(1)] });
  check('v1 trims numbers', friends(q('SELECT friend_id FROM pairs WHERE owner_id = 100')), [1]);
  check('v1 leaves list', friends(q('SELECT friend_id FROM streak_list WHERE owner_id = 100 AND stopped = 0')), [1, 2, 3]);

  // 9b. Visual gifts: an account stores its list; another app gets it only for IDs it asks about.
  const gifts = async (device, body) => {
    const request = {
      url: 'https://bot.example/api/gifts', method: 'POST',
      headers: { get: (k) => (k === 'authorization' ? 'Bearer ' + TOKENS[device] : null) },
      json: async () => body,
    };
    const response = await worker.fetch(request, env);
    return { status: response.status, body: JSON.parse(response.body) };
  };
  r = await gifts('A', { gifts: ['5170145012310081615', '5170145012310081615', 'x', 6028601630662853006], check: [] });
  check('gifts stored, deduplicated, junk and rounded numbers dropped', r.body.mine, ['5170145012310081615']);
  r = await gifts('A', { gifts: ['5170145012310081615', '6028601630662853006'], check: [] });
  check('64-bit ids kept exactly as strings', r.body.mine, ['5170145012310081615', '6028601630662853006']);
  r = await gifts('C', { check: [100, 999] });
  check('other app sees the list of a checked id', r.body.users, { 100: ['5170145012310081615', '6028601630662853006'] });
  r = await gifts('C', { check: [999] });
  check('unchecked ids are not handed out', r.body.users, {});
  r = await gifts('C', { gifts: [] , check: [100] });
  check('empty list clears own gifts', r.body.mine, []);

  // 9b2. One own gift put on or taken off: a device with an old list takes nothing off.
  const stored = (id) => q('SELECT gifts FROM visual_gifts WHERE tg_id = ?', [id]).map((x) => x.gifts);
  r = await gifts('B', { own: { add: '71' }, check: [] });
  check('own: added at the end, the rest stays', [r.body.api, r.body.own, r.body.mine], [2, { add: '71', changed: true }, ['5170145012310081615', '6028601630662853006', '71']]);
  check('own: stored as the apps send it', stored(100), ['["5170145012310081615","6028601630662853006","71"]']);
  r = await gifts('B', { own: { add: '71' }, check: [] });
  check('own: a repeat adds nothing', [r.status, r.body.own, r.body.mine.length], [200, { add: '71', changed: false }, 3]);
  r = await gifts('A', { own: { add: '72' }, upgrade: { ref: 'o72', model: 'M', pattern: 'P', backdrop: 'B' }, wear: { ref: 'o72' }, meta: [{ ref: 'o71', pinned: true }], check: [] });
  check('own: bought and upgraded in one request', [r.body.mine.slice(2), r.body.mineMeta[72].u.m, r.body.worn[100].ref], [['71', '72'], 'M', 'o72']);
  r = await gifts('B', { own: { remove: '72' }, check: [] });
  check('own: one off, with what was set on it alone', [r.body.own, r.body.mine, r.body.mineMeta[71].pin > 0, r.body.worn[100], q("SELECT ref FROM visual_gift_meta WHERE tg_id = 100").map((x) => x.ref)],
    [{ remove: '72', changed: true }, ['5170145012310081615', '6028601630662853006', '71'], true, undefined, ['o71']]);
  r = await gifts('B', { own: { remove: '72' }, check: [] });
  check('own: a repeat takes nothing', [r.status, r.body.own.changed, r.body.mine.length], [200, false, 3]);
  for (const bad of [{}, { add: 'x' }, { add: 6028601630662853006 }, { add: '1', remove: '2' }, { add: '' }]) check(`own: bad ${JSON.stringify(bad)}`, (await gifts('B', { own: bad, check: [] })).status, 400);
  await gifts('C', { own: { add: '5' }, check: [] });
  r = await gifts('C', { own: { remove: '5' }, check: [] });
  check('own: first and last', [r.body.mine, stored(200)], [[], []]);
  await gifts('C', { gifts: Array.from({ length: 100 }, (_, i) => String(1000 + i)), check: [] });
  r = await gifts('C', { own: { add: '5' }, check: [] });
  check('own: a full list', [r.status, r.body.error, (await gifts('C', { own: { add: '1000' }, check: [] })).status], [429, 'too many gifts', 200]);
  await gifts('C', { gifts: [], check: [] });
  await gifts('A', { own: { remove: '71' }, check: [] });

  // 9c. Free gifts: A (100) gives C (200) a gift; C and anyone asking about 200 see it with the sender; C can take it off.
  r = await gifts('A', { send: { to: 200, gift: '5170145012310081615' }, check: [] });
  check('gift sent', typeof r.body.sent, 'number');
  const sentId = r.body.sent;
  r = await gifts('A', { send: { to: 100, gift: '5170145012310081615' }, check: [] });
  check('a gift bought for oneself', typeof r.body.sent, 'number');
  await gifts('A', { hide: [r.body.sent], check: [] });
  r = await gifts('A', { send: { to: 200, gift: 'x' } });
  check('no junk gift id', r.status, 400);
  r = await gifts('C', { check: [] });
  check('recipient sees own received gift', r.body.mineReceived.map((g) => [g.gift, g.from]), [['5170145012310081615', 100]]);
  r = await gifts('B', { check: [200] });
  check('others see received gifts of a checked id', r.body.received[200].map((g) => g.from), [100]);
  r = await gifts('A', { hide: [sentId], check: [200] });
  check('sender cannot take it off', r.body.received[200].length, 1);
  r = await gifts('C', { hide: [sentId], check: [] });
  check('recipient takes it off', r.body.mineReceived, []);
  // 9c2. The giver takes a gift back; nobody else can, and not once it is upgraded.
  r = await gifts('A', { send: { to: 200, gift: '31', text: 'hi', anonymous: true }, check: [200] });
  const backId = r.body.sent;
  check('the giver learns the gift can be taken back', r.body.received[200].map((g) => [g.id, g.from, g.back]), [[backId, 0, true]]);
  r = await gifts('C', { check: [] });
  check('the recipient is not offered that', r.body.mineReceived.map((g) => g.back), [undefined]);
  r = await gifts('C', { takeBack: backId, check: [] });
  check('the recipient cannot take back what was given to them', [r.status, r.body.error], [400, 'no such gift']);
  q(`UPDATE visual_gift_received SET from_id = 300 WHERE id = ${backId}`);
  r = await gifts('A', { takeBack: backId, check: [200] });
  check('nor can someone who did not give it', r.status, 400);
  r = await gifts('A', { check: [200] });
  check('a gift of someone else is not offered, and is still there', r.body.received[200].map((g) => [g.id, g.back]), [[backId, undefined]]);
  q(`UPDATE visual_gift_received SET from_id = 100 WHERE id = ${backId}`);
  await gifts('C', { wear: { ref: `r${backId}` }, meta: [{ ref: `r${backId}`, pinned: true }], check: [] });
  for (const bad of ['x', 0, -1, null, {}, backId + 1000]) {
    r = await gifts('A', { takeBack: bad, check: [] });
    check(`junk is not taken back (${JSON.stringify(bad)})`, r.status, 400);
  }
  r = await gifts('A', { takeBack: backId, check: [200] });
  check('the giver takes it back', [r.status, r.body.takenBack, r.body.received[200], r.body.worn[200]], [200, backId, undefined, undefined]);
  check('nothing is left of it', [q(`SELECT * FROM visual_gift_meta WHERE ref = 'r${backId}'`), q(`SELECT * FROM visual_gift_worn WHERE ref = 'r${backId}'`)], [[], []]);
  r = await gifts('A', { takeBack: backId, check: [] });
  check('only once', r.status, 400);
  r = await gifts('A', { takeBack: backId, takeBackAgain: true, check: [] });
  check('asked again after a lost answer: it is taken', [r.status, r.body.takenBack], [200, backId]);
  check('not for anybody else', (await gifts('C', { takeBack: backId, takeBackAgain: true, check: [] })).status, 400);
  check('nor for a gift never taken back', (await gifts('A', { takeBack: backId + 1000, takeBackAgain: true, check: [] })).status, 400);
  check('the daily quota stays used', q('SELECT COUNT(*) AS c FROM visual_gift_sends WHERE from_id = 100')[0].c, 2);
  r = await gifts('A', { send: { to: 200, gift: '31' }, check: [] });
  const keptId = r.body.sent;
  await gifts('C', { upgrade: { ref: `r${keptId}`, model: 'M', pattern: 'P', backdrop: 'B' }, check: [] });
  r = await gifts('A', { takeBack: keptId, check: [] });
  check('an upgraded gift stays', [r.status, r.body.error], [409, 'upgraded']);
  check('also when asked again', [(await gifts('A', { takeBack: keptId, takeBackAgain: true, check: [] })).status, q('SELECT COUNT(*) AS c FROM visual_gift_taken')[0].c], [409, 1]);
  r = await gifts('A', { check: [200] });
  check('and is not offered', r.body.received[200].map((g) => [g.id, g.back]), [[keptId, undefined]]);
  await gifts('C', { hide: [keptId], check: [] });
  r = await gifts('A', { send: { to: 100, gift: '31' }, check: [] });
  const boughtId = r.body.sent;
  r = await gifts('A', { takeBack: boughtId, check: [] });
  check('a gift bought for oneself is not taken back', r.status, 400);
  await gifts('A', { hide: [boughtId], check: [] });
  q('DELETE FROM visual_gift_sends WHERE from_id = 100');
  q('INSERT INTO visual_gift_sends (from_id, created_at) VALUES (100, ' + Math.floor(Date.now() / 1000) + ')');
  // One sender keeps at most 10 gifts on one profile; the day's other 10 go to someone else.
  for (let i = 0; i < 10; i++) await gifts('A', { send: { to: 200, gift: '1' } });
  r = await gifts('A', { send: { to: 200, gift: '1' } });
  check('at most 10 from one sender on one profile', [r.status, r.body.error], [429, 'too many gifts there']);
  for (let i = 0; i < 9; i++) await gifts('A', { send: { to: 201, gift: '1' } });
  r = await gifts('A', { send: { to: 202, gift: '1' } });
  check('daily limit', [r.status, r.body.error], [429, 'too many gifts today']);
  // The recipient taking gifts off does not give the sender new ones.
  const given = q('SELECT id FROM visual_gift_received WHERE from_id = 100').map((x) => x.id);
  await gifts('C', { hide: given, check: [] });
  r = await gifts('A', { send: { to: 200, gift: '1' } });
  check('hiding does not reset the daily limit', r.status, 429);
  // Passing a gift on counts too, an own gift put on from the shop just before included.
  r = await gifts('A', { gifts: ['55'], transfer: { ref: 'o55', to: 200 }, check: [] });
  check('a transfer counts against the daily limit', r.status, 429);
  // A new day.
  q('DELETE FROM visual_gift_sends');

  // 9d. Feedback and donations (no streak-bot link needed).
  const post = async (path, body, headers = {}) => {
    const response = await worker.fetch({
      url: 'https://bot.example' + path, method: 'POST',
      headers: { get: (k) => headers[k] || null },
      json: async () => body,
    }, env);
    return { status: response.status, body: JSON.parse(response.body) };
  };
  sent.length = 0;
  r = await post('/api/feedback', { kind: 'bug', text: 'Crash when opening the gift shop', version: '1.0.27', os: 'iOS 26.3' }, { 'cf-connecting-ip': '1.2.3.4' });
  check('anonymous feedback accepted', r.body.ok, true);
  check('admin gets the report', sent.some((m) => m.method === 'sendMessage' && /Ошибка/.test(m.text) && /аноним/.test(m.text)), true);
  r = await post('/api/feedback', { kind: 'idea', text: 'Dark theme for the shop', userId: 200, name: 'C' }, { 'cf-connecting-ip': '1.2.3.4', authorization: 'Bearer ' + TOKENS.C });
  check('verified sender named', sent.some((m) => /Идея/.test(m.text) && /id 200\)/.test(m.text)), true);
  check('reply mapping kept', q('SELECT user_id FROM support ORDER BY admin_msg_id DESC LIMIT 1')[0].user_id, 200);
  r = await post('/api/feedback', { kind: 'bug', text: 'x' }, { 'cf-connecting-ip': '1.2.3.4' });
  check('too short refused', r.status, 400);
  for (let i = 0; i < 3; i++) await post('/api/feedback', { kind: 'bug', text: 'again ' + i }, { 'cf-connecting-ip': '1.2.3.4' });
  r = await post('/api/feedback', { kind: 'bug', text: 'one too many' }, { 'cf-connecting-ip': '1.2.3.4' });
  check('rate limited per address', r.status, 429);
  r = await post('/api/donate', { stars: 100 });
  check('donation link', r.body.link, 'https://t.me/$invoice');
  check('invoice in stars', sent.filter((m) => m.method === 'createInvoiceLink').map((m) => [m.currency, m.prices[0].amount, m.payload]), [['XTR', 100, 'donate:100']]);
  r = await post('/api/donate', { stars: 0 });
  check('bad amount refused', r.status, 400);

  // 9e. A day restored on one device (a request from the bot) reaches the account's other devices.
  q('DELETE FROM streak_list WHERE owner_id = 100 AND friend_id = 1');
  q('INSERT INTO streak_list (owner_id, friend_id, start_day, stopped, updated_at) VALUES (100, 1, 20400, 0, 1)');
  await sync('A', { v: 2, pairs: [{ ...pair(1, 20400), restored: [20419, 20420, 99999, 1, 'x'] }] });
  r = await sync('B', { v: 2, pairs: [pair(1, 20400)] });
  check('restored days shared', (r.body.restored || []).filter((x) => x.friend === 1).map((x) => x.day).sort(), [20419]);

  // 9f. Linking with Telegram's signed web-app data: no message to the bot.
  const D = 'd'.repeat(48);
  const login = (initData, token = D) => post('/api/login', { initData }, { authorization: 'Bearer ' + token });
  r = await login(call({ op: 'webappdata', id: 300 }));
  check('signed login links', [r.status, r.body.id], [200, 300]);
  check('owner row for the new token', q('SELECT tg_id FROM owners WHERE token_hash = ?', [call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode(D)) })])[0].tg_id, 300);
  r = await login(call({ op: 'webappdata', id: 300, forge: 100 }), 'e'.repeat(48));
  check('changed user refused', r.status, 403);
  r = await login(call({ op: 'webappdata', id: 300, age: 3600 }), 'e'.repeat(48));
  check('old data refused', r.status, 403);
  r = await login('hash=00&user=1', 'e'.repeat(48));
  check('junk refused', r.status, 403);

  // 9g. The admin's group with topics becomes the inbox: reports go to their topics, a reply there reaches the author.
  const WEBHOOK = call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode('x:webhook')) }).slice(0, 48);
  const update = async (message) => worker.fetch({ url: 'https://bot.example/tg', method: 'POST',
    headers: { get: (k) => (k === 'x-telegram-bot-api-secret-token' ? WEBHOOK : null) }, json: async () => ({ update_id: 1, message }) }, env);
  const GROUP = -1001234;
  const admin = { id: 800000000 + 80000000 + 7000000 + 825713, first_name: 'Admin', language_code: 'ru' };
  sent.length = 0;
  await update({ message_id: 1, from: { id: 5, first_name: 'X' }, chat: { id: GROUP, type: 'supergroup', is_forum: true }, text: '/inbox' });
  check('only the admin sets the inbox', sent.filter((m) => m.method === 'createForumTopic').length, 0);
  await update({ message_id: 2, from: admin, chat: { id: GROUP, type: 'supergroup', is_forum: false }, text: '/inbox' });
  check('topics needed', sent.some((m) => m.chat_id === GROUP && /Темы/.test(m.text || '')), true);
  sent.length = 0;
  await update({ message_id: 3, from: admin, chat: { id: GROUP, type: 'supergroup', is_forum: true }, text: '/inbox@infoastragram_bot' });
  check('four topics made', sent.filter((m) => m.method === 'createForumTopic').map((m) => m.name), ['🐞 Ошибки', '💡 Идеи', '💛 Донаты', '💬 Поддержка']);
  const box = JSON.parse(q("SELECT value FROM kv WHERE key = 'inbox'")[0].value);
  check('inbox stored', box.chat, GROUP);
  sent.length = 0;
  await update({ message_id: 4, from: admin, chat: { id: GROUP, type: 'supergroup', is_forum: true }, text: '/inbox' });
  check('again: no new topics', sent.filter((m) => m.method === 'createForumTopic').length, 0);
  sent.length = 0;
  r = await post('/api/feedback', { kind: 'idea', text: 'Topics are nice', userId: 200 }, { 'cf-connecting-ip': '9.9.9.9', authorization: 'Bearer ' + TOKENS.C });
  const notice = sent.find((m) => m.method === 'sendMessage');
  check('idea goes to its topic', [notice.chat_id, notice.message_thread_id], [GROUP, box.idea]);
  const noticeId = nextMessageId - 1;
  sent.length = 0;
  await update({ message_id: 77, message_thread_id: box.idea, from: admin, chat: { id: GROUP, type: 'supergroup', is_forum: true }, text: 'Thanks!', reply_to_message: { message_id: noticeId } });
  check('reply in the group reaches the author', sent.filter((m) => m.method === 'copyMessage').map((m) => [m.chat_id, m.from_chat_id, m.message_id]), [[200, GROUP, 77]]);
  sent.length = 0;
  await update({ message_id: 78, from: admin, chat: { id: GROUP, type: 'supergroup', is_forum: true }, text: 'chatter' });
  check('other group messages ignored', sent.length, 0);
  sent.length = 0;
  await update({ message_id: 9, from: { id: 200, first_name: 'C', language_code: 'ru' }, chat: { id: 200, type: 'private' }, successful_payment: { currency: 'XTR', total_amount: 50, invoice_payload: 'donate:50' } });
  const donation = sent.find((m) => /Донат/.test(m.text || ''));
  check('donation goes to its topic', [donation.chat_id, donation.message_thread_id], [GROUP, box.donate]);
  q("DELETE FROM kv WHERE key = 'inbox'");

  // 9h. Gifts like Telegram's: a caption and an anonymous giver, pinning, hiding, upgrades with numbers, passing on, wearing.
  r = await gifts('C', { send: { to: 100, gift: '777', text: 'С днём рождения!', anonymous: true }, check: [] });
  const anonId = r.body.sent;
  r = await gifts('A', { check: [] });
  const mineAnon = r.body.mineReceived.find((g) => g.id === anonId);
  check('recipient sees the caption and the giver', [mineAnon.text, mineAnon.from, mineAnon.anon], ['С днём рождения!', 200, true]);
  r = await gifts('C', { check: [100] });
  const seenAnon = r.body.received[100].find((g) => g.id === anonId);
  check('others see the caption, not the anonymous giver', [seenAnon.text, seenAnon.from], ['С днём рождения!', 0]);
  r = await gifts('A', { gifts: ['5170145012310081615', '6028601630662853006'], meta: [{ ref: 'o5170145012310081615', pinned: true }, { ref: 'o6028601630662853006', hidden: true }, { ref: 'o42', pinned: true }], check: [] });
  check('owner sees pin and hidden', [r.body.mineMeta['5170145012310081615'].pin > 0, r.body.mineMeta['6028601630662853006'].hidden], [true, true]);
  check('a gift not on the profile is not pinned', q("SELECT COUNT(*) AS c FROM visual_gift_meta WHERE ref = 'o42'")[0].c, 0);
  r = await gifts('C', { check: [100] });
  check('a hidden gift is not handed out', r.body.users[100], ['5170145012310081615']);
  check('others see the pin', r.body.usersMeta[100]['5170145012310081615'].pin > 0, true);
  r = await gifts('A', { upgrade: { ref: `r${anonId}`, model: 'Blue Star', pattern: 'Moon', backdrop: 'Midnight' }, check: [] });
  check('upgrade numbered from 1', r.body.upgraded.u, { n: 1, m: 'Blue Star', p: 'Moon', b: 'Midnight' });
  r = await gifts('A', { upgrade: { ref: `r${anonId}`, model: 'Other', pattern: 'x', backdrop: 'y' }, check: [] });
  check('a gift is upgraded once', r.body.upgraded.u.m, 'Blue Star');
  r = await gifts('C', { send: { to: 100, gift: '777' }, check: [] });
  r = await gifts('A', { upgrade: { ref: `r${r.body.sent}`, model: 'M', pattern: 'P', backdrop: 'B' }, check: [] });
  check('the next one of the same gift is #2', r.body.upgraded.u.n, 2);
  r = await gifts('C', { upgrade: { ref: `r${anonId}`, model: 'M', pattern: 'P', backdrop: 'B' }, check: [] });
  check('nobody upgrades a gift that is not theirs', r.status, 400);
  r = await gifts('A', { wear: { ref: `r${anonId}` }, check: [] });
  check('worn by its owner', r.body.worn[100].u.n, 1);
  r = await gifts('C', { check: [100] });
  check('others see what is worn', [r.body.worn[100].gift, r.body.worn[100].u.m], ['777', 'Blue Star']);
  q('DELETE FROM visual_gift_sends');
  r = await gifts('B', { transfer: { ref: `r${anonId}`, to: 200 }, check: [] });
  check('an upgraded gift is not passed on', [r.status, r.body.error, q('SELECT COUNT(*) AS c FROM visual_gift_received WHERE id = ?', [anonId])[0].c, q('SELECT COUNT(*) AS c FROM visual_gift_sends')[0].c], [400, 'upgraded', 1, 0]);
  q("UPDATE visual_gift_meta SET unique_look = '' WHERE tg_id = 100 AND ref = ?", [`r${anonId}`]);
  r = await gifts('B', { transfer: { ref: `r${anonId}`, to: 200 }, check: [] });
  check('passed on', typeof r.body.transferred, 'number');
  check('taken off when passed on', r.body.worn[100], undefined);
  r = await gifts('C', { check: [] });
  const movedId = q('SELECT MAX(id) AS id FROM visual_gift_received WHERE to_id = 200')[0].id;
  const moved = r.body.mineReceived.find((g) => g.id === movedId);
  check('the new owner gets it from the one who passed it', [moved.from, moved.u, moved.text, moved.anon], [100, undefined, undefined, undefined]);
  r = await gifts('C', { gifts: ['9'], check: [] });
  r = await gifts('C', { transfer: { ref: 'o9', to: 100 }, check: [] });
  check('an own gift passed on leaves the list', r.body.mine, []);
  r = await gifts('A', { check: [] });
  check('and reaches the other profile', r.body.mineReceived.some((g) => g.id === r.body.mineReceived[0].id && g.gift === '9' && g.from === 200), true);
  r = await gifts('A', { wear: null, meta: [{ ref: 'o5170145012310081615', pinned: false }], check: [] });
  check('unpinned', r.body.mineMeta['5170145012310081615'], undefined);
  // The pinned gifts in a new order; a gift that is not pinned stays so.
  const own1 = 'o5170145012310081615', own2 = 'o6028601630662853006';
  await gifts('A', { meta: [{ ref: own2, hidden: false, pinned: true }], check: [] });
  await gifts('A', { pinOrder: [own2, own1, 'bad'], check: [] });
  check('ordering does not pin', q(`SELECT ref FROM visual_gift_meta WHERE tg_id = 100 AND pinned_at > 0`).map((x) => x.ref), [own2]);
  await gifts('A', { meta: [{ ref: own1, pinned: true }], check: [] });
  await gifts('A', { pinOrder: [own1, own2], check: [] });
  check('pins in the order asked for', q(`SELECT ref FROM visual_gift_meta WHERE tg_id = 100 AND pinned_at > 0 ORDER BY pinned_at`).map((x) => x.ref), [own1, own2]);
  await gifts('A', { pinOrder: [own2, own1], check: [] });
  check('and the other way round', q(`SELECT ref FROM visual_gift_meta WHERE tg_id = 100 AND pinned_at > 0 ORDER BY pinned_at`).map((x) => x.ref), [own2, own1]);
  await gifts('A', { meta: [{ ref: own1, pinned: false }, { ref: own2, pinned: false, hidden: true }], check: [] });

  // 9h2. Only the admin may set the number (or change an upgraded gift); anyone else gets the next number.
  r = await gifts('A', { upgrade: { ref: 'o5170145012310081615', model: 'Gold', pattern: 'Star', backdrop: 'Black', number: 7 }, check: [] });
  check('a non-admin cannot choose the number', [r.body.upgraded.u.m, r.body.upgraded.u.n === 7], ['Gold', false]);
  r = await gifts('A', { upgrade: { ref: 'o5170145012310081615', model: 'Silver', pattern: 'Star', backdrop: 'Black' }, check: [] });
  check('a non-admin cannot change an upgraded gift', r.body.upgraded.u.m, 'Gold');

  // 9h2b. An upgraded gift's owner picks its number while no other gift of the kind has it, and the count skips it.
  const goldRef = 'o5170145012310081615';
  r = await gifts('A', { number: { ref: goldRef, n: 777 }, check: [] });
  check('own number', [r.status, r.body.upgraded.u.n, r.body.upgraded.u.m, r.body.mineMeta['5170145012310081615'].u.n], [200, 777, 'Gold', 777]);
  for (const bad of [{ ref: goldRef, n: 0 }, { ref: goldRef, n: 1000001 }, { ref: 'o999', n: 5 }, { ref: goldRef }]) {
    check(`bad number ${JSON.stringify(bad)}`, (await gifts('A', { number: bad, check: [] })).status, 400);
  }
  await gifts('C', { gifts: ['5170145012310081615'], check: [] });
  check('not before the upgrade', (await gifts('C', { number: { ref: goldRef, n: 5 }, check: [] })).status, 400);
  q("UPDATE visual_gift_numbers SET next = 777 WHERE gift_id = '5170145012310081615'");
  r = await gifts('C', { upgrade: { ref: goldRef, model: 'M', pattern: 'P', backdrop: 'B' }, check: [] });
  check('the count skips a picked number', r.body.upgraded.u.n, 778);
  r = await gifts('C', { number: { ref: goldRef, n: 777 }, check: [] });
  check('a number somebody has is refused', [r.status, r.body.error], [409, 'number taken']);
  check('one own number again is fine', (await gifts('A', { number: { ref: goldRef, n: 777 }, check: [] })).status, 200);
  await gifts('C', { gifts: [], check: [] });

  // 9h2c. Play Gram: the server says who sent it, to its recipient only.
  // Before that: only somebody who shows AstraGram to everyone is said to have it.
  q('DELETE FROM badges WHERE tg_id = 200');
  for (const table of ['custom_profile', 'custom_rating', 'premium_look']) q(`DELETE FROM ${table} WHERE tg_id = 200`);
  check('gram: recipient not seen', (await gifts('A', { gramTo: 200, check: [] })).body.gramReaches, false);
  q('INSERT INTO badges (tg_id, updated_at) VALUES (200, ?)', [Math.floor(Date.now() / 1000)]);
  check('gram: recipient seen', (await gifts('A', { gramTo: 200, check: [] })).body.gramReaches, true);
  q('DELETE FROM badges WHERE tg_id = 200');
  check('gram: not asked', (await gifts('A', { check: [] })).body.gramReaches, undefined);
  r = await gifts('A', { gram: { to: 200, amount: '8555000000000' }, check: [] });
  const gramId = r.body.gram;
  check('gram sent', [r.status, gramId > 0, r.body.gramIn], [200, true, []]);
  r = await gifts('C', { check: [] });
  check('gram received', r.body.gramIn.map((x) => [x.id, x.from, x.amount]), [[gramId, 100, '8555000000000']]);
  for (const bad of [{ to: 100, amount: '5' }, { to: 200, amount: '0' }, { to: 200, amount: 5 }, { to: 200, amount: '-5' }, { amount: '5' }, { to: 200, amount: '1234567890123456789' }]) {
    check(`bad transfer ${JSON.stringify(bad)}`, (await gifts('A', { gram: bad, check: [] })).status, 400);
  }
  // With the app's own ID a repeat is the same transfer.
  const key = 'A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11';
  r = await gifts('A', { gram: { to: 201, amount: '5', key }, check: [] });
  const keyed = r.body.gram;
  check('gram: a repeat is the same one', [keyed > gramId, (await gifts('B', { gram: { to: 201, amount: '5', key }, check: [] })).body.gram === keyed, q('SELECT COUNT(*) AS c FROM gram_transfers WHERE to_id = 201')[0].c], [true, true, 1]);
  check('gram: the ID of another transfer', [(await gifts('A', { gram: { to: 201, amount: '6', key }, check: [] })).status, (await gifts('A', { gram: { to: 200, amount: '5', key }, check: [] })).status], [409, 409]);
  check('gram: a bad ID', [(await gifts('A', { gram: { to: 201, amount: '5', key: 'x' }, check: [] })).status, (await gifts('A', { gram: { to: 201, amount: '5', key: null }, check: [] })).status], [400, 400]);
  check('gram: somebody else\'s same ID is their own', (await gifts('C', { gram: { to: 201, amount: '5', key }, check: [] })).body.gram > keyed, true);
  for (let i = 0; i < 28; i++) await gifts('A', { gram: { to: 201, amount: '1' }, check: [] });
  check('gram: 30 a day', (await gifts('A', { gram: { to: 200, amount: '1' }, check: [] })).status, 429);
  check('gram: a repeat passes the limit', (await gifts('A', { gram: { to: 201, amount: '5', key }, check: [] })).body.gram, keyed);
  // What is on the balance already, for a new installation.
  check('gram seen: nothing at first', [r.body.gramSeen, (await gifts('C', { check: [] })).body.gramSeen], [0, 0]);
  check('gram seen: a number with no transfer is not kept', (await gifts('C', { gramSeen: gramId - 1, check: [] })).body.gramSeen, 0);
  check('gram seen: confirmed', (await gifts('C', { gramSeen: gramId, check: [] })).body.gramSeen, gramId);
  check('gram seen: never past the last transfer, never back', [(await gifts('C', { gramSeen: 9e15, check: [] })).body.gramSeen, (await gifts('C', { gramSeen: 1, check: [] })).body.gramSeen], [gramId, gramId]);
  check('gram seen: one\'s own only', (await gifts('A', { gramSeen: gramId, check: [] })).body.gramSeen, 0);
  q("DELETE FROM gram_transfers WHERE to_id = 201");

  // 9h3. Crafting: the server rolls it, the gifts put in are used up, and only one's own upgraded gifts go in.
  await gifts('C', { gifts: ['11', '12', '13', '14'], check: [] });
  for (const id of ['11', '12', '13']) await gifts('C', { upgrade: { ref: `o${id}`, model: `M${id}`, pattern: 'P', backdrop: 'B' }, check: [] });
  const craft = (refs) => gifts('C', { craft: { refs, model: 'Crafted', pattern: 'P2', backdrop: 'B2' }, check: [] });
  check('a craft takes two gifts at least', (await craft(['o11'])).status, 400);
  check('one gift does not count twice', (await craft(['o11', 'o11'])).status, 400);
  check('five are too many', (await craft(['o11', 'o12', 'o13', 'o14', 'o15'])).status, 400);
  check('only upgraded gifts are crafted', (await craft(['o11', 'o14'])).status, 400);
  check('only own gifts are crafted', (await craft(['o11', 'o5170145012310081615'])).status, 400);
  const craft2 = (refs) => gifts('C', { craft: { v: 2, refs, model: 'Crafted', pattern: 'P2', backdrop: 'B2' }, check: [] });
  check('from 1.0.89 a craft takes three gifts at least', (await craft2(['o11', 'o12'])).status, 400);
  const realRandom = Math.random;
  Math.random = () => 0;
  r = await craft(['o11', 'o12']);
  check('a lucky craft gives the look', [r.body.crafted.success, r.body.crafted.ref, r.body.crafted.u.m, r.body.crafted.u.b], [true, 'o11', 'Crafted', 'B2']);
  check('the gift put in is used up', [r.body.mine, r.body.mineMeta['11'].u.m, r.body.mineMeta['12']], [['11', '13', '14'], 'Crafted', undefined]);
  Math.random = () => 0.999;
  r = await craft(['o11', 'o13']);
  check('a failed craft uses up both', [r.body.crafted.success, r.body.crafted.u, r.body.mine, r.body.mineMeta['11']], [false, undefined, ['14'], undefined]);
  // Several gifts of one kind, bought for oneself; three of them have a chance of 50%.
  const bought = [];
  for (let i = 0; i < 6; i++) bought.push(`r${(await gifts('C', { send: { to: 200, gift: '11' }, check: [] })).body.sent}`);
  check('one buys several gifts of a kind', new Set(bought).size, 6);
  for (const ref of bought) await gifts('C', { upgrade: { ref, model: 'M', pattern: 'P', backdrop: 'B' }, check: [] });
  Math.random = () => 0.49;
  r = await craft2(bought.slice(0, 3));
  check('three gifts: under 50% is luck', r.body.crafted.success, true);
  Math.random = () => 0.51;
  r = await craft2(bought.slice(3));
  check('three gifts: over 50% is not', r.body.crafted.success, false);
  await gifts('C', { hide: [Number(bought[0].slice(1))], check: [] });
  Math.random = realRandom;
  await gifts('C', { gifts: [], check: [] });

  // 9i. Local Premium looks: set, seen by others, junk dropped, turned off.
  r = await gifts('A', { premiumLook: { status: '5170145012310081615', nameColor: 3, profileColor: 7, bad: 'x', backgroundEmoji: 12.5 }, check: [] });
  check('own look comes back', r.body.premiumLooks[100], { status: '5170145012310081615', nameColor: 3, profileColor: 7 });
  r = await gifts('C', { check: [100] });
  check('others see the look', r.body.premiumLooks[100].profileColor, 7);
  r = await gifts('A', { premiumLook: null, check: [] });
  check('turned off', r.body.premiumLooks[100], undefined);

  // 9j. A rating set for oneself: seen by others, kept when the app says nothing, junk refused, taken off.
  r = await gifts('A', { rating: 77, check: [] });
  check('own rating comes back', r.body.ratings, { 100: 77 });
  r = await gifts('A', { check: [] });
  check('rating kept', r.body.ratings[100], 77);
  r = await gifts('C', { check: [100, 101] });
  check('others see the rating', r.body.ratings, { 100: 77 });
  for (const bad of [0, -1, 1000, 1.5, '50', {}]) {
    await gifts('A', { rating: 77, check: [] });
    r = await gifts('A', { rating: bad, check: [] });
    check(`bad rating ${JSON.stringify(bad)} is none`, r.body.ratings, {});
  }
  await gifts('A', { rating: 5, check: [] });
  r = await gifts('A', { rating: null, check: [] });
  check('rating taken off', r.body.ratings, {});

  // 9k. The rest drawn on one's own profile: seen by others, beside a rating, junk dropped, taken off.
  const drawn = { wallet: '9999999990000000000'.slice(0, 18), check: true, style: 'crown', names: ['astra_test'] };
  r = await gifts('A', { rating: 9, profile: drawn, check: [] });
  check('own drawn profile comes back', r.body.profiles, { 100: drawn });
  check('and the rating beside it', r.body.ratings, { 100: 9 });
  r = await gifts('C', { check: [100, 101] });
  check('others see the drawn profile', r.body.profiles, { 100: drawn });
  r = await gifts('A', { profile: { wallet: 5, check: 'yes', names: ['x', '1abc', 'good_name', 'good_name', 'bad name'] }, check: [] });
  check('junk in a drawn profile is dropped', r.body.profiles, { 100: { names: ['good_name'] } });
  const card = [{ ref: 'o42', x: 0.5, y: 0.67, angle: -0.12, scale: 0.75, color: true }, { ref: 'r7', x: 0.8, y: 0.18, angle: 0.14, scale: 1.1, color: false }];
  await gifts('A', { profile: { wallet: '5', card }, check: [] });
  r = await gifts('C', { check: [100] });
  check('others see the gifts on the card', r.body.profiles, { 100: { wallet: '5', card } });
  r = await gifts('A', { profile: { wallet: '6', check: true }, check: [] });
  check('an app that knows no card leaves it', r.body.profiles, { 100: { wallet: '6', card, check: true } });
  r = await gifts('A', { profile: { wallet: '5', card: [] }, check: [] });
  check('a card with nothing on it stays known', r.body.profiles, { 100: { wallet: '5', card: [] } });
  r = await gifts('A', { profile: { wallet: '5', card: [...card, { ...card[0] }, { ...card[1], ref: 'r8', color: true }, { ...card[1], ref: 'x1' }, { ...card[1], ref: 'r9', x: 2 }, null, 5] }, check: [] });
  check('junk on the card is dropped', r.body.profiles, { 100: { wallet: '5', card: [...card, { ...card[1], ref: 'r8' }] } });
  r = await gifts('A', { profile: { check: true, card }, check: [] });
  check('no card without a wallet', r.body.profiles, { 100: { check: true } });
  r = await gifts('A', { profile: { check: true, style: 'major' }, check: [] });
  check('an unknown badge is the check mark', r.body.profiles, { 100: { check: true } });
  r = await gifts('A', { profile: { style: 'star' }, check: [] });
  check('no badge without the check mark', r.body.profiles, {});
  r = await gifts('A', { profile: { boost: 7, auction: 0, channel: 5000, premium: 12, tag: '  Очень   длинная метка участника ' }, check: [] });
  check('a level and a tag are kept, income is dropped', r.body.profiles, { 100: { boost: 7, tag: 'Очень длинная ме' } });
  for (const bad of [{}, [], 'x', { wallet: '0' }, { wallet: '-5' }, { names: [] }]) {
    r = await gifts('A', { profile: bad, check: [] });
    check(`bad drawn profile ${JSON.stringify(bad)} is none`, r.body.profiles, {});
  }
  await gifts('A', { profile: drawn, check: [] });
  r = await gifts('A', { rating: null, profile: null, check: [] });
  check('drawn profile taken off', [r.body.profiles, r.body.ratings], [{}, {}]);

  // 9j. Gifts asked about with another linked account's token come back for that account too.
  r = await gifts('A', { check: [100] });
  check('the token owner is not dropped from check', Array.isArray(r.body.users[100]), true);

  // 9k. A received gift passed on gets a new row, and the old one goes.
  const oldRow = q("INSERT INTO visual_gift_received (to_id, from_id, gift_id, created_at) VALUES (100, 5, '31', 1) RETURNING id")[0].id;
  r = await gifts('A', { transfer: { ref: `r${oldRow}`, to: 200 }, check: [] });
  check('a passed-on gift reaches the new owner', q('SELECT gift_id FROM visual_gift_received WHERE id = ? AND to_id = 200', [r.body.transferred]).map((x) => x.gift_id), ['31']);
  check('the old row is gone', q('SELECT COUNT(*) AS c FROM visual_gift_received WHERE id = ?', [oldRow])[0].c, 0);
  q('DELETE FROM visual_gift_received WHERE to_id = 200');
  q('DELETE FROM visual_gift_sends');
  // 9k2. A full profile takes no more gifts, and nothing on it is pushed off (several accounts could otherwise wipe
  // out every gift a person was given).
  for (let i = 0; i < 100; i++) q("INSERT INTO visual_gift_received (to_id, from_id, gift_id, created_at) VALUES (200, ?, '32', 1)", [5000 + i]);
  const keepRow = q("INSERT INTO visual_gift_received (to_id, from_id, gift_id, created_at) VALUES (100, 5, '33', 1) RETURNING id")[0].id;
  r = await gifts('A', { send: { to: 200, gift: '1' } });
  check('a full profile refuses a new gift', r.status, 429);
  r = await gifts('A', { transfer: { ref: `r${keepRow}`, to: 200 } });
  check('and a gift passed on', r.status, 429);
  check('nothing pushed off the full profile', q('SELECT COUNT(*) AS c FROM visual_gift_received WHERE to_id = 200')[0].c, 100);
  check('the refused gift stays with its owner', q('SELECT COUNT(*) AS c FROM visual_gift_received WHERE id = ?', [keepRow])[0].c, 1);
  q('DELETE FROM visual_gift_received WHERE to_id IN (100, 200)');
  q('DELETE FROM visual_gift_sends');

  // 9l. A device a day behind does not put yesterday's numbers back over today's.
  await sync('A', { v: 2, pairs: [{ ...pair(1, 20400), count: 5, mine: 3, theirs: 3, day: 20430 }] });
  await sync('B', { v: 2, pairs: [{ ...pair(1, 20400), count: 9, mine: 0, theirs: 0, todayDone: false, day: 20429 }] });
  row = q('SELECT count, day FROM pairs WHERE owner_id = 100 AND friend_id = 1')[0];
  check('one day back is ignored', [row.count, row.day], [5, 20430]);

  // 9m. The bot offers a restore only from a row of the owner's current day; the request is kept until the app confirms it.
  const today = Math.floor(Date.now() / 1000 / 86400);
  const callback = async (from, data) => worker.fetch({ url: 'https://bot.example/tg', method: 'POST',
    headers: { get: (k) => (k === 'x-telegram-bot-api-secret-token' ? WEBHOOK : null) }, json: async () => ({ update_id: 2, callback_query: { id: 'q', from, data } }) }, env);
  const friend = { id: 600, first_name: 'F', language_code: 'ru' };
  const restorePair = { friend: 600, count: 4, mine: 0, theirs: 0, todayDone: false, restoresLeft: 5, lostCount: 0, startDay: today - 10 };
  // A second device of account 200: the streak must still be listed once.
  q('INSERT INTO owners (token_hash, tg_id, name, created_at) VALUES (?, 200, ?, 0)', ['f'.repeat(64), 'OwnerC2']);
  await sync('C', { v: 2, pairs: [{ ...restorePair, restorableDay: today - 2, day: today - 1 }] });
  sent.length = 0;
  const mine = async () => {
    const pass = (await post('/api/site', { action: 'hello', initData: call({ op: 'webappdata', id: 600 }) })).body;
    return pass.streaks.map((x) => [x.owner, x.restore]);
  };
  check('a streak is listed once with two devices, a stale row offers no restore', await mine(), [[200, false]]);
  sent.length = 0;
  await callback(friend, 'r:200');
  check('a stale restore is refused', [sent.find((m) => m.method === 'answerCallbackQuery').text, q('SELECT COUNT(*) AS c FROM restore_requests')[0].c], ['Восстановить уже нельзя', 0]);
  await sync('C', { v: 2, pairs: [{ ...restorePair, restorableDay: today - 1, day: today }] });
  sent.length = 0;
  check('a current row offers the restore', await mine(), [[200, true]]);
  // The buttons under older messages still work.
  await callback(friend, 'r:200');
  check('the restore is asked for', q('SELECT day FROM restore_requests WHERE owner_id = 200').map((x) => x.day), [today - 1]);
  r = await sync('C', { v: 2, pairs: [{ ...restorePair, restorableDay: today - 1, day: today }] });
  check('the request is handed over', r.body.restores, [{ friend: 600, day: today - 1 }]);
  check('and kept until confirmed', q('SELECT COUNT(*) AS c FROM restore_requests WHERE owner_id = 200')[0].c, 1);
  r = await sync('C', { v: 2, pairs: [{ ...restorePair, restorableDay: null, day: today, restored: [today - 1] }] });
  check('a confirmed request goes', q('SELECT COUNT(*) AS c FROM restore_requests WHERE owner_id = 200')[0].c, 0);
  q('INSERT INTO restore_requests (owner_id, friend_id, day, created_at) VALUES (200, 601, 5, 0)');
  r = await sync('C', { pairs: [] });
  check('an old app gets the request once', [r.body.restores, q('SELECT COUNT(*) AS c FROM restore_requests WHERE owner_id = 200')[0].c], [[{ friend: 601, day: 5 }], 0]);
  q("DELETE FROM owners WHERE name = 'OwnerC2'");

  // 9n. "/start l<token>" links only after the button is pressed, and never moves a token to another account.
  const linkToken = '1'.repeat(48);
  const linkHash = call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode(linkToken)) });
  sent.length = 0;
  await update({ message_id: 30, from: { id: 700, first_name: 'L', language_code: 'ru' }, chat: { id: 700, type: 'private' }, text: '/start l' + linkToken });
  check('the link asks first', [q('SELECT COUNT(*) AS c FROM owners WHERE token_hash = ?', [linkHash])[0].c, sent[0].reply_markup.inline_keyboard[0][0].web_app.url], [0, 'https://bot.example/?s=link&t=' + linkToken]);
  const linkAs = async (id, token) => {
    const { pass } = (await post('/api/site', { action: 'hello', initData: call({ op: 'webappdata', id }) })).body;
    return (await post('/api/site', { action: 'link', pass, token })).body.ok;
  };
  check('the button on the site links', [await linkAs(700, linkToken), q('SELECT tg_id FROM owners WHERE token_hash = ?', [linkHash]).map((x) => x.tg_id)], [true, [700]]);
  check('a linked token stays with its account', [await linkAs(701, linkToken), q('SELECT tg_id FROM owners WHERE token_hash = ?', [linkHash]).map((x) => x.tg_id)], [false, [700]]);
  check('not a token: refused', await linkAs(701, 'x'), false);
  r = await login(call({ op: 'webappdata', id: 701 }), linkToken);
  check('nor through the signed login', [r.status, q('SELECT tg_id FROM owners WHERE token_hash = ?', [linkHash])[0].tg_id], [409, 700]);

  // 9o. An unproven sender's report gets no reply mapping: the admin's answer would go to whoever they named.
  const supportRows = q('SELECT COUNT(*) AS c FROM support')[0].c;
  sent.length = 0;
  r = await post('/api/feedback', { kind: 'bug', text: 'Claimed to be 200', userId: 200 }, { 'cf-connecting-ip': '7.7.7.7' });
  check('no reply mapping for an unproven sender', q('SELECT COUNT(*) AS c FROM support')[0].c, supportRows);
  check('the admin is told', sent.some((m) => /не подтверждён — ответ/.test(m.text || '')), true);

  // 9p. The admin's own donation is thanked and logged.
  sent.length = 0;
  await update({ message_id: 40, from: admin, chat: { id: admin.id, type: 'private' }, successful_payment: { currency: 'XTR', total_amount: 5, invoice_payload: 'donate:5' } });
  check('admin donation thanked and logged', [sent.some((m) => /Спасибо/.test(m.text || '')), sent.some((m) => /Донат 5/.test(m.text || ''))], [true, true]);

  // 9p2. After an outage everything of the last day comes at once.
  const daysAgo = Math.floor(Date.now() / 1000) - 7200;
  const late = async (id, text, date = daysAgo) => {
    sent.length = 0;
    await update({ message_id: 41, date, from: { id, first_name: 'L', language_code: 'ru' }, chat: { id, type: 'private' }, text });
    return [sent.filter((m) => m.method === 'sendMessage' && m.chat_id === id).length, (q('SELECT stopped FROM friends WHERE tg_id = ?', [id])[0] || {}).stopped];
  };
  check('late: a first Start is answered once', [await late(811, '/start'), await late(811, '/start'), await late(811, '/plus')], [[1, 0], [0, 0], [0, 0]]);
  check('late: a Start does not undo a Stop, which still works', [await late(811, '/stop'), await late(811, '/start')], [[0, 1], [0, 1]]);
  check('late: a question is never too late', [(await late(812, 'Не открывается магазин подарков'))[0] > 0, sent.some((m) => /магазин подарков/.test(m.text || '') && m.chat_id !== 812)], [true, true]);
  check('in time: as always', await late(811, '/start', daysAgo + 7200), [1, 0]);
  // The longest message reaches the inbox whole, in two parts, and its reply finds the person.
  sent.length = 0;
  q('DELETE FROM support');
  const long = 'я'.repeat(4058) + '😀'.repeat(19);
  await update({ message_id: 42, from: { id: 812, first_name: 'L', language_code: 'ru' }, chat: { id: 812, type: 'private' }, text: long });
  const parts = sent.filter((m) => m.method === 'sendMessage' && m.chat_id !== 812 && /я|😀/.test(m.text)).map((m) => m.text);
  check('a long question: two whole parts', [parts.length, Math.max(...parts.map((p) => p.length)) <= 4096, parts.join('').endsWith(long), parts.some((p) => /[\uD800-\uDBFF]$/.test(p))], [2, true, true, false]);
  check('a long question: can be answered', q('SELECT user_id FROM support').map((x) => x.user_id), [812]);
  q('DELETE FROM support'); q('DELETE FROM ai_log WHERE user_id IN (811, 812)'); q('DELETE FROM friends WHERE tg_id IN (811, 812)'); q('DELETE FROM profiles WHERE tg_id IN (811, 812)');
  // The database is down: the person is asked to write again, Telegram is not asked to repeat.
  const working = env.DB.prepare;
  env.DB.prepare = () => { throw new Error('down'); };
  sent.length = 0;
  const down = await worker.fetch({ url: 'https://bot.example/tg', method: 'POST', headers: { get: () => WEBHOOK }, json: async () => ({ message: { message_id: 43, from: { id: 813, language_code: 'en' }, chat: { id: 813, type: 'private' }, text: 'Help' } }) }, env);
  env.DB.prepare = working;
  check('a failure is told', [down.status, sent.map((m) => [m.chat_id, /write again/.test(m.text)])], [200, [[813, true]]]);

  // 9q. A broadcast drain claims its rows; a 429 puts the rest back in order, the counts are written per broadcast.
  const bc = q('INSERT INTO broadcasts (total, created_at) VALUES (3, 0) RETURNING id')[0].id;
  for (const chat of [801, 802, 803]) q('INSERT INTO broadcast_queue (broadcast_id, chat_id, from_chat, msg_id, created_at) VALUES (?, ?, 1, 1, ?)', [bc, chat, Math.floor(Date.now() / 1000)]);
  rateLimitedChat = 802;
  const cron = async () => {
    let pending;
    await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 1) }, env, { waitUntil: (p) => { pending = p; } });
    await pending;
  };
  sent.length = 0;
  await cron();
  check('rate limited: the rest stays queued', q('SELECT chat_id FROM broadcast_queue WHERE broadcast_id = ? ORDER BY id', [bc]).map((x) => x.chat_id), [802, 803]);
  rateLimitedChat = null;
  await cron();
  check('drained once each, reported', [q('SELECT delivered, done FROM broadcasts WHERE id = ?', [bc]).map((x) => [x.delivered, x.done])[0],
    sent.filter((m) => m.method === 'copyMessage' && m.chat_id >= 801 && m.chat_id <= 803).map((m) => m.chat_id),
    sent.filter((m) => /Рассылка завершена/.test(m.text || '')).length], [[3, 1], [801, 802, 802, 803], 1]);
  // A row another drain has claimed and is still sending is out of the queue: the broadcast is not reported yet.
  const bc2 = q('INSERT INTO broadcasts (total, created_at) VALUES (2, 0) RETURNING id')[0].id;
  q('INSERT INTO broadcast_queue (broadcast_id, chat_id, from_chat, msg_id, created_at) VALUES (?, 804, 1, 1, ?)', [bc2, Math.floor(Date.now() / 1000)]);
  await cron();
  check('a row in flight elsewhere: not reported yet', q('SELECT delivered, done FROM broadcasts WHERE id = ?', [bc2]).map((x) => [x.delivered, x.done])[0], [1, 0]);

  // 9r. Checking IDs has an hourly budget per account.
  q('INSERT OR REPLACE INTO check_budget (tg_id, period, used) VALUES (100, ?, 40000)', [Math.floor(Date.now() / 1000 / 3600)]);
  const badge = async (device, body) => {
    const response = await worker.fetch({ url: 'https://bot.example/api/badge', method: 'POST',
      headers: { get: (k) => (k === 'authorization' ? 'Bearer ' + TOKENS[device] : null) }, json: async () => body }, env);
    return response.status;
  };
  check('over the budget: badge refused', await badge('B', { show: true, check: [1] }), 429);
  check('over the budget: gifts refused', (await gifts('A', { check: [1] })).status, 429);
  check('no check, no budget needed', (await gifts('A', { check: [] })).status, 200);
  // A gift that asks about its recipient only still goes through; anything more is refused before the gift is given.
  q('DELETE FROM visual_gift_sends');
  const overBudget = await gifts('A', { send: { to: 909, gift: '1' }, check: [909] });
  check('over the budget: a gift is still given', [overBudget.status, overBudget.body.received[909].length], [200, 1]);
  check('over the budget: a gift with more IDs refused', [(await gifts('A', { send: { to: 909, gift: '1' }, check: [909, 1] })).status,
    (await gifts('A', { send: { to: 909, gift: '1' }, check: [1] })).status], [429, 429]);
  check('a refused gift was not given', q('SELECT COUNT(*) AS c FROM visual_gift_received WHERE to_id = 909')[0].c, 1);
  q('UPDATE check_budget SET used = 5990');
  check('a check that does not fit is not counted', [await badge('B', { show: true, check: Array.from({ length: 11 }, (_, i) => i + 1) }), q('SELECT used FROM check_budget')[0].used], [429, 5990]);
  check('a smaller one still fits', [await badge('B', { show: true, check: Array.from({ length: 10 }, (_, i) => i + 1) }), q('SELECT used FROM check_budget')[0].used], [200, 6000]);
  q('UPDATE check_budget SET period = period - 1');
  check('a new hour starts anew', [await badge('B', { show: true, check: [1] }), q('SELECT used FROM check_budget')[0].used], [200, 1]);
  q('DELETE FROM check_budget');
  check('within the budget', await badge('B', { show: true, check: [1] }), 200);

  // 9r2. The gifts' answer names who shows the badge, only to an account that shows its own; and a full check stays
  // within three trips to the database (sign-in, budget, one batch).
  q('DELETE FROM badges');
  q('INSERT INTO badges (tg_id, updated_at) VALUES (200, ?)', [Math.floor(Date.now() / 1000)]);
  check('no own badge: none named', (await gifts('A', { check: [200, 201] })).body.badges, undefined);
  await badge('A', { show: true, check: [] });
  check('own badge: named', (await gifts('A', { check: [200, 201] })).body.badges, [200]);
  const fullCheck = Array.from({ length: 300 }, (_, i) => 5000 + i);
  trips = 0;
  statements = 0;
  check('a full check answered', (await gifts('A', { check: fullCheck })).status, 200);
  check('a full check: trips, statements within the free plan', [trips <= 4, statements <= 50], [true, true]);
  trips = 0;
  await badge('A', { show: true, check: fullCheck });
  check('a full badge check: trips', trips <= 3, true);
  q('DELETE FROM badges');

  // 9s. Security fixes (2026-11-25).
  const tgUpdate = async (update, secret) => {
    const response = await worker.fetch({ url: 'https://bot.example/tg', method: 'POST',
      headers: { get: (k) => (k === 'x-telegram-bot-api-secret-token' ? secret : null) }, json: async () => update }, env);
    return response.status;
  };
  const secret = (await call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode('x:webhook')) })).slice(0, 48);
  // Without BOT_TOKEN the webhook refuses everything, even the secret made from an empty token.
  const noToken = { ...env, BOT_TOKEN: '' };
  const emptySecret = (await call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode(':webhook')) })).slice(0, 48);
  const noTokenStatus = (await worker.fetch({ url: 'https://bot.example/tg', method: 'POST',
    headers: { get: (k) => (k === 'x-telegram-bot-api-secret-token' ? emptySecret : null) }, json: async () => ({}) }, noToken)).status;
  check('webhook without a token is closed', noTokenStatus, 503);
  check('wrong webhook secret refused', await tgUpdate({}, 'nope'), 403);
  const loginNoToken = await worker.fetch({ url: "https://bot.example/api/login", method: "POST",
    headers: { get: (k) => (k === 'authorization' ? 'Bearer ' + 'e'.repeat(48) : null) },
    json: async () => ({ initData: call({ op: 'webappdata', id: 900 }) }) }, noToken);
  check("login without a token is refused", loginNoToken.status, 403);

  // "/start f<id>" names the owner only to someone in their list of streaks.
  const startF = async (fromId, ownerId) => {
    sent.length = 0;
    await tgUpdate({ message: { chat: { type: 'private', id: fromId }, from: { id: fromId, first_name: 'F', language_code: 'ru' }, text: `/start f${ownerId}` } }, secret);
    return (sent.find((m) => m.method === 'sendMessage') || {}).text || '';
  };
  q('DELETE FROM pairs WHERE owner_id = 200 AND friend_id = 910');
  check('a stranger asking about an ID learns no name', /OwnerC/.test(await startF(910, 200)), false);
  check('and gets the same reply as for an unknown ID', (await startF(910, 200)).replace(/собеседника/g, ''), (await startF(910, 123456)).replace(/собеседника/g, ''));
  q('INSERT OR REPLACE INTO streak_list (owner_id, friend_id, start_day, stopped, updated_at) VALUES (200, 910, 1, 0, 0)');
  check('someone in the owner\'s list is told who', /OwnerC/.test(await startF(910, 200)), true);
  q('DELETE FROM streak_list WHERE owner_id = 200 AND friend_id = 910');

  // Parallel syncs with one token: one passes the throttle.
  call({ op: 'reset' });
  const syncNoReset = async () => {
    const response = await worker.fetch({ url: 'https://bot.example/api/sync', method: 'POST',
      headers: { get: (k) => (k === 'authorization' ? 'Bearer ' + TOKENS.C : null) }, json: async () => ({ v: 2, pairs: [] }) }, env);
    return response.status;
  };
  const statuses = await Promise.all([syncNoReset(), syncNoReset(), syncNoReset()]);
  check('parallel syncs: one passes', statuses.filter((x) => x === 200).length, 1);
  // At most MAX_PAIRS (300) pairs per account, however many syncs bring new IDs.
  q('DELETE FROM pairs WHERE owner_id = 200');
  const many = (from) => Array.from({ length: 300 }, (_, i) => ({ ...pair(100000 + from + i), day: 20420 }));
  await sync('C', { v: 2, pairs: many(0) });
  await sync('C', { v: 2, pairs: many(300) });
  check('pairs capped per account', q('SELECT COUNT(*) AS c FROM pairs WHERE owner_id = 200')[0].c, 300);
  check('the list capped per account', q('SELECT COUNT(*) AS c FROM streak_list WHERE owner_id = 200')[0].c <= 600, true);
  // Restored days: only the recent ones, at most 10 a pair.
  q('DELETE FROM streak_restores WHERE owner_id = 200');
  const old = Array.from({ length: 60 }, (_, i) => 20360 + i);
  await sync('C', { v: 2, pairs: [{ ...pair(100000), restored: old }] });
  const days = q('SELECT day FROM streak_restores WHERE owner_id = 200 AND friend_id = 100000').map((x) => x.day);
  check('restored days: the newest 10, within 30 days', [days.length, Math.min(...days) >= 20390], [10, true]);
  q('DELETE FROM pairs WHERE owner_id = 200');
  q('DELETE FROM streak_list WHERE owner_id = 200');
  q('DELETE FROM streak_restores WHERE owner_id = 200');

  // New-streak notices: at most 20 a day per owner; "m:" under older ones silences the owner.
  q('DELETE FROM notified');
  q('DELETE FROM notify_log');
  for (let i = 0; i < 25; i++) q('INSERT OR REPLACE INTO friends (tg_id, started_at, stopped) VALUES (?, 0, 0)', [300000 + i]);
  sent.length = 0;
  await sync('C', { v: 2, pairs: Array.from({ length: 25 }, (_, i) => pair(300000 + i)) });
  const notices = sent.filter((m) => m.method === 'sendMessage' && /начал\(а\) с тобой огонёк/.test(m.text || ''));
  check('notices capped per day', notices.length, 20);
  check('a notice opens the site', notices[0].reply_markup.inline_keyboard.flat().map((b) => b.web_app.url), ['https://bot.example/']);
  sent.length = 0;
  await tgUpdate({ callback_query: { id: 'cb', from: { id: notices[0].chat_id, first_name: 'F', language_code: 'ru' }, data: 'm:200' } }, secret);
  check('silenced', q('SELECT COUNT(*) AS c FROM muted WHERE friend_id = ? AND owner_id = 200', [notices[0].chat_id])[0].c, 1);
  check('a silenced owner is not listed', (await post('/api/site', { action: 'hello', initData: call({ op: 'webappdata', id: notices[0].chat_id }) })).body.streaks, []);
  q('DELETE FROM pairs WHERE owner_id = 200');
  q('DELETE FROM streak_list WHERE owner_id = 200');
  q('DELETE FROM friends WHERE tg_id >= 300000');

  // A name made to look like a link loses the link shape in the bot's texts.
  q("UPDATE owners SET name = 'https://t.me/evil' WHERE tg_id = 200");
  q('INSERT OR REPLACE INTO friends (tg_id, started_at, stopped) VALUES (310000, 0, 0)');
  q('DELETE FROM notify_log');
  sent.length = 0;
  await sync('C', { v: 2, pairs: [pair(310000)] });
  const lure = (sent.find((m) => m.method === 'sendMessage') || {}).text || '';
  check('no link in a quoted name', [/t\.me/.test(lure), /https:\/\//.test(lure)], [false, false]);
  q("UPDATE owners SET name = 'OwnerC' WHERE tg_id = 200");
  q('DELETE FROM pairs WHERE owner_id = 200');
  q('DELETE FROM streak_list WHERE owner_id = 200');

  // Feedback: an IPv6 /64 is one sender; unverified feedback has a global hourly cap.
  q('DELETE FROM feedback');
  for (let i = 0; i < 5; i++) await post('/api/feedback', { kind: 'bug', text: 'v6 ' + i }, { 'cf-connecting-ip': `2001:db8:1:2::${i + 1}` });
  r = await post('/api/feedback', { kind: 'bug', text: 'v6 again' }, { 'cf-connecting-ip': '2001:0db8:0001:0002:ffff::9' });
  check('an IPv6 /64 is one sender', r.status, 429);
  const hour = Math.floor(Date.now() / 1000);
  for (let i = 0; i < 60; i++) q("INSERT INTO feedback (kind, text, tg_id, verified, ip, app, created_at) VALUES ('bug', 'x', NULL, 0, ?, '', ?)", ['10.0.' + i + '.1', hour]);
  r = await post('/api/feedback', { kind: 'bug', text: 'yet another' }, { 'cf-connecting-ip': '8.8.4.4' });
  check('unverified feedback capped per hour', r.status, 429);
  r = await post('/api/feedback', { kind: 'bug', text: 'from a linked app' }, { 'cf-connecting-ip': '8.8.4.4', authorization: 'Bearer ' + TOKENS.C });
  check('a linked sender still gets through', r.status, 200);
  q('DELETE FROM feedback');

  // Reminders: at most 40 a run, marked before sending, so the next run sends the rest and nothing twice.
  const nowS = Math.floor(Date.now() / 1000);
  const tz19 = (19 * 3600) - (nowS % 86400);   // a time zone where it is 19:xx now
  const dayAt = Math.floor((nowS + tz19) / 86400);
  q('UPDATE owners SET tz = ?, last_sync = ? WHERE tg_id = 200', [tz19, nowS]);
  for (let i = 0; i < 45; i++) {
    q('INSERT OR REPLACE INTO friends (tg_id, started_at, stopped) VALUES (?, 0, 0)', [320000 + i]);
    q('INSERT INTO pairs (owner_id, friend_id, count, mine, theirs, today_done, restores_left, restorable_day, lost_count, day, need, updated_at, reminded_day) VALUES (200, ?, 5, 3, 0, 0, 5, NULL, 0, ?, 3, ?, 0)', [320000 + i, dayAt, nowS]);
  }
  const reminderRun = async () => {
    sent.length = 0;
    let pendingRun;
    await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 15) }, env, { waitUntil: (p) => { pendingRun = p; } });
    await pendingRun;
    return sent.filter((m) => m.method === 'sendMessage' && /огонёк не погас/.test(m.text || '')).length;
  };
  check('reminders: 40 in a run', await reminderRun(), 40);
  check('reminders: the rest in the next', await reminderRun(), 5);
  check('reminders: nothing twice', await reminderRun(), 0);
  // The network fails for one, one blocked the bot: the first gets it in the next run, the other no more at all.
  const marks = () => q('SELECT COUNT(*) AS c FROM pairs WHERE owner_id = 200 AND reminded_day = 0')[0].c;
  q('UPDATE pairs SET reminded_day = 0 WHERE owner_id = 200 AND friend_id < 320005');
  const plainSend = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    const to = JSON.parse(init.body).chat_id;
    if (to === 320001) throw new Error('network');
    return to === 320002 ? { json: async () => ({ ok: false, error_code: 403 }) } : plainSend(url, init);
  };
  check('reminders: one failure leaves the rest alone', [await reminderRun(), marks(), q('SELECT tg_id FROM friends WHERE stopped = 1 AND tg_id >= 320000').map((x) => x.tg_id)], [3, 1, [320002]]);
  globalThis.fetch = async (url, init) => (JSON.parse(init.body).chat_id === 320001 ? { json: async () => ({ ok: false, error_code: 429 }) } : plainSend(url, init));
  check('reminders: a limit leaves it for later', [await reminderRun(), marks()], [0, 1]);
  globalThis.fetch = plainSend;
  check('reminders: and then it comes', [await reminderRun(), marks()], [1, 0]);
  q('UPDATE pairs SET reminded_day = 0 WHERE owner_id = 200'); q('UPDATE friends SET stopped = 0 WHERE tg_id >= 320000');
  q('INSERT INTO broadcast_queue (broadcast_id, chat_id, from_chat, msg_id, created_at) VALUES (999, 805, 1, 1, ?)', [nowS]);
  check('reminders: fewer beside a broadcast', await reminderRun(), 25);
  q('DELETE FROM pairs WHERE owner_id = 200');
  q('DELETE FROM friends WHERE tg_id >= 320000');

  // 10. Unlink forgets the list.
  call({ op: 'reset' });
  await worker.fetch({ url: 'https://bot.example/api/unlink', method: 'POST', headers: { get: (k) => (k === 'authorization' ? 'Bearer ' + TOKENS.A : null) }, json: async () => ({}) }, env);
  check('unlink clears list', q('SELECT COUNT(*) AS c FROM streak_list WHERE owner_id = 100')[0].c, 0);
  check('unlink clears visual gifts', q('SELECT COUNT(*) AS c FROM visual_gifts WHERE tg_id = 100')[0].c, 0);
  check('unlink clears given gifts', q('SELECT COUNT(*) AS c FROM visual_gift_received WHERE from_id = 100')[0].c, 0);

  // 12. Admin panel: only Telegram-signed data from the admin's account opens it.
  const ADMIN = 800000000 + 80000000 + 7000000 + 825713;
  // As the admin's site does: Telegram's data for a pass, then the numbers with it.
  const adminApi = async (initData, action = 'overview') => {
    const entry = await post('/api/admin', { action: 'hello', initData });
    return entry.status === 200 ? post('/api/admin', { action, pass: entry.body.pass }) : entry;
  };
  r = await adminApi(call({ op: 'webappdata', id: 300 }));
  check('admin api: other user refused', [r.status, r.body.list], [403, undefined]);
  r = await adminApi(call({ op: 'webappdata', id: 300, forge: ADMIN }));
  check('admin api: forged admin refused', r.status, 403);
  r = await adminApi('');
  check('admin api: no data refused', r.status, 403);
  q("INSERT INTO badges (tg_id, updated_at) VALUES (4242, 1)");
  r = await adminApi(call({ op: 'webappdata', id: ADMIN }));
  for (let i = 0; i < 100; i++) await null;   // the releases are read after the first answer
  r = await adminApi(call({ op: 'webappdata', id: ADMIN }));
  check('admin api: admin gets stats', r.status, 200);
  check('releases counted', [r.body.releases.total, r.body.releases.week, r.body.releases.downloads, r.body.releases.downloadsWeek], [2, 1, 12, 7]);
  check('users listed', r.body.list.length > 0 && r.body.list.every((x) => Number.isInteger(x.id)), true);
  check('linked user named from login', (r.body.list.find((x) => x.id === 300) || {}).name, 'Тест');
  check('opening does not wait for name lookups', (r.body.list.find((x) => x.id === 4242) || {}).username, '');
  // People who only pressed Start in the bot are listed too, with flags; the broadcast reach matches the queue's rule.
  q("INSERT OR REPLACE INTO friends (tg_id, started_at, stopped) VALUES (5151, 10, 0), (5252, 20, 1)");
  r = await adminApi(call({ op: 'webappdata', id: ADMIN }));
  const botOnly = r.body.list.find((x) => x.id === 5151) || {};
  const stoppedOne = r.body.list.find((x) => x.id === 5252) || {};
  check('bot-only person listed', [botOnly.bot, botOnly.app, botOnly.stopped, botOnly.reach], [true, false, false, true]);
  check('stopped person listed', [stoppedOne.stopped, stoppedOne.reach], [true, false]);
  const queueReach = q('SELECT tg_id FROM friends WHERE stopped = 0 UNION SELECT tg_id FROM owners WHERE tg_id NOT IN (SELECT tg_id FROM friends WHERE stopped = 1)').filter((x) => x.tg_id !== ADMIN).length;
  check('reach equals broadcast recipients', r.body.users.reach, queueReach);
  check('counts add up', r.body.users.stopped >= 1 && r.body.users.botOnly >= 1 && r.body.users.all === r.body.list.length, true);
  const names = await adminApi(call({ op: 'webappdata', id: ADMIN }), 'names');
  check('names action looks up unknown names', [names.status, (names.body.names[4242] || {}).username], [200, 'tg4242']);
  r = await adminApi(call({ op: 'webappdata', id: ADMIN }));
  check('looked-up name kept', (r.body.list.find((x) => x.id === 4242) || {}).username, 'tg4242');
  q('DELETE FROM friends WHERE tg_id IN (5151, 5252)');
  r = await worker.fetch({ url: 'https://bot.example/admin', method: 'GET', headers: { get: () => null } }, env);
  check('admin page served without data', [r.status, /api\/admin/.test(r.body), /887825713/.test(r.body)], [200, true, false]);
  sent.length = 0;
  await update({ message_id: 90, from: admin, chat: { id: ADMIN, type: 'private' }, text: '/admin' });
  check('/admin sends the web-app button', sent.filter((m) => m.method === 'sendMessage').map((m) => m.reply_markup.inline_keyboard[0][0].web_app.url), ['https://bot.example/admin']);
  sent.length = 0;
  await update({ message_id: 91, from: { id: 5, first_name: 'X' }, chat: { id: 5, type: 'private' }, text: '/admin' });
  check('/admin: no button for others', sent.some((m) => m.reply_markup && JSON.stringify(m.reply_markup).includes('/admin')), false);
  check('profile remembered from a message', q('SELECT first_name FROM profiles WHERE tg_id = 5')[0].first_name, 'X');

  // Every command only opens the site, at its part: one message with one button.
  const user = { id: 810, first_name: 'U', language_code: 'ru' };
  const say = (text, id = 99, extra = {}) => update({ message_id: id, from: user, chat: { id: 810, type: 'private' }, text, ...extra });
  const clicks = (data) => worker.fetch({ url: 'https://bot.example/tg', method: 'POST',
    headers: { get: (k) => (k === 'x-telegram-bot-api-secret-token' ? WEBHOOK : null) },
    json: async () => ({ update_id: 2, callback_query: { id: 'cb', from: user, data, message: { message_id: 1, chat: { id: 810 } } } }) }, env);
  const replies = () => sent.filter((m) => m.method === 'sendMessage' && m.chat_id === 810);
  const opens = () => replies().map((m) => m.reply_markup.inline_keyboard.flat().map((b) => (b.web_app ? b.web_app.url.replace('https://bot.example', '') : JSON.stringify(b))).join());
  const opened = {};
  const paths = { '/start': '/', '/menu': '/', '/streaks': '/', '/start donate': '/?s=donate', '/donate': '/?s=donate', '/start plus': '/?s=plus', '/plus': '/?s=plus',
    '/terms': '/?s=terms', '/support': '/?s=support', '/paysupport': '/?s=support', '/rules': '/?s=rules', '/privacy': '/?s=privacy', '/help': '/?s=help', '/stop': '/?s=reminders', '/start whatever': '/', '/Help@infoastragram_bot': '/?s=help' };
  for (const text of Object.keys(paths)) { sent.length = 0; await say(text); opened[text] = opens().join(' | '); }
  check('commands open the site', opened, paths);
  check('no command is named in the replies', Object.keys(paths).length > 0 && replies().some((m) => /(^|\s)\/[a-z]/.test(m.text)), false);
  await say('/stop');
  check('/stop works at once', q('SELECT stopped FROM friends WHERE tg_id = 810')[0].stopped, 1);
  await say('/start');
  check('/start turns the news on again', q('SELECT stopped FROM friends WHERE tg_id = 810')[0].stopped, 0);
  // 13. What is typed in the chat reaches support as if written on the site (no AI here, as when it is off), and the chat
  // only says so. A couple of characters or an unknown command get the button alone.
  for (const text of ['ок', '/nosuch']) {
    sent.length = 0;
    await say(text);
    check('chat: only the button for ' + text, [opens(), sent.some((m) => m.method === 'forwardMessage')], [['/'], false]);
  }
  const inbox = () => sent.filter((m) => m.chat_id !== 810 && /810/.test((m.text || '') + (m.caption || '')));
  sent.length = 0;
  await say('не работает перевод', 100);
  check('chat: a question goes to support', [inbox().length, /не работает перевод/.test(inbox()[0].text), opens()], [1, true, ['/?s=support']]);
  check('chat: and is in the site\'s chat', (await post('/api/site', { action: 'chat', pass: (await post('/api/site', { action: 'hello', initData: call({ op: 'webappdata', id: 810 }) })).body.pass })).body.messages.map((m) => m.text), ['не работает перевод', 'passed']);
  sent.length = 0;
  await say(undefined, 101, { photo: [{ file_id: 'p' }], caption: 'вот снимок' });
  check('chat: a photo is forwarded once and logged', [sent.filter((m) => m.method === 'forwardMessage').map((m) => m.message_id), inbox().filter((m) => m.method === 'sendMessage').length, opens(),
    q('SELECT question FROM ai_log WHERE user_id = 810 ORDER BY id DESC LIMIT 1')[0].question], [[101], 0, ['/?s=support'], '📎 Фото\nвот снимок']);
  // The buttons under messages from before.
  for (const [data, path] of [['u:support', '/?s=support'], ['u:human', '/?s=support'], ['u:plus_refund:5', '/?s=plus'], ['u:t3', '/'], ['u:menu', '/']]) {
    sent.length = 0;
    await clicks(data);
    check('old button ' + data, [sent.filter((m) => m.method === 'answerCallbackQuery').length, opens()], [1, [path]]);
  }

  // 13a. The site: a person sees only their own data, by Telegram's signature and then the server's pass.
  const site = async (action, more) => post('/api/site', { action, ...more });
  const hello = async (id) => (await site('hello', { initData: call({ op: 'webappdata', id }) })).body;
  check('site: forged data refused', (await site('hello', { initData: call({ op: 'webappdata', id: 300, forge: ADMIN }) })).status, 403);
  check('site: no pass refused', (await site('home', {})).status, 401);
  const me = await hello(610);
  check('site: hello', [me.ok, me.id, me.streaks], [true, 610, []]);
  check('site: pass moved to another account refused', (await site('home', { pass: me.pass.replace(/^610/, String(ADMIN)) })).status, 401);
  check('site: expired pass refused', (await site('home', { pass: me.pass.replace(/\.\d+\./, '.1.') })).status, 401);
  // The two sites do not mix: neither pass opens the other's route, and the clients' route has no admin action at all.
  const panel = async (action, more) => post('/api/admin', { action, ...more });
  const boss = (await panel('hello', { initData: call({ op: 'webappdata', id: ADMIN }) })).body;
  check('admin: signed in', [boss.ok, boss.id], [true, ADMIN]);
  const bossAsClient = await hello(ADMIN);
  check('admin: the clients\' pass does not open the panel', [(await panel('overview', { pass: me.pass })).status, (await panel('overview', { pass: bossAsClient.pass })).status], [401, 401]);
  check('admin: its pass does not open the clients\' site', (await site('home', { pass: boss.pass })).status, 401);
  const ADMIN_ACTIONS = ['overview', 'names', 'user', 'dialogs', 'dialog', 'take', 'give', 'msg', 'restrict', 'lift', 'bans', 'feedback', 'ai', 'ai_set', 'ai_resume', 'ai_test', 'post_preview', 'post_send', 'post_cancel', 'post_media', 'plus_sales', 'plus_gifts', 'plus_give', 'plus_take'];
  const taken = [];
  for (const action of ADMIN_ACTIONS) {
    if ((await site(action, { pass: bossAsClient.pass, id: 5, text: 'x' })).body.text !== 'unknown action') taken.push(action);
    if ((await panel(action, { pass: me.pass, id: 5, text: 'x' })).status !== 401) taken.push('panel ' + action);
  }
  check('site: no admin action on the clients\' route', taken, []);
  await sync('C', { v: 2, pairs: [{ ...restorePair, friend: 610, restorableDay: today - 1, day: today, theirs: 1 }] });
  r = await site('home', { pass: me.pass });
  check('site: streak listed', r.body.streaks.map((s) => [s.owner, s.mine, s.theirs, s.restore]), [[200, 1, 0, true]]);
  r = await site('restore', { pass: me.pass, owner: 200 });
  check('site: restore asked for', [r.body.ok, q('SELECT day FROM restore_requests WHERE friend_id = 610').map((x) => x.day)], [true, [today - 1]]);
  check('site: restore of a stranger refused', (await site('restore', { pass: me.pass, owner: 100 })).body.ok, false);
  r = await site('home', { pass: me.pass });
  check('site: restore not offered twice', [r.body.streaks[0].restore, r.body.streaks[0].asked], [false, true]);
  await site('mute', { pass: me.pass, owner: 200 });
  check('site: muted streak gone', (await site('home', { pass: me.pass })).body.streaks, []);
  r = await site('reminders', { pass: me.pass, on: false });
  check('site: reminders off', [r.body.reminders, q('SELECT stopped FROM friends WHERE tg_id = 610')[0].stopped], [false, 1]);
  check('site: donation link', (await site('donate', { pass: me.pass, stars: 50 })).body.link, 'https://t.me/$invoice');
  check('site: donation of nothing refused', (await site('donate', { pass: me.pass, stars: 0 })).body.ok, false);
  // Support from the site (no AI here): the admin gets it, can answer, and the person reads the answer on the site.
  sent.length = 0;
  r = await site('send', { pass: me.pass, text: 'Не работает перевод' });
  check('site: message shown as passed on', r.body.messages.map((m) => m.by), ['me', 'note']);
  const passed = sent.filter((m) => /\(id 610\):[^]*Не работает перевод/.test(m.text || ''));
  check('site: message in the inbox once, answerable', [passed.length, q('SELECT COUNT(*) AS c FROM support WHERE user_id = 610')[0].c], [1, 1]);
  r = await panel('dialog', { pass: boss.pass, id: 610 });
  check('site admin: reads the dialog', r.body.messages.map((m) => m.text), ['Не работает перевод', 'Передано вам']);
  sent.length = 0;
  r = await panel('msg', { pass: boss.pass, id: 610, text: 'Уже чиним' });
  check('site admin: answer delivered, chat taken over', [r.body.ok, r.body.live, sent.some((m) => m.chat_id === 610 && m.text === 'Уже чиним')], [true, true, true]);
  r = await site('chat', { pass: me.pass });
  check('site: the answer is in the chat', r.body.messages.slice(-1).map((m) => [m.by, m.text]), [['dev', 'Уже чиним']]);
  r = await site('chat', { pass: (await hello(611)).pass });
  check('site: another person sees none of it', r.body.messages, []);
  r = await panel('give', { pass: boss.pass, id: 610 });
  check('site admin: chat given back', r.body.live, false);
  for (let i = 0; i < 12; i++) r = await site('send', { pass: me.pass, text: 'спам ' + i });
  check('site: flood stopped', [r.body.ok, q("SELECT COUNT(*) AS c FROM ai_log WHERE user_id = 610 AND question != ''")[0].c], [false, 10]);
  await panel('restrict', { pass: boss.pass, id: 610, kind: 'mute', seconds: 3600, reason: 'спам' });
  check('site: a muted person cannot write', /не можете писать/.test((await site('send', { pass: me.pass, text: 'привет' })).body.text), true);
  check('site admin: listed among restrictions', (await panel('bans', { pass: boss.pass })).body.list.map((x) => [x.id, x.kind, x.reason]), [[610, 'mute', 'спам']]);
  r = await panel('lift', { pass: boss.pass, id: 610, kind: 'mute' });
  check('site admin: restriction lifted', [r.body.ok, q('SELECT COUNT(*) AS c FROM bot_bans')[0].c], [true, 0]);
  // A banned person still opens the rules, their data and their payments, and gets nothing else.
  const said = async (text, id = 610) => {
    sent.length = 0;
    await tgUpdate({ message: { message_id: 1, from: { id, first_name: 'R', language_code: 'ru' }, chat: { id, type: 'private' }, text } }, secret);
    return sent.filter((x) => x.chat_id === id && x.text).map((x) => x.reply_markup.inline_keyboard[0][0].web_app.url.replace('https://bot.example', '')).join();
  };
  sent.length = 0;
  await panel('restrict', { pass: boss.pass, id: 610, kind: 'ban', reason: 'реклама' });
  check('rules: a button in the notice of a ban', sent.filter((x) => x.chat_id === 610 && /реклама/.test(x.text || '')).map((x) => x.reply_markup.inline_keyboard[0][0].web_app.url), ['https://bot.example/?s=rules']);
  check('banned: what still opens', [await said('/rules'), await said('/privacy'), await said('/plus'), await said('/terms'), await said('/stop')], ['/?s=rules', '/?s=privacy', '/?s=plus', '/?s=terms', '/?s=reminders']);
  check('banned: nothing else', [await said('/menu'), await said('помогите мне')], ['', '']);
  check('banned: own data and payments on the site', [(await site('reminders', { pass: me.pass, on: false })).body.ok, (await site('plus', { pass: me.pass })).body.ok, (await site('restore', { pass: me.pass, owner: 200 })).body.ok, (await site('plus_buy', { pass: me.pass, kind: 'month' })).body.ok], [true, true, false, false]);
  await panel('lift', { pass: boss.pass, id: 610, kind: 'ban' });
  check('site admin: cannot restrict themselves', (await panel('restrict', { pass: boss.pass, id: ADMIN, kind: 'ban' })).body.ok, false);
  // Files: to support from the clients' site, to a person and as a post from the admin's. The caption cannot add a field.
  const bytes = (text) => Array.from(new TextEncoder().encode(text));
  const file = async (which, pass, headers, data = 'DATA') => {
    const all = { 'x-pass': pass, 'x-kind': 'photo', 'x-name': 'photo.jpg', 'content-length': String(data.length), ...headers };
    const response = await worker.fetch({ url: `https://bot.example/api/${which}/file`, method: 'POST', headers: { get: (k) => (k in all ? all[k] : null) },
      body: { pipeTo: async (to) => { await to.getWriter().write(bytes(data)); } } }, env);
    return { status: response.status, body: JSON.parse(response.body) };
  };
  q('DELETE FROM ai_log WHERE user_id = 610');
  sent.length = 0;
  const trick = 'Снимок\r\n--x\r\ncontent-disposition: form-data; name="chat_id"\r\n\r\n5';
  r = await file('site', me.pass, { 'x-text': encodeURIComponent(trick) });
  const photo = sent.find((m) => m.method === 'sendPhoto');
  check('file: reaches the inbox whole', [r.body.ok, photo.whole, photo.photo, photo.chat_id !== '5', photo.caption.includes('(id 610)')], [true, true, { name: 'photo.jpg', data: 'DATA' }, true, true]);
  check('file: in the chat, and answerable', [/^📎 Фото\nСнимок/.test(r.body.messages[0].text), q('SELECT COUNT(*) AS c FROM support WHERE user_id = 610')[0].c > 0], [true, true]);
  r = await file('site', me.pass, { 'x-kind': 'video', 'x-size': '640,360,12', 'x-name': encodeURIComponent('a"b.mp4') });
  const video = sent.find((m) => m.method === 'sendVideo');
  check('file: a video with its size, a clean name', [r.body.ok, video.width, video.height, video.duration, video.video.name], [true, '640', '360', '12', 'a_b.mp4']);
  check('file: refused without a pass, too big, of another kind', [(await file('site', 'x', {})).status, (await file('site', me.pass, { 'content-length': String(11 << 20) })).body.ok, (await file('site', me.pass, { 'x-kind': 'constructor' })).body.ok], [401, false, false]);
  await panel('restrict', { pass: boss.pass, id: 610, kind: 'mute', seconds: 3600 });
  check('file: a muted person cannot send', (await file('site', me.pass, {})).body.ok, false);
  await panel('lift', { pass: boss.pass, id: 610, kind: 'mute' });
  check('file: the clients\' pass does not open the panel\'s', [(await file('admin', me.pass, {})).status, (await file('admin', bossAsClient.pass, {})).status], [401, 401]);
  sent.length = 0;
  r = await file('admin', boss.pass, { 'x-to': '610', 'x-text': encodeURIComponent('Вот так') });
  check('file: from the admin to a person', [r.body.ok, sent.filter((m) => m.method === 'sendPhoto').map((m) => [m.chat_id, m.caption]), r.body.messages.slice(-1)[0].text, r.body.live], [true, [['610', 'Вот так']], '📎 Фото\nВот так', true]);
  await panel('give', { pass: boss.pass, id: 610 });
  r = await file('admin', boss.pass, { 'x-text': encodeURIComponent('<b>Пост</b>') });
  check('file: a post waits for the confirmation', [r.body.ok, r.body.count > 0, q("SELECT value FROM kv WHERE key = 'pending_post'")[0].value.includes(String(r.body.post)), q('SELECT COUNT(*) AS c FROM broadcast_queue')[0].c], [true, true, true, 0]);
  await panel('post_cancel', { pass: boss.pass });
  // A broadcast goes only after the preview is confirmed, and only once.
  const queued = () => q('SELECT COUNT(*) AS c FROM broadcast_queue')[0].c;
  r = await panel('post_preview', { pass: boss.pass, text: '<b>Новость</b>' });
  const shownPost = r.body;
  check('site admin: preview sends nothing out', [shownPost.ok, shownPost.count > 0, queued()], [true, true, 0]);
  check('site admin: another post is not sent', [(await panel('post_send', { pass: boss.pass, post: shownPost.post + 1 })).body.ok, queued()], [false, 0]);
  r = await panel('post_send', { pass: boss.pass, post: shownPost.post });
  check('site admin: post queued', [r.body.count, queued()], [shownPost.count, shownPost.count]);
  check('site admin: not sent twice', [(await panel('post_send', { pass: boss.pass, post: shownPost.post })).body.ok, queued()], [false, shownPost.count]);
  q('DELETE FROM broadcast_queue'); q('DELETE FROM broadcasts');
  for (const action of ['overview', 'user', 'dialogs', 'feedback', 'ai']) check('site admin: ' + action, (await panel(action, { pass: boss.pass, id: 610 })).body.ok, true);
  const page = async (path) => worker.fetch({ url: 'https://bot.example' + path, method: 'GET', headers: { get: () => null } }, env);
  const clientPage = await page('/'), adminPage = await page('/admin');
  check('clients\' page: public part in, no one named', [clientPage.status, /Как установить AstraGram/.test(clientPage.body), /Боту:|Клиент ругается/.test(clientPage.body), clientPage.body.includes(String(ADMIN)), /script-src 'sha256-/.test(clientPage.headers['content-security-policy'])], [200, true, false, false, true]);
  check('clients\' page: nothing of the admin\'s', /api\/admin|post_send|limitPerson|админ/i.test(clientPage.body), false);
  check('admin\'s page: nothing of the clients\'', /api\/site|VIEWS\.support|Мои огоньки/.test(adminPage.body), false);
  sent.length = 0;
  await update({ message_id: 401, from: admin, chat: { id: ADMIN, type: 'private' }, text: '/menu' });
  check('/menu: the admin gets only the panel', sent.filter((m) => m.method === 'sendMessage').map((m) => m.reply_markup.inline_keyboard.flat().filter((b) => b.web_app).map((b) => b.web_app.url)), [['https://bot.example/admin']]);
  const panelFor = async (text, extra = {}) => { sent.length = 0; await update({ message_id: 402, from: admin, chat: { id: ADMIN, type: 'private' }, text, ...extra }); return sent.filter((m) => m.method === 'sendMessage').map((m) => m.reply_markup.inline_keyboard[0][0].web_app.url.replace('https://bot.example', '')).join(); };
  check('the admin\'s commands open the panel', [await panelFor('/post'), await panelFor('/plus on'), await panelFor('/dialog 610'), await panelFor('/ban 610 спам'), await panelFor('/plus give 610'), await panelFor('/ai_off'), await panelFor('/banlist'), await panelFor('/stats')],
    ['/admin?s=post', '/admin?s=plus', '/admin?s=dialog&id=610', '/admin?s=user&id=610', '/admin?s=user&id=610', '/admin?s=ai', '/admin?s=bans', '/admin']);
  check('and change nothing by themselves', [q('SELECT COUNT(*) AS c FROM bot_bans')[0].c, q("SELECT COUNT(*) AS c FROM kv WHERE key = 'plus_sales' AND value = '1'")[0].c], [0, 0]);
  sent.length = 0;
  await update({ message_id: 400, from: { id: 612, first_name: 'N', language_code: 'ru' }, chat: { id: 612, type: 'private' }, text: '/start' });
  check('/start opens the site', sent.filter((m) => m.method === 'sendMessage').map((m) => m.reply_markup.inline_keyboard[0][0].web_app.url), ['https://bot.example/']);
  await site('delete', { pass: me.pass });
  check('site: data deleted', q('SELECT (SELECT COUNT(*) FROM ai_log WHERE user_id = 610) + (SELECT COUNT(*) FROM friends WHERE tg_id = 610) + (SELECT COUNT(*) FROM profiles WHERE tg_id = 610) AS c')[0].c, 0);
  q('DELETE FROM ai_log WHERE user_id IN (611, 612)');
  sent.length = 0;

  // 13b. The AI's daily allowance is spent: a common question gets the playbook's own answer, the rest go to the admin.
  globalThis.console = globalThis.console || {};
  console.error = console.error || (() => {});
  globalThis.setTimeout = globalThis.setTimeout || ((done) => Promise.resolve().then(done));
  let asked = 0;
  env.AI = { run: async () => { asked++; throw new Error('4006: you have used up your daily free allocation of 10,000 neurons'); } };
  // The answers are read on the site; the chat says there is one.
  q('DELETE FROM ai_log WHERE user_id = 810');
  const logged = () => q('SELECT answer, handed_off FROM ai_log WHERE user_id = 810 ORDER BY id DESC LIMIT 1')[0];
  await say('не приходят уведомления', 106);
  check('no neurons: ready answer', /Уведомления без push/.test(logged().answer), true);
  check('no neurons: no notes to the bot in it', /Боту:|Слова:/.test(logged().answer), false);
  check('no neurons: the chat points to it', [/Ответ на ваш вопрос/.test(replies().slice(-1)[0].text), opens().slice(-1)[0]], [true, '/?s=support']);
  sent.length = 0;
  await say('у меня странная полоска сверху', 107);
  check('no neurons: tried once, then left alone', asked, 1);
  check('no neurons: unknown question passed on', [logged().handed_off, inbox().length, /передан разработчику/.test(replies()[0].text)], [1, 1, true]);
  await say('я задонатил звезды и ничего', 108);
  check('no neurons: money reaches the developer', [logged().answer.length > 20, logged().handed_off], [true, 1]);
  await say('привет', 109);
  check('no neurons: greeting answered', /Рады вас видеть/.test(logged().answer), true);
  sent.length = 0;
  const reader = (await hello(810)).pass;
  r = await site('send', { pass: reader, text: 'где смотреть удаленные сообщения и как переводить чат на английский' });
  check('no neurons: topics offered and passed on', [r.body.topics.length > 0, r.body.topics.every((x) => x.q && x.a.length > 20 && !/Боту:|Слова:/.test(x.a)), inbox().length], [true, true, 1]);
  // The spare helper (Groq) answers when Cloudflare does not, and gets the question without the client's name.
  const realFetch = globalThis.fetch, groq = [];
  globalThis.AbortSignal = globalThis.AbortSignal || { timeout: () => undefined };
  globalThis.fetch = async (url, init) => {
    if (!String(url).includes('api.groq.com')) return realFetch(url, init);
    groq.push(init.body);
    return { ok: true, status: 200, json: async () => ({ choices: [{ message: { content: 'Ответ запасного помощника' } }] }), text: async () => '' };
  };
  env.GROQ_API_KEY = 'test';
  sent.length = 0;
  await say('у меня странная полоска сверху', 111);
  check('groq: answers the client', /Ответ запасного помощника/.test(logged().answer), true);
  check('groq: asked once, no id in the request', [groq.length, /810/.test(groq[0] || '')], [1, false]);
  globalThis.fetch = realFetch;
  delete env.GROQ_API_KEY;
  q("DELETE FROM kv WHERE key = 'ai_spent'");
  delete env.AI;

  // 13c. The widget's numbers: sums only, kept for a while, and no failure when YouTube does not answer.
  r = await worker.fetch({ url: 'https://bot.example/api/stats', method: 'GET', headers: { get: () => null } }, env);
  const stats = typeof r.body === 'string' ? JSON.parse(r.body) : r.body;
  check('stats: accounts', stats.users, q('SELECT COUNT(*) AS c FROM (SELECT tg_id FROM owners UNION SELECT tg_id FROM badges)')[0].c);
  check('stats: only numbers', Object.entries(stats).every(([k, v]) => k === 'youtube' || typeof v === 'number'), true);

  // 14. "Delete my data": every table, proven by the token or by signed web-app data.
  q("INSERT OR REPLACE INTO profiles (tg_id, first_name, last_name, username, updated_at) VALUES (200, 'C', '', 'c', 1)");
  q('INSERT OR REPLACE INTO friends (tg_id, started_at, stopped) VALUES (200, 0, 0)');
  q("INSERT OR REPLACE INTO premium_look (tg_id, look, updated_at) VALUES (200, '{}', 1)");
  q('INSERT OR REPLACE INTO custom_rating (tg_id, level, updated_at) VALUES (200, 5, 1)');
  q("INSERT OR REPLACE INTO custom_profile (tg_id, data, updated_at) VALUES (200, '{}', 1)");
  q("INSERT INTO feedback (kind, text, tg_id, verified, ip, app, created_at) VALUES ('bug', 'x', 200, 1, '1.1.1.1', '', 1)");
  r = await post('/api/delete', {}, { authorization: 'Bearer ' + TOKENS.C });
  check('delete: ok', [r.status, r.body.ok], [200, true]);
  check('delete: confirmed transfers and gifts taken back', q('SELECT (SELECT COUNT(*) FROM gram_seen WHERE tg_id = 200) + (SELECT COUNT(*) FROM visual_gift_taken WHERE from_id = 200) AS c')[0].c, 0);
  check('delete: transfers', q('SELECT COUNT(*) AS c FROM gram_transfers WHERE to_id = 200 OR from_id = 200')[0].c, 0);
  for (const [table, column] of [['owners', 'tg_id'], ['profiles', 'tg_id'], ['friends', 'tg_id'], ['feedback', 'tg_id'], ['premium_look', 'tg_id'], ['custom_rating', 'tg_id'], ['custom_profile', 'tg_id']]) {
    check(`delete: ${table} cleared`, q(`SELECT COUNT(*) AS c FROM ${table} WHERE ${column} = 200`)[0].c, 0);
  }
  r = await post('/api/delete', {}, { authorization: 'Bearer ' + TOKENS.C });
  check('delete: unknown token refused', r.status, 403);
  q("INSERT OR REPLACE INTO profiles (tg_id, first_name, last_name, username, updated_at) VALUES (300, 'D', '', 'd', 1)");
  r = await post('/api/delete', { initData: call({ op: 'webappdata', id: 300 }) });
  check('delete by signed data: ok', [r.status, r.body.ok], [200, true]);
  check('delete by signed data: profile cleared', q('SELECT COUNT(*) AS c FROM profiles WHERE tg_id = 300')[0].c, 0);

  {
  const seconds = () => Math.floor(Date.now() / 1000);
  // 15. A deleted account's devices are told so (410) and not that their link expired (401); a new link works.
  const as = (token) => ({ authorization: 'Bearer ' + token });
  const link = (hash, id, tz = 0, lastSync = 0) => q('INSERT OR REPLACE INTO owners (token_hash, tg_id, name, created_at, last_sync, tz) VALUES (?, ?, ?, ?, ?, ?)', [hash, id, 'Имя', seconds(), lastSync, tz]);
  const hashOf = (token) => call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode(token)) });
  const D1 = 'd'.repeat(48), D2 = 'e'.repeat(48);
  for (const path of ['/api/hello', '/api/sync', '/api/badge', '/api/gifts']) {
    check(`deleted account: ${path}`, (await post(path, {}, as(TOKENS.C))).status, 410);
  }
  check('unknown token', (await post('/api/hello', {}, as('f'.repeat(48)))).status, 401);
  link(hashOf(D1), 400); link(hashOf(D2), 400);
  q("INSERT INTO visual_gift_received (id, to_id, from_id, gift_id, created_at) VALUES (90001, 401, 400, '5', ?)", [seconds()]);
  q("INSERT INTO visual_gift_meta (tg_id, ref, text) VALUES (401, 'r90001', 'подпись')");
  q("INSERT INTO visual_gift_meta (tg_id, ref, text) VALUES (400, 'o5', 'x')");
  q("INSERT INTO visual_gift_worn (tg_id, ref, updated_at) VALUES (400, 'o5', 1)");
  await post('/api/unlink', {}, as(D1));
  check('unlink: texts on sent gifts, own gift settings and the worn gift go', q("SELECT (SELECT COUNT(*) FROM visual_gift_meta WHERE tg_id IN (400, 401)) + (SELECT COUNT(*) FROM visual_gift_worn WHERE tg_id = 400) AS c")[0].c, 0);
  check('unlink: another device may link again', (await post('/api/hello', {}, as(D2))).status, 401);
  link(hashOf(D1), 400); link(hashOf(D2), 400);
  q("INSERT INTO visual_gift_received (id, to_id, from_id, gift_id, created_at) VALUES (90002, 401, 400, '5', ?)", [seconds()]);
  q("INSERT INTO visual_gift_meta (tg_id, ref, text) VALUES (401, 'r90002', 'подпись')");
  await post('/api/delete', {}, as(D1));
  check('delete: the text on a sent gift goes', q("SELECT COUNT(*) AS c FROM visual_gift_meta WHERE tg_id = 401")[0].c, 0);
  check('delete: the other device hears it', (await post('/api/hello', {}, as(D2))).status, 410);
  check('delete: nothing says whose the tokens were', Object.keys(q('SELECT * FROM revoked_tokens LIMIT 1')[0]), ['token_hash', 'created_at']);

  // 16. Hello, the badge and the gifts at launch do not turn the streak sync away; two syncs in a row still are.
  const syncBody = (friends) => ({ v: 2, pairs: friends.map((f) => pair(f, 20400)), tz: 10800 });
  for (const [path, body] of [['/api/hello', {}], ['/api/badge', { show: true, check: [] }], ['/api/gifts', { check: [] }]]) {
    link(hashOf(D1), 410);
    await post(path, body, as(D1));
    check(`sync right after ${path}`, (await post('/api/sync', syncBody([]), as(D1))).status, 200);
  }
  check('two syncs in a row', (await post('/api/sync', syncBody([]), as(D1))).status, 429);
  const E1 = '2'.repeat(48);
  await post('/api/login', { initData: call({ op: 'webappdata', id: 410 }) }, as(E1));
  check('a new link takes the account\'s time zone', q('SELECT tz FROM owners WHERE token_hash = ?', [hashOf(E1)]).map((x) => x.tz), [10800]);

  // 17. People the daily limit left out hear about their streak later, once, in their language.
  for (let i = 0; i < 40; i++) q('INSERT OR REPLACE INTO friends (tg_id, started_at, stopped) VALUES (?, 0, 0)', [7000 + i]);
  q("INSERT INTO friend_lang (tg_id, lang) SELECT tg_id, 'en' FROM friends WHERE tg_id BETWEEN 7000 AND 7039");
  const many = Array.from({ length: 40 }, (_, i) => 7000 + i);
  const told = () => sent.filter((m) => m.method === 'sendMessage' && m.chat_id >= 7000 && m.chat_id < 7040);
  const syncAgain = async () => { sent.length = 0; q('UPDATE owners SET last_sync = 0'); return post('/api/sync', syncBody(many), as(D1)); };
  await syncAgain();
  const first = told();
  check('the limit leaves some out', first.length > 0 && first.length < 40, true);
  check('told in English', [/started a streak with you/.test(first[0].text), /Open AstraGram/.test(JSON.stringify(first[0].reply_markup)), /[а-я]/i.test(first[0].text.replace('Имя', '').replace(/Имя/g, ''))], [true, true, false]);
  await syncAgain();
  check('nobody more the same day', told().length, 0);
  const heard = new Set(first.map((m) => m.chat_id));
  for (let day = 0; day < 40 && heard.size < 40; day++) {
    q('UPDATE notify_log SET created_at = created_at - 90000');
    await syncAgain();
    for (const m of told()) { check('told once', heard.has(m.chat_id), false); heard.add(m.chat_id); }
  }
  check('in the end everyone is told', [heard.size, q('SELECT COUNT(*) AS c FROM notify_pending')[0].c], [40, 0]);

  // The evening reminder is in their language too.
  const tzNow = (19 * 3600) - (seconds() % 86400), today = Math.floor((seconds() + tzNow) / 86400);
  q('UPDATE owners SET tz = ? WHERE tg_id = 410', [tzNow]);
  q('DELETE FROM pairs WHERE owner_id = 410 AND friend_id != 7000');
  q('UPDATE pairs SET count = 1, today_done = 0, theirs = 1, day = ?, updated_at = ?, reminded_day = -1 WHERE owner_id = 410', [today, seconds()]);
  sent.length = 0;
  let reminding;
  await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 15) }, env, { waitUntil: (p) => { reminding = p; } });
  await reminding;
  check('reminder in English', told().map((m) => m.text), ['🔥 1 day with Имя: write 2 more today to keep the streak alive.']);

  // 18. "I don't know them" is taken back by opening the invite.
  q('INSERT INTO muted (friend_id, owner_id) VALUES (810, 410)');
  await say('/start f410', 200);
  check('the invite takes the mute back', q('SELECT COUNT(*) AS c FROM muted WHERE friend_id = 810 AND owner_id = 410')[0].c, 0);

  // 19. The cleanup keeps what is in use and removes what the policy says goes.
  const old = seconds() - 100 * 86400;
  q('DELETE FROM owners'); q('DELETE FROM visual_gift_received'); q('DELETE FROM visual_gift_meta'); q('DELETE FROM visual_gift_worn'); q('DELETE FROM premium_look'); q('DELETE FROM kv'); q('DELETE FROM bot_bans');
  link(hashOf(D1), 500, 0, seconds());
  q('INSERT INTO owners (token_hash, tg_id, name, created_at, last_sync) VALUES (?, 501, ?, ?, ?)', ['gone', 'X', old, old]);
  q('INSERT INTO owners (token_hash, tg_id, name, created_at, last_sync) VALUES (?, 502, ?, ?, ?)', ['away', 'X', old, seconds() - 40 * 86400]);
  const gift = (id, to, from) => { q("INSERT INTO visual_gift_received (id, to_id, from_id, gift_id, created_at) VALUES (?, ?, ?, '5', ?)", [id, to, from, old]); q("INSERT INTO visual_gift_meta (tg_id, ref, text) VALUES (?, ?, 't')", [to, 'r' + id]); };
  gift(1, 500, 501); gift(2, 501, 500); gift(3, 502, 599); gift(4, 598, 500); gift(5, 598, 599);
  for (const id of [500, 501, 502]) q("INSERT INTO premium_look (tg_id, look, updated_at) VALUES (?, '{}', ?)", [id, old]);
  q("INSERT INTO visual_gift_worn (tg_id, ref, updated_at) VALUES (500, 'r1', ?), (501, 'r2', ?)", [old, old]);
  for (const key of ['aih:1', 'sup:1', 'live:1', 'bannote:1', 'bannote:2', 'stats']) q("INSERT INTO kv (key, value, updated_at) VALUES (?, '1', ?)", [key, old]);
  q("INSERT INTO kv (key, value, updated_at) VALUES ('aih:2', '1', ?)", [seconds()]);
  q("INSERT INTO bot_bans (tg_id, kind, created_at) VALUES (2, 'ban', 1)");
  q("INSERT INTO revoked_tokens (token_hash, created_at) VALUES ('oldest', 1)");
  let cleaning;
  const clean = async () => { await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, 8) }, env, { waitUntil: (p) => { cleaning = p; } }); await cleaning; };
  await clean();
  check('cleanup: gifts', q('SELECT id FROM visual_gift_received ORDER BY id').map((x) => x.id), [1, 3, 4]);
  check('cleanup: their texts', q('SELECT ref FROM visual_gift_meta ORDER BY ref').map((x) => x.ref), ['r1', 'r3', 'r4']);
  check('cleanup: worn', q('SELECT tg_id FROM visual_gift_worn').map((x) => x.tg_id), [500]);
  check('cleanup: looks of accounts still connected', q('SELECT tg_id FROM premium_look').map((x) => x.tg_id), [500, 502]);
  check('cleanup: an account away a month keeps its gifts', q('SELECT tg_id FROM account_left').map((x) => x.tg_id), [502]);
  check('cleanup: kv', q("SELECT key FROM kv WHERE key LIKE '%:%' OR key = 'stats' ORDER BY key").map((x) => x.key), ['aih:2', 'bannote:2', 'stats']);
  check('cleanup: old revoked tokens', q("SELECT COUNT(*) AS c FROM revoked_tokens WHERE token_hash = 'oldest'")[0].c, 0);
  q('UPDATE account_left SET left_at = ?', [old]);
  await clean();
  check('cleanup: and loses them after 90 days', q('SELECT id FROM visual_gift_received ORDER BY id').map((x) => x.id), [1, 4]);
  check('cleanup: and its look', q('SELECT tg_id FROM premium_look').map((x) => x.tg_id), [500]);
  }

  // 20. AstraGram Plus.
  {
  const hashOf = (token) => call({ op: 'sha256', bytes: Array.from(new TextEncoder().encode(token)) });
  const seconds = () => Math.floor(Date.now() / 1000);
  q('DELETE FROM owners'); q('DELETE FROM kv'); q('DELETE FROM bot_bans'); q('DELETE FROM check_budget');
  for (const [k, id] of [['A', 100], ['C', 200]]) q('INSERT INTO owners (token_hash, tg_id, name, created_at) VALUES (?, ?, ?, ?)', [hashOf(TOKENS[k]), id, k, seconds()]);
  const plus = (device, body) => post('/api/plus', body, { authorization: 'Bearer ' + TOKENS[device] });
  const person = (id) => ({ id, first_name: 'P' + id, language_code: 'ru' });
  const pre = async (id, payload, stars) => {
    sent.length = 0;
    await worker.fetch({ url: 'https://bot.example/tg', method: 'POST', headers: { get: () => WEBHOOK }, json: async () => ({ pre_checkout_query: { id: 'q', from: person(id), currency: 'XTR', total_amount: stars, invoice_payload: payload } }) }, env);
    return sent.find((m) => m.method === 'answerPreCheckoutQuery').ok;
  };
  const pay = (id, payload, stars, charge, extra = {}) => update({ message_id: 900, date: seconds(), from: person(id), chat: { id, type: 'private' }, successful_payment: { currency: 'XTR', total_amount: stars, invoice_payload: payload, telegram_payment_charge_id: charge, ...extra } });
  const state = async (d) => (await plus(d, {})).body;
  const seen = async (d, id) => (await post('/api/gifts', { check: [id] }, { authorization: 'Bearer ' + TOKENS[d] })).body;
  const kvOff = async (on) => manage('plus_sales', { on });
  const bossPass = (await post('/api/admin', { action: 'hello', initData: call({ op: 'webappdata', id: ADMIN }) })).body.pass;
  const manage = async (action, more) => (await post('/api/admin', { action, pass: bossPass, ...more })).body;
  const passes = {};
  const onSite = async (id, action, more) => {
    passes[id] = passes[id] || (await post('/api/site', { action: 'hello', initData: call({ op: 'webappdata', id }) })).body.pass;
    return (await post('/api/site', { action, pass: passes[id], ...more })).body;
  };
  const month = (n) => ({ subscription_expiration_date: seconds() + n * 86400, is_recurring: true, is_first_recurring: true });

  check('plus: off by default', [(await state('A')).sales, (await state('A')).active, (await plus('A', { buy: 'month' })).status, await pre(100, 'plus:month:100', 100)], [false, false, 409, false]);
  check('plus: the admin can try it', await pre(admin.id, 'plus:month:100', 100), true);
  check('plus: no look without it', (await plus('A', { look: { badge: 'plus' } })).status, 403);
  sent.length = 0;
  await update({ message_id: 901, from: person(100), chat: { id: 100, type: 'private' }, text: '/plus on' });
  check('plus: the app offers nothing yet', (await seen('A', 200)).plusOffered, false);
  check('plus: only the admin turns it on', (await state('A')).sales, false);
  check('plus: the panel turns it on', (await manage('plus_sales', { on: true })).sales, true);
  r = await state('A');
  check('plus: on, early price, one of the first', [r.sales, r.prices, r.first], [true, { month: 100, year: 250, yearLater: 500, yearEarly: 50, forever: 250, foreverLater: 500, early: 0 }, true]);
  sent.length = 0;
  r = await plus('A', { buy: 'month' });
  const invoice = sent.find((m) => m.method === 'createInvoiceLink');
  check('plus: a monthly invoice', [r.body.link, invoice.payload, invoice.subscription_period, invoice.currency], ['https://t.me/$invoice', 'plus:month:100', 2592000, 'XTR']);
  check('plus: wrong price refused', [await pre(100, 'plus:month:1', 1), await pre(100, 'plus:month:100', 1), await pre(100, 'plus:year:500', 500), await pre(100, 'plus:month:100', 100)], [false, false, false, true]);

  await pay(100, 'plus:month:100', 100, 'c1', month(30));
  await pay(100, 'plus:month:100', 100, 'c1', month(30));
  r = await state('A');
  check('plus: a month, the repeated update counted once', [r.active, r.forever, r.renews, r.refund, q('SELECT COUNT(*) AS c FROM plus_payments')[0].c], [true, false, true, 100, 1]);
  check('plus: a second subscription refused, a year allowed, forever no more', [await pre(100, 'plus:month:100', 100), await pre(100, 'plus:year:250', 250), await pre(100, 'plus:forever:250', 250)], [false, true, false]);
  q('UPDATE plus_payments SET expires_at = ?', [seconds() + 60]); q('UPDATE plus SET until = ?', [seconds() + 60]);
  await kvOff(false);
  check('plus: the renewal passes with sales off', [await pre(100, 'plus:month:100', 100), await pre(200, 'plus:month:100', 100)], [true, false]);
  await kvOff(true);
  sent.length = 0;
  await pay(100, 'plus:month:100', 100, 'c2', { ...month(30), is_first_recurring: false });
  check('plus: renewed quietly', [(await state('A')).until > seconds() + 29 * 86400, sent.some((m) => m.chat_id === 100)], [true, false]);

  check('plus: look and number', [(await plus('A', { look: { name: [255, 65280], badge: 'plus', frame: 'Bad Name', x: 1 }, number: 777 })).body.look, (await state('A')).number], [{ name: [255, 65280], badge: 'plus' }, 777]);
  const layout = { avatar: 'none', name: 'right', entrance: 'type' };
  const setLook = async (look) => (await plus('A', { look })).body.look;
  check('plus: a layout', await setLook({ frame: 'gold', layout: { ...layout, gifts: 'Bad Name', x: 'left' } }), { frame: 'gold', layout });
  check('plus: an older app leaves it', await setLook({ frame: 'ice' }), { frame: 'ice', layout });
  check('plus: the usual layout again', await setLook({ frame: 'ice', layout: {} }), { frame: 'ice' });
  await setLook({ name: [255, 65280], badge: 'plus' });
  r = await seen('C', 100);
  check('plus: others see it', [r.plus[100], r.first], [{ name: [255, 65280], badge: 'plus', number: 777 }, [100, 200]]);

  await pay(200, 'plus:forever:250', 250, 'f1');
  check('plus: a taken number refused', [(await plus('C', { number: 777 })).status, (await plus('C', { number: 0 })).status, (await plus('C', { number: 778 })).status], [409, 400, 200]);
  r = await state('C');
  check('plus: forever', [r.active, r.forever, r.until, r.prices.yearEarly], [true, true, 0, 49]);
  check('plus: forever needs nothing more', [await pre(200, 'plus:month:100', 100), await pre(200, 'plus:forever:250', 250)], [false, false]);

  // A year over a month: it starts at the month's end, and the month's renewal is stopped by its first charge.
  sent.length = 0;
  const monthEnd = (await state('A')).until;
  await pay(100, 'plus:year:250', 250, 'f2');
  await pay(100, 'plus:year:250', 250, 'f2');
  const edit = sent.find((m) => m.method === 'editUserStarSubscription');
  r = await state('A');
  check('plus: a year on top of the month', [r.until - monthEnd, r.forever, r.paidAhead, r.refund], [365 * 86400, false, true, 250]);
  check('plus: nothing more to buy', [await pre(100, 'plus:month:100', 100), await pre(100, 'plus:year:250', 250), (await plus('A', { buy: 'year' })).body.message.includes('уже оплачен до')], [false, false, true]);
  check('plus: the month is not charged again', [edit && edit.telegram_payment_charge_id, edit && edit.is_canceled, (await state('A')).renews], ['c1', true, false]);
  sent.length = 0;
  r = (await plus('A', { refund: true })).body;
  check('plus: refund gives the month back', [sent.find((m) => m.method === 'refundStarPayment').telegram_payment_charge_id, r.active, r.forever, r.refund], ['f2', true, false, 0]);
  check('plus: one refund per account', (await plus('A', { refund: true })).status, 409);

  // 1.0.117's second button asks for "forever": the invoice is for 12 months and says so, and the bot writes nothing.
  q('UPDATE plus_payments SET refunded = 1 WHERE charge_id = ?', ['f1']); q('UPDATE plus SET forever = 0 WHERE tg_id = 200');
  sent.length = 0;
  r = await plus('C', { buy: 'forever' });
  const offer = sent.find((m) => m.method === 'createInvoiceLink');
  check('plus: the old button sells 12 months', [r.status, Boolean(r.body.link), offer.payload, offer.title, offer.description.includes('12 месяцев'), sent.some((m) => m.method === 'sendMessage')], [200, true, 'plus:year:250', 'AstraGram Plus на 12 месяцев', true, false]);
  await pay(200, 'plus:year:250', 250, 'y1');
  check('plus: a year from today', Math.abs((await state('C')).until - seconds() - 365 * 86400) < 5, true);
  q("DELETE FROM plus_payments WHERE charge_id = 'y1'"); q("UPDATE plus_payments SET refunded = 0 WHERE charge_id = 'f1'"); q('UPDATE plus SET forever = 1, until = 0 WHERE tg_id = 200');

  // Ended: hidden at once, the number kept for a month, then free.
  q('UPDATE plus_payments SET expires_at = ? WHERE tg_id = 100', [seconds() - 2 * 86400]); q('UPDATE plus SET until = ? WHERE tg_id = 100', [seconds() - 2 * 86400]);
  check('plus: ended, seen by nobody', [(await seen('C', 100)).plus[100], (await state('A')).active, (await state('A')).number], [undefined, false, 777]);
  let work;
  const cron = async (minute) => { await worker.scheduled({ scheduledTime: Date.UTC(2026, 0, 1, 0, minute) }, env, { waitUntil: (p) => { work = p; } }); await work; };
  await cron(8);
  check('plus: the number waits', q('SELECT number FROM plus WHERE tg_id = 100')[0].number, 777);
  q('UPDATE plus SET until = ? WHERE tg_id = 100', [seconds() - 40 * 86400]);
  await cron(8);
  check('plus: then it is free', q('SELECT number FROM plus WHERE tg_id = 100')[0].number, null);

  // The Stars history: a lost payment, a refund made elsewhere, an earlier donation; a later one gives nothing.
  const launch = Number(q("SELECT value FROM kv WHERE key = 'plus_launch'")[0].value);
  const from = (id, payload) => ({ type: 'user', user: { id }, transaction_type: 'invoice_payment', invoice_payload: payload });
  starHistory = [
    { id: 'd1', amount: 50, date: launch - 100, source: from(301, 'donate:50') },
    { id: 'lost', amount: 250, date: seconds(), source: from(302, 'plus:forever:250') },
    { id: 'f1', amount: 250, date: seconds(), source: from(200, 'plus:forever:250') },
    { id: 'f1', amount: 250, date: seconds(), receiver: { type: 'user', user: { id: 200 } } },
    { id: 'd2', amount: 50, date: launch + 100, source: from(303, 'donate:50') },
  ];
  await cron(9);
  await cron(9);
  check('plus: history', q('SELECT tg_id, forever FROM plus WHERE tg_id IN (200, 301, 302, 303) ORDER BY tg_id').map((x) => [x.tg_id, x.forever]), [[200, 0], [301, 1], [302, 1]]);

  // A photo or a clip behind the profile.
  {
    const plainFetch = globalThis.fetch, posts = [];
    globalThis.FormData = class { constructor() { this.fields = {}; } append(k, v) { this.fields[k] = v; } };
    globalThis.Blob = class { constructor(parts, o) { this.type = o.type; } };
    const realCrypto = globalThis.crypto;
    globalThis.crypto = { ...realCrypto, subtle: realCrypto.subtle, getRandomValues: (a) => { for (let i = 0; i < a.length; i++) a[i] = Math.floor(Math.random() * 256); return a; } };
    globalThis.fetch = async (url, init) => {
      if (init && init.body instanceof FormData) {
        posts.push({ url, ...init.body.fields });
        return { json: async () => ({ ok: true, result: { message_id: 9, chat: { id: 1 }, ...(url.endsWith('/sendPhoto') ? { photo: [{ file_id: 'small' }, { file_id: 'P' }] } : { animation: { file_id: 'V' } }) } }) };
      }
      if (url.endsWith('/getFile')) return { json: async () => ({ ok: true, result: { file_path: 'x/' + JSON.parse(init.body).file_id } }) };
      if (url.includes('/file/bot')) return { ok: true, body: url.split('/').pop() };
      return plainFetch(url, init);
    };
    const jpeg = [0xff, 0xd8, 0xff, 0xe0, 0, 0, 0, 0, 0, 0, 0, 0], mp4 = [0, 0, 0, 24, ...[...'ftypmp42'].map((c) => c.charCodeAt(0))];
    const upload = async (d, bytes, headers = {}) => {
      const all = { authorization: 'Bearer ' + TOKENS[d], 'x-color': '255', ...headers };
      const res = await worker.fetch({ url: 'https://bot.example/api/plus/media', method: 'POST', headers: { get: (k) => all[k] ?? null }, arrayBuffer: async () => new Uint8Array(bytes).buffer }, env);
      return { status: res.status, body: JSON.parse(res.body) };
    };
    const file = async (id) => { const res = await worker.fetch({ url: 'https://bot.example/plus/media/' + id, method: 'GET', headers: { get: () => null } }, env); return [res.status, res.body, res.headers && res.headers['content-type']]; };
    q('UPDATE plus SET forever = 0, until = 0 WHERE tg_id = 100');
    q('UPDATE plus SET forever = 1 WHERE tg_id = 200');
    check('plus media: needs Plus', (await upload('A', jpeg)).status, 403);
    await plus('C', { look: { frame: 'gold', background: 'night', tint: 5, effect: 'snow', media: { id: 'f'.repeat(32), kind: 'photo', color: 1 } } });
    check('plus media: a look cannot name one', (await state('C')).look, { frame: 'gold', background: 'night', effect: 'snow', tint: 5 });
    check('plus media: refused', [(await upload('C', [1, 2, 3])).status, (await upload('C', jpeg, { 'x-color': 'red' })).status, (await upload('C', jpeg, { 'content-length': '99999999' })).status], [400, 400, 413]);
    let m = (await upload('C', jpeg)).body.look;
    const first = m.media.id;
    check('plus media: a photo instead of the colour', [m.frame, m.background, m.tint, m.media.kind, m.media.color, /200/.test(posts[0].caption)], ['gold', undefined, undefined, 'photo', 255, true]);
    check('plus media: served', await file(first), [200, 'P', 'image/jpeg']);
    check('plus media: others see it', (await seen('A', 200)).plus[200].media.id, first);
    check('plus media: a new look keeps it', (await plus('C', { look: { frame: 'ice' } })).body.look.media.id, first);
    const crop = async (c) => { const { zoom, x, y } = (await plus('C', { look: { frame: 'ice' }, ...(c ? { crop: c } : {}) })).body.look.media; return [zoom, x, y]; };
    check('plus media: the part that shows', await crop({ id: first, zoom: 400, x: 0, y: 1000 }), [400, 0, 1000]);
    check('plus media: others see the same part', (({ zoom, x, y }) => [zoom, x, y])((await seen('A', 200)).plus[200].media), [400, 0, 1000]);
    check('plus media: a look without a part keeps it', await crop(null), [400, 0, 1000]);
    check('plus media: a part of another media is not taken', await crop({ id: 'f'.repeat(32), zoom: 2000, x: 1, y: 1 }), [400, 0, 1000]);
    check('plus media: a wrong part fills from the middle', await crop({ id: first, zoom: 9e9, x: -1, y: 0.5 }), [undefined, undefined, undefined]);
    check('plus media: a part sent with the file', (({ zoom, x, y }) => [zoom, x, y])((await upload('C', jpeg, { 'x-crop': '1500,250,0' })).body.look.media), [1500, 250, 0]);
    posts.length = 1;
    m = (await upload('C', mp4)).body.look;
    check('plus media: a new one starts from the middle', m.media.zoom, undefined);
    check('plus media: a clip takes its place', [m.media.kind, await file(m.media.id), (await file(first))[0]], ['video', [200, 'V', 'video/mp4'], 404]);
    const press = (from, data) => update2({ id: 'cb', from, data, message: { chat: { id: admin.id }, message_id: 1 } });
    const update2 = (callback_query) => worker.fetch({ url: 'https://bot.example/tg', method: 'POST', headers: { get: () => WEBHOOK }, json: async () => ({ callback_query }) }, env);
    const button = JSON.parse(posts[1].reply_markup).inline_keyboard[0][0].callback_data;
    await press(person(100), button);
    check('plus media: only the admin takes it down', Boolean((await state('C')).look.media), true);
    await press(admin, button);
    check('plus media: taken down for the owner and others at once', [(await seen('C', 200)).plus[200], (await seen('A', 200)).plus[200]].map((l) => [l.frame, l.media]), [['ice', undefined], ['ice', undefined]]);
    check('plus media: taken down', [(await state('C')).look, (await file(m.media.id))[0]], [{ frame: 'ice' }, 404]);
    await upload('C', jpeg);
    m = (await plus('C', { look: { background: 'rose' }, media: false })).body.look;
    check('plus media: a colour takes its place', m, { background: 'rose' });
    q('UPDATE plus_media SET uploads = 15 WHERE tg_id = 200');
    check('plus media: a day has its limit', (await upload('C', jpeg)).status, 429);
    q("UPDATE plus SET forever = 0, look = '' WHERE tg_id = 200");
    globalThis.fetch = plainFetch;
    globalThis.crypto = realCrypto;
  }

  // Showing gifts to others: free until it starts, then with Plus only. The owner, the admin and the giver still see them.
  q('INSERT INTO owners (token_hash, tg_id, name, created_at) VALUES (?, ?, ?, ?)', [hashOf(TOKENS.B), admin.id, 'B', seconds()]);
  q('DELETE FROM visual_gift_received'); q('DELETE FROM visual_gifts');
  q("INSERT INTO visual_gift_received (id, to_id, from_id, gift_id, created_at) VALUES (1, 200, 100, '5', 1), (2, 200, 9, '6', 1)");
  q("INSERT INTO visual_gifts (tg_id, gifts, updated_at) VALUES (200, '[\"7\"]', ?), (301, '[\"8\"]', ?)", [seconds(), seconds()]);
  q("INSERT INTO visual_gift_worn (tg_id, ref, updated_at) VALUES (200, 'o7', 1)");
  const gifts = async (d, id) => { const b = await seen(d, id); return [b.users[id] || [], (b.received[id] || []).map((x) => x.id).sort(), Boolean(b.worn[id])]; };
  check('gifts: free at first', await gifts('A', 200), [['7'], [1, 2], true]);
  await manage('plus_gifts', { when: 'month' });
  check('gifts: and during the notice', await gifts('A', 200), [['7'], [1, 2], true]);
  await manage('plus_gifts', { when: 'now' });
  check('gifts: without Plus the worn one, and what I gave', await gifts('A', 200), [['7'], [1], true]);
  q("INSERT INTO visual_gift_meta (tg_id, ref, pinned_at) VALUES (200, 'r2', 5)");
  check('gifts: a pinned one first', await gifts('A', 200), [[], [1, 2], false]);
  q('UPDATE visual_gift_received SET from_id = 9');
  check('gifts: one in all', await gifts('A', 200), [[], [2], false]);
  check('gifts: the admin sees all', await gifts('B', 200), [['7'], [1, 2], true]);
  check('gifts: with Plus everyone does', (await gifts('A', 301))[0], ['8']);
  const own = (await post('/api/gifts', {}, { authorization: 'Bearer ' + TOKENS.C })).body;
  check('gifts: the owner sees their own', [own.mine, own.mineReceived.length], [['7'], 2]);
  await manage('plus_gifts', { when: 'off' });
  check('gifts: free again', await gifts('A', 200), [['7'], [1, 2], true]);

  // A payment whose write fails is asked for again.
  const batchless = env.DB.prepare;
  env.DB.prepare = (sql) => { if (/plus_payments/.test(sql)) throw new Error('down'); return batchless(sql); };
  const failed = await pay(304, 'plus:forever:250', 250, 'f4');
  env.DB.prepare = batchless;
  check('plus: a failed write is retried', [failed.status, (await pay(304, 'plus:forever:250', 250, 'f4')).status, q('SELECT forever FROM plus WHERE tg_id = 304')[0].forever], [500, 200, 1]);

  // Deleting the data hides it and keeps what was paid.
  await pay(200, 'plus:forever:250', 250, 'f5');
  await plus('C', { look: { badge: 'plus' }, number: 5 });
  await post('/api/delete', {}, { authorization: 'Bearer ' + TOKENS.C });
  check('plus: deleted', q('SELECT COUNT(*) AS c FROM plus WHERE tg_id = 200')[0].c, 0);
  q('DELETE FROM revoked_tokens');
  q('INSERT INTO owners (token_hash, tg_id, name, created_at) VALUES (?, 200, ?, ?)', [hashOf(TOKENS.C), 'C', seconds()]);
  r = await state('C');
  check('plus: restored on coming back', [r.forever, r.look, r.number], [true, null, 0]);

  // The clients' page: the state, buying, the terms, and one's own refund.
  r = await onSite(305, 'plus');
  check('plus on the site: for sale', [r.ok, r.sales, r.active, r.terms.length > 5, r.look, r.number], [true, true, false, true, undefined, undefined]);
  check('plus on the site: without the app connected', r.linked, false);
  q('INSERT INTO owners (token_hash, tg_id, name, created_at) VALUES (?, 305, ?, ?)', ['plus-linked', 'W', seconds()]);
  check('plus on the site: with the app connected', (await onSite(305, 'plus')).linked, true);
  q("DELETE FROM owners WHERE token_hash = 'plus-linked'");
  sent.length = 0;
  check('plus on the site: an invoice', [(await onSite(305, 'plus_buy', { kind: 'year' })).link, sent.find((m) => m.method === 'createInvoiceLink').payload], ['https://t.me/$invoice', `plus:year:${r.prices.year}`]);
  await pay(305, 'plus:month:100', 100, 'w1', month(30));
  r = await onSite(305, 'plus');
  check('plus on the site: bought', [r.active, r.renews, r.refund, (await onSite(305, 'home')).plus], [true, true, 100, { shown: true, active: true }]);
  check('plus on the site: renewal off', (await onSite(305, 'plus_cancel')).renews, false);
  check('plus on the site: another payment is not refunded by mistake', (await onSite(305, 'plus_refund', { refundId: r.refundId - 1 })).ok, false);
  sent.length = 0;
  const back = await onSite(305, 'plus_refund', { refundId: r.refundId });
  check('plus on the site: refunded once', [back.ok, back.active, sent.filter((m) => m.method === 'refundStarPayment').length, (await onSite(305, 'plus_refund', { refundId: r.refundId })).ok], [true, false, 1, false]);
  // The panel: give, take, refund.
  check('panel: given', [(await manage('plus_give', { id: 306 })).ok, (await onSite(306, 'plus')).forever, (await manage('user', { id: 306 })).plus.given], [true, true, true]);
  check('panel: taken', [(await manage('plus_take', { id: 306 })).ok, (await onSite(306, 'plus')).active], [true, false]);
  await pay(306, 'plus:month:100', 100, 'w2', month(30));
  const card = (await manage('user', { id: 306 })).plus;
  check('panel: another payment is not refunded', (await manage('plus_refund', { id: 306, refundId: card.refundId - 1 })).ok, false);
  check('panel: refunded', [card.refund, (await manage('plus_refund', { id: 306, refundId: card.refundId })).ok, (await onSite(306, 'plus')).active], [100, true, false]);
  }

  print(failures ? `${failures} FAILED` : 'all passed');
})().catch((e) => print('Exception ' + e + '\n' + e.stack));
