"""Build YunxuLearn's offline KK asset from a pinned CMUdict source.

The CEEC word list is read from the official PDF or its pdftotext -raw output.
Overrides use the asset schema. Aliases map an official spelling to a list of
forms, or to an object mapping the displayed form to its source lookup key.
"""

import argparse
from collections import Counter, defaultdict
from itertools import chain
import json
from pathlib import Path
import re
import subprocess


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_WORD_LIST = ROOT / "docs/materials/高中英文參考詞彙表(111學年度起適用).pdf"
POS = r"(?:adj|adv|art|aux|conj|n|prep|pron|v)"
POS_TAG = rf"(?:{POS}\.?|\({POS}\.\))"
ROW = re.compile(rf"([A-Za-z][^\d]*)\s+{POS_TAG}(?:/{POS_TAG})*\s+([1-6])$")
VOWELS = {
    "AA": "ɑ", "AE": "æ", "AO": "ɔ", "AW": "aʊ", "AY": "aɪ",
    "EH": "ɛ", "EY": "e", "IH": "ɪ", "IY": "i", "OW": "o",
    "OY": "ɔɪ", "UH": "ʊ", "UW": "u",
}
CONSONANTS = {
    "B": "b", "CH": "tʃ", "D": "d", "DH": "ð", "F": "f", "G": "ɡ",
    "HH": "h", "JH": "dʒ", "K": "k", "L": "l", "M": "m", "N": "n",
    "NG": "ŋ", "P": "p", "R": "r", "S": "s", "SH": "ʃ", "T": "t",
    "TH": "θ", "V": "v", "W": "w", "Y": "j", "Z": "z", "ZH": "ʒ",
}
# Maximal onset for compounds and ordinary English syllables. Do not move a
# consonant left of a stressed syllable into an unattested consonant cluster.
ONSET_CLUSTERS = {
    tuple(cluster.split())
    for cluster in (
        "P R", "B R", "T R", "D R", "K R", "G R", "F R", "TH R", "SH R",
        "P L", "B L", "K L", "G L", "F L", "S L",
        "T W", "D W", "K W", "G W", "S W", "TH W", "HH W",
        "P Y", "B Y", "K Y", "G Y", "F Y", "V Y", "HH Y", "M Y", "N Y",
        "S P", "S T", "S K", "S M", "S N", "S F",
        "S P R", "S T R", "S K R", "S P L", "S K L", "S K W", "S K Y",
    )
}
ONSETS = ONSET_CLUSTERS | {
    (phone,) for phone in CONSONANTS.keys() - {"NG"}
}


def lookup_key(word):
    return word.strip().lower()


def read_ceec(path):
    if path.suffix.lower() == ".pdf":
        raw = subprocess.check_output(
            ["pdftotext", "-f", "65", "-l", "115", "-raw", str(path), "-"],
            encoding="utf-8",
        )
    else:
        raw = path.read_text(encoding="utf-8")
    # Word and POS continuations that are split across PDF text lines.
    raw = re.sub(r"sportsman/sportswoma\s+n\b", "sportsman/sportswoman", raw)
    raw = re.sub(r"(neither adj\./adv\./pron\./)\s+conj\.", r"\1conj.", raw)
    entries = {}
    pending = []
    for line in raw.splitlines():
        line = line.strip()
        if (
            not line
            or line.startswith(("依字母排序", "高中英文參考詞彙表"))
            or re.fullmatch(r"[A-Z]|\d{2,3}", line)
        ):
            continue
        pending.append(line)
        match = ROW.fullmatch(" ".join(pending))
        if match:
            word, level = match.groups()
            key = lookup_key(word)
            if key in entries:
                raise ValueError(f"Duplicate CEEC lookup key: {word}")
            entries[key] = level
            pending.clear()
    if pending or Counter(entries.values()) != dict.fromkeys("123456", 1002):
        raise ValueError("Expected the 111 CEEC alphabetical section, 1,002 entries per level")
    return entries


