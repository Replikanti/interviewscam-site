#!/usr/bin/env python3
"""Split docs/SPEC.md and ADR-0002 to ADR-0009 (Replikanti/interviewscam#100).

split  ROOT REF DATE  write ROOT/docs from the documents of git revision REF
verify ROOT REF       prove that nothing was lost; print every added, broken and changed line
links  ROOT           relative links of AGENTS.md, README.md and docs/ that point nowhere
cites  ROOT           every cited part, section and Numbers title is named in its entry
Standard library only; run with python3 -I -B. cuts.tsv and edits.json lie next to this file.
"""
import difflib
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
LIMIT, OPEN, CLOSED = 32768, 21504, 30720
TABLE = re.compile(r"^\|")
HEAD = re.compile(r"^#{2,4} ")
AMEND = re.compile(r"^\s*(?:- )?\*(?:Amend|Added|Corrected|Fix round|What the closed world leaves|T1 and T2)"
                   r"|^\*\*Amendment ")

AMENDED = ("\n*Amended DATE (Replikanti/interviewscam#100, decided by the planner under the operator's standing "
           "rule for this project):* split into files of at most 32,768 bytes "
           "([ADR-0012](0012-document-files.md)). No decision and no number changes.\n")


def git_show(root, ref, path):
    return subprocess.run(["git", "-C", str(root), "show", f"{ref}:{path}"], check=True,
                          stdout=subprocess.PIPE).stdout.decode("utf-8")


def cuts():
    out = {}
    for line in (HERE / "cuts.tsv").read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            path, key, label, anchor = line.split("\t")
            out.setdefault(path, []).append((key, label, anchor))
    return out


def once(lines, anchor, path):
    hits = [i for i, line in enumerate(lines) if line.startswith(anchor)]
    if len(hits) != 1:
        sys.exit(f"{path}: {len(hits)} lines start with {anchor!r}, want 1")
    return hits[0]


def edit(text, path, date):
    edits = json.loads((HERE / "edits.json").read_text(encoding="utf-8"))
    if path.startswith("docs/adr/"):
        edits.append({"file": path, "find": "\n## Context\n", "replace": AMENDED + "\n## Context\n"})
    for e in edits:
        if e["file"] == path:
            if text.count(e["find"]) != 1:
                sys.exit(f"{path}: {text.count(e['find'])} matches of {e['find'][:60]!r}, want 1")
            text = text.replace(e["find"], e["replace"].replace("DATE", date))
    return text


def break_row(line):
    """The one table row that is longer than a file: its cells as paragraphs under a heading."""
    title, body, breaks = [c.strip() for c in line.strip().strip("|").split("|")]
    body = re.sub(r" (?=\*\*(?:Measured in PR 4|Re-checked in|Re-derived in|Sample of|Where the rule"
                  r"|The 10297 s job))", "\n\n", body)
    return ["### `check.sh` workflow timeouts", "", title, "", *body.split("\n"), "",
            "#### What breaks at another value", "", breaks]


def plain(text):
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text).replace("`", "").replace("**", "")
    return re.sub(r"\s+", " ", text).strip()


def row_title(line):
    """The opening words of a row without its value, then its constants, so a re-derived number
    changes no list."""
    full = plain(line.split("|")[1])
    cell = re.sub(r"^\d+ ", "", full)
    for m in re.finditer(r"(?<![\w.#/+-])(?<!rule )(?<!rules )(?<!round )(?<!case )(?<!PR )(?<!and )"
                         r"(?<!case \()(?<!part )-?\d", cell):
        if m.start() >= 10:
            cell = cell[:m.start()]
            break
    cell = cell if len(cell) <= 90 else cell[:90].rsplit(" ", 1)[0]
    while cell.count("(") > cell.count(")"):  # cut in a parenthesis: it goes, and a word it stood on
        cell = re.sub(r"\S*$", "", cell[:cell.rindex("(")])
    cell = re.sub(r"(?: (?:as|at least|starts at|has|of|to|at|by|about|from|in|in the|the|every|and the))+$",
                  "", cell.strip(" ,;:=(")).strip(" ,;:=(")
    more = [c for c in re.findall(r"\b[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+\b", full) if c not in cell]
    return cell + (f" ({', '.join(more)})" if more else "")


def opener(line):
    line = re.sub(r"^\*\*(Amendment .*?)\*\*.*", r"\1", line)  # a bold lead is the title
    text = plain(re.sub(r"^\s*(?:- )?", "", line))
    text = re.sub(r"[,;]? ?(?:plan )?(?:decisions? [^;:)]*?taken|decisions? taken|decided) by the planner "
                  r"under the operator's (?:standing rule|rule of 2026-11-20) for this project", "", text)
    m = re.match(r"\*(.*?)\*(?=\s|$)", text)
    text = m.group(1) if m else text
    return (text if len(text) <= 110 else text[:110].rsplit(" ", 1)[0]).strip(" ,;:.*(")


