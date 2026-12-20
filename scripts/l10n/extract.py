#!/usr/bin/env python3
"""Collects every English UI string (the translation keys) from the Swift sources.

    python3 scripts/l10n/extract.py            # update the catalogs and source.json
    python3 scripts/l10n/extract.py --check    # exit 1 if anything is out of date or unrouted (CI-friendly)

Where keys come from:
  * MenaceCore (pure logic, no SwiftUI): `Loc.t("…")` / `Loc.f("…")` literals, plus the authored tables that are
    translated where they are read: Lines (gremlin dialogue), Catalog names, Mischief lines, Reminder nudges, and the
    diary fragments made from mischief lines.
  * App/, Shared/, Widgets/: `L("…")` / `LF("…")` literals, and the literal keys SwiftUI looks up by itself
    (`Text("…")`, `Button("…")`, `Label("…", systemImage:)`, `.accessibilityLabel("…")`, `.navigationTitle("…")`, …),
    App Intents titles (`LocalizedStringResource`, `IntentDescription`, `shortTitle:`).

It writes:
  * Shared/Localizable.xcstrings: adds new keys (no translations), marks keys no longer in the code as stale
    (`--prune` deletes them), and keeps every translation already there.
  * scripts/l10n/source.json: the translators' brief, one {"key", "context"} per key.

It also lints: a string literal with words in it that reaches the UI without going through either route
(e.g. `Text(someCondition ? "a" : name)`, an interpolated `Text("\\(n) points")`) is reported as unrouted.
Literals that are not UI text (ids, SF Symbols, defaults keys, …) are skipped by the rules in `IGNORED`.
"""
import json
import re
import sys
import unicodedata
from collections import OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "Shared" / "Localizable.xcstrings"
INFOPLIST_CATALOG = ROOT / "App" / "InfoPlist.xcstrings"
SHORTCUTS_CATALOG = ROOT / "App" / "AppShortcuts.xcstrings"
SOURCE_JSON = ROOT / "scripts" / "l10n" / "source.json"
CORE = ROOT / "MenaceCore" / "Sources" / "MenaceCore"
APP_DIRS = [ROOT / "App", ROOT / "Shared", ROOT / "Widgets"]
LANGUAGES = ["ja", "de", "fr", "pt-BR", "es", "ko", "zh-Hans", "zh-Hant"]
BUBBLE_MAX = 32  # MenaceCore DialogueTests: every speech-bubble line is at most 32 characters

# Info.plist strings shown to the player (InfoPlist.xcstrings is keyed by the plist key).
INFOPLIST = {
    "NSPhotoLibraryAddUsageDescription": ("Save your gremlin's videos and cards to Photos.",
                                          "iOS permission prompt when saving a share video or card to Photos."),
}

# Siri / Shortcuts phrases (AppShortcuts.xcstrings). ${applicationName} must stay in every translation.
SHORTCUT_PHRASE = re.compile(r'"((?:[^"\\]|\\.)*)"')


# ---------------------------------------------------------------- Swift string literals

def literals(src):
    """Yields (start, end, raw_body, has_interpolation) for every "…" literal outside comments."""
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            i = src.find("\n", i)
            if i < 0:
                return
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if c == '"':
            j, interp = scan_string(src, i)
            yield i, j, src[i + 1:j - 1], interp
            i = j
            continue
        i += 1


def scan_string(src, i):
    """From the opening quote at i, returns (index after the closing quote, has_interpolation)."""
    j, interp = i + 1, False
    while j < len(src):
        c = src[j]
        if c == "\\":
            if src[j + 1] == "(":
                interp = True
                j = skip_parens(src, j + 1)
                continue
            j += 2
            continue
        if c == '"':
            return j + 1, interp
        if c == "\n":
            raise SystemExit(f"unterminated string literal near: {src[i:i + 60]!r}")
        j += 1
    raise SystemExit("unterminated string literal")


def skip_parens(src, j):
    """From an opening paren at j (inside an interpolation), returns the index after its match."""
    depth = 0
    while j < len(src):
        c = src[j]
        if c == '"':
            j, _ = scan_string(src, j)
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return j + 1
        j += 1
    raise SystemExit("unbalanced interpolation")


def unescape(body):
    return (body.replace('\\"', '"').replace("\\n", "\n").replace("\\t", "\t")
            .replace("\\'", "'").replace("\\\\", "\\"))


