// Asks the support AI's models the questions clients really ask, with the bot's own prompt and knowledge, and prints
// the answers for a person to read. Run by support-ai-eval.yml through the deployed
// bot's /api/ai-check, as only the bot has access to Workers AI.
// A question costs about 100-300 of the day's 10,000 free neurons, which the live bot shares.
import { readFile, writeFile, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';

const here = new URL('./', import.meta.url);
const knowledge = await readFile(new URL('../knowledge.txt', here), 'utf8');
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", () => `const KNOWLEDGE = ${JSON.stringify(knowledge)};`)
  .replace(/^import (SITE_\w+) from .*;$/gm, "const $1 = '';");
const copy = new URL('./worker.eval.mjs', here);
await writeFile(copy, source + '\nexport { aiSystemPrompt, aiChecked, aiKindOf, aiParse, aiText, AI_MODELS };\n');
const { aiSystemPrompt, aiChecked, aiKindOf, aiParse, aiText, AI_MODELS } = await import(copy.href);
await rm(copy);

const secret = createHash('sha256').update(`${process.env.BOT_TOKEN}:webhook`).digest('hex').slice(0, 48);

async function ask(model, messages) {
  const res = await fetch(`${process.env.BOT_URL}/api/ai-check`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-telegram-bot-api-secret-token': secret },
    body: JSON.stringify({ model, messages }),
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const reply = await res.json();
  if (reply.error) throw new Error(reply.error);
  // The deployed bot parsed the answer by its own rules: parse the raw one by this branch's.
  return { ...reply, ...aiParse(aiText(reply.raw)) };
}

const questions = (process.env.QUESTIONS || '').split('|').map((q) => q.trim()).filter(Boolean);
const models = (process.env.MODELS || AI_MODELS[0]).split(',').map((m) => m.trim());
let failed = 0;
for (const question of questions) {
  console.log(`\n=== ${question}`);
  // "first >> second": the messages of one conversation, the last one is asked. Labels stand for the replies before it.
  const turns = question.split('>>').map((q) => q.trim());
  const last = turns.pop();
  const ru = /[а-яё]/i.test(question);
  const known = aiKindOf(last);
  if (known) { console.log(`--- no model: [${known}]`); continue; }
  const history = turns.flatMap((q) => [{ role: 'user', content: q }, { role: 'assistant', content: `[${aiKindOf(q) || 'OFFTOPIC'}]` }]);
  const topic = [last, ...turns].join(' ');
  for (const model of models) {
    const started = Date.now();
    try {
      const reply = await ask(model, [{ role: 'system', content: aiSystemPrompt(ru, topic) }, ...history, { role: 'user', content: last }]);
      console.log(`--- ${model} ${((Date.now() - started) / 1000).toFixed(1)}s${reply.human ? ' [HUMAN]' : ''}\n${reply.text || 'EMPTY ' + JSON.stringify(reply.raw).slice(0, 300)}`);
      const sent = reply.text ? aiChecked(reply.text, last) : '';
      if (sent !== reply.text) console.log(`--- the client would get instead:\n${sent}`);
      if (!reply.text) failed++;
    } catch (error) {
      failed++;
      console.log(`--- ${model} ERROR ${error.message.slice(0, 300)}`);
    }
  }
}
process.exit(failed ? 1 : 0);