def contents(key, body):
    """What a citation names in this file: headings, amendments, the rows of the Numbers table."""
    out, numbers = [], key.startswith(("numbers", "timeouts"))
    for line in body:
        if HEAD.match(line):
            out.append(plain(line.lstrip("# ")))
            numbers = numbers and out[-1] == "Numbers"
        elif AMEND.match(line) and key != "status":
            out.append(opener(line))
        elif line.startswith("| ") and not line.startswith("| Number |") and numbers:
            out.append("row: " + row_title(line))
        elif line.startswith("- **") and numbers:
            out.append("row: " + row_title("| " + line[4:].split("**")[0] + " |"))
    return out


def split_one(root, ref, path, table, date):
    text = edit(git_show(root, ref, path), path, date)
    lines = text.rstrip("\n").split("\n")
    long_rows = [i for i, x in enumerate(lines) if len(x.encode()) > LIMIT]
    for i in reversed(long_rows):
        lines[i:i + 1] = break_row(lines[i])
    at = [once(lines, anchor.replace("DATE", date), path) for _, _, anchor in table]
    if at != sorted(at):
        sys.exit(f"{path}: the anchors are out of order")
    folder, name = path.rsplit("/", 1)
    stem = name.removesuffix(".md")
    title = lines[0].removeprefix("# ")
    short = title.split(":")[0] if title.startswith("ADR") else "the SPEC"
    files, listing = {}, []
    for (key, label, _), lo, hi in zip(table, at, at[1:] + [len(lines)]):
        body = lines[lo:hi]
        while body and not body[-1]:
            body.pop()
        new = f"{stem}.{key}.md"
        head = [f"# {title}: {label}", "", f"A file of [{short}]({name}), which lists all of them.", ""]
        if TABLE.match(body[0]) and not body[0].startswith("| Number |"):
            top = max(i for i in range(lo) if lines[i].startswith("| Number |"))
            head += lines[top:top + 2]
        files[f"{folder}/{new}"] = "\n".join(head + body) + "\n"
        listing.append(f"- [{label}]({new})")
        listing += [f"  - {c}" for c in contents(key, body) if c.lower() != label.lower()]
    adr = "0012-document-files.md" if folder.endswith("adr") else "adr/0012-document-files.md"
    entry = lines[:at[0]]
    while not entry[-1]:
        entry.pop()
    first = next(i for i, x in enumerate(entry) if x.startswith("## "))
    note = [f"This document is split into files that an agent loads whole ([ADR-0012]({adr})). In the order "
            "of this list they read as one document, and all of them together are "
            f"{short}. A citation names a part, a section or a row, never a file: find it here.",
            "", *listing, ""]
    entry[first:first] = note
    files[path] = "\n".join(entry) + "\n"
    return files


def split(root, ref, date):
    bad = 0
    for path, table in cuts().items():
        files = split_one(root, ref, path, table, date)
        for old in (root / path).parent.glob(Path(path).stem + ".*.md"):
            old.unlink()
        names = list(files)
        for i, new in enumerate(names):
            (root / new).write_text(files[new], encoding="utf-8")
            size = len(files[new].encode())
            block = re.sub(r"[a-z]?\.md$", "", new)
            last = not any(re.sub(r"[a-z]?\.md$", "", n) == block for n in names[i + 1:])
            note = "OVER" if size > LIMIT else "MOVE THE CUT" if size > (OPEN if last else CLOSED) else ""
            bad += bool(note)
            print(f"{size:6d} {new} {note}".rstrip())
    return 1 if bad else 0


def listed(root, path):
    """The entry and its parts, in the order of the entry's list."""
    text = (root / path).read_text(encoding="utf-8")
    stem = Path(path).name.removesuffix(".md")
    parts = re.findall(r"^- \[[^\]]*\]\((" + re.escape(stem) + r"\.[^)]+)\)$", text, re.M)
    return [path] + [f"{path.rsplit('/', 1)[0]}/{p}" for p in parts]


def words_gone(old, new, report=None):
    """The words of the lines OLD that the lines NEW, pairs of file and line, do not have in their
    place. REPORT gets a line for each added line, changed text and broken row."""
    gone, say = [], report or (lambda line: None)
    for op, a, b, c, d in difflib.SequenceMatcher(None, old, [x for _, x in new], False).get_opcodes():
        if op == "equal":
            continue
        was, now, where = " ".join(old[a:b]).split(), [], None
        for f, x in new[c:d]:
            # A line that shares few words with the old text next to it is a line of its own.
            if sum(w in was for w in x.split()) < 0.8 * len(x.split()):
                say(f"ADDED {f}: {x}")
            else:
                now, where = now + x.split(), where or f
        for op2, e, f2, g, h in difflib.SequenceMatcher(None, was, now, False).get_opcodes():
            if op2 != "equal":
                lost = [w for w in was[e:f2] if w != "|"]
                gone += lost
                say(f"{'CHANGED' if lost else 'BROKEN'} {where or new[min(c, len(new) - 1)][0]}: "
                    f"-{' '.join(was[e:f2])!r} +{' '.join(now[g:h])!r}")
    return gone


