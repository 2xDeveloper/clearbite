"""Fetches real products from Open Food Facts for the scoring check.

Saves the most-scanned US products per category to data/products.json, with the same fields the app asks for.
Open Food Facts limits searches to 10 a minute, so this waits between requests. Categories that are already in the
file are skipped. Run: python tools/scoring/fetch_products.py
"""
import json
import time
import urllib.parse
import urllib.request
from pathlib import Path

OUT = Path(__file__).resolve().parent / "data" / "products.json"
FIELDS = ",".join([
    "code", "product_name", "product_name_en", "generic_name", "brands", "ingredients_text", "ingredients_text_en",
    "nutriments", "nova_group", "categories_tags", "allergens_tags", "serving_quantity", "serving_size",
    "product_quantity", "product_quantity_unit", "quantity", "unique_scans_n",
])
# (category tag, how many to keep)
CATEGORIES = [
    ("bacons", 3), ("sodas", 3), ("diet-sodas", 2), ("energy-drinks", 2), ("sports-drinks", 2), ("iced-teas", 2),
    ("orange-juices", 2), ("apple-juices", 1), ("whole-milks", 2), ("skimmed-milks", 1), ("semi-skimmed-milks", 1),
    ("flavoured-milks", 2), ("plant-based-milks", 2), ("coffee-drinks", 2), ("cheddar-cheeses", 2), ("greek-style-yogurts", 2),
    ("fruit-yogurts", 1), ("ice-creams", 2), ("breakfast-cereals", 4), ("rolled-oats", 1), ("white-breads", 2),
    ("whole-wheat-breads", 1), ("pastas", 1), ("rices", 2), ("potato-crisps", 2), ("tortilla-chips", 2), ("pizzas", 2),
    ("cookies", 2), ("candies", 2), ("milk-chocolates", 2), ("dark-chocolates", 1), ("chocolate-bars", 2),
    ("peanut-butters", 1), ("almonds", 1), ("eggs", 1), ("chicken-breasts", 1), ("salmons", 1), ("canned-tunas", 1),
    ("protein-powders", 2), ("protein-bars", 2), ("french-fries", 1), ("doughnuts", 1), ("beers", 2), ("hot-dogs", 1),
    ("instant-noodles", 1), ("granola-bars", 2), ("waters", 1), ("bananas", 1), ("hummus", 1), ("crackers", 1),
]


def search(tag: str, n: int) -> list:
    q = urllib.parse.urlencode({
        "categories_tags": f"en:{tag}", "countries_tags": "en:united-states", "sort_by": "unique_scans_n",
        "page_size": str(n + 3), "fields": FIELDS,
    })
    req = urllib.request.Request(f"https://world.openfoodfacts.org/api/v2/search?{q}",
                                 headers={"User-Agent": "ClearBite/1.0 (iOS app; scoring tests)"})
    with urllib.request.urlopen(req, timeout=40) as r:
        data = json.load(r)
    keep = []
    for p in data.get("products", []):
        has_numbers = bool((p.get("nutriments") or {}).get("carbohydrates_100g") is not None)
        if p.get("code") and has_numbers and (p.get("product_name") or p.get("product_name_en")):
            p["_category"] = tag
            keep.append(p)
        if len(keep) >= n:
            break
    return keep


def main() -> None:
    have = json.loads(OUT.read_text(encoding="utf-8")) if OUT.exists() else []
    done = {p["_category"] for p in have}
    for tag, n in CATEGORIES:
        if tag in done:
            continue
        for attempt in range(3):
            try:
                found = search(tag, n)
                break
            except Exception as e:  # network hiccup or rate limit: wait and retry
                print(f"{tag}: {e}", flush=True)
                time.sleep(20)
        else:
            continue
        have.extend(found)
        OUT.write_text(json.dumps(have, indent=1), encoding="utf-8")
        print(f"{tag}: {', '.join((p.get('product_name') or '?')[:30] for p in found)}", flush=True)
        time.sleep(7)
    print(f"done, {len(have)} products", flush=True)


if __name__ == "__main__":
    main()
