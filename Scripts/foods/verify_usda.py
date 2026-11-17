#!/usr/bin/env python3
"""Check foods.csv against USDA FoodData Central (SR Legacy), the source its non-approximate rows cite.

Every row with approx = 0 must carry an fdc_id, and its per-100 g kcal, protein, carbs and fat must
equal that USDA record (kcal to the unit, macros to 0.1 g). Exits non-zero on any mismatch.

Dev-time only: the USDA download is not in git (see .gitignore). Get it once with
    mkdir -p Scripts/foods/usda && curl -sSfL -o Scripts/foods/usda/sr_legacy.zip \\
      https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip

Usage (from the repo root):
    python3 -I Scripts/foods/verify_usda.py            # check
    python3 -I Scripts/foods/verify_usda.py --fix      # rewrite mismatching values from USDA
    python3 -I Scripts/foods/verify_usda.py --portions # also list USDA household portions per food
"""
import csv
import io
import pathlib
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
CSV_PATH = ROOT / "Scripts" / "foods" / "foods.csv"
ZIP_PATH = ROOT / "Scripts" / "foods" / "usda" / "sr_legacy.zip"
PREFIX = "FoodData_Central_sr_legacy_food_csv_2018-04/"
NUTRIENTS = {"1008": "kcal", "1003": "protein", "1005": "carbs", "1004": "fat"}


def table(z, name):
    return csv.DictReader(io.TextIOWrapper(z.open(PREFIX + name), encoding="utf-8"))


def load_usda(ids, portions):
    if not ZIP_PATH.exists():
        sys.exit(f"missing {ZIP_PATH.relative_to(ROOT)} — see the docstring for the download command")
    with zipfile.ZipFile(ZIP_PATH) as z:
        names = {r["fdc_id"]: r["description"] for r in table(z, "food.csv") if r["fdc_id"] in ids}
        values = {}
        for r in table(z, "food_nutrient.csv"):
            key = NUTRIENTS.get(r["nutrient_id"])
            if key and r["fdc_id"] in ids:
                values.setdefault(r["fdc_id"], {})[key] = float(r["amount"])
        sizes = {}
        if portions:
            for r in table(z, "food_portion.csv"):
                if r["fdc_id"] in ids:
                    label = " ".join(x for x in (r["amount"], r["modifier"]) if x)
                    sizes.setdefault(r["fdc_id"], []).append(f"{label} = {float(r['gram_weight']):g} g")
    return names, values, sizes


def fmt(x):
    return f"{x:g}"


def main():
    fix = "--fix" in sys.argv
    show_portions = "--portions" in sys.argv
    with CSV_PATH.open(encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        fields = reader.fieldnames
        rows = list(reader)

    problems = []
    for r in rows:
        if r["approx"] == "0" and not r["fdc_id"]:
            problems.append(f"{r['id']}: cites USDA but has no fdc_id")
        if r["approx"] == "1" and r["fdc_id"]:
            problems.append(f"{r['id']}: approximate row should not carry an fdc_id")

    ids = {r["fdc_id"] for r in rows if r["fdc_id"]}
    names, values, sizes = load_usda(ids, show_portions)

    fixed = 0
    for r in rows:
        fid = r["fdc_id"]
        if not fid:
            continue
        if fid not in values:
            problems.append(f"{r['id']}: fdc_id {fid} not found in SR Legacy")
            continue
        usda = values[fid]
        expected = {"kcal": round(usda["kcal"]), "protein": round(usda["protein"], 1),
                    "carbs": round(usda["carbs"], 1), "fat": round(usda["fat"], 1)}
        diffs = [f"{k} {r[k]} → {fmt(v)}" for k, v in expected.items() if abs(float(r[k]) - v) > 1e-9]
        if diffs:
            if fix:
                for k, v in expected.items():
                    r[k] = fmt(v)
                fixed += 1
                print(f"fixed {r['id']} ({names[fid][:60]}): " + ", ".join(diffs))
            else:
                problems.append(f"{r['id']} vs #{fid} {names[fid][:60]}: " + ", ".join(diffs))
        if show_portions:
            print(f"{r['id']} | ours: {r['servings']} | USDA: {'; '.join(sizes.get(fid, [])) or '—'}")

    if fix and fixed:
        with CSV_PATH.open("w", encoding="utf-8", newline="") as f:
            w = csv.DictWriter(f, fieldnames=fields, lineterminator="\n")
            w.writeheader()
            w.writerows(rows)
    checked = sum(1 for r in rows if r["fdc_id"])
    if problems:
        print("\n".join(problems))
        sys.exit(f"✗ {len(problems)} problem(s) in {checked} USDA rows")
    print(f"✓ {checked} rows match USDA FoodData Central" + (f" ({fixed} fixed)" if fixed else ""))


if __name__ == "__main__":
    main()
