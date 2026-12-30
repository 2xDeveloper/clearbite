// Runs the real Worker in Cloudflare's local runtime, from the real wrangler.toml, with a fake OpenAI behind it.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, before, describe, test } from 'node:test';
import { startFakeOpenAI, success } from './fake-openai.mjs';

const SERVER_DIR = fileURLToPath(new URL('..', import.meta.url));
const SECRET = 'test-app-secret';
const KEY = 'not-a-real-key';
const JPEG_B64 = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), randomBytes(3000)]).toString('base64');

function freePort() {
  return new Promise((resolve) => {
    const probe = createServer();
    probe.listen(0, '127.0.0.1', () => {
      const { port } = probe.address();
      probe.close(() => resolve(port));
    });
  });
}

// Wrangler starts more programs, so the whole tree has to go. On Linux and Mac the worker gets its own process group.
function stopTree(child) {
  try {
    if (process.platform === 'win32') execFileSync('taskkill', ['/PID', String(child.pid), '/T', '/F'], { stdio: 'ignore' });
    else process.kill(-child.pid, 'SIGKILL');
  } catch {}
}

async function startWorker(fake, vars = {}) {
  const port = await freePort();
  const persist = mkdtempSync(join(tmpdir(), 'clearbite-worker-'));
  const all = {
    OPENAI_API_KEY: KEY,
    CLEARBITE_APP_SECRET: SECRET,
    OPENAI_BASE: fake.url,
    PHOTO_MODELS: 'gpt-6-luna,gpt-5-nano',
    TEXT_MODELS: 'gpt-6-luna,gpt-5-nano',
    PROFILE_MODELS: 'gpt-6-luna,gpt-5-nano',
    PHOTOS_PER_DAY: '3',
    DAILY_SPEND_CAP_USD: '1',
    MONTHLY_SPEND_CAP_USD: '5',
    ...vars,
  };
  const args = [
    join(SERVER_DIR, 'node_modules/wrangler/bin/wrangler.js'), 'dev',
    '--port', String(port), '--ip', '127.0.0.1', '--inspector-port', String(await freePort()), '--persist-to', persist,
    '--show-interactive-dev-session=false',
    ...Object.entries(all).flatMap(([key, value]) => ['--var', `${key}:${value}`]),
  ];
  const child = spawn(process.execPath, args, {
    cwd: SERVER_DIR,
    env: { ...process.env, WRANGLER_SEND_METRICS: 'false' },
    stdio: 'ignore',
    detached: process.platform !== 'win32',
  });
  const url = `http://127.0.0.1:${port}`;
  const stop = () => {
    stopTree(child);
    try {
      rmSync(persist, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 });
    } catch {}
  };
  for (let i = 0; i < 120; i++) {
    try {
      if ((await fetch(`${url}/`)).status === 404) return { url, stop };
    } catch {}
    await new Promise((r) => setTimeout(r, 500));
  }
  stop();
  throw new Error('worker did not start');
}

function device(id = randomUUID()) {
  return `${id}.${createHmac('sha256', SECRET).update(id).digest('hex')}`;
}

