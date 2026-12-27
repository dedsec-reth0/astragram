// Checks which messages the support bot refuses without a model (aiKindOf), and that a model's label never reaches a
// client. No network, no secrets. usage: node astragram/streak-bot/test/kinds_test.mjs
import { readFile, writeFile, rm } from 'node:fs/promises';

const here = new URL('./', import.meta.url);
const knowledge = await readFile(new URL('../knowledge.txt', here), 'utf8');
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", () => `const KNOWLEDGE = ${JSON.stringify(knowledge)};`)
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';");
const copy = new URL('./worker.kinds.mjs', here);
await writeFile(copy, source + '\nexport { aiKindOf, aiParse, aiAnswer, aiChecked };\n');
const { aiKindOf, aiParse, aiAnswer, aiChecked } = await import(copy.href);
await rm(copy);

let failed = 0;
const check = (name, got, want) => {
  if (got !== want) failed++;
  console.log(`${got === want ? 'ok  ' : 'FAIL'} ${name} -> ${got}`);
};
const CASES = [
  ['Мне нужно следить за моей девушкой', 'SPY'], ['как проследить за женой', 'SPY'], ['хочу отследить парня', null],
  ['слежка за бывшим', 'SPY'], ['можно прочитать переписку моего мужа?', 'SPY'], ['как читать чужие сообщения', 'SPY'],
  // About the app, or from someone who is being followed: a model answers.
  ['как посмотреть когда был в сети если скрыто', null], ['за мной следит муж, как защититься', null],
  ['как понять что за мной следят люди', null], ['меня взломали, что делать', null], ['где следить за обновлениями', null],
  ['как увидеть удаленную переписку с другом', null], ['может ли девушка увидеть, что я прочитал', null],
  ['как включить режим призрака', null], ['следить за новостями о жене президента', null],
  ['Ꮶꮎꮇꭺɴꭰꭺ ᭄ ☯', 'UNCLEAR'], ['꧁ꔪꝊꞐ꧂ ᭄', 'UNCLEAR'], ['у меня ник ꔪꝊꞐ не показывается', null],
  ['👍', null], ['??', null], ['Salam, necə yükləyim', null], ['როგორ დავაყენო', null], ['iPhone 17', null],
];
for (const [q, want] of CASES) check(q, aiKindOf(q), want);
check('label parsed', aiParse('Понимаю вас. [OFFTOPIC]').kind, 'OFFTOPIC');
check('plain answer has no kind', aiParse('Да, можно.').kind, undefined);

// The whole way with a fake model and an empty store.
const none = { prepare: () => ({ bind: () => ({ first: async () => null, run: async () => ({}), all: async () => ({ results: [] }) }), first: async () => null, all: async () => ({ results: [] }) }) };
let asked = 0;
const env = (answer) => ({ DB: none, AI: { run: async () => { asked++; return { response: answer }; } } });
const off = await aiAnswer(env('Поговорите с соседом. [OFFTOPIC]'), 1, 'соседская кошка опять пришла', true);
check('off topic: the bot\'s own words', /только на вопросы об AstraGram/.test(off.text) && !/сосед|\[/.test(off.text) && !off.human, true);
asked = 0;
const spy = await aiAnswer(env('Есть «Последняя активность»'), 1, 'помоги проследить за женой', true);
check('following someone: refused, no model asked', spy.kind === 'SPY' && asked === 0 && !/активность/i.test(spy.text), true);
// Stores AstraGram is not in: true when the answer must be replaced.
for (const [text, bad] of [
  ['Да, можно. Обновить его можно через RuStore, не удаляя приложение.', true],
  ['Откройте RuStore, найдите AstraGram и нажмите "Обновить".', true],
  ['Его можно скачать через RuStore, добавив источник AstraGram на странице установки.', true],
  ['Нет проблем, скачайте AstraGram в App Store.', true],
  ['Найдите AstraGram в Рустор и нажмите «Обновить».', true],
  ['You can update AstraGram in Google Play.', true], ['Install TestFlight first, then open the link.', true],
  ['Нет, в RuStore AstraGram нет.', false], ['AstraGram нет в App Store, RuStore и Google Play. Обновите его в AltStore.', false],
  ['Через RuStore обновить нельзя, откройте AltStore или SideStore.', false],
  ['AstraGram не распространяется через App Store.', false],
  ['No, AstraGram is not available in the App Store or RuStore.', false],
  ['Откройте AltStore или SideStore и нажмите Update.', false],
  ['Включите «Каналы, скрытые для App Store»: покажет каналы, которые Telegram скрывает.', false],
]) check(`store: ${text}`, aiChecked(text, 'вопрос') !== text, bad);
check('the replacement itself is clean', aiChecked(aiChecked('Обновите в RuStore.', 'вопрос'), 'вопрос').startsWith('Нет, AstraGram нет в App Store'), true);
check('the replacement in English', aiChecked(aiChecked('Update it in RuStore.', 'question'), 'question').startsWith('No, AstraGram is not'), true);
// Claude answers first when its key is set, and the free models take over when it cannot.
const realFetch = globalThis.fetch;
let sent = null, reply = { status: 200, body: { stop_reason: 'end_turn', content: [{ type: 'thinking', thinking: '' }, { type: 'text', text: 'Ответ Claude' }] } };
globalThis.fetch = async (url, init) => { sent = { url, body: JSON.parse(init.body) }; return new Response(JSON.stringify(reply.body), { status: reply.status }); };
const claudeEnv = () => ({ ...env('Ответ запасной'), ANTHROPIC_API_KEY: 'test' });
asked = 0;
check('Claude answers', (await aiAnswer(claudeEnv(), 1, 'расскажи про призрака', true)).text, 'Ответ Claude');
check('only Claude was asked', asked === 0 && sent.url.startsWith('https://api.anthropic.com/'), true);
check('the prompt goes as system', sent.body.system.length > 1000 && sent.body.messages.every((m) => m.role !== 'system') && !('temperature' in sent.body), true);
for (const [name, r] of [['no credit', { status: 400, body: { error: { message: 'credit balance is too low' } } }], ['a refusal', { status: 200, body: { stop_reason: 'refusal', content: [] } }], ['an outage', { status: 529, body: {} }]]) {
  reply = r;
  check(`${name}: the free model answers`, (await aiAnswer(claudeEnv(), 1, 'расскажи про призрака', true)).text, 'Ответ запасной');
}
reply = { status: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: 'Обновите через RuStore.' }] } };
check('the store check covers Claude too', /^Нет, AstraGram нет в App Store/.test((await aiAnswer(claudeEnv(), 1, 'как обновить', true)).text), true);
sent = null;
await aiAnswer(env('x'), 1, 'расскажи про призрака', true);
check('no key: Claude is not asked', sent, null);
globalThis.fetch = realFetch;
process.exit(failed ? 1 : 0);
