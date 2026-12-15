#!/usr/bin/env python3
"""The strings check (#326): catalogs and sources agree, and no user-facing
literal hides in Swift.

Every string a user reads is a manual entry in its target's string catalog,
and the code refers to it through the symbol the build generates from the
key (`menuContent.quickStart` -> `.menuContentQuickStart`). This script is
what `just strings` and CI run:

  1. No user-facing literal in the sources of a target. Two nets: a quoted
     string where SwiftUI or Foundation would treat it as a key — Text("…"),
     Button("…"), .help("…"), String(localized: "…") and friends — and,
     because a String parameter hides prose from the compiler just as well,
     any literal that reads like prose (a capitalised word followed by a
     word, or three words in a row) and any multi-line literal. Data goes
     through Text(verbatim:), which is exempt, as is a comment line.
  2. Every catalog entry is manual, carries an English value (a stringUnit
     or plural variations), and has a key of the form area.camelSlug.
  3. Every entry's symbol is referenced from the target's sources, so a
     dead entry fails here. (The reverse — a symbol with no entry — is a
     compile error already.)

Runs on Linux with python3 alone, no Xcode: the app layers never compile
in CI, so this is the only check the catalogs get there.
"""
import json, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# target sources -> (catalog, extra source dirs compiled into the same bundle)
TARGETS = {
    "Sources/MomentTally":         ("Sources/MomentTally/Resources/Localizable.xcstrings", []),
    "Sources/MomentTallyKit":      ("Sources/MomentTallyKit/Resources/Localizable.xcstrings", []),
    "Sources/MomentTallyIOS":      ("Sources/MomentTallyIOS/Resources/Localizable.xcstrings", []),
    "Sources/MomentTallyActivity": ("Sources/MomentTallyActivity/Resources/Localizable.xcstrings", []),
    "ios/App":                     ("ios/App/Localizable.xcstrings", ["ios/Shared"]),
    "ios/Widgets":                 ("ios/Widgets/Localizable.xcstrings", ["ios/Shared"]),
}
# The App Intents exception: an intent's title, description and parameter
# titles must be string literals (the metadata processor halts the build
# otherwise), so a file listed here keeps them as literals, and its
# target's catalog holds them keyed by their own English text, with no
# extractionState and no symbol. Each such key must appear as a literal in
# the file. Everything else in that target follows the symbol rule.
APP_INTENTS = {"ios/Shared/StopTimerIntent.swift"}
VIEWS = r"\b(?:Text|Label|Button|Toggle|Section|Picker|TextField|SecureField|Menu|Link|Stepper|DatePicker|ContentUnavailableView|LabeledContent|NavigationLink|Tab|ProgressView|GroupBox|DisclosureGroup|Form|Alert|ColorPicker|IntentDescription)\(\""
MODIFIERS = r"\.(?:navigationTitle|help|accessibilityLabel|accessibilityHint|accessibilityValue|badge|confirmationDialog|alert|prompt|toolTip)\(\""
OTHER = r"String\(localized:\s*\"|LocalizedStringResource\(\"|LocalizedStringKey\(\"|LocalizedStringResource\s*=\s*\"|@Parameter\(title:\s*\""
LITERAL = re.compile(f"{VIEWS}|{MODIFIERS}|{OTHER}")
PROSE = re.compile(r'"(?:[^"\\]|\\.)*(?:\b[A-Z][a-z]+ [a-z]+\b|\b[a-z]+ [a-z]+ [a-z]+\b)(?:[^"\\]|\\.)*"|"""')
# lines where a prose-looking literal is not user-facing: identifiers,
# resource names, logging, storage keys, SQL.
NOT_PROSE = re.compile(r"systemImage: \"|symbol: \"|forResource|identifier|print\(|assert|fatalError|precondition|Logger|logger\.|log\.|debugDescription|#if|URL\(|url|rawValue|named:|UserDefaults|forKey:|CFBundle|Keychain|kSec|Notification|CloudKit|CKRecord|recordType|entitlement|sqlite|SELECT|INSERT|CREATE|PRAGMA")
KEY = re.compile(r"^[a-z][A-Za-z0-9]*(?:\.[a-z][A-Za-z0-9]*)+$")

def symbol(key):
    head, *rest = key.split(".")
    return head + "".join(p[0].upper() + p[1:] for p in rest if p)

def swift_files(dirs):
    for d in dirs:
        yield from sorted((ROOT / d).rglob("*.swift"))

problems = []
for target, (catalog, extra) in TARGETS.items():
    sources = list(swift_files([target] + extra))
    text = {f: f.read_text() for f in sources}
    intents = "\n".join(b for f, b in text.items() if str(f.relative_to(ROOT)) in APP_INTENTS)
    # 1. literals
    for f, body in text.items():
        if str(f.relative_to(ROOT)) in APP_INTENTS:
            continue
        for n, line in enumerate(body.split("\n"), 1):
            if line.lstrip().startswith("//") or "verbatim:" in line:
                continue
            if LITERAL.search(line):
                problems.append(f"{f.relative_to(ROOT)}:{n}: localizable literal; use a catalog symbol (or Text(verbatim:) for data)")
            elif PROSE.search(line) and not NOT_PROSE.search(line):
                problems.append(f"{f.relative_to(ROOT)}:{n}: prose literal in a String position; use String(localized: .symbol) (or Text(verbatim:) for data)")
    # 2 + 3. catalog entries
    path = ROOT / catalog
    if not path.exists():
        problems.append(f"{catalog}: missing"); continue
    data = json.loads(path.read_text())
    if data.get("sourceLanguage") != "en":
        problems.append(f"{catalog}: sourceLanguage must be en")
    blob = "\n".join(text.values())
    for key, entry in data.get("strings", {}).items():
        where = f"{catalog}: {key!r}"
        if not KEY.match(key) and intents and f'"{key}"' in intents and "extractionState" not in entry:
            continue  # an App Intents literal, keyed by its text
        if not KEY.match(key):
            problems.append(f"{where}: key must look like area.camelSlug")
        if entry.get("extractionState") != "manual":
            problems.append(f"{where}: extractionState must be \"manual\"")
        en = entry.get("localizations", {}).get("en", {})
        if not (en.get("stringUnit", {}).get("value") or en.get("variations")):
            problems.append(f"{where}: no English value")
        if not re.search(r"\." + re.escape(symbol(key)) + r"\b", blob):
            problems.append(f"{where}: symbol .{symbol(key)} is not referenced from {target}")

for p in problems: print(p)
print(f"check-strings: {len(problems)} problem(s)")
sys.exit(1 if problems else 0)
