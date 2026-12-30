import { PRIVACY_HTML } from './privacy.js';
import { PHOTO_SCHEMA, PHOTO_SYSTEM, PROFILE_SCHEMA, PROFILE_SYSTEM, TIP_SCHEMA, TIP_SYSTEM, withLevels } from './prompts.js';

export { Ledger } from './ledger.js';

/**
 * ClearBite's AI server. Holds the OpenAI key, forwards the app's three kinds of call, and stops them at the limits.
 *
 *   POST /v1/photo    { image: base64 JPEG, profile, hint? }  reads a food photo
 *   POST /v1/tip      { product, risk, factors, profile }      explains a scanned product's score
 *   POST /v1/profile  { survey, facts }                       writes the skin profile after the quiz
 *   GET  /v1/health   whether the AI is switched on
 *   GET  /privacy     the privacy policy
 *
 * Photos and answers pass through and are never stored or logged.
 */

const OPENAI = 'https://api.openai.com/v1';
const MAX_PHOTO_BYTES = 4 * 1024 * 1024;
const MAX_JSON_BYTES = 64 * 1024;
const CALL_TIMEOUT_MS = 45_000;

// Dollars per million tokens, from OpenAI's price page, Nov 2026.
const PRICES = {
  'gpt-6-luna': { in: 0.1, out: 0.5 },
  'gpt-6.1-terra': { in: 1, out: 5 },
  'gpt-5-nano': { in: 0.05, out: 0.4 },
  'gpt-5-mini': { in: 0.25, out: 2 },
  'gpt-4o-mini': { in: 0.15, out: 0.6 },
};
const UNPRICED = { in: 5, out: 30 }; // The cap should overcount a model nobody priced here, not undercount it.

const KINDS = {
  photo: { system: PHOTO_SYSTEM, schema: PHOTO_SCHEMA, name: 'food_photo', limit: 'PHOTOS_PER_DAY', models: 'PHOTO_MODELS', effort: 'PHOTO_EFFORT', estimate: 0.004, maxTokens: 2500, after: withLevels },
  tip: { system: TIP_SYSTEM, schema: TIP_SCHEMA, name: 'food_tip', limit: 'TIPS_PER_DAY', models: 'TEXT_MODELS', effort: 'TEXT_EFFORT', estimate: 0.002, maxTokens: 1200 },
  profile: { system: PROFILE_SYSTEM, schema: PROFILE_SCHEMA, name: 'skin_profile', limit: 'PROFILES_PER_DAY', models: 'PROFILE_MODELS', effort: 'PROFILE_EFFORT', estimate: 0.01, maxTokens: 4000 },
};

const encoder = new TextEncoder();

export default {
  async fetch(request, env, ctx) {
    try {
      const { pathname } = new URL(request.url);
      if (request.method === 'POST' && pathname === '/v1/photo') return await handle('photo', request, env, ctx);
      if (request.method === 'POST' && pathname === '/v1/tip') return await handle('tip', request, env, ctx);
      if (request.method === 'POST' && pathname === '/v1/profile') return await handle('profile', request, env, ctx);
      if (request.method === 'GET' && pathname === '/v1/health') return reply(200, { ok: true, ai: Boolean(env.OPENAI_API_KEY) && num(env.MONTHLY_SPEND_CAP_USD, 0) > 0 });
      if (request.method === 'GET' && pathname === '/privacy') {
        return new Response(PRIVACY_HTML, { headers: { 'content-type': 'text/html; charset=utf-8' } });
      }
      return reply(404, { error: 'not_found' });
    } catch (error) {
      console.error('unhandled', error?.message);
      return reply(500, { error: 'server' });
    }
  },
};

async function handle(kind, request, env, ctx) {
  const spec = KINDS[kind];
  const device = await checkDevice(request.headers.get('x-clearbite-device'), env);
  if (!device) return reply(401, { error: 'bad_device' });
  if (!hasAllowedLength(request, kind === 'photo' ? MAX_PHOTO_BYTES : MAX_JSON_BYTES)) return reply(413, { error: 'too_big' });

  let body;
  try {
    body = await request.json();
  } catch {
    return reply(400, { error: 'bad_request' });
  }
  const job = BUILD[kind](body);
  if (!job) return reply(400, { error: 'bad_request' });

  if (!env.OPENAI_API_KEY) return reply(503, { error: 'ai_off' });

  const models = listOf(env[spec.models]);
  if (!models.length) return reply(503, { error: 'ai_off' });
  const book = ledger(env);
  const ticket = await book.reserve({
    subject: `d:${device}`,
    kind,
    limit: num(env[spec.limit], 0),
    micros: Math.round(spec.estimate * 1e6),
    caps: { day: dollars(env.DAILY_SPEND_CAP_USD), month: dollars(env.MONTHLY_SPEND_CAP_USD) },
  });
  if (!ticket.ok) {
    if (ticket.why === 'limit') return reply(429, { error: 'limit', used: ticket.used, limit: ticket.limit });
    return reply(503, { error: 'paused' });
  }

  // waitUntil keeps this going if the app hangs up, so the ledger always gets settled.
  const work = finish(env, book, ticket, spec, models, job, env[spec.effort]);
  ctx.waitUntil(work);
  return work;
}

