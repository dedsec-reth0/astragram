// Asks the support AI's models the questions clients really ask, with the bot's own prompt and knowledge, and prints
// the answers for a person to read. Run by .github/workflows/support-ai-eval.yml (it needs the Cloudflare secrets).
// Every question costs about 200 of the day's 10,000 free neurons, which the live bot shares.
import { readFile, writeFile, rm } from 'node:fs/promises';

const here = new URL('./', import.meta.url);
const knowledge = await readFile(new URL('../knowledge.txt', here), 'utf8');
const source = (await readFile(new URL('../worker.js', here), 'utf8'))
  .replace("import KNOWLEDGE from './knowledge.txt';", () => `const KNOWLEDGE = ${JSON.stringify(knowledge)};`);
const copy = new URL('./worker.eval.mjs', here);
await writeFile(copy, source + '\nexport { aiSystemPrompt, aiRun, AI_MODELS };\n');
const { aiSystemPrompt, aiRun, AI_MODELS } = await import(copy.href);
await rm(copy);

const env = {
  AI: {
    async run(model, body) {
      const res = await fetch(`https://api.cloudflare.com/client/v4/accounts/${process.env.CLOUDFLARE_ACCOUNT_ID}/ai/run/${model}`, {
        method: 'POST',
        headers: { authorization: `Bearer ${process.env.CLOUDFLARE_API_TOKEN}`, 'content-type': 'application/json' },
        body: JSON.stringify(body),
      });
      const data = await res.json();
      if (!data.success) throw new Error(JSON.stringify(data.errors));
      return data.result;
    },
  },
};

const questions = (process.env.QUESTIONS || '').split('|').map((q) => q.trim()).filter(Boolean);
const models = (process.env.MODELS || AI_MODELS[0]).split(',').map((m) => m.trim());
let failed = 0;
for (const question of questions) {
  console.log(`\n=== ${question}`);
  const ru = /[а-яё]/i.test(question);
  for (const model of models) {
    const started = Date.now();
    try {
      const reply = await aiRun(env, model, [{ role: 'system', content: aiSystemPrompt(ru) }, { role: 'user', content: question }], 700);
      console.log(`--- ${model} ${((Date.now() - started) / 1000).toFixed(1)}s${reply.human ? ' [HUMAN]' : ''}\n${reply.text || 'EMPTY ' + JSON.stringify(reply.raw).slice(0, 300)}`);
      if (!reply.text) failed++;
    } catch (error) {
      failed++;
      console.log(`--- ${model} ERROR ${error.message.slice(0, 300)}`);
    }
  }
}
process.exit(failed ? 1 : 0);