def has_words(s):
    return re.search(r"[A-Za-z]{2,}", re.sub(r"\\\(.*?\)", "", s)) is not None


# ---------------------------------------------------------------- the rules

# A literal directly after one of these is a key SwiftUI (or App Intents) translates by itself.
SWIFTUI_KEY = re.compile(
    r"(?:\bText|\bButton|\bLabel|\bToggle|\bSection|\bTextField|\bSecureField|\bDatePicker|\bPicker|\bLink|"
    r"\bNavigationLink|\bMenu|\bProgressView|\bSharePreview|\bIntentDescription|\bLocalizedStringKey|"
    r"\bLocalizedStringResource|\.navigationTitle|\.accessibilityLabel|\.accessibilityHint|\.accessibilityValue|"
    r"\.alert|\.confirmationDialog|\.configurationDisplayName|\.description|\.help)\(\s*$"
    r"|(?:accessibilityAction\(named:|shortTitle:|prompt:\s*Text\(|LocalizedStringResource\s*=)\s*$")
OUR_KEY = re.compile(r"(?:\bL|\bLF|\bLoc\.t|\bLoc\.f)\(\s*$")

# Literals that are not UI text.
IGNORED = re.compile(
    r"(?:systemName:|systemImage:|systemImageName:|forKey:|forInfoDictionaryKey:|accessibilityIdentifier\(|"
    r"\.id\(|scrollTo\(|named:|withExtension:|forResource:|Notification\.Name\(|kind:|coordinateSpace\(name:|"
    r"\.named\(|URL\(string:|style:|ThemePalette\.forID\(|SockView\(style:|stableHash\(|mood:|dateFormat\s*=|"
    r"\bcase\b|==|!=|\bprefix\s*=|appendingPathComponent\(|scheme\s*=|URLQueryItem\(|groupID\s*=|address\s*=|"
    r"\bid:|prop:|symbol:|page:|gallery\s*=|format:|configurationFileNamed:|productID\s*=|subject\s*=|"
    r"\.string\(forKey:|value:|table:|\[)\s*$")
# A bare identifier or SF Symbol name ("seal.fill", "mischiefSheet", "sock") is never UI text.
IDENTIFIER = re.compile(r"^[a-z][A-Za-z0-9]*(?:\.[a-z][A-Za-z0-9]*)*$")


def ctx_before(src, start, width=160):
    line_start = src.rfind("\n", 0, start) + 1
    return src[max(line_start, start - width):start]


# ---------------------------------------------------------------- collecting

class Keys:
    def __init__(self):
        self.items = OrderedDict()  # key -> {"context": [...], "where": set(), "bubble": bool, "kind": str}
        self.unrouted = []

    def add(self, key, where, context, bubble=False, origin="app", args="", swiftui=False):
        if not key or not (has_words(key) or "%@" in key):
            return
        e = self.items.setdefault(key, {"context": [], "where": [], "bubble": False, "origin": origin, "args": "",
                                            "swiftui": False})
        e["swiftui"] = e["swiftui"] or swiftui
        if args and not e["args"]:
            e["args"] = args
        if context and context not in e["context"]:
            e["context"].append(context)
        if where not in e["where"]:
            e["where"].append(where)
        e["bubble"] = e["bubble"] or bubble
        if origin == "core":
            e["origin"] = "core"


def rel(p):
    return str(p.relative_to(ROOT))


def block(src, start_marker, end_marker):
    a = src.index(start_marker)
    b = src.index(end_marker, a)
    return a, b