async function finish(env, book, ticket, spec, models, job, effort) {
  let outcome;
  try {
    outcome = await askModels(env, models, spec, job, effort);
  } catch (error) {
    console.error('call failed', error?.message);
    outcome = { kind: 'busy', billed: 0 };
  }
  if (outcome.kind === 'ok') {
    await book.settle(ticket, outcome.micros);
    const result = spec.after ? spec.after(outcome.result) : outcome.result;
    return reply(200, { result, model: outcome.model, used: ticket.used, limit: ticket.limit });
  }
  await book.refund(ticket, outcome.billed ?? 0);
  if (outcome.kind === 'refused') return reply(422, { error: 'refused' });
  if (outcome.kind === 'account') return reply(503, { error: 'ai_down' });
  return reply(503, { error: 'busy' });
}

// MARK: Requests

const text = (value, max) => (typeof value === 'string' ? value.trim().slice(0, max) : '');

const BUILD = {
  photo(body) {
    const image = typeof body?.image === 'string' ? body.image : '';
    // Base64 of a JPEG starts with /9j/. Anything else isn't the app's photo.
    if (!image.startsWith('/9j/') || image.length > MAX_PHOTO_BYTES || !/^[A-Za-z0-9+/=]+$/.test(image.slice(0, 4096))) return null;
    const profile = text(body.profile, 1500) || 'No profile yet.';
    const hint = text(body.hint, 200);
    return {
      user: `This person's skin profile:\n${profile}\n${hint ? `\nThey said: ${hint}\n` : ''}\nAnalyze the photo.`,
      image,
    };
  },
  tip(body) {
    const product = body?.product;
    const name = text(product?.name, 200);
    const risk = Number(body?.risk);
    if (!name || !Number.isFinite(risk) || risk < 0 || risk > 100) return null;
    const factors = Array.isArray(body.factors) ? body.factors.slice(0, 12).map((f) => text(f, 200)).filter(Boolean) : [];
    const lines = [
      `Product: ${name}${text(product.brand, 100) ? ` by ${text(product.brand, 100)}` : ''}`,
      text(product.serving, 100) && `Serving: ${text(product.serving, 100)}`,
      text(product.ingredients, 2500) && `Ingredients: ${text(product.ingredients, 2500)}`,
      `Acne-risk estimate for this person: ${Math.round(risk)}%${Number.isFinite(Number(body.average)) ? ` (an average person: ${Math.round(Number(body.average))}%)` : ''}`,
      factors.length ? `What drove it:\n- ${factors.join('\n- ')}` : 'Nothing in it stood out.',
      `\nThis person's skin profile:\n${text(body.profile, 1500) || 'No profile yet.'}`,
    ];
    return { user: lines.filter(Boolean).join('\n') };
  },
  profile(body) {
    const survey = text(body?.survey, 8000);
    if (survey.length < 20) return null;
    return { user: `Their quiz answers:\n${survey}\n\nWhat the app worked out:\n${text(body.facts, 3000) || 'Nothing.'}` };
  },
};

// MARK: OpenAI

/** Tries each model in turn. Stops at the first answer, and at problems another model won't fix (no key, no credit). */
async function askModels(env, models, spec, job, effort) {
  let billed = 0;
  for (const model of models) {
    const outcome = await askOne(env, model, spec, job, effort);
    billed += outcome.billed ?? 0;
    if (outcome.kind === 'ok') return { ...outcome, micros: outcome.micros + billed - (outcome.billed ?? 0) };
    if (outcome.kind === 'account' || outcome.kind === 'refused') return { ...outcome, billed };
    console.warn('model failed', model, outcome.status ?? outcome.kind);
  }
  return { kind: 'busy', billed };
}

