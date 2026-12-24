"""Offline sanity checks for AdvancedTrader and LibHistoireStub/ (adapted from WritCrafter's).

Not a full parser. It catches the mistakes that most often stop an ESO addon from loading:
  - unbalanced function/if/for/while/do/repeat blocks and brackets
  - strings left open at the end of a line
  - C-style operators (!=, &&, ||) that Lua doesn't have
  - accidental globals (top-level assignments without `local`)
  - manifest entries that don't exist, and .lua or .xml files the manifest forgot
  - .xml files that can't be read
  - SecurePostHook on a control (it only accepts tables)
  - tonumber() wrapped directly around a call, which throws when the call returns nothing
  - `local a, b = x and f()`: and/or keep only a call's first value, so b is always nil

Usage: python -I scripts/check_lua.py
"""
import pathlib
import re
import sys
import xml.etree.ElementTree

REPO = pathlib.Path(__file__).resolve().parent.parent

# (folder, manifest, allowed globals, skipped top-level folders)
ADDONS = [
    (REPO, "AdvancedTrader.addon", {"AdvancedTrader", "AdvancedTraderSearchesVars"},
     {".git", "docs", "scripts", "tests", ".claude", "LibHistoireStub", "AdvancedTraderSearches"}),
    (REPO / "AdvancedTraderSearches", "AdvancedTraderSearches.addon", {"AdvancedTraderSearches"}, set()),
    (REPO / "LibHistoireStub", "LibHistoire.addon", {"LibHistoire"}, set()),
]

# Set per addon by main() before its files are checked.
ALLOWED_GLOBALS = set()

TOKEN = re.compile(
    r"""
    (?P<longcomment>--\[(?P<lceq>=*)\[.*?\](?P=lceq)\])
  | (?P<comment>--[^\n]*)
  | (?P<longstring>\[(?P<lseq>=*)\[.*?\](?P=lseq)\])
  | (?P<string>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')
  | (?P<badstring>["'])
  | (?P<badop>!=|&&|\|\|)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<bracket>[(){}\[\]])
  | (?P<newline>\n)
  | (?P<other>.)
    """,
    re.VERBOSE | re.DOTALL,
)

OPENERS = {"function", "if", "for", "while", "do", "repeat"}
PAIRS = {")": "(", "}": "{", "]": "["}