def collect_core(keys):
    for path in sorted(CORE.glob("*.swift")):
        src = path.read_text()
        name = path.name
        for s, e, body, interp in literals(src):
            before = ctx_before(src, s)
            if OUR_KEY.search(before):
                if interp:
                    keys.unrouted.append(f"{rel(path)}: interpolated key {body!r} (use %@ / %lld)")
                keys.add(unescape(body), rel(path), core_context(name, src, s), origin="core",
                         args=describe_args(unescape(body), call_args(src, e)))

    # Lines: every literal in the two tables except the dictionary keys of `contexts`.
    src = (CORE / "Lines.swift").read_text()
    a, b = block(src, "static let table", "/// Urgent states")
    section = None
    for s, e, body, interp in literals(src):
        if not a <= s < b:
            continue
        before = ctx_before(src, s, 40)
        m = re.search(r"\.(\w+):\s*\[\s*$", src[max(0, s - 40):s])
        if src[e:e + 1] == ":":
            section = "context: " + body
            continue
        if m:
            section = "reaction: " + m.group(1)
        keys.add(unescape(body), "MenaceCore/Sources/MenaceCore/Lines.swift",
                 f"Gremlin speech bubble ({section or 'line'}). Its own voice: small, smug, playful; mostly lowercase.",
                 bubble=True, origin="core")

    # Catalog names.
    src = (CORE / "Catalog.swift").read_text()
    for m in re.finditer(r'Item\(id: "(\w+)", slot: \.(\w+), name: "((?:[^"\\]|\\.)*)"', src):
        slot = {"theme": "background theme (sky colour)", "sock": "sock for the Sock Tug game", "hat": "hat",
                "neck": "neckwear", "fur": "fur colour"}[m.group(2)]
        keys.add(unescape(m.group(3)), "MenaceCore/Sources/MenaceCore/Catalog.swift",
                 f"Wardrobe item name: {slot}. Short (shown under a 60 pt swatch).", origin="core")
    for m in re.finditer(r'Pack\(id: \w+, name: "((?:[^"\\]|\\.)*)"', src):
        keys.add(unescape(m.group(1)), "MenaceCore/Sources/MenaceCore/Catalog.swift",
                 "Name of the paid collection. Brand name: keep in English.", origin="core")
    for m in re.finditer(r'Look\(name: "((?:[^"\\]|\\.)*)"', src):
        keys.add(unescape(m.group(1)), "MenaceCore/Sources/MenaceCore/Catalog.swift",
                 "Name of a ready-made outfit in the Midnight Snack collection. Short, playful.", origin="core")

    # Mischief events: the event line, each choice's VoiceOver text and the gremlin's reply.
    src = (CORE / "Mischief.swift").read_text()
    for m in re.finditer(r'\.init\(id: "\w+", prop: "[^"]*", line: "((?:[^"\\]|\\.)*)"', src):
        line = unescape(m.group(1))
        keys.add(line, "MenaceCore/Sources/MenaceCore/Mischief.swift",
                 "Mischief: the gremlin announces what it is up to (big text on the mischief card; also the rap sheet "
                 "'Known for: “…”').", origin="core")
        fragment = line.lower().strip(".")
        keys.add(fragment, "MenaceCore/Sources/MenaceCore/Diary.swift",
                 f"Diary fragment for the mischief line “{line}”: lowercase, mid-sentence (joined into a list of what "
                 "happened that day; the first letter is capitalised in code).", origin="core")
    for m in re.finditer(r'c\("[^"]*", "((?:[^"\\]|\\.)*)", [^"]*"((?:[^"\\]|\\.)*)"\)', src):
        keys.add(unescape(m.group(1)), "MenaceCore/Sources/MenaceCore/Mischief.swift",
                 "Mischief choice, VoiceOver label of the button (the button itself shows 'Let it' / 'Stop it').",
                 origin="core")
        keys.add(unescape(m.group(2)), "MenaceCore/Sources/MenaceCore/Mischief.swift",
                 "Gremlin speech bubble: its reply after the player picks a mischief choice.", bubble=True, origin="core")

    # Reminder nudges (translated where they are picked).
    src = (CORE / "Reminders.swift").read_text()
    a, b = block(src, "static let nudges", "]")
    for s, e, body, interp in literals(src):
        if a <= s < b:
            keys.add(unescape(body), "MenaceCore/Sources/MenaceCore/Reminders.swift",
                     "notification: daily reminder body.", origin="core",
                     args=describe_args(unescape(body), ["nudges["]))