async function askOne(env, model, spec, job, effort, withEffort = true) {
  const content = job.image
    ? [{ type: 'text', text: job.user }, { type: 'image_url', image_url: { url: `data:image/jpeg;base64,${job.image}`, detail: 'high' } }]
    : job.user;
  const body = {
    model,
    messages: [{ role: 'system', content: spec.system }, { role: 'user', content }],
    response_format: { type: 'json_schema', json_schema: { name: spec.name, strict: true, schema: spec.schema } },
    max_completion_tokens: spec.maxTokens,
  };
  const level = withEffort ? effortFor(model, effort) : null;
  if (level) body.reasoning_effort = level;

  let response;
  try {
    response = await fetch(`${env.OPENAI_BASE || OPENAI}/chat/completions`, {
      method: 'POST',
      headers: { authorization: `Bearer ${env.OPENAI_API_KEY}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(CALL_TIMEOUT_MS),
    });
  } catch (error) {
    // A call that timed out may still have been billed. Count the estimate so the caps stay honest.
    return { kind: 'busy', billed: Math.round(spec.estimate * 1e6), status: error?.name };
  }

  let json = null;
  try {
    json = await response.json();
  } catch {}

  if (!response.ok) {
    const code = json?.error?.code ?? '';
    const message = String(json?.error?.message ?? '');
    if (response.status === 401 || response.status === 403 || code === 'insufficient_quota') {
      console.error('openai account problem', response.status, code);
      return { kind: 'account', status: response.status };
    }
    // Some models don't take reasoning_effort, or not this value. Ask once more without it.
    if (response.status === 400 && level && /reasoning/i.test(`${json?.error?.param ?? ''} ${message}`)) {
      return askOne(env, model, spec, job, effort, false);
    }
    return { kind: 'busy', status: response.status };
  }

  const choice = json?.choices?.[0];
  const micros = costMicros(model, json?.usage);
  if (choice?.message?.refusal) return { kind: 'refused', billed: micros };
  if (choice?.finish_reason === 'length') return { kind: 'busy', billed: micros, status: 'length' };
  let result;
  try {
    result = JSON.parse(choice?.message?.content ?? '');
  } catch {
    return { kind: 'busy', billed: micros, status: 'bad_json' };
  }
  if (!result || typeof result !== 'object') return { kind: 'busy', billed: micros, status: 'bad_json' };
  return { kind: 'ok', result, model, micros };
}

/** "none" is the fastest setting on the GPT-6 models. GPT-5 calls it "minimal", and GPT-4 has no setting at all. */
function effortFor(model, wanted) {
  if (!wanted || model.startsWith('gpt-4')) return null;
  if (model.startsWith('gpt-5') && wanted === 'none') return 'minimal';
  return wanted;
}

function costMicros(model, usage) {
  const price = PRICES[model] ?? UNPRICED;
  const input = num(usage?.prompt_tokens, 0);
  const output = num(usage?.completion_tokens, 0);
  return Math.round(input * price.in + output * price.out);
}

// MARK: Devices

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
let secretKey; // Imported once per secret value.

/** The header is "<uuid>.<HMAC of the uuid>". Without the app's secret, nobody can invent new devices. */
async function checkDevice(header, env) {
  if (!header || !env.CLEARBITE_APP_SECRET) return null;
  const [id, signature] = header.split('.');
  if (!UUID.test(id ?? '') || !/^[0-9a-f]{64}$/.test(signature ?? '')) return null;
  if (secretKey?.value !== env.CLEARBITE_APP_SECRET) {
    const key = await crypto.subtle.importKey('raw', encoder.encode(env.CLEARBITE_APP_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
    secretKey = { value: env.CLEARBITE_APP_SECRET, key };
  }
  const bytes = Uint8Array.from(signature.match(/../g), (h) => parseInt(h, 16));
  return (await crypto.subtle.verify('HMAC', secretKey.key, bytes, encoder.encode(id))) ? id : null;
}

// MARK: Helpers

const ledger = (env) => env.LEDGER.get(env.LEDGER.idFromName('main'));
const num = (value, fallback) => {
  if (value === undefined || value === null || value === '') return fallback;
  const n = Number(value);
  return Number.isFinite(n) ? n : fallback;
};
const listOf = (value) => String(value ?? '').split(',').map((s) => s.trim()).filter(Boolean);
const dollars = (value) => Math.round(num(value, 0) * 1e6);

function hasAllowedLength(request, max) {
  const length = Number(request.headers.get('content-length'));
  return length > 0 && length <= max;
}

function reply(status, body) {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } });
}
