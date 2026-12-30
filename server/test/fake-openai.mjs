// A stand-in for OpenAI's Chat Completions API. It records each call and answers in OpenAI's shapes.
// In tests, set fake.answer to change how it replies. To run it alone: node test/fake-openai.mjs 8789
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

export const PHOTO_RESULT = {
  isFood: true,
  title: 'Pepperoni pizza slice',
  items: [{ name: 'Pepperoni pizza', portion: '1 large slice' }],
  confidence: 'high',
  amounts: {
    isDrink: false, netCarbsGrams: 34, glycemicIndex: 60, sugarGrams: 4, addedSugarGrams: 2, fiberGrams: 2, saturatedFatGrams: 7,
    deepFried: false, milkMl: 0, skimMilk: false, cheeseGrams: 35, yogurtGrams: 0, iceCreamGrams: 0, otherDairyGrams: 0, wheyGrams: 0,
    chocolateGrams: 0, alcoholDrinks: 0, oilyFishGrams: 0, produceGrams: 10, ultraProcessed: true,
  },
  summary: 'Cheese and a white-flour crust are the parts that matter for skin here.',
  tip: 'Since dairy is on your list, go lighter on cheese or add a side salad.',
  swaps: ['Thin-crust veggie pizza', 'Grilled chicken wrap'],
};

export const TIP_RESULT = { summary: 'Almost all of the score comes from 39 g of liquid sugar.', tip: 'Have it with food, not alone.', swaps: ['Sparkling water with lime'] };

export const PROFILE_RESULT = {
  headline: 'Oily, sugar-sensitive skin',
  acneType: 'Inflamed, hormonal pattern',
  summary: 'Your breakouts look driven by sugar spikes and hormones.',
  insights: ['You drink 2 to 3 sodas a day.'],
  plan: [{ title: 'Swap one soda', detail: 'Trade one soda a day for sparkling water.' }],
  watchList: [{ trigger: 'sugar', note: 'Sodas are your biggest daily sugar source.' }],
};

/** The normal answer: success in the right shape, picked by the schema the server asked for. */
export function success(json) {
  const name = json?.response_format?.json_schema?.name;
  const result = name === 'food_photo' ? PHOTO_RESULT : name === 'food_tip' ? TIP_RESULT : PROFILE_RESULT;
  return {
    status: 200,
    body: {
      id: 'chatcmpl-test',
      object: 'chat.completion',
      model: json?.model,
      choices: [{ index: 0, message: { role: 'assistant', content: JSON.stringify(result), refusal: null }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 1800, completion_tokens: 300, total_tokens: 2100 },
    },
  };
}

export function startFakeOpenAI(port = 0) {
  const fake = { calls: [], answer: success, port: 0, url: '' };
  const server = createServer((request, response) => {
    const chunks = [];
    request.on('data', (chunk) => chunks.push(chunk));
    request.on('end', () => {
      let json = null;
      try {
        json = JSON.parse(Buffer.concat(chunks).toString());
      } catch {}
      fake.calls.push({ path: request.url, json, auth: request.headers.authorization });
      const answer = fake.answer(json, fake.calls.length);
      response.writeHead(answer.status, { 'content-type': 'application/json' });
      response.end(JSON.stringify(answer.body));
    });
  });
  return new Promise((resolve) => {
    server.listen(port, '127.0.0.1', () => {
      fake.port = server.address().port;
      fake.url = `http://127.0.0.1:${fake.port}/v1`;
      fake.close = () => new Promise((done) => {
        server.closeAllConnections();
        server.close(done);
      });
      resolve(fake);
    });
  });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const fake = await startFakeOpenAI(Number(process.argv[2] ?? 8789));
  console.log(`fake OpenAI on ${fake.url}`);
}