function post(base, path, body, dev = device()) {
  return fetch(`${base}${path}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-clearbite-device': dev },
    body: JSON.stringify(body),
  });
}

const photo = { image: JPEG_B64, profile: 'Sensitive to dairy (1.4x).' };
const tip = { product: { name: 'Coca-Cola', brand: 'Coca-Cola', ingredients: 'carbonated water, sugar' }, risk: 64, average: 48, factors: ['Sugar: 39 g'], profile: 'Sugar-sensitive.' };
const profile = { survey: 'Age: 16-19\nSkin: oily\nSugary drinks: 2-3 a day', facts: 'sugar 1.4x' };

describe('ClearBite worker', () => {
  let fake;
  let worker;
  before(async () => {
    fake = await startFakeOpenAI();
    worker = await startWorker(fake);
  });
  after(async () => {
    worker?.stop();
    await fake?.close();
  });

  test('refuses calls without a signed device', async () => {
    const none = await fetch(`${worker.url}/v1/photo`, { method: 'POST', body: '{}' });
    assert.equal(none.status, 401);
    const forged = await post(worker.url, '/v1/photo', photo, `${randomUUID()}.${'0'.repeat(64)}`);
    assert.equal(forged.status, 401);
  });

  test('health says the AI is on', async () => {
    assert.deepEqual(await (await fetch(`${worker.url}/v1/health`)).json(), { ok: true, ai: true });
  });

  test('reads a photo with the cheapest model and the strict schema', async () => {
    fake.calls.length = 0;
    fake.answer = success;
    const res = await post(worker.url, '/v1/photo', photo);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.result.title, 'Pepperoni pizza slice');
    assert.equal(body.result.amounts.cheeseGrams, 35);
    // The first version of the app reads levels, so the server fills them in from the amounts.
    assert.deepEqual(body.result.components, {
      isDrink: false, dairy: 1, skimMilk: false, whey: 0, sugarGrams: 4, addedSugar: false, refinedCarbs: 2, fried: 0,
      saturatedFat: 2, chocolate: 0, alcohol: 0, omega3: 0, fiber: 1, vegetables: 0, ultraProcessed: 1,
    });
    assert.equal(body.model, 'gpt-6-luna');
    assert.equal(fake.calls.length, 1);
    const call = fake.calls[0];
    assert.equal(call.path, '/v1/chat/completions');
    assert.equal(call.auth, `Bearer ${KEY}`);
    assert.equal(call.json.model, 'gpt-6-luna');
    assert.equal(call.json.reasoning_effort, 'none');
    assert.equal(call.json.response_format.type, 'json_schema');
    assert.equal(call.json.response_format.json_schema.strict, true);
    assert.equal(call.json.response_format.json_schema.name, 'food_photo');
    const schema = call.json.response_format.json_schema.schema;
    assert.deepEqual(schema.properties.amounts.required, Object.keys(schema.properties.amounts.properties));
    const parts = call.json.messages[1].content;
    assert.ok(parts.find((p) => p.type === 'text').text.includes('Sensitive to dairy'));
    assert.ok(parts.find((p) => p.type === 'image_url').image_url.url.startsWith('data:image/jpeg;base64,/9j/'));
  });

  test('explains a scanned product', async () => {
    fake.calls.length = 0;
    const res = await post(worker.url, '/v1/tip', tip);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).result.swaps[0], 'Sparkling water with lime');
    const user = fake.calls[0].json.messages[1].content;
    assert.ok(user.includes('Acne-risk estimate for this person: 64% (an average person: 48%)'));
    assert.equal(fake.calls[0].json.response_format.json_schema.name, 'food_tip');
  });

  test('writes the skin profile with a little more thinking', async () => {
    fake.calls.length = 0;
    const res = await post(worker.url, '/v1/profile', profile);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).result.headline, 'Oily, sugar-sensitive skin');
    assert.equal(fake.calls[0].json.reasoning_effort, 'low');
  });

  test('turns away things that are not photos', async () => {
    const res = await post(worker.url, '/v1/photo', { image: Buffer.from('not a jpeg').toString('base64') });
    assert.equal(res.status, 400);
    assert.equal((await post(worker.url, '/v1/tip', { product: {}, risk: 5 })).status, 400);
    assert.equal((await post(worker.url, '/v1/profile', { survey: 'hi' })).status, 400);
  });

  test('stops a phone at its daily photo limit', async () => {
    fake.answer = success;
    const me = device();
    for (let i = 0; i < 3; i++) assert.equal((await post(worker.url, '/v1/photo', photo, me)).status, 200);
    const res = await post(worker.url, '/v1/photo', photo, me);
    assert.equal(res.status, 429);
    assert.deepEqual(await res.json(), { error: 'limit', used: 3, limit: 3 });
    // Someone else still gets theirs.
    assert.equal((await post(worker.url, '/v1/photo', photo)).status, 200);
  });

  test('a failed photo does not use up one of the day', async () => {
    const me = device();
    fake.answer = () => ({ status: 500, body: { error: { message: 'boom' } } });
    for (let i = 0; i < 4; i++) assert.equal((await post(worker.url, '/v1/photo', photo, me)).status, 503);
    fake.answer = success;
    assert.equal((await post(worker.url, '/v1/photo', photo, me)).status, 200);
  });

  test('falls back to the second model when the first is down', async () => {
    fake.calls.length = 0;
    fake.answer = (json) => (json.model === 'gpt-6-luna' ? { status: 503, body: { error: { message: 'overloaded' } } } : success(json));
    const res = await post(worker.url, '/v1/photo', photo);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).model, 'gpt-5-nano');
    assert.deepEqual(fake.calls.map((c) => [c.json.model, c.json.reasoning_effort]), [['gpt-6-luna', 'none'], ['gpt-5-nano', 'minimal']]);
    fake.answer = success;
  });

  test('no credit means the AI is down, without trying other models', async () => {
    fake.calls.length = 0;
    fake.answer = () => ({ status: 429, body: { error: { code: 'insufficient_quota', message: 'You exceeded your current quota' } } });
    const res = await post(worker.url, '/v1/photo', photo);
    assert.equal(res.status, 503);
    assert.deepEqual(await res.json(), { error: 'ai_down' });
    assert.equal(fake.calls.length, 1);
    fake.answer = success;
  });

  test('asks again without reasoning_effort if a model refuses the setting', async () => {
    fake.calls.length = 0;
    fake.answer = (json) => (json.reasoning_effort
      ? { status: 400, body: { error: { message: "Unsupported value: 'reasoning_effort'", param: 'reasoning_effort' } } }
      : success(json));
    const res = await post(worker.url, '/v1/tip', tip);
    assert.equal(res.status, 200);
    assert.equal(fake.calls.length, 2);
    assert.equal(fake.calls[1].json.reasoning_effort, undefined);
    assert.equal(fake.calls[1].json.model, 'gpt-6-luna');
    fake.answer = success;
  });

  test('passes on a refusal', async () => {
    fake.answer = (json) => ({ status: 200, body: { choices: [{ message: { content: null, refusal: "I can't help with that." }, finish_reason: 'stop' }], usage: { prompt_tokens: 10, completion_tokens: 5 } } });
    const res = await post(worker.url, '/v1/photo', photo);
    assert.equal(res.status, 422);
    fake.answer = success;
  });

  test('never echoes the key', async () => {
    const res = await post(worker.url, '/v1/photo', photo);
    assert.ok(!(await res.text()).includes(KEY));
  });
});

describe('ClearBite worker without a key or budget', () => {
  let fake;
  let off;
  let broke;
  before(async () => {
    fake = await startFakeOpenAI();
    [off, broke] = await Promise.all([
      startWorker(fake, { OPENAI_API_KEY: '' }),
      startWorker(fake, { DAILY_SPEND_CAP_USD: '0.003' }),
    ]);
  });
  after(async () => {
    off?.stop();
    broke?.stop();
    await fake?.close();
  });

  test('says the AI is off when there is no key', async () => {
    assert.deepEqual(await (await fetch(`${off.url}/v1/health`)).json(), { ok: true, ai: false });
    const res = await post(off.url, '/v1/photo', photo);
    assert.equal(res.status, 503);
    assert.deepEqual(await res.json(), { error: 'ai_off' });
    assert.equal(fake.calls.length, 0);
  });

  test('pauses when the daily spend cap would be passed', async () => {
    const res = await post(broke.url, '/v1/photo', photo);
    assert.equal(res.status, 503);
    assert.deepEqual(await res.json(), { error: 'paused' });
    // A tip's estimate still fits under the cap.
    assert.equal((await post(broke.url, '/v1/tip', tip)).status, 200);
  });
});