def check_file(path):
    errors = []
    text = path.read_text(encoding="utf-8")
    line = 1
    blocks = []      # (keyword, line)
    brackets = []    # (char, line)
    pending_do = 0   # `for`/`while` own the next `do`
    for m in TOKEN.finditer(text):
        kind = m.lastgroup
        value = m.group(kind)
        if kind in ("longcomment", "longstring"):
            line += value.count("\n")
            continue
        if kind == "newline":
            line += 1
            continue
        if kind == "badstring":
            errors.append(f"{path.name}:{line}: string never closed on this line (write line breaks as \\n)")
        elif kind == "badop":
            errors.append(f"{path.name}:{line}: '{value}' is not a Lua operator")
        elif kind == "bracket":
            if value in "({[":
                brackets.append((value, line))
            elif not brackets or brackets[-1][0] != PAIRS[value]:
                errors.append(f"{path.name}:{line}: unmatched '{value}'")
            else:
                brackets.pop()
        elif kind == "name":
            if value in ("for", "while"):
                blocks.append((value, line))
                pending_do += 1
            elif value == "do":
                if pending_do:
                    pending_do -= 1
                else:
                    blocks.append(("do", line))
            elif value in OPENERS:
                blocks.append((value, line))
            elif value == "end":
                if not blocks or blocks[-1][0] == "repeat":
                    errors.append(f"{path.name}:{line}: 'end' without an open block")
                else:
                    blocks.pop()
            elif value == "until":
                if not blocks or blocks[-1][0] != "repeat":
                    errors.append(f"{path.name}:{line}: 'until' without 'repeat'")
                else:
                    blocks.pop()
    for keyword, opened in blocks:
        errors.append(f"{path.name}:{opened}: '{keyword}' is never closed")
    for char, opened in brackets:
        errors.append(f"{path.name}:{opened}: '{char}' is never closed")

    # A local function called on a line above its definition, with no forward declaration
    # ("local Name" on its own) above the call: Lua resolves that call to a missing global.
    lines = text.splitlines()
    for number, raw in enumerate(lines, 1):
        d = re.match(r"^\s*local\s+function\s+([A-Za-z_]\w*)\s*\(", raw)
        if not d:
            continue
        name = d.group(1)
        call = re.compile(r"(?<![\w.:])" + re.escape(name) + r"\s*\(")
        declared = re.compile(r"^\s*local\s+" + re.escape(name) + r"\s*$")
        # An earlier definition of the same name (another function's own local helper, say):
        # calls above it are that definition's business, checked on its own pass.
        defined = re.compile(r"^\s*local\s+function\s+" + re.escape(name) + r"\s*\(")
        for earlier, line_text in enumerate(lines[:number - 1], 1):
            if declared.match(line_text) or defined.match(line_text):
                break
            code = line_text.split("--", 1)[0]
            if call.search(code):
                errors.append(f"{path.name}:{earlier}: calls local function '{name}' before it's defined (line {number})")
                break

    for number, raw in enumerate(text.splitlines(), 1):
        # Top-level assignment to a bare name = a global.
        g = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=[^=]", raw)
        if g and g.group(1) not in ALLOWED_GLOBALS:
            errors.append(f"{path.name}:{number}: global assignment to '{g.group(1)}'")
        code = raw.split("--", 1)[0]
        # SecurePostHook only takes tables; tooltips and other controls are userdata.
        h = re.search(r"SecurePostHook\(\s*([A-Za-z_]\w*(?:Tooltip|Control|Window)\b)", code)
        if h:
            errors.append(f"{path.name}:{number}: SecurePostHook on control '{h.group(1)}'; use ZO_PostHook")
        # A call that returns nothing (bare `return`, select() past the end) makes tonumber throw.
        if re.search(r"\btonumber\(\s*[A-Za-z_][\w.:]*\(", code):
            errors.append(f"{path.name}:{number}: tonumber() of a call result; capture it in a local first")
        # `a, b = x and f()`: and/or truncate the call to one value, so b is always nil.
        m = re.match(r"^\s*(?:local\s+)?[A-Za-z_][\w.]*\s*,\s*[A-Za-z_][\w.,\s]*=\s*(.*)$", code)
        if m and re.search(r"\b(?:and|or)\s+[A-Za-z_][\w.:]*\(", m.group(1)) and "{" not in m.group(1):
            errors.append(f"{path.name}:{number}: several values from 'x and f()'; and/or keep only the first, use an if")
    return errors


def manifest_files(manifest):
    files = []
    for raw in manifest.read_text(encoding="utf-8").splitlines():
        entry = raw.strip()
        if entry and not entry.startswith((";", "#")):
            files.append(entry.replace("\\", "/"))
    return files


def check_addon(root, manifest_name, skip_dirs):
    errors = []
    listed = manifest_files(root / manifest_name)
    for entry in listed:
        if "$(" in entry:
            continue
        if not (root / entry).is_file():
            errors.append(f"{manifest_name}: '{entry}' does not exist")
    on_disk = sorted(
        p.relative_to(root).as_posix()
        for p in root.rglob("*.lua")
        if not skip_dirs.intersection(p.relative_to(root).parts)
    )
    for rel in on_disk:
        if rel not in listed:
            errors.append(f"{manifest_name}: '{rel}' is not listed")
        errors.extend(check_file(root / rel))
    for path in sorted(root.rglob("*.xml")):
        rel = path.relative_to(root)
        if skip_dirs.intersection(rel.parts):
            continue
        if rel.as_posix() not in listed:
            errors.append(f"{manifest_name}: '{rel.as_posix()}' is not listed")
        try:
            xml.etree.ElementTree.parse(path)
        except xml.etree.ElementTree.ParseError as error:
            errors.append(f"{rel.as_posix()}: {error}")
    return errors, len(on_disk)


def main():
    global ALLOWED_GLOBALS
    errors, count = [], 0
    for root, manifest_name, allowed, skip_dirs in ADDONS:
        ALLOWED_GLOBALS = allowed
        addon_errors, addon_count = check_addon(root, manifest_name, skip_dirs)
        errors.extend(addon_errors)
        count += addon_count
    for e in errors:
        print(e)
    print(f"{count} Lua files checked, {len(errors)} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