def core_context(name, src, pos):
    """A short note for a Loc.t / Loc.f key in the core, from the file and the enclosing property."""
    head = src[:pos]
    prop = None
    for m in re.finditer(r"(?:public )?(?:static )?(?:var|func) (\w+)", head):
        prop = m.group(1)
    enum = None
    for m in re.finditer(r"(?:enum|struct) (\w+)", head):
        enum = m.group(1)
    if name == "Progression.swift":
        if enum == "ChallengeKind":
            return "Daily challenge: its title on the stamp card and in VoiceOver. Imperative, short."
        return {
            "spoken": "Discovery (achievement) name, shown once found. Short.",
            "hint": "Discovery: how to earn it, shown when a locked one is tapped. Short instruction.",
            "teaser": "Discovery not found yet: a cryptic nudge in the gremlin's voice. Enough to chase, not the answer.",
        }.get(prop, "Discovery")
    if name == "Points.swift":
        if prop == "rule":
            return "Points rules list: how many points and when. + / − (U+2212) sign at the start stays."
        return "Points history row: why the score changed. Short."
    if name == "PetState.swift":
        if prop in ("displayName", "titleName"):
            return ("Stand-in for the gremlin's name before the player names it. 'your gremlin' is used mid-sentence, "
                    "'Your gremlin' at the start of a sentence or as a title. Fills %@ in many sentences.")
        return "Mood label (temper gauge, VoiceOver). One word."
    if name == "Reminders.swift":
        return "notification: reminder body. %@ = the gremlin's name (or 'Your gremlin')."
    if name == "Diary.swift":
        return ("Diary: one line per day, built from fragments. Fragments are lowercase and mid-sentence; "
                "'%@, %@' joins list items, '%@ and %@' joins the last one, '%@.' ends the sentence.")
    return ""


def collect_app(keys):
    for d in APP_DIRS:
        for path in sorted(d.rglob("*.swift")):
            src = path.read_text()
            r = rel(path)
            for s, e, body, interp in literals(src):
                before = ctx_before(src, s)
                text = unescape(body)
                if OUR_KEY.search(before):
                    if interp:
                        keys.unrouted.append(f"{r}: interpolated key {body!r} (use %@ / %lld)")
                        continue
                    keys.add(text, r, app_context(r, src, s, text, ours=True), bubble=is_bubble(r, src, s),
                             args=describe_args(text, call_args(src, e)))
                    continue
                if SWIFTUI_KEY.search(before):
                    if interp:
                        if has_words(body):
                            keys.unrouted.append(f"{r}: interpolated SwiftUI literal {body!r}: use LF(\"…\", …)")
                        continue
                    keys.add(text, r, app_context(r, src, s, text, ours=False), swiftui=True)
                    continue
                if not has_words(body) or IGNORED.search(before) or IDENTIFIER.match(body):
                    continue
                if path.name == "AppShortcuts.swift":
                    continue  # phrases live in AppShortcuts.xcstrings
                if path.name == "FeedbackMail.swift":
                    continue  # the feedback email goes to the developer: English on purpose
                if text in ROUTED_ELSEWHERE.get(path.name, ()):
                    continue
                line_no = src.count("\n", 0, s) + 1
                keys.unrouted.append(f"{r}:{line_no}: {body!r}")


# Literals that are fine where they are (with the reason), so the lint stays quiet.
ROUTED_ELSEWHERE = {
    # recentLines holds English keys; the fallback is translated by the L(...) around the whole expression.
    "ShareCardSheet.swift": {"my alibi is adorable."},
    # Notification title when unnamed: the brand, kept in English on purpose.
    "GameModel.swift": {"Little Menace"},
}


def is_bubble(r, src, pos):
    if r.endswith(("IdleActs.swift", "SpecialReactions.swift")):
        return re.search(r"line:\s*L\(\s*$|let line = .*L?F?\(\s*$", ctx_before(src, pos)) is not None
    if r.endswith("GameModel.swift"):
        return re.search(r"showLine\(L\(\s*$|line: L\(\s*$", ctx_before(src, pos)) is not None
    return False


