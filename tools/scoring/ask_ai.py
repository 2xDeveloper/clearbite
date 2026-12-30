"""Asks the photo AI about a list of named foods and saves its answers to data/ai_answers.json for the scoring check.

Each food goes out as a picture of its name plus the same words as the hint, through your own Worker, so this uses the
address and secret in App/ServerConfig.swift and every call is a real, paid AI call. Run: python tools/scoring/ask_ai.py
Needs Pillow 10.1 or newer.
"""
import base64
import hashlib
import hmac
import io
import json
import re
import sys
import textwrap
import urllib.error
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent / "data" / "ai_answers.json"
DEVICE = "00000000-0000-4000-8000-00000000a1c0"  # A made-up phone, so this has its own daily limit.

FOODS = [
    "3 strips of crispy bacon",
    "A 12 oz can of Coca-Cola",
    "2 slices of pepperoni pizza",
    "Grilled chicken breast with a cup of white rice and broccoli",
    "A cheeseburger and medium fries",
    "Whey protein shake: 1 scoop mixed with water",
    "A glazed donut",
    "A banana",
    "Plain Greek yogurt, 1 cup",
    "Bowl of Frosted Flakes with 2% milk",
    "Chipotle chicken burrito with rice, beans, cheese and sour cream",
    "8 oz grilled steak with a baked potato and butter",
    "A Snickers bar",
    "A bowl of vanilla ice cream, about 1 cup",
]


def server_config() -> tuple[str, str]:
    text = (ROOT / "App" / "ServerConfig.swift").read_text(encoding="utf-8")
    url = re.search(r'baseURL = URL\(string: "([^"]+)"\)', text).group(1)
    secret = re.search(r'appSecret = "([^"]+)"', text).group(1)
    if "example.com" in url or secret.startswith("replace-with"):
        sys.exit("Set baseURL and appSecret in App/ServerConfig.swift first.")
    return url.rstrip("/"), secret


def card(words: str) -> str:
    """A plain card with the food's name on it, as a base64 JPEG."""
    image = Image.new("RGB", (768, 768), (250, 247, 240))
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default(size=56)
    lines = textwrap.wrap(words, 20)
    y = 384 - len(lines) * 36
    for line in lines:
        draw.text(((768 - draw.textlength(line, font=font)) / 2, y), line, fill=(30, 30, 30), font=font)
        y += 72
    data = io.BytesIO()
    image.save(data, "JPEG", quality=85)
    return base64.b64encode(data.getvalue()).decode()


def main() -> None:
    url, secret = server_config()
    signature = hmac.new(secret.encode(), DEVICE.encode(), hashlib.sha256).hexdigest()
    answers = []
    for words in FOODS:
        body = json.dumps({"image": card(words), "profile": "No profile yet.", "hint": words}).encode()
        request = urllib.request.Request(f"{url}/v1/photo", data=body, method="POST", headers={
            "content-type": "application/json",
            "x-clearbite-device": f"{DEVICE}.{signature}",
            "user-agent": "ClearBite/1.0 (scoring check)",
        })
        try:
            with urllib.request.urlopen(request, timeout=90) as response:
                result = json.load(response)["result"]
        except urllib.error.HTTPError as error:
            print(f"{words}: HTTP {error.code}")
            continue
        amounts = {name: value for name, value in result["amounts"].items() if value}
        print(f"{words}\n   {amounts}\n   {result['summary']}", flush=True)
        answers.append({"name": words, "result": result})
    OUT.write_text(json.dumps(answers, indent=1), encoding="utf-8")
    print(f"saved {len(answers)} answers to {OUT}")


if __name__ == "__main__":
    main()
