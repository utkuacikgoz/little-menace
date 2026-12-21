#!/usr/bin/env python3
"""Writes translations into the string catalogs.

    python3 scripts/l10n/merge.py              # every scripts/l10n/<lang>.json that exists
    python3 scripts/l10n/merge.py ja de        # just these
    python3 scripts/l10n/merge.py --strict     # also fail if a language leaves any key untranslated

Each <lang>.json is a flat object {"English key": "translation"} with keys exactly as in scripts/l10n/source.json.
Languages: ja, de, fr, pt-BR, es, ko, zh-Hans, zh-Hant.

Fails loudly (exit 1, nothing written) on:
  * a key that is not in any catalog (typo, or the English changed: rerun extract.py and update the file);
  * an empty or whitespace-only translation;
  * format placeholders that don't match the key: the same %@ / %lld / %lf placeholders, each exactly once.
    Without numbers they must keep the key's order; to reorder, number all of them (%2$@ … %1$lld);
  * a speech-bubble line (context "bubble ≤32") longer than 32 characters;
  * a Siri phrase without ${applicationName}.
Translations go in with state "translated"; anything already in the catalog for other keys is kept.
"""
import json
import re
import sys
import unicodedata
from collections import Counter, OrderedDict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CATALOGS = [ROOT / "Shared" / "Localizable.xcstrings", ROOT / "App" / "InfoPlist.xcstrings",
            ROOT / "App" / "AppShortcuts.xcstrings"]
LANGUAGES = ["ja", "de", "fr", "pt-BR", "es", "ko", "zh-Hans", "zh-Hant"]
BUBBLE_MAX = 32

SPEC = re.compile(r"%(?:(\d+)\$)?(@|lld|ld|d|lf|f)")


def specs(text):
    """[(position or None, type)] for every placeholder; raises on a stray '%'."""
    out, i = [], 0
    while True:
        j = text.find("%", i)
        if j < 0:
            return out
        if text.startswith("%%", j):
            i = j + 2
            continue
        m = SPEC.match(text, j)
        if not m:
            raise ValueError(f"stray '%' at {text[j:j + 6]!r} (write %% for a percent sign)")
        kind = {"ld": "lld", "d": "lld", "f": "lf"}.get(m.group(2), m.group(2))
        out.append((int(m.group(1)) if m.group(1) else None, kind))
        i = m.end()


def check_placeholders(key, value):
    want = [k for _, k in specs(key)]
    got = specs(value)
    if not want and not got:
        return
    numbered = [p for p, _ in got if p is not None]
    if numbered and len(numbered) != len(got):
        raise ValueError("mixes numbered (%1$@) and plain (%@) placeholders")
    if numbered:
        if sorted(numbered) != list(range(1, len(want) + 1)):
            raise ValueError(f"numbered placeholders must be %1$ … %{len(want)}$ each once, got {sorted(numbered)}")
        for pos, kind in got:
            if want[pos - 1] != kind:
                raise ValueError(f"%{pos}$ should be a {fmt(want[pos - 1])}, got {fmt(kind)}")
        return
    kinds = [k for _, k in got]
    if Counter(kinds) != Counter(want):
        raise ValueError(f"placeholders {placeholders(want)} in the key, {placeholders(kinds)} in the translation")
    if kinds != want:
        raise ValueError(f"placeholders reordered ({placeholders(kinds)}); number them to reorder, e.g. %2$@ %1$lld")


def fmt(kind):
    return {"@": "%@ (text)", "lld": "%lld (number)", "lf": "%lf (decimal)"}[kind]


def placeholders(kinds):
    return " ".join("%" + k for k in kinds) or "none"


def load_json(path):
    return json.loads(path.read_text(), object_pairs_hook=OrderedDict)


def dump(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    strict = "--strict" in sys.argv
    langs = args or [l for l in LANGUAGES if (HERE / f"{l}.json").exists()]
    if not langs:
        sys.exit("no scripts/l10n/<lang>.json files to merge")
    for l in langs:
        if l not in LANGUAGES:
            sys.exit(f"unknown language {l!r}; expected one of {', '.join(LANGUAGES)}")

    catalogs = {path: load_json(path) for path in CATALOGS if path.exists()}
    # English text -> (catalog, key in that catalog). InfoPlist entries are keyed by the plist key.
    where = {}
    for path, cat in catalogs.items():
        for key, entry in cat["strings"].items():
            english = key
            if path.name == "InfoPlist.xcstrings":
                english = entry.get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value", key)
            where[english] = (path, key)
    source = load_json(HERE / "source.json") if (HERE / "source.json").exists() else []
    bubbles = {e["key"] for e in source if f"bubble ≤{BUBBLE_MAX}" in e.get("context", "")}

    errors, missing = [], {}
    staged = []
    for lang in langs:
        path = HERE / f"{lang}.json"
        if not path.exists():
            errors.append(f"{lang}: {path.relative_to(ROOT)} not found")
            continue
        try:
            table = load_json(path)
        except json.JSONDecodeError as e:
            errors.append(f"{lang}: not valid JSON: {e}")
            continue
        if not isinstance(table, dict):
            errors.append(f"{lang}: expected a JSON object of English key -> translation")
            continue
        for key, value in table.items():
            label = f"{lang}: {key!r}"
            if key not in where:
                errors.append(f"{label}: not in the catalog (rerun extract.py, or the English changed)")
                continue
            if not isinstance(value, str) or not value.strip():
                errors.append(f"{label}: empty translation")
                continue
            try:
                check_placeholders(key, value)
            except ValueError as e:
                errors.append(f"{label}: {e} -> {value!r}")
                continue
            if key in bubbles and len(unicodedata.normalize("NFC", value)) > BUBBLE_MAX:
                errors.append(f"{label}: speech bubble over {BUBBLE_MAX} characters "
                              f"({len(unicodedata.normalize('NFC', value))}) -> {value!r}")
                continue
            if "${applicationName}" in key and "${applicationName}" not in value:
                errors.append(f"{label}: Siri phrase must keep ${{applicationName}} -> {value!r}")
                continue
            staged.append((lang, key, value))
        missing[lang] = [k for k in where if k not in table]

    if errors:
        print(f"{len(errors)} problem(s); nothing written:", file=sys.stderr)
        for e in errors:
            print("  " + e, file=sys.stderr)
        sys.exit(1)

    if "--dry-run" in sys.argv:
        for lang in langs:
            print(f"{lang}: OK, {len(where) - len(missing.get(lang, []))}/{len(where)} translated (dry run, nothing written)")
            for k in missing.get(lang, [])[:20]:
                print(f"   missing: {k!r}")
        sys.exit(1 if strict and any(missing.get(l) for l in langs) else 0)

    for lang, key, value in staged:
        path, ckey = where[key]
        entry = catalogs[path]["strings"][ckey]
        locs = entry.setdefault("localizations", OrderedDict())
        locs[lang] = {"stringUnit": {"state": "translated", "value": value}}
        entry["localizations"] = OrderedDict(sorted(locs.items()))
        catalogs[path]["strings"][ckey] = OrderedDict(sorted(entry.items()))
    for path, cat in catalogs.items():
        dump(path, cat)

    total = len(where)
    for lang in langs:
        done = total - len(missing.get(lang, []))
        print(f"{lang}: {done}/{total} translated")
        for k in missing.get(lang, [])[:10]:
            print(f"   missing: {k!r}")
        if len(missing.get(lang, [])) > 10:
            print(f"   … and {len(missing[lang]) - 10} more")
    if strict and any(missing.get(l) for l in langs):
        sys.exit(1)


if __name__ == "__main__":
    main()
