#!/usr/bin/env python3
"""Build Resources/Foods/foods.json from Scripts/foods/foods.csv (SPEC §10.2).

Usage (from the repo root):
    python3 -I Scripts/foods/build_foods.py

Values are per 100 g. Non-approximate rows follow USDA FoodData Central (public domain);
approximate rows are composite dishes estimated from their ingredients.
Columns: id, category, slots (b,l,d,s or empty = any), suggest (1/0), approx (1/0),
kcal, protein, carbs, fat, name_en, name_ar, allergens ("milk|gluten"; best effort),
servings ("en|ar|grams;..."), fdc_id (USDA FoodData Central SR Legacy id; required when approx = 0,
checked by verify_usda.py), aliases (other names people use: "بيبسي|pepsi"; for matching only).
"""
import csv
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "Scripts" / "foods" / "foods.csv"
OUT = ROOT / "Resources" / "Foods" / "foods.json"
SLOTS = {"b": "breakfast", "l": "lunch", "d": "dinner", "s": "snack"}
ALLERGENS = {"milk", "egg", "gluten", "peanut", "treeNuts", "sesame", "fish", "shellfish", "soy"}
CATEGORIES = {"protein", "dairy", "supplements", "grains", "bread", "legumes", "vegetables",
              "fruit", "nuts", "fats", "dishes", "fastfood", "sweets", "beverages"}


def fail(row, msg):
    sys.exit(f"{SRC.name} row '{row.get('id', '?')}': {msg}")


def main():
    foods, seen = [], set()
    with SRC.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            fid = row["id"].strip()
            if not fid or fid in seen:
                fail(row, "missing or duplicate id")
            seen.add(fid)
            if row["category"] not in CATEGORIES:
                fail(row, f"unknown category {row['category']}")
            kcal, p, c, fat = (float(row[k]) for k in ("kcal", "protein", "carbs", "fat"))
            implied = 4 * p + 4 * c + 9 * fat
            if abs(implied - kcal) > max(0.15 * kcal, 12):
                fail(row, f"kcal {kcal} far from 4p+4c+9f = {implied:.0f}")
            servings = []
            for part in filter(None, row["servings"].split(";")):
                en, ar, grams = part.split("|")
                servings.append({"nameEn": en.strip(), "nameAr": ar.strip(), "grams": float(grams)})
            if not servings:
                fail(row, "no servings")
            slots = [SLOTS[s.strip()] for s in row["slots"].split(",") if s.strip()]
            allergens = [a for a in (row.get("allergens") or "").split("|") if a]
            fdc = (row.get("fdc_id") or "").strip()
            if (row["approx"] == "0") != bool(fdc):
                fail(row, "USDA rows need an fdc_id and estimates must not have one")
            aliases = [a.strip() for a in (row.get("aliases") or "").split("|") if a.strip()]
            if not set(allergens) <= ALLERGENS:
                fail(row, f"unknown allergen in {allergens}")
            foods.append({
                "id": fid,
                "category": row["category"],
                "nameEn": row["name_en"].strip(),
                "nameAr": row["name_ar"].strip(),
                "per100g": {"kcal": kcal, "protein": p, "carbs": c, "fat": fat},
                "servings": servings,
                "slots": slots or None,
                "suggest": row["suggest"] == "1",
                "allergens": allergens,
                "approximate": row["approx"] == "1",
                "source": f"USDA FoodData Central #{fdc}" if fdc else "Estimate from ingredients",
                "aliases": aliases or None,
            })
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({"version": 1, "foods": foods}, ensure_ascii=False, indent=1) + "\n",
                   encoding="utf-8")
    print(f"wrote {len(foods)} foods to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
