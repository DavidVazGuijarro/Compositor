#!/usr/bin/env python3
"""Checks the Spanish translation without building the app, so it runs anywhere Python does.

It fails when:
  - a string in Localizable.xcstrings has no Spanish translation, or one whose format specifiers (%@, %lld…) differ
    from the English key's, which would crash or garble the text at run time;
  - a Swift file holds a Spanish literal, since the English text is the key and the Spanish belongs in the catalog;
  - a literal handed to a view as its title, label or tip has no entry in the catalog, so it would show in English.

  scripts/check-localization.py            # from the repository root
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Compositor" / "Localizable.xcstrings"
SOURCES = ROOT / "Compositor"
LANGUAGE = "es"

# Spanish on purpose: the command palette's search aliases, so a command can be found by its Spanish name too.
SPANISH_ALLOWED = {"Compositor/UI/CommandPalette.swift", "Compositor/UI/CommandPaletteView.swift"}
# Not the app's own text.
SKIPPED_DIRECTORIES = ("Compositor/ThirdParty/",)
# Names that read the same in every language: the app, color models, units and devices, and each language's own name
# in the Language setting.
VERBATIM = {"Compositor", "CMYK", "RGB", "px", "Español", "English", "iPhone 18 Pro", "iPhone 18 Pro Max",
            'MacBook Pro 14\\"', 'MacBook Pro 16\\"', "Studio Display"}

SPANISH = re.compile(r"[áéíóúñÁÉÍÓÚÑ¿¡«»]")
LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
SPECIFIER = re.compile(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\d+f|u|llu)")
# Literals in these positions reach the screen: SwiftUI looks the first group up itself, and the second group is
# passed to helpers that look it up with `localizedUI`.
DISPLAYED = re.compile(
    r'(?:\b(?:Text|Button|Toggle|Label|Section|Picker|Menu|ContentUnavailableView|Window)\(\s*'
    r'|\.(?:help|accessibilityLabel|navigationTitle)\(\s*'
    r'|\b(?:help|title|label|prompt|message):\s*'
    r'|\b(?:slider|control|geometrySlider|calibrationSlider|colorSlider|pointSlider|amount|swatch|field|icon)\(\s*'
    r'|\bString\(localized:\s*|\bNSLocalizedString\(\s*|\.addButton\(withTitle:\s*|\bNSMenuItem\(title:\s*)'
    r'"((?:[^"\\\n]|\\.)*)"')


def specifiers(text):
    # Positional forms (%1$lld) count as their plain kind, so a reordered translation still matches.
    return sorted(re.sub(r"\d+\$", "", s) for s in SPECIFIER.findall(text))


def catalog_problems(strings):
    problems = []
    for key, entry in strings.items():
        if entry.get("shouldTranslate") is False:
            continue
        localization = entry.get("localizations", {}).get(LANGUAGE)
        if not localization:
            problems.append(f"catalog: no translation for {key!r}")
            continue
        units = [localization["stringUnit"]] if "stringUnit" in localization else [
            variation["stringUnit"]
            for variations in localization.get("variations", {}).values()
            for variation in variations.values()
        ]
        for unit in units:
            value = unit.get("value", "")
            if unit.get("state") != "translated" or not value.strip():
                problems.append(f"catalog: {key!r} isn't translated")
            elif specifiers(key) != specifiers(value):
                problems.append(f"catalog: {key!r} and its translation {value!r} have different format specifiers")
    return problems


def placeholders_to_marks(text):
    """The text with each interpolation, `\\(…)` in Swift or a specifier in the catalog, as one mark, to match a
    literal to its key without knowing the interpolated values' types."""
    out, i = "", 0
    while i < len(text):
        if text.startswith("\\(", i):
            depth, j = 0, i + 1
            while j < len(text):
                depth += {"(": 1, ")": -1}.get(text[j], 0)
                if depth == 0:
                    break
                j += 1
            out, i = out + "\u00a7", j + 1
        else:
            out, i = out + text[i], i + 1
    return SPECIFIER.sub("\u00a7", out.replace("%%", "%"))


def source_problems(keys):
    problems = []
    shapes = {placeholders_to_marks(key) for key in keys}
    for path in sorted(SOURCES.rglob("*.swift")):
        relative = path.relative_to(ROOT).as_posix()
        if relative.startswith(SKIPPED_DIRECTORIES):
            continue
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line
            if code.lstrip().startswith("//"):
                continue
            if relative not in SPANISH_ALLOWED:
                for literal in LITERAL.findall(code):
                    if SPANISH.search(literal) and literal not in VERBATIM:
                        problems.append(f"{relative}:{number}: Spanish literal {literal!r}; use the English text as "
                                        "the key and put the Spanish in the catalog")
            for literal in DISPLAYED.findall(code):
                # Interpolated text becomes a key with specifiers, and one-letter or symbol labels need no
                # translation.
                if "\\(" in literal:
                    if literal.count("(") != literal.count(")"):
                        continue  # cut short by a quote inside an interpolation, as in `\\(x ?? String(localized: "…"))`
                    words = re.sub(r"\\\(.*?\)", "", literal)
                    if re.search(r"[A-Za-z]{3,}", words) and placeholders_to_marks(literal) not in shapes:
                        problems.append(f"{relative}:{number}: {literal!r} is shown but has no entry in the catalog")
                    continue
                if (not re.search(r"[A-Za-z]{2,}", literal) or literal in keys
                        or literal in VERBATIM or re.fullmatch(r"[a-z]+(\.[a-z0-9-]+)+", literal)):
                    continue
                problems.append(f"{relative}:{number}: {literal!r} is shown but has no entry in the catalog")
    return problems


def main():
    strings = json.loads(CATALOG.read_text(encoding="utf-8"))["strings"]
    problems = catalog_problems(strings) + source_problems(set(strings))
    for problem in problems:
        print(problem)
    print(f"{len(strings)} strings in the catalog, {len(problems)} problem(s).")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