def read_cmudict(path):
    pronunciations = defaultdict(list)
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith((";;;", "#")):
            continue
        word, phones = line.split(maxsplit=1)
        key = lookup_key(re.sub(r"\(\d+\)$", "", word))
        pronunciations[key].append(phones.split("#", 1)[0].split())
    return pronunciations


COMPOUND_PREFIXES = (
    "down", "under", "over", "trans", "back", "post", "out", "off",
    "pre", "dis", "mis", "un", "up", "re",
)


def compound_boundary(word, phones, cmudict):
    """Keep a prefix's final consonants when a complete suffix is attested."""
    if "-" in word:
        tail = word.rsplit("-", maxsplit=1)[-1]
        tails = (tail,)
    else:
        tails = (
            word[len(prefix):] for prefix in COMPOUND_PREFIXES
            if word.startswith(prefix)
        )
    unstressed = [phone.rstrip("012") for phone in phones]
    for tail in tails:
        for suffix in cmudict.get(tail, ()):
            start = len(phones) - len(suffix)
            if start <= 0 or not any(phone[-1].isdigit() for phone in phones[:start]):
                continue
            if unstressed[start:] == [phone.rstrip("012") for phone in suffix]:
                return start

    # A compound such as life + long can otherwise lose the first word's /f/
    # to the second syllable. Require both constituent phone sequences to match.
    for split in range(3, len(word) - 2):
        left, right = word[:split], word[split:]
        for initial in cmudict.get(left, ()):
            for final in cmudict.get(right, ()):
                if unstressed == [phone.rstrip("012") for phone in chain(initial, final)]:
                    return len(initial)
    return 0


FIRST_PRIMARY = {
    "baseball", "genuine", "sightseeing", "somewhat", "upgrade", "widespread",
}
DISCARD_FIRST_STRESS = {"duration", "hospitable"}


def to_kk(word, phones, boundary=0):
    vowel_positions = [i for i, phone in enumerate(phones) if phone[-1:] in "012"]
    if not vowel_positions:
        raise ValueError(f"Pronunciation has no vowel: {' '.join(phones)}")

    primary_vowels = [i for i in vowel_positions if phones[i].endswith("1")]
    # Treat repeated primary stress in the upstream dictionary as a primary
    # and a secondary mark. These words keep primary stress on the earlier beat.
    primary_index = 0 if word in FIRST_PRIMARY else -1
    keep_primary = primary_vowels[primary_index] if primary_vowels else None

    stress = {}
    previous_vowel = -1
    for vowel in vowel_positions:
        if len(vowel_positions) > 1 and phones[vowel][-1] != "0":
            onset = 0 if previous_vowel < 0 else vowel
            if previous_vowel >= 0:
                earliest = max(previous_vowel + 1, vowel - 3)
                if previous_vowel < boundary <= vowel:
                    earliest = max(earliest, boundary)
                for candidate in range(earliest, vowel):
                    if tuple(phones[candidate:vowel]) in ONSETS:
                        onset = candidate
                        break
            if vowel == keep_primary:
                stress[onset] = "ˈ"
            elif phones[vowel].endswith("2") or word not in DISCARD_FIRST_STRESS:
                stress[onset] = "ˌ"
        previous_vowel = vowel

    symbols = []
    for i, phone in enumerate(phones):
        if i in stress:
            symbols.append(stress[i])
        match phone:
            case "AH0":
                symbols.append("ə")
            case "AH1" | "AH2":
                symbols.append("ʌ")
            case "ER0":
                symbols.append("ɚ")
            case "ER1" | "ER2":
                symbols.append("ɝ")
            case _:
                symbols.append(VOWELS[phone[:-1]] if phone[-1:].isdigit() else CONSONANTS[phone])
    return "".join(symbols)


def lookup_readings(key, cmudict, overrides):
    if key in overrides:
        return overrides[key]
    return [
        {"kk": kk}
        for kk in dict.fromkeys(
            to_kk(key, phones, compound_boundary(key, phones, cmudict))
            for phones in cmudict.get(key, ())
        )
    ]


