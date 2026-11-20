#!/usr/bin/env python3
"""Build Resources/Exercises/exercises.json and the bundled images (SPEC §2, §19).

Source: free-exercise-db (github.com/yuhonas/free-exercise-db, Unlicense / public domain) at a pinned
commit, joined with the app's own curated text in exercises_ar.csv. Only exercises listed in the CSV
are included. Images are bundled flat as ex-<id>-0.jpg / ex-<id>-1.jpg (no runtime download).

Usage: python3 -I Scripts/exercises/build_exercises.py [--cache DIR]
"""
import argparse
import csv
import json
import os
import pathlib
import sys
import subprocess

PINNED_COMMIT = "f00c92c7dcf1216a928a52c3706c7ce8e2f71ed5"
RAW = f"https://raw.githubusercontent.com/yuhonas/free-exercise-db/{PINNED_COMMIT}"

ROOT = pathlib.Path(__file__).resolve().parents[2]
CSV_PATH = ROOT / "Scripts/exercises/exercises_ar.csv"
OUT_DIR = ROOT / "Resources/Exercises"


def fetch(url: str, dest: pathlib.Path) -> pathlib.Path:
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        # curl uses the system's certificates (python.org builds may have none).
        subprocess.run(["curl", "-sSfL", "--max-time", "60", "-o", str(dest), url], check=True)
    return dest


def split(text: str) -> list[str]:
    return [p.strip() for p in text.split("|") if p.strip()]


def image_name(exercise_id: str, index: int) -> str:
    return f"ex-{exercise_id}-{index}.jpg"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", default=os.path.join(os.environ.get("TMPDIR", "/tmp"), "free-exercise-db"))
    args = parser.parse_args()
    cache = pathlib.Path(args.cache) / PINNED_COMMIT

    source = json.loads(fetch(f"{RAW}/dist/exercises.json", cache / "exercises.json").read_text())
    by_id = {e["id"]: e for e in source}

    with CSV_PATH.open(encoding="utf-8") as f:
        rows = list(csv.DictReader(f))

    errors, exercises = [], []
    seen = set()
    for row in rows:
        ex_id = row["id"].strip()
        if ex_id in seen:
            errors.append(f"duplicate id {ex_id}")
            continue
        seen.add(ex_id)
        src = by_id.get(ex_id)
        if src is None:
            errors.append(f"unknown id {ex_id}")
            continue
        for key in ("nameEn", "nameAr", "howToEn", "howToAr", "goalEn", "goalAr"):
            if not row[key].strip():
                errors.append(f"{ex_id}: missing {key}")
        if len(split(row["howToEn"])) != len(split(row["howToAr"])):
            errors.append(f"{ex_id}: howTo steps differ between languages")
        if len(split(row["cuesEn"])) != len(split(row["cuesAr"])):
            errors.append(f"{ex_id}: cues differ between languages")
        images = []
        for i, path in enumerate(src["images"][:2]):
            name = image_name(ex_id, i)
            data = fetch(f"{RAW}/exercises/{path}", cache / "images" / path).read_bytes()
            (OUT_DIR / name).write_bytes(data)
            images.append(name)
        exercises.append({
            "id": ex_id,
            "nameEn": row["nameEn"].strip(),
            "nameAr": row["nameAr"].strip(),
            "equipment": src.get("equipment") or "body only",
            "mechanic": src.get("mechanic") or "isolation",
            "level": src.get("level") or "beginner",
            "primaryMuscles": src["primaryMuscles"],
            "secondaryMuscles": src["secondaryMuscles"],
            "howToEn": split(row["howToEn"]),
            "howToAr": split(row["howToAr"]),
            "cuesEn": split(row["cuesEn"]),
            "cuesAr": split(row["cuesAr"]),
            "goalEn": row["goalEn"].strip(),
            "goalAr": row["goalAr"].strip(),
            "images": images,
        })

    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1

    # Drop images of exercises no longer listed.
    keep = {name for e in exercises for name in e["images"]}
    for old in OUT_DIR.glob("ex-*.jpg"):
        if old.name not in keep:
            old.unlink()

    out = {"version": 1, "source": f"free-exercise-db@{PINNED_COMMIT[:12]} (Unlicense)", "exercises": exercises}
    (OUT_DIR / "exercises.json").write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    size = sum(p.stat().st_size for p in OUT_DIR.glob("ex-*.jpg"))
    print(f"{len(exercises)} exercises, {len(keep)} images, {size / 1024 / 1024:.1f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