MANUAL = {
    # Words that are ambiguous on their own.
    "Feed": "Verb: button / action that feeds the gremlin a snack. Short.",
    "Pet": "Verb: button / action that pets (strokes) the gremlin. Short.",
    "Play": "Verb: button that opens the mini-games. Short.",
    "Nap": "Verb: button that puts the gremlin down for a nap. Short.",
    "Wake": "Verb: button that wakes the gremlin. Short.",
    "Tickle": "Verb: VoiceOver action, long-press the gremlin. Short.",
    "Points": "Noun: the score. Button / screen title. Short.",
    "points": "Noun, after the score number on the share card ('1,240 points'). Short.",
    "Share": "Verb: share button / menu item. Short.",
    "Stamps": "Noun: menu item that opens the weekly stamp card. Short.",
    "Diary": "Noun: menu item that opens the gremlin's diary. Short.",
    "Wardrobe": "Noun: menu item that opens the outfits screen. Short.",
    "Settings": "Noun: menu item / screen title. Short.",
    "Done": "Button that closes a sheet. Short.",
    "Again": "Button: play the same game again. Short.",
    "Discovery": "Noun: points history row for finding a discovery (achievement). Short.",
    "Discoveries": "Noun: heading of the achievements list. Short.",
    "Fed": "Points history row: you fed it. Short.",
    "Full": "VoiceOver state: its belly is full.",
    "Snack": "Short name of the Snack Toss game under its icon. Very short.",
    "Tug": "Short name of the Sock Tug game under its icon. Very short.",
    "Hunt": "Short name of the Cushion Hunt game under its icon. Very short.",
    "Dance": "Short name of the Copycat Dance game under its icon. Very short.",
    "Snack toss": "Mini-game name (translate). VoiceOver label of its button.",
    "Sock tug": "Mini-game name (translate): tug of war with a sock.",
    "Cushion hunt": "Mini-game name (translate): find the gremlin under one of three cushions.",
    "Copycat dance": "Mini-game name (translate): repeat the gremlin's dance moves.",
    "Up": "Dance move direction (VoiceOver). Short.",
    "Down": "Dance move direction (VoiceOver). Short.",
    "Left": "Dance move direction (VoiceOver). Short.",
    "Right": "Dance move direction (VoiceOver). Short.",
    "left": "Cushion position, fills %@ in Cushion Hunt VoiceOver sentences ('under the left cushion').",
    "middle": "Cushion position, fills %@ in Cushion Hunt VoiceOver sentences.",
    "right": "Cushion position, fills %@ in Cushion Hunt VoiceOver sentences.",
    "Little Menace": "App name (brand). Keep in English.",
    "Midnight Snack": "Name of the paid collection (brand). Keep in English.",
    "Fridge Raid": "Name of a Midnight Snack performance (the gremlin raids the fridge). Short.",
    "Moon Howl": "Name of a Midnight Snack performance (the gremlin howls at the moon). Short.",
    "Blanket Cape": "Name of a Midnight Snack performance (the gremlin wears a blanket as a cape). Short.",
    "LITTLE MENACE PD": "Joke 'police department' header on the mugshot card. Keep the brand in English; 'PD' may be "
                        "adapted (e.g. the local word for police). All caps.",
    "NEW": "Badge on the newest mini-game. Very short, all caps where the script has caps.",
    "TODAY": "Label on the daily challenge ticket. Very short, all caps where the script has caps.",
    "STAMP CARD": "Header of the weekly stamp card. All caps where the script has caps.",
    "z": "Snore letter drawn over the sleeping gremlin. Keep 'z' unless your language writes snoring differently.",
    "%@: %@": "'Name: line' (VoiceOver / widget), e.g. 'Mo: hungry'. First %@ is the gremlin's name.",
    "%@. %@": "Joins a title and its explanation for VoiceOver.",
    "%@. %@.": "Joins an item name and why it's locked, for VoiceOver.",
    "%@, %@": "Diary: joins two items of a list (the last one is joined with '%@ and %@').",
    "%@ and %@": "Joins the last two items of a list: 'hungry and bored', 'ate a snack, napped and won 2 of 3 games'.",
    "%@.": "Diary: ends the day's sentence (e.g. a full stop; use 。 where natural).",
    "Your gremlin": "Stand-in for the name before the player names it, at the start of a sentence or as a title.",
    "your gremlin": "Stand-in for the name before the player names it, mid-sentence ('Start Over resets your gremlin's level…').",
    "Hats": "Wardrobe tab name. Short.",
    "Neck": "Wardrobe tab name: neckwear (bells, scarves). Short.",
    "Skies": "Wardrobe tab name: background themes. Short.",
    "Socks": "Wardrobe tab name: socks for the Sock Tug game. Short.",
    "Fur": "Wardrobe tab name: fur colours. Short.",
    "Let it": "Mischief choice button: let the gremlin carry on. Very short.",
    "Stop it": "Mischief choice button: stop the gremlin. Very short.",
    "Name": "Text field label: the gremlin's name.",
    "Name me?": "Placeholder in the name field, in the gremlin's voice. Short.",
    "Not now": "Button: dismiss (the review question / the name prompt). Short.",
    "Today": "Today (the day). Short.",
    "today": "Under the score: today's gains and losses ('today +12 −3'). Very short.",
    "Tap to toss the snack": "Mini-game hint shown at the top while playing Snack Toss. Short.",
    "Pull when it gets tired": "Mini-game hint shown at the top while playing Sock Tug. Short.",
    "Watch which cushion": "Mini-game hint shown at the top while playing Cushion Hunt. Short.",
    "Watch, then copy the moves": "Mini-game hint shown at the top while playing Copycat Dance. Short.",
    "Wakes in": "Nap Live Activity: followed by a countdown timer ('Wakes in 12:34'). Short.",
    "Time": "Settings: label of the reminder time picker. Short.",
    "Show": "Points screen: label of the History / Rules switch (mostly hidden). Short.",
    "Video": "Badge on the share card preview: the card is a video. Very short.",
    "No. %@": "Mugshot card: case number ('No. 12345').",
    "Sound": "Settings toggle: sound effects on/off. Short.",
    "Haptics": "Settings toggle: vibration feedback on/off. Short.",
    "Reminders": "Settings toggle: daily reminder notifications on/off. Short.",
    "%@ ×%lld": "Points history row: reason × how many times ('Fed ×3').",
    "Level %lld": "Level number (game progress). Short.",
}


