#!/usr/bin/env python3
# Offline check of the eval cases' file graders (no model calls). For each tests/graders/<plugin>/<case>/, the
# case's scaffold runs in a temp dir and good/ is laid over it: every regex-on-file and file_exists grader of
# tests/evals/<plugin>/<case>/case.yaml must pass there and fail on at least one decoy tree (the untouched
# scaffold, and each decoy-*/ laid over it), so a grader that passes everything or nothing is caught.
# Semantics follow claude plugin eval: regex is a JavaScript RegExp search (run in node); file_exists sees only
# files the run created, never the scaffold's. Also rejects Python-only regex syntax in every case's patterns.
import fnmatch
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

import yaml

KIT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
SUITES = os.path.join(KIT, "tests", "evals")
FIXTURES = os.path.join(KIT, "tests", "graders")
# JavaScript reads \A, \Z and \z as plain letters and has no (?P<..>) or inline flags.
PY_ONLY = re.compile(r"\\[AZz]|\(\?P|\(\?[aiLmsux]+[):]")


def js_test(items):
    """[(pattern, flags, text)] -> [bool]: new RegExp(pattern, flags).test(text), in node."""
    code = (
        "const a=JSON.parse(require('fs').readFileSync(0,'utf8'));"
        "console.log(JSON.stringify(a.map(([p,f,t])=>new RegExp(p,f).test(t))))"
    )
    out = subprocess.run(["node", "-e", code], input=json.dumps(items), capture_output=True, text=True, check=True)
    return json.loads(out.stdout)


def files_under(root):
    return {
        os.path.relpath(os.path.join(d, f), root).replace(os.sep, "/")
        for d, _, fs in os.walk(root)
        for f in fs
    }


def build(scaffold, overlay, into):
    """Scaffold into `into`, lay `overlay` over it; return the files the overlay created."""
    os.makedirs(into)
    if scaffold:
        subprocess.run(["bash", scaffold], cwd=into, check=True, capture_output=True)
    before = files_under(into)
    if overlay:
        shutil.copytree(overlay, into, dirs_exist_ok=True)
    return files_under(into) - before


def offline_graders(case):
    return [
        g for g in case.get("graders", [])
        if g["type"] == "file_exists" or (g["type"] == "regex" and isinstance(g.get("target"), dict))
    ]


def grade(graders, tree, created):
    """One bool per grader: does it pass on this tree?"""
    out, regex = [], []
    for g in graders:
        if g["type"] == "file_exists":
            # shortcut: fnmatch's * also crosses "/", broader than the eval's glob; upgrade if a case needs the difference
            hit = any(fnmatch.fnmatchcase(f, g["path"]) for f in created)
            out.append(hit == g.get("exists", True))
            continue
        if g.get("match", "contains") not in ("contains", "not_contains"):
            raise ValueError(f"{g['name']}: match {g['match']!r} is not supported here")
        path = os.path.join(tree, g["target"]["path"])
        # a missing target file never contains the pattern (the eval docs leave this case open)
        text = open(path, encoding="utf-8").read() if os.path.isfile(path) else None
        regex.append((len(out), g, text))
        out.append(None)
    found = js_test([(g["pattern"], g.get("flags", ""), t) for _, g, t in regex if t is not None])
    for i, g, t in regex:
        hit = found.pop(0) if t is not None else False
        out[i] = hit if g.get("match", "contains") == "contains" else not hit
    return out


def check_case(graders, scaffold, fixture):
    """Problems (strings) for one case: good/ must pass every grader, some decoy tree must fail each."""
    good = os.path.join(fixture, "good")
    decoys = [None] + sorted(glob.glob(os.path.join(fixture, "decoy-*")))
    with tempfile.TemporaryDirectory(prefix="ak-graders.") as tmp:
        trees = {}
        for name, overlay in [("good", good if os.path.isdir(good) else None)] + [
            (os.path.basename(d) if d else "scaffold", d) for d in decoys
        ]:
            tree = os.path.join(tmp, name)
            trees[name] = grade(graders, tree, build(scaffold, overlay, tree))
    problems = []
    for i, g in enumerate(graders):
        if not trees["good"][i]:
            problems.append(f"{g['name']}: fails on good/ (passes nothing?)")
        if all(trees[n][i] for n in trees if n != "good"):
            problems.append(f"{g['name']}: passes on every decoy ({', '.join(n for n in trees if n != 'good')})")
    return problems


def self_test():
    """The checker itself must flag a grader that passes everything and one that passes nothing."""
    with tempfile.TemporaryDirectory(prefix="ak-graders-self.") as tmp:
        os.makedirs(os.path.join(tmp, "good"))
        with open(os.path.join(tmp, "good", "a.md"), "w", encoding="utf-8") as f:
            f.write("Review on: 2026-12-01 · open\n")
        target = {"source": "file", "path": "a.md"}
        graders = [
            {"name": "sound", "type": "regex", "target": target, "pattern": r"(^|\n)Review on: \d{4}"},
            {"name": "everything", "type": "regex", "target": target, "pattern": "x", "match": "not_contains"},
            {"name": "nothing", "type": "regex", "target": target, "pattern": "(?!)"},
            {"name": "created", "type": "file_exists", "path": "a.md"},
        ]
        got = check_case(graders, None, tmp)
    want = ["everything: passes on every decoy (scaffold)", "nothing: fails on good/ (passes nothing?)"]
    return [] if got == want else [f"self-test: got {got}, want {want}"]


def main():
    failures = self_test()
    for case_file in sorted(glob.glob(os.path.join(SUITES, "*", "*", "case.yaml"))):
        rel = os.path.relpath(os.path.dirname(case_file), SUITES)
        case = yaml.safe_load(open(case_file, encoding="utf-8"))
        for g in case.get("graders", []):
            for key in ("pattern", "input_match"):
                if PY_ONLY.search(str(g.get(key, ""))):
                    failures.append(f"{rel}: {g['name']}: {key} uses Python-only regex syntax (JavaScript RegExp)")
    cases = 0
    for fixture in sorted(glob.glob(os.path.join(FIXTURES, "*", "*", ""))):
        rel = os.path.relpath(fixture, FIXTURES)
        case_file = os.path.join(SUITES, rel, "case.yaml")
        if not os.path.isfile(case_file):
            failures.append(f"{rel}: no tests/evals/{rel}/case.yaml")
            continue
        case = yaml.safe_load(open(case_file, encoding="utf-8"))
        graders = offline_graders(case)
        if not graders:
            failures.append(f"{rel}: the case has no regex-on-file or file_exists grader")
            continue
        script = (case.get("context") or {}).get("scaffold_script")
        scaffold = os.path.join(SUITES, rel, script) if script else None
        failures += [f"{rel}: {p}" for p in check_case(graders, scaffold, fixture)]
        cases += 1
        print(f"checked {rel}: {len(graders)} grader(s)")
    for f in failures:
        print(f"FAIL {f}")
    print(f"graders: {cases} case(s), {len(failures)} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