def write_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def build(ceec, cmudict, overrides, aliases, lookup_aliases):
    unknown_aliases = aliases.keys() - ceec.keys()
    if unknown_aliases:
        raise ValueError(f"Alias must refer to an official CEEC entry: {sorted(unknown_aliases)}")

    entries = {}
    missing = {}
    unlabeled = []
    for word in ceec:
        if word in aliases:
            forms = aliases[word]
            if isinstance(forms, list):
                forms = {form: form for form in forms}
            readings = []
            unresolved = []
            for form, source in forms.items():
                form_key = lookup_key(form)
                source_key = lookup_key(source)
                component = [
                    {key: value for key, value in reading.items() if key != "form"}
                    for reading in overrides.get(word, ())
                    if lookup_key(reading.get("form", "")) == form_key
                ] or lookup_readings(source_key, cmudict, overrides)
                if component:
                    if form_key not in ceec:
                        entries[form_key] = overrides.get(form_key, component)
                    readings.extend({**reading, "form": form} for reading in component)
                else:
                    unresolved.append(form)
            if unresolved:
                missing[word] = unresolved
            if word in overrides:
                readings = overrides[word]
        else:
            readings = lookup_readings(word, cmudict, overrides)
            if not readings:
                missing[word] = [word]

        if readings:
            entries[word] = readings
            if len(readings) > 1 and any(set(reading) == {"kk"} for reading in readings):
                unlabeled.append(word)

    for alias, target in lookup_aliases.items():
        alias_key = lookup_key(alias)
        target_key = lookup_key(target)
        if target_key not in entries:
            raise ValueError(f"Unknown target for lookup alias {alias}: {target}")
        target_readings = entries[target_key]
        if alias_key in entries and entries[alias_key] != target_readings:
            raise ValueError(f"Lookup alias conflicts with existing readings: {alias}")
        if alias_key in missing:
            raise ValueError(f"Resolve incomplete official entry with --aliases or --overrides: {alias}")
        entries[alias_key] = target_readings

    # An explicit override for a component may also be used as its standalone
    # lookup entry. Reject unused overrides to catch spelling drift and typos.
    unused_overrides = overrides.keys() - entries.keys()
    if unused_overrides:
        raise ValueError(f"Overrides did not match CEEC or displayed aliases: {sorted(unused_overrides)}")

    report = {
        "ceecEntries": len(ceec),
        "completeCeecEntries": len(ceec) - len(missing),
        "lookupEntries": len(entries),
        "readings": sum(len(readings) for readings in entries.values()),
        "missing": dict(sorted(missing.items())),
        "unlabeledVariants": sorted(unlabeled),
    }
    return {"version": 1, "entries": dict(sorted(entries.items()))}, report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--word-list", type=Path, default=DEFAULT_WORD_LIST)
    parser.add_argument("--cmudict", type=Path, required=True)
    parser.add_argument("--overrides", type=Path, required=True)
    parser.add_argument("--aliases", type=Path)
    parser.add_argument(
        "--lookup-aliases", type=Path, help="Map literal App spelling to an existing lookup key"
    )
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--missing", type=Path, help="Write coverage and review diagnostics as JSON")
    args = parser.parse_args()

    override_asset = json.loads(args.overrides.read_text(encoding="utf-8"))
    if override_asset.get("version") != 1:
        raise ValueError("Expected version 1 override asset")
    aliases = json.loads(args.aliases.read_text(encoding="utf-8")) if args.aliases else {}
    lookup_aliases = (
        json.loads(args.lookup_aliases.read_text(encoding="utf-8")) if args.lookup_aliases else {}
    )
    generated, report = build(
        read_ceec(args.word_list), read_cmudict(args.cmudict), override_asset["entries"],
        aliases, lookup_aliases,
    )
    write_json(args.output, generated)
    if args.missing:
        write_json(args.missing, report)
    print(
        f"{report['completeCeecEntries']}/{report['ceecEntries']} complete CEEC entries, "
        f"{report['lookupEntries']} lookup entries, {report['readings']} readings"
    )


if __name__ == "__main__":
    main()