def app_context(r, src, pos, text, ours):
    if text in MANUAL:
        return MANUAL[text]
    before = ctx_before(src, pos)
    where = r.split("/")[-1].replace(".swift", "")
    notes = []
    if r.startswith("Widgets/") or where in ("WidgetViews", "NapActivityViews"):
        notes.append("widget / Live Activity. short")
    if re.search(r"accessibility\w*\(\s*$|accessibility\w*\(.*\?\s*(?:L\()?\s*$|accessibilityAction", before) \
            or "Announcer." in before or "spoken" in before:
        notes.append("VoiceOver only (spoken, not shown)")
    elif re.search(r"Button\(\s*$|Label\(\s*$", before):
        notes.append("button label. short")
    elif re.search(r"navigationTitle\(\s*$", before):
        notes.append("screen title. short")
    elif re.search(r"Section\(\s*$", before):
        notes.append("section heading. short")
    elif re.search(r"\.alert\(|confirmationDialog\(", before):
        notes.append("alert title")
    elif re.search(r"LocalizedStringResource|shortTitle:", before):
        notes.append("Siri / Shortcuts action title. short")
    elif re.search(r"IntentDescription\(", before):
        notes.append("Shortcuts app: description of the action")
    elif re.search(r"\.description\(|configurationDisplayName\(", before):
        notes.append("widget gallery text")
    screen = {
        "HomeView": "Home screen", "DiaryView": "Diary sheet / rap sheet card", "SettingsView": "Settings",
        "WardrobeView": "Wardrobe (outfits) sheet", "StampCardView": "Stamp card sheet (weekly stamps, challenge, "
        "discoveries)", "PointsView": "Points screen", "CollectionView": "Midnight Snack collection screen",
        "ShareCardSheet": "Share card", "HowToPlay": "First-run guide", "RoundResult": "Result screen after a "
        "mini-game", "CushionHuntView": "Cushion Hunt game", "CopycatView": "Copycat Dance game",
        "SnackTossView": "Snack Toss game", "SockTugView": "Sock Tug game", "ActivityContainer": "Mini-game screen", "GameModel": "Game feedback", "OffscreenCare": "Siri / widget status",
        "PurchaseManager": "Store error", "MoodViews": "Temper gauge", "Props": "Need ring buttons",
        "IdleActs": "Gremlin speech bubble (something it does on its own)", "SpecialReactions": "Midnight Snack "
        "performance", "WidgetGallery": "Widget preview gallery", "PointsBadge": "Score on the home screen",
        "MischiefSheet": "Mischief card", "LittleMenaceWidgets": "Widget", "NapActivityViews": "Nap Live Activity",
        "WidgetViews": "Widget",
    }.get(where, where)
    notes.insert(0, screen)
    return ". ".join(n[0].upper() + n[1:] if i == 0 else n for i, n in enumerate(notes)) + "."


def call_args(src, end):
    """The argument expressions after a format key literal ending at `end`: `LF("…", a, b)` gives ["a", "b"]."""
    args, depth, cur, j = [], 0, "", end
    while j < len(src):
        c = src[j]
        if c == '"':
            k, _ = scan_string(src, j)
            cur += src[j:k]
            j = k
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                break
            depth -= 1
        if c == "," and depth == 0:
            if cur.strip():
                args.append(cur.strip())
            cur = ""
        else:
            cur += c
        j += 1
    if cur.strip():
        args.append(cur.strip())
    return args