def text_lines(text):
    return [x.strip() for x in text.split("\n") if x.strip()]


def verify(root, ref):
    """Independent of cuts.tsv: compare the words of REF's file with those of the entry and parts.
    Fails when other words are gone than those the edits of edits.json take out."""
    total, bad = 0, 0
    for path in cuts():
        text = git_show(root, ref, path)
        old, files = text_lines(text), listed(root, path)
        new = [(f, x) for f in files for x in text_lines((root / f).read_text(encoding="utf-8"))]
        gone = words_gone(old, new, print)
        want = words_gone(old, [(path, x) for x in text_lines(edit(text, path, "DATE"))])
        total += len(gone)
        print(f"{path}: {sum(len(x.split()) for x in old)} words of {ref} in {len(files)} files")
        if sorted(gone) != sorted(want):
            bad += 1
            print(f"LOST {path}: {len(gone)} words are gone or changed, the edits explain {len(want)}")
    print(f"words of {ref} that are gone or changed: {total}, {'all' if not bad else 'NOT all'} of them "
          "by an edit of edits.json")
    return 1 if bad else 0


def no_code(text):
    text = re.sub(r"^(```|~~~).*?^\1", "", text, flags=re.M | re.S)
    return re.sub(r"(`+)(?!`).*?(?<!`)\1(?!`)", " ", text, flags=re.S)


def links(root):
    bad = n = 0
    for f in [root / "AGENTS.md", root / "README.md", *sorted((root / "docs").rglob("*.md"))]:
        for target in re.findall(r"\]\(([^()\s]+)\)", no_code(f.read_text(encoding="utf-8"))):
            if re.match(r"[a-z]+:|#", target):
                continue
            n += 1
            if not (f.parent / target.split("#")[0]).exists():
                bad += 1
                print(f"NOWHERE {f.relative_to(root)}: {target}")
    print(f"{n} relative links, {bad} point nowhere")
    return 1 if bad else 0


def cites(root):
    entries = {}
    for path in cuts():
        key = "SPEC" if "SPEC" in path else path.split("/")[-1][:4]
        entries[key] = [plain(re.sub(r"^(?:#+ | *- (?:row: )?)", "", x))
                        for x in (root / path).read_text(encoding="utf-8").split("\n")]
    files = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], check=True,
                           stdout=subprocess.PIPE).stdout.decode().split("\0")
    n, bad = 0, set()
    for name in filter(None, files):
        try:
            text = (root / name).read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        text = re.sub(r"\s*\n\s*(?:#|//|\*|<!--)?\s*", " ", text)
        for m in re.finditer(r"ADR-(\d{4})(?:\]\([^)]*\))?,? parts? (\d+)((?:(?:, | and | to )\d+(?![\w.%]))*)", text):
            if m.group(1) in entries:
                for part in [m.group(2), *re.findall(r"\d+", m.group(3))]:
                    n += 1
                    if not any(x.startswith(f"{part}. ") for x in entries[m.group(1)]):
                        bad.add(f"{name}: {m.group(0)}")
        for m in re.finditer(r"SPEC(?:\.md)? (?:§|sections? )(\d+)", text):
            n += 1
            if not any(x.startswith(f"{m.group(1)}. ") for x in entries["SPEC"]):
                bad.add(f"{name}: {m.group(0)}")
        for m in re.finditer(r"ADR-(\d{4})(?:\]\([^)]*\))?,? Numbers,? (?:row )?[\"(]+([^\")]{4,80})\"", text):
            if m.group(1) in entries:
                n += 1
                want = plain(m.group(2)).lower()
                rows = [re.sub(r" \([A-Z0-9_, ]+\)$", "", x).lower() for x in entries[m.group(1)]]
                if not any(r and (want.startswith(r) or r.startswith(want)) for r in rows):
                    bad.add(f"{name}: {m.group(0)}")
    for b in sorted(bad):
        print(f"NOT IN THE ENTRY {b}")
    print(f"{n} citations, {len(bad)} not named in the entry")
    return 1 if bad else 0


if __name__ == "__main__":
    command, base = sys.argv[1], Path(sys.argv[2]).resolve()
    sys.exit({"split": split, "verify": verify, "links": links, "cites": cites}[command](base, *sys.argv[3:]))
