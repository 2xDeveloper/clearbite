# ClearBite

[![build and tests](https://github.com/2xDeveloper/clearbite/actions/workflows/tests.yml/badge.svg)](https://github.com/2xDeveloper/clearbite/actions/workflows/tests.yml)

An iPhone app for people with acne who want to see which foods may be linked to their breakouts. Scan a barcode or take a photo of a meal, and it gives a personal risk score with the reasons behind it.

> **The score is educational. It is not medical advice.** It is an estimate, it has not been clinically tested, and it cannot tell anyone what causes their acne. For severe or painful acne, see a dermatologist.

![Four screens: a drawn face map in the quiz, a skin profile, a 39% score for a slice of pizza, and the list of what added to that score](docs/screens.png)

*iPhone simulator, with the app's built-in test data.*

## What it does

- Asks up to 32 questions about skin, diet and habits, then builds a profile with a sensitivity for six food triggers, such as dairy and sugar.
- Scans a barcode or a product QR code, looks the product up in Open Food Facts, and scores one serving.
- Reads a photo of a meal, a drink or a label. An AI model estimates what is in it, and the app works out the score.
- Shows what raised or lowered the score, how it compares with an average person, a tip, and up to three swaps.
- Asks how your skin is doing 3 days and 14 days after a high-risk food, and uses the answers in later scores.
- Saves the quiz, scans and photos on the phone. There are no accounts.

## How it works

The app is SwiftUI with no outside packages. Barcodes go straight to Open Food Facts. Everything that needs AI goes to a small Cloudflare Worker in [`server/`](server), which holds the OpenAI key, so there is no key in the app. The app signs a random device ID, and the Worker checks that signature, the size of the request, the phone's daily limit and the spending caps before it calls the model.

- **The AI never picks the score.** It only fills in amounts, like grams of added sugar or millilitres of milk, in a strict JSON format ([`server/src/prompts.js`](server/src/prompts.js)). [`App/Models/AcneEngine.swift`](App/Models/AcneEngine.swift) turns the amounts into points on curves that level off, so the same amounts always give the same score. The quiz and check-ins can only move a trigger's weight between 0.75 and 1.3.
- **Labels leave things out.** [`App/Services/FoodDatabase.swift`](App/Services/FoodDatabase.swift) fills the gaps. It guesses how much of an ingredient there is from its place in the list, and picks a typical glycemic index from the type of food.
- **Money is reserved before it is spent.** [`server/src/ledger.js`](server/src/ledger.js) is a Durable Object that handles one request at a time. It books the estimated cost first, then settles the real cost. If the call fails, the user gets the try back.
- **Model trouble is expected.** [`server/src/index.js`](server/src/index.js) has a timeout, tries a second model when the first is down, and stops at once if the account is out of credit.
- **The scoring runs without a phone.** [`tools/scoring/main.swift`](tools/scoring/main.swift) calls the app's own scoring code from the command line and prints a table for 63 typical meals with target ranges, 61 real products and 14 saved AI answers.

<img src="docs/check-in.png" width="300" alt="The check-in screen asks if there are any new breakouts since an iced latte 3 days ago">

## Run it

**Server tests.** They run the real Worker on your computer against a fake OpenAI, so they need no key and cost nothing. You need Node 22.

```bash
cd server
npm ci
npm test
```

**The app with test data.** Open `ClearBite.xcodeproj` in Xcode 16 or newer, add the launch arguments `-mockAI -mockFood -seedProfile -seedHistory` to the scheme, and run it in a simulator (iOS 17 or newer). It needs no server this way. Product > Test runs the UI tests, which use the same test data.

**The app with your own server.**

1. In [`App/ServerConfig.swift`](App/ServerConfig.swift), set `appSecret` to a long random string.
2. In `server/`, run `npm ci`, then `npx wrangler secret put OPENAI_API_KEY`, then `bash deploy.sh`. You need a Cloudflare account and an OpenAI key.
3. Put your Worker's address in `baseURL` in the same file and run the app.

Daily limits, spending caps and model names are in [`server/wrangler.toml`](server/wrangler.toml).

**The scoring table.** On a Mac with Xcode: `bash tools/scoring/run.sh`

## Built with

Swift, SwiftUI, AVFoundation, CryptoKit, XCTest, JavaScript, Cloudflare Workers, Durable Objects with SQLite, OpenAI API, Open Food Facts.

## Status

Prototype, November 2026.