ARG_MEANING = [
    (r"titleName|displayName|attributes\.name|^name$", "the gremlin's name (or 'Your gremlin')"),
    (r"item\.name|names\.joined|parts", "wardrobe item name(s)"),
    (r"special\.name", "a Midnight Snack performance name"),
    (r"collection\?\.name|l\.name", "the collection or look name"),
    (r"price|\$0", "the price, already formatted by the App Store (e.g. $3.99)"),
    (r"reason\.label", "why the points changed (a Points history label)"),
    (r"kind\.spoken|c\.spoken", "the daily challenge"),
    (r"d\.spoken", "the discovery name"),
    (r"d\.teaser", "the discovery's cryptic nudge"),
    (r"d\.hint", "how to earn the discovery"),
    (r"e\.line", "a mischief line"),
    (r"^line$", "a gremlin speech line"),
    (r"feeling", "how it feels (e.g. 'hungry and bored')"),
    (r"spots", "a cushion position (left / middle / right)"),
    (r"mood\.label", "the mood (Annoyed / Angry / Furious)"),
    (r"i\.title|target\.title", "a title"),
    (r"i\.text|target\.body", "its explanation"),
    (r"^outcome$", "'Won' or 'Lost'"),
    (r"^detail$", "the round result (e.g. '6 of 8 caught')"),
    (r"^note$", "why it is locked"),
    (r"^label$", "the item description so far"),
    (r"^careCap$", "'up to 20 a day from care'"),
    (r"String\(format", "a 5-digit case number"),
    (r"formatted\(\)", "the score (a formatted number)"),
    (r"^joined$|^capitalized$|^bit$", "part of the day's list of what happened"),
    (r"nudges\[", "the gremlin's name (or 'Your gremlin')"),
]


def describe_args(text, args):
    """'%@ = the gremlin's name; %lld = a number' for a format key, from the argument expressions."""
    specs = re.findall(r"%(?:\d+\$)?(?:@|lld|ld|d|lf|f)", text)
    if not specs:
        return ""
    parts = []
    for i, spec in enumerate(specs):
        if spec.endswith("@"):
            arg = args[i] if i < len(args) else ""
            meaning = next((m for pat, m in ARG_MEANING if re.search(pat, arg)), "text filled in by the app")
        else:
            meaning = "a number"
        label = "%" + str(i + 1) + "$" + spec[1:] if len(specs) > 1 else spec
        parts.append(f"{label} = {meaning}")
    note = "Placeholders: " + "; ".join(parts) + ". Keep them all; reorder with the numbered form (%1$@, %2$lld) if needed."
    if "%%" in text:
        note += " '%%' is a literal percent sign."
    return note


def placeholder_note(text):
    specs = re.findall(r"%(?:\d+\$)?(?:@|lld|ld|d|lf|f)", text)
    if not specs:
        return "'%%' is a literal percent sign"
    parts = []
    if any(s.endswith("@") for s in specs):
        parts.append("%@ = text (usually the gremlin's name or an item name)")
    if any(s.endswith(("lld", "ld", "d")) for s in specs):
        parts.append("%lld = a number")
    return "; ".join(parts) + "; keep every placeholder, reorder as %1$@, %2$lld if needed"


# ---------------------------------------------------------------- output

def context_for(key, e):
    notes = [c for c in e["context"] if c]
    text = " / ".join(dict.fromkeys(notes)) or "UI text."
    if key in MANUAL and MANUAL[key] not in text:
        text = MANUAL[key] + " " + text
    if e["bubble"]:
        n = len(unicodedata.normalize("NFC", key))
        text += f" bubble ≤{BUBBLE_MAX}" if n <= BUBBLE_MAX else f" bubble: keep as short as the English ({n})"
    if e.get("args"):
        text += " " + e["args"]
    elif "%%" in key:
        text += " '%%' is a literal percent sign."
    return text.strip()


def load(path, default):
    if path.exists():
        return json.loads(path.read_text(), object_pairs_hook=OrderedDict)
    return default


def dump(path, data):
    text = json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n"
    old = path.read_text() if path.exists() else None
    if old != text:
        path.write_text(text)
        return True
    return False


def build_catalog(keys, prune):
    cat = load(CATALOG, OrderedDict(sourceLanguage="en", strings=OrderedDict(), version="1.0"))
    strings = cat["strings"]
    out = OrderedDict()
    for key in sorted(set(strings) | set(keys.items), key=lambda k: (k.lower(), k)):
        entry = OrderedDict(strings.get(key, {}))
        if key in keys.items:
            # Keys Xcode finds itself (SwiftUI literals) are "extracted"; keys only reached through L / LF / Loc are
            # "manual", so an Xcode build never marks them stale.
            if keys.items[key]["swiftui"]:
                entry.pop("extractionState", None)
            else:
                entry["extractionState"] = "manual"
            entry["comment"] = context_for(key, keys.items[key])
        else:
            if prune:
                continue
            entry["extractionState"] = "stale"
        if not entry.get("localizations"):
            entry.pop("localizations", None)  # Xcode leaves it out until there is a translation
        out[key] = OrderedDict(sorted(entry.items()))  # Xcode's own order: comment, extractionState, localizations
    cat["strings"] = out
    return cat


def build_infoplist():
    cat = load(INFOPLIST_CATALOG, OrderedDict(sourceLanguage="en", strings=OrderedDict(), version="1.0"))
    for plist_key, (english, note) in INFOPLIST.items():
        e = cat["strings"].setdefault(plist_key, OrderedDict())
        e["comment"] = note
        e["extractionState"] = "extracted_with_value"
        locs = e.setdefault("localizations", OrderedDict())
        locs["en"] = {"stringUnit": {"state": "new", "value": english}}
        cat["strings"][plist_key] = OrderedDict(sorted(e.items()))
    return cat


def build_shortcuts():
    src = (ROOT / "App" / "AppShortcuts.swift").read_text()
    cat = load(SHORTCUTS_CATALOG, OrderedDict(sourceLanguage="en", strings=OrderedDict(), version="1.0"))
    phrases = []
    for m in re.finditer(r"phrases:\s*\[(.*?)\]", src, re.S):
        for p in SHORTCUT_PHRASE.finditer(m.group(1)):
            phrases.append(p.group(1).replace("\\(.applicationName)", "${applicationName}"))
    for ph in phrases:
        e = cat["strings"].setdefault(ph, OrderedDict())
        e["comment"] = "Siri / Shortcuts phrase. Keep ${applicationName} (the app name) in every phrase."
        e["extractionState"] = "manual"
        if not e.get("localizations"):
            e.pop("localizations", None)
        cat["strings"][ph] = OrderedDict(sorted(e.items()))
    for k in list(cat["strings"]):
        if k not in phrases:
            del cat["strings"][k]
    return cat, phrases


def main():
    check = "--check" in sys.argv
    prune = "--prune" in sys.argv
    keys = Keys()
    collect_core(keys)
    collect_app(keys)

    cat = build_catalog(keys, prune)
    info = build_infoplist()
    shortcuts, phrases = build_shortcuts()
    source = [{"key": k, "context": context_for(k, e)} for k, e in sorted(keys.items.items(), key=lambda kv: kv[0].lower())]
    for plist_key, (english, note) in INFOPLIST.items():
        source.append({"key": english, "context": f"{note} (InfoPlist {plist_key})"})
    for ph in phrases:
        source.append({"key": ph, "context": "Siri / Shortcuts phrase. Keep ${applicationName} exactly as is."})

    core = sum(1 for e in keys.items.values() if e["origin"] == "core")
    stale = [k for k, e in cat["strings"].items() if e.get("extractionState") == "stale"]
    print(f"{len(keys.items)} keys ({core} core, {len(keys.items) - core} app), "
          f"{len(INFOPLIST)} Info.plist, {len(phrases)} Siri phrases; {len(stale)} stale")
    for u in keys.unrouted:
        print("unrouted:", u)

    if check:
        changed = []
        for path, data in ((CATALOG, cat), (INFOPLIST_CATALOG, info), (SHORTCUTS_CATALOG, shortcuts),
                           (SOURCE_JSON, source)):
            text = json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n"
            if not path.exists() or path.read_text() != text:
                changed.append(rel(path))
        if changed:
            print("out of date:", ", ".join(changed))
        sys.exit(1 if changed or keys.unrouted else 0)

    for path, data in ((CATALOG, cat), (INFOPLIST_CATALOG, info), (SHORTCUTS_CATALOG, shortcuts), (SOURCE_JSON, source)):
        if dump(path, data):
            print("wrote", rel(path))
    sys.exit(1 if keys.unrouted else 0)


if __name__ == "__main__":
    main()
