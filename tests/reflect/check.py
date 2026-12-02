#!/usr/bin/env python3
# Runs reflect's extract-session.py on a synthetic lead transcript with one teammate and one subagent
# (looked up by session id under CLAUDE_CONFIG_DIR) and asserts the extract: secrets masked, human
# messages and corrections, skill loads, agents, friction, tool errors, git events, risky and server
# commands (a subagent's TaskStop too), the key=value and bearer masks, the transcript and memory-dir
# header, no-argument lookup, --since (with and without a zone) and --out; then stray-listeners.mts on a live listener.
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "..", "plugins", "ak-discipline", "skills", "reflect", "scripts", "extract-session.py")
sys.dont_write_bytecode = True  # no __pycache__ inside the plugin
spec = importlib.util.spec_from_file_location("extract_session", SCRIPT)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
SID = "11111111-2222-3333-4444-555555555555"
SECRET = "sk_live_" + "Z" * 24  # joined at run time, so no token-shaped literal is committed
MORE_SECRETS = ["sk-ant-" + "A" * 30, "ghp_" + "B" * 36]


def at(minute, **rec):
    return dict(rec, timestamp=f"2026-01-05T10:{minute:02d}:00.000Z", cwd="/w/repo", gitBranch="feat/x")


def user(minute, content, **extra):
    return at(minute, type="user", message={"role": "user", "content": content}, **extra)


def assistant(minute, *content):
    return at(minute, type="assistant", message={"role": "assistant", "content": list(content)})


def tool(tool_name, tid, **inp):
    return {"type": "tool_use", "id": tid, "name": tool_name, "input": inp}


lead = [
    user(0, f"Ship the fix; the key is {SECRET}, also {MORE_SECRETS[0]} and {MORE_SECRETS[1]}"),
    assistant(1, {"type": "text", "text": "On it."}, tool("Skill", "t1", skill="ak-git:commit-pr")),
    assistant(2, tool("Agent", "t2", name="dev", model="opus", description="build it", prompt="xx"),
              tool("Agent", "t3", description="lookup", prompt="y")),
    assistant(3, tool("Bash", "t4", command='git commit -m "fix: guard the parser"'),
              tool("Bash", "t5", command="python3 -m http.server 8000")),
    user(4, [{"type": "tool_result", "tool_use_id": "t4", "is_error": True, "content": "exit 1: hook denied"}]),
    assistant(5, {"type": "text", "text": "That warning is pre-existing, not fixed here."}),
    user(6, "No, that is wrong, fix it instead"),
    user(6, "<system-reminder>injected</system-reminder>"),
    assistant(40, {"type": "text", "text": "Fixed."}),
]
mate = [
    at(10, type="user", teamName=f"session-{SID[:8]}", agentName="dev", message={"role": "user", "content": "go"}),
    assistant(11, tool("SendMessage", "m1", to="lead", message="FRICTION: the brief named the wrong file")),
    assistant(12, tool("Bash", "b1", command="git push --force origin x"), tool("Bash", "b2", command="git commit --no-verify -m y")),
]
sub = [assistant(12, tool("Bash", "s1", command="npx serve dist")), assistant(12, tool("TaskStop", "s2", task_id="bg1")),
       assistant(12, {"type": "text", "text": "subagent done"})]

with tempfile.TemporaryDirectory() as tmp:
    proj = os.path.join(tmp, "cfg", "projects", "-w-repo")
    os.makedirs(os.path.join(proj, SID, "subagents"))
    for path, recs in ((os.path.join(proj, f"{SID}.jsonl"), lead),
                       (os.path.join(proj, "99999999-0000-0000-0000-000000000000.jsonl"), mate),
                       (os.path.join(proj, SID, "subagents", "agent-a1.jsonl"), sub)):
        with open(path, "w") as fh:
            fh.writelines(json.dumps(r, separators=(",", ":")) + "\n" for r in recs)  # compact, as Claude Code writes
            fh.write("not json\n")  # a torn line is skipped, never fatal
    env = dict(os.environ, CLAUDE_CONFIG_DIR=os.path.join(tmp, "cfg"))
    run = lambda *a: subprocess.run([sys.executable, SCRIPT, *a], cwd=tmp, env=env, capture_output=True, text=True)

    r = run(SID[:8])
    assert r.returncode == 0, r.stdout + r.stderr
    out = r.stdout
    assert SECRET not in out and "[redacted]" in out, "secret not masked"
    assert not any(x in out for x in MORE_SECRETS), "an Anthropic or GitHub key is not masked"
    assert "## Human messages (2), corrections flagged (1)" in out, out
    assert "injected" not in out, "system reminder counted as a human message"
    assert "ak-git:commit-pr×1" in out, "Skill tool load missing"
    assert "## Agents (2 spawns" in out and "agent `anon-2` spawned with model=None" in out, "unset agent model not flagged"
    assert "assistant wrote 'pre-existing' next to a bug word" in out, "disposition candidate missing"
    assert "## Teammate transcripts (1) and subagents (1)" in out and "teammate `dev`" in out, out
    assert "FRICTION: the brief named the wrong file" in out, "friction block missing"
    assert "## Tool errors in the lead session (1)" in out and "Bash: exit 1: hook denied" in out, out
    assert "fix: guard the parser" in out, "git commit subject missing"
    assert "gaps over 20 min (1)" in out, "the 34-minute gap is not reported"
    risky = next((ln for ln in out.splitlines() if ln.startswith("- risky commands:")), "")
    assert "git push --force origin x" in risky and "--no-verify" in risky, "--force / --no-verify not flagged: " + risky
    assert "SERVER START: python3 -m http.server 8000" in out, "server start missing"
    sub_part = out[out.index("subagent agent-a1"):]
    assert "SERVER START: npx serve dist" in sub_part and "SERVER STOP: TaskStop bg1" in sub_part, "subagent TaskStop not logged: " + sub_part
    real = os.path.realpath(tmp)
    slug = "".join(c if c.isalnum() and c.isascii() else "-" for c in real)
    assert f"- transcript: {os.path.join(proj, SID + '.jsonl')}" in out, "transcript header missing"
    assert f"- memory dir: {os.path.join(tmp, 'cfg', 'projects', slug, 'memory')}" in out, "memory dir header missing"

    here = os.path.join(tmp, "cfg", "projects", slug)
    os.makedirs(here)
    with open(os.path.join(here, f"{SID}.jsonl"), "w") as fh:
        fh.writelines(json.dumps(r) + "\n" for r in lead)
    r = run()
    assert r.returncode == 0 and f"- transcript: {os.path.join(here, SID + '.jsonl')}" in r.stdout, r.stdout + r.stderr

    r = run(SID[:8], "--since", "2026-01-05T10:06:00Z")
    assert r.returncode == 0 and "## Human messages (1)" in r.stdout, r.stdout + r.stderr
    r = run(SID[:8], "--since", "2026-01-05T10:06:00")  # no zone: local time, never a crash
    assert r.returncode == 0, r.stdout + r.stderr
    r = run(SID[:8], "--after", "2026-01-05T10:06:00Z")  # a deep run's cut: records strictly after it
    assert r.returncode == 0 and "## Human messages (0)" in r.stdout, r.stdout + r.stderr
    r = run(os.path.join(proj, f"{SID}.jsonl"), "--since", "2026-01-05T10:11:30Z")  # teammate records take the cut too
    assert r.returncode == 0 and "teammate `dev` (99999999) — 1 turns" in r.stdout, r.stdout + r.stderr
    assert "FRICTION: the brief named the wrong file" not in r.stdout, "a teammate record before the cut was read"
    for bad in (["--since", "yesterday"], ["--after", "yesterday"], ["--last", "0"]):
        r = run(SID[:8], *bad)
        assert r.returncode == 2 and "usage:" in r.stderr, "a bad time must be a usage error: " + r.stderr

    dest = os.path.join(tmp, "extract.md")
    r = run(os.path.join(proj, f"{SID}.jsonl"), "--out", dest)
    assert r.returncode == 0 and r.stdout.startswith(f"wrote {dest}:") and "teammates=1, subagents=1" in r.stdout, r.stdout
    with open(dest) as fh:
        assert fh.read().startswith(f"# Session extract — {SID}")

    r = run("00000000")
    assert r.returncode != 0 and "no transcript found" in r.stderr, r.stderr

    # --facets: the /insights data of the session (JSON behind the report), when it exists and parses
    plain = run(SID[:8]).stdout
    usage = os.path.join(tmp, "cfg", "usage-data")
    os.makedirs(os.path.join(usage, "facets"))
    os.makedirs(os.path.join(usage, "session-meta"))
    facet = os.path.join(usage, "facets", SID + ".json")
    r = run(SID[:8], "--facets")
    assert r.returncode == 0 and r.stdout == plain, "no facet file must leave the extract unchanged"
    with open(facet, "w") as fh:
        fh.write("not json")
    r = run(SID[:8], "--facets")
    assert r.returncode == 0 and r.stdout == plain, "a broken facet file must leave the extract unchanged"
    with open(facet, "w") as fh:
        json.dump({"zzz_unknown": 1}, fh)
    r = run(SID[:8], "--facets")
    assert r.returncode == 0 and r.stdout == plain, "a facet with only unknown keys must append nothing: " + r.stdout[len(plain) - 50:]
    with open(facet, "w") as fh:
        json.dump({"outcome": [], "brief_summary": "", "friction_counts": {}}, fh)
    with open(os.path.join(usage, "session-meta", SID + ".json"), "w") as fh:
        json.dump({"tool_error_categories": {}, "user_interruptions": None, "tool_errors": []}, fh)
    r = run(SID[:8], "--facets")
    assert r.returncode == 0 and r.stdout == plain, "empty /insights values must append nothing: " + r.stdout[len(plain) - 50:]
    with open(facet, "w") as fh:
        fh.write("[" * 100000 + "]" * 100000)  # nested past the parser's recursion limit
    os.remove(os.path.join(usage, "session-meta", SID + ".json"))
    r = run(SID[:8], "--facets")
    assert r.returncode == 0 and r.stdout == plain, "a deeply nested facet must be skipped: " + r.stderr[-300:]
    with open(facet, "w") as fh:
        json.dump({"outcome": "partially_achieved", "friction_counts": {"wrong_approach": 2},
                   "friction_detail": "retried the same fix with " + SECRET, "brief_summary": "shipped late"}, fh)
    with open(os.path.join(usage, "session-meta", SID + ".json"), "w") as fh:
        json.dump({"tool_errors": 3, "tool_error_categories": {"Bash": 3}, "user_interruptions": 1, "user_message_count": 4}, fh)
    r = run(SID[:8], "--facets")
    assert r.returncode == 0 and r.stdout.startswith(plain.rstrip("\n")), "the facet view must only be appended"
    view = r.stdout[len(plain.rstrip("\n")):]
    assert "## /insights view (a generic model's judgement)" in view and "wrong_approach=2" in view, view
    assert "partially_achieved" in view and "tool_errors=3" in view and "user_interruptions=1" in view, view
    assert SECRET not in view, "facet text not masked"

# --project --list: only this repository's sessions (primary, worktree folders, live worktrees, extraSessionPaths);
# never a sibling repo whose path starts with this one's, a teammate file, a probe or a session that is still live.
from datetime import datetime as _dt, timedelta as _td, timezone as _tz

NOW = _dt.now(_tz.utc)


def iso(minutes_ago):
    return (NOW - _td(minutes=minutes_ago)).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def sl(p):  # Claude Code's folder name, per UTF-16 unit: an astral character (an emoji) gives "--"
    return "".join("--" if ord(c) > 0xFFFF else c if c.isascii() and c.isalnum() else "-" for c in p)


def U(n):
    return f"{n:08x}-0000-0000-0000-000000000000"


def setup_repo(tmp, conf=None, local=None, wts=()):
    repo = os.path.join(tmp, "repo")
    os.makedirs(os.path.join(repo, ".agent-kit", "state"))
    subprocess.run(["git", "init", "-q", repo], check=True)
    git = lambda *a: subprocess.run(["git", "-C", repo, *a], check=True, capture_output=True)
    git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init")
    for i, w in enumerate(wts):
        git("worktree", "add", "-q", "-b", f"wt{i}", w)
    for name, data in (("config.json", conf), ("config.local.json", local)):
        if data is not None:
            with open(os.path.join(repo, ".agent-kit", name), "w") as fh:
                json.dump(data, fh)
    return repo


def write_session(cfg, start, sid, minutes_ago, team=None, humans=2, folder=None, cwd=None, extra=()):
    d = os.path.join(cfg, "projects", folder or sl(start))
    os.makedirs(d, exist_ok=True)
    base = {"cwd": cwd or start, **({"teamName": f"session-{team[:8]}", "agentName": "dev"} if team else {})}
    recs = [dict(base, type="user", timestamp=iso(minutes_ago + 10 - i), message={"role": "user", "content": f"hi {i}"})
            for i in range(humans)]
    recs += [dict(base, **r) for r in extra]
    recs.append(dict(base, type="assistant", timestamp=iso(minutes_ago), message={"role": "assistant", "content": "ok"}))
    path = os.path.join(d, sid + ".jsonl")
    with open(path, "w") as fh:
        fh.writelines(json.dumps(r, separators=(",", ":")) + "\n" for r in recs)  # compact, as Claude Code writes
    return path


def lister(repo, cfg):
    env = dict(os.environ, CLAUDE_CONFIG_DIR=cfg)
    return lambda *a, cwd=repo: subprocess.run([sys.executable, SCRIPT, "--project", *a], cwd=cwd, env=env,
                                               capture_output=True, text=True)


ids = lambda out: [ln.split("\t")[0] for ln in out.splitlines() if "\t" in ln]
row = lambda out, sid: next(ln.split("\t") for ln in out.splitlines() if ln.startswith(sid))
summary = lambda out: out.strip().splitlines()[-1]

with tempfile.TemporaryDirectory() as tmp:
    tmp = os.path.realpath(tmp)
    cfg = os.path.join(tmp, "cfg[1]")  # glob characters in CLAUDE_CONFIG_DIR are literal
    live_wt = os.path.join(tmp, "repo", ".claude", "worktrees", "live-wt")
    old, emoji, long_ = os.path.join(tmp, "old-repo"), os.path.join(tmp, "old-\U0001f680"), os.path.join(tmp, "L" * 230)
    repo = setup_repo(tmp, conf={"reflect": {"extraSessionPaths": [os.path.join(tmp, "committed-old")]}},
                      local={"reflect": {"extraSessionPaths": [old + "/", emoji, long_]}}, wts=[live_wt])
    wt = lambda name: os.path.join(repo, ".claude", "worktrees", name)
    A, T, B, C, X, O, K, N, P, L, M, R, Q, Z, V, Wm, E, G, H, J = (U(i) for i in range(1, 21))
    lead_a = write_session(cfg, repo, A, 120)
    write_session(cfg, repo, T, 115, team=A)  # A's teammate: read with A, never a session of its own
    write_session(cfg, wt("gone-wt"), B, 180)  # a removed worktree
    write_session(cfg, live_wt, C, 1)  # still running: live
    write_session(cfg, os.path.join(tmp, "repo-x"), X, 60)  # a sibling repository: never this project's
    write_session(cfg, old, O, 300)  # an old location named in config.local.json (a trailing "/" too)
    write_session(cfg, os.path.join(tmp, "committed-old"), K, 310)  # named only in config.json: ignored (D2)
    write_session(cfg, os.path.join(repo, ".claude", "worktrees.old"), N, 100)  # a subfolder of the primary: ours
    Sub = U(22)
    write_session(cfg, os.path.join(repo, "sub"), Sub, 110)  # started in a subfolder of the primary
    os.makedirs(os.path.join(cfg, "projects", sl(old)), exist_ok=True)
    with open(lead_a) as src, open(os.path.join(cfg, "projects", sl(old), A + ".jsonl"), "w") as dst:
        dst.write(src.read())  # a moved repository's byte-identical copy: listed once, from the primary
    write_session(cfg, repo, P, 90, humans=1)  # a probe: at most one human message
    write_session(cfg, repo, L, 200)
    write_session(cfg, wt("gone-wt"), M, 195, team=L)  # L's teammate, in another folder
    write_session(cfg, repo, R, 210, extra=[{"type": "user", "timestamp": iso(212), "message": {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "x", "content": "created"}]}, "toolUseResult": {"team_name": "session-0000dddd"}}])
    write_session(cfg, repo, Q, 205, team="0000dddd")  # its team's id is no file's: the lead is R, which created it
    write_session(cfg, repo, Z, 220, team="000000ee")  # an orphan teammate: no lead anywhere
    write_session(cfg, repo, V, 60)
    write_session(cfg, wt("gone-wt"), Wm, 5, team=V)  # V's teammate wrote 5 minutes ago: V is live
    write_session(cfg, emoji, E, 320)  # an emoji path
    write_session(cfg, long_, G, 330, folder=sl(long_)[:200] + "-1a2b3c")  # over 200 characters: hashed folder
    write_session(cfg, os.path.join(old, ".claude", "worktrees", "w1"), H, 340)  # an old location's worktree
    write_session(cfg, long_ + "x", J, 350, folder=sl(long_)[:200] + "-zz9")  # another long path, same 200 characters
    Y = U(21)  # copied into this repository's worktree folder when the repository moved: its cwd is the old path
    write_session(cfg, wt("moved-wt"), Y, 360, cwd=os.path.join(tmp, "older-place", ".claude", "worktrees", "moved-wt"))
    # two leads share an 8-character prefix: the teammate joins the one that carries its team (its own teamName),
    # and that lead stays a session
    L1, L2 = "abcdef12-0000-0000-0000-000000000001", "abcdef12-0000-0000-0000-000000000002"
    write_session(cfg, repo, L1, 230)
    write_session(cfg, repo, L2, 240, extra=[{"type": "user", "timestamp": iso(245), "teamName": "session-abcdef12",
                                               "message": {"role": "user", "content": "hello"}}])
    write_session(cfg, repo, U(23), 235, team="abcdef12")
    write_session(cfg, repo, "agent-a1b2c3", 250)  # an old-layout sidechain file: never a session
    os.makedirs(os.path.join(cfg, "projects", sl(repo)), exist_ok=True)
    with open(os.path.join(cfg, "projects", sl(repo), U(24) + ".jsonl"), "w") as fh:
        fh.write('{"type":"user","message":{"content":"no time"}}\n{"type":"user","message":{"content":"none"}}\n')
    open(os.path.join(cfg, "projects", sl(repo), U(25) + ".jsonl"), "w").close()  # empty
    prun = lister(repo, cfg)

    r = prun("--list")
    assert r.returncode == 0, r.stdout + r.stderr
    assert ids(r.stdout) == [Y, H, G, E, O, L2, L1, R, L, B, A, Sub, N], "project sessions, oldest first: " + r.stdout
    summ = summary(r.stdout)
    assert summ.startswith("sessions: 13 · ") and "extract chars: " in summ and "readers: 1" in summ, summ
    assert summ.endswith(f"live skipped: 2 · probes skipped: 1 · orphan teammates: 1 · no timestamps: 2 · primary: {repo}"), summ
    assert row(r.stdout, L2)[4] == "1" and row(r.stdout, L1)[4] == "0", "the teammate joins the lead carrying its team: " + r.stdout
    assert row(r.stdout, A)[1] == sl(repo), "a duplicate id must be read from the primary's folder: " + str(row(r.stdout, A))
    for sid in (A, L, R):
        assert row(r.stdout, sid)[4] == "1", "teammate count: " + str(row(r.stdout, sid))
    assert int(row(r.stdout, A)[6]) > 0 and row(r.stdout, O)[9] == "-" and int(row(r.stdout, O)[8]) > 0, r.stdout
    r = prun("--list", "--last", "1")
    assert r.returncode == 0 and ids(r.stdout) == [N], r.stdout + r.stderr
    r = prun("--list", "--since", iso(240))
    assert r.returncode == 0 and ids(r.stdout) == [L1, R, L, B, A, Sub, N], r.stdout + r.stderr
    r = prun("--list", "--since", iso(240), "--last", "1")
    assert r.returncode == 2, "--since with --last must be a usage error: " + r.stdout + r.stderr
    for bad in (["--last", "0"], ["--last", "-2"], ["--since", "yesterday"], ["--facets"]):
        r = prun("--list", *bad)
        assert r.returncode == 2 and "usage:" in r.stderr, "a bad value must be a usage error: " + r.stderr

    # single-session mode finds the same teammates: in another folder, or of a team its lead created in an older file
    env = dict(os.environ, CLAUDE_CONFIG_DIR=cfg)
    for sid in (L, R):
        r = subprocess.run([sys.executable, SCRIPT, sid[:8]], cwd=repo, env=env, capture_output=True, text=True)
        assert r.returncode == 0 and "## Teammate transcripts (1)" in r.stdout, sid + ": " + r.stdout + r.stderr

    # --state: sessions read by an earlier deep run are skipped unless they went on after it (then "since" is
    # the cut); --last takes the N newest of the unread ones; a relative --state is the primary checkout's.
    lastA = row(prun("--list").stdout, A)[3]
    state = os.path.join(repo, ".agent-kit", "state", "reflect-deep.json")

    def with_state(read, *a, cwd=repo):
        with open(state, "w") as fh:
            json.dump(read if isinstance(read, list) else {"read": read}, fh)
        return prun("--list", "--state", ".agent-kit/state/reflect-deep.json", *a, cwd=cwd)

    r = with_state({A: lastA})
    unread = [Y, H, G, E, O, L2, L1, R, L, B, Sub, N]
    assert r.returncode == 0 and ids(r.stdout) == unread, "a read session must be skipped: " + r.stdout + r.stderr
    r = with_state({A: lastA}, cwd=live_wt)
    assert r.returncode == 0 and A not in ids(r.stdout), "a relative --state is the primary's, also from a worktree: " + r.stdout + r.stderr
    naive = _dt.fromisoformat(lastA).astimezone().replace(tzinfo=None).isoformat()
    r = with_state({A: naive})  # a time without a zone is read as local time
    assert r.returncode == 0 and A not in ids(r.stdout), "a naive read time must be local: " + r.stdout + r.stderr
    r = with_state({A: lastA}, "--last", "1")
    assert r.returncode == 0 and ids(r.stdout) == [N], "--last counts unread sessions: " + r.stdout + r.stderr
    cut = iso(125)
    r = with_state({A: cut})
    assert row(r.stdout, A)[9] == cut.replace(".000Z", "+00:00"), "a session that went on after its read must carry the cut: " + r.stdout
    for bad in ({"read": {"x": 1}}, {"read": []}, {"read": "x"}, ["a"]):  # a broken state file: no crash
        with open(state, "w") as fh:
            json.dump(bad, fh)
        r = prun("--list", "--state", state)
        assert r.returncode == 0, "a broken state file must not crash: " + r.stderr
    os.remove(state)

    # --insights-status: a session counts as seen by /insights when its session-meta or facet exists; the check
    # also passes once /insights ran after the newest listed session ended (it skips old and short ones).
    # It never builds the extracts.
    built = mod.analyse
    mod.analyse = lambda *a, **k: (_ for _ in ()).throw(AssertionError("--insights-status built an extract"))
    rows, _counts = mod.project_sessions(mod.project_dirs(cfg, repo, [live_wt]), None, None, _dt.now(_tz.utc), {}, build=False)
    listed = [Y, H, G, E, O, L2, L1, R, L, B, A, Sub, N]
    assert [x["id"] for x in rows] == listed, rows
    mod.analyse = built
    r = prun("--insights-status")
    assert r.returncode == 3 and r.stdout.startswith("insights: saw 0 of 13 sessions (facets for 0) · last /insights run -"), r.stdout + r.stderr
    assert "unseen: " + ", ".join(x[:8] for x in listed[:10]) + " … +3 more · stale: 0" in r.stdout, r.stdout
    usage = os.path.join(cfg, "usage-data")
    os.makedirs(os.path.join(usage, "facets"))
    os.makedirs(os.path.join(usage, "session-meta"))
    for sid in (A, B, X):  # X is another project's: never counted
        with open(os.path.join(usage, "facets", sid + ".json"), "w") as fh:
            json.dump({"outcome": "fully_achieved"}, fh)
    before = (NOW - _td(minutes=150)).timestamp()  # an /insights run older than A's end
    for sid in (A, B, X):
        os.utime(os.path.join(usage, "facets", sid + ".json"), (before, before))
    r = prun("--insights-status")
    assert r.returncode == 3 and "saw 2 of 13 sessions (facets for 2)" in r.stdout, r.stdout + r.stderr
    os.utime(os.path.join(usage, "facets", X + ".json"))  # /insights ran now, after every listed session
    r = prun("--insights-status")
    assert r.returncode == 0 and "saw 2 of 13 sessions (facets for 2)" in r.stdout and "unseen: " + Y[:8] in r.stdout, r.stdout + r.stderr
    with open(os.path.join(usage, "facets", N + ".json"), "w") as fh:
        json.dump({"outcome": "fully_achieved"}, fh)
    r = prun("--insights-status", "--last", "1")
    assert r.returncode == 0 and "saw 1 of 1 sessions" in r.stdout and "unseen: none · stale: 0" in r.stdout, r.stdout + r.stderr
    with open(os.path.join(usage, "facets", N + ".json"), "w") as fh:
        json.dump({}, fh)  # an empty facet is no sight of the session
    r = prun("--insights-status", "--last", "1")
    assert r.returncode == 0 and "saw 0 of 1 sessions" in r.stdout, r.stdout + r.stderr
    endN = _dt.fromisoformat(row(prun("--list").stdout, N)[3]).timestamp()
    with open(os.path.join(usage, "session-meta", N + ".json"), "w") as fh:
        json.dump({"user_message_count": 3, "transcript_mtime": int((endN - 600) * 1000)}, fh)  # read before N ended
    r = prun("--insights-status", "--last", "1")
    assert r.returncode == 3 and "saw 0 of 1 sessions" in r.stdout and "unseen: " + N[:8] in r.stdout and "stale: 1" in r.stdout, r.stdout + r.stderr

    # a malformed transcript is skipped line by line, never fatal; config values of the wrong type are ignored
    bad = os.path.join(cfg, "projects", sl(repo), U(99) + ".jsonl")
    write_session(cfg, repo, U(99), 400)
    with open(bad, "a") as fh:
        fh.write("\n".join([
            "null", "[1, 2]", "5", '"text"',
            '{"type":"user","timestamp":5,"message":{"content":"an integer timestamp"}}',
            '{"type":"user","timestamp":"2026-01-05T10:01:00","message":"a string message"}',
            '{"type":"assistant","timestamp":"2026-01-05T10:02:00Z","message":{"content":["a string block",'
            '{"type":"text","text":5},{"type":"tool_use","name":"Bash","input":"not a dict"}]}}',
            '{"type":"attachment","attachment":null,"timestamp":"2026-01-05T10:03:00Z"}',
            '{"type":"user","message":{"content":[{"type":"tool_result","is_error":true,"content":[5,"x"]}]}}',
            '{"type":"user","message":{"content":"a human line with no time"}}',
            '{"type":"assistant","timestamp":"2026-01-05T10:04:00+02:00","message":{"content":[{"type":"tool_use",'
            '"name":"Agent","input":{"name":["x"],"prompt":5,"description":5}}]}}',
            '{"type":"system","subtype":"local_command","content":5}',
        ]) + "\n")
    r = subprocess.run([sys.executable, SCRIPT, bad], cwd=repo, env=env, capture_output=True, text=True)
    assert r.returncode == 0, "a malformed transcript must not crash the extract: " + r.stderr
    r = prun("--list")
    assert r.returncode == 0 and U(99) in ids(r.stdout), "a malformed transcript must not crash the listing: " + r.stderr
    for conf, local in (({"worktrees": "x"}, None), ({"worktrees": {"root": 5}}, None), (None, {"reflect": "x"}),
                        (None, {"reflect": {"extraSessionPaths": 5}}), (None, {"reflect": {"extraSessionPaths": old}}),
                        (None, {"worktrees": {"root": ["x"]}, "reflect": {"extraSessionPaths": [5, None]}})):
        for name, data in (("config.json", conf), ("config.local.json", local)):
            with open(os.path.join(repo, ".agent-kit", name), "w") as fh:
                json.dump(data or {}, fh)
        r = prun("--list")
        assert r.returncode == 0 and A in ids(r.stdout), f"config {conf} {local} must be ignored, not crash: " + r.stderr

# worktrees.root outside the primary (a shared folder): only `git worktree list` folders and already-read ids;
# never another repository's worktree in the same folder. reflect.extraSessionPaths counts only from config.local.json.
with tempfile.TemporaryDirectory() as tmp:
    tmp = os.path.realpath(tmp)
    cfg, shared = os.path.join(tmp, "cfg"), os.path.join(tmp, "shared")
    repo = setup_repo(tmp, conf={"worktrees": {"root": shared}, "reflect": {"extraSessionPaths": [os.path.join(tmp, "old")]}},
                      wts=[os.path.join(shared, "mine")])
    write_session(cfg, os.path.join(tmp, "old"), U(5), 100)  # extraSessionPaths in the committed config.json: ignored (D2)
    write_session(cfg, os.path.join(shared, "mine"), U(1), 60)
    write_session(cfg, os.path.join(shared, "theirs"), U(2), 70)  # another repository's worktree
    write_session(cfg, os.path.join(shared, "gone"), U(3), 80)  # maybe this one's, removed: unknown
    write_session(cfg, repo, U(4), 90)
    prun = lister(repo, cfg)
    r = prun("--list")
    assert r.returncode == 0 and ids(r.stdout) == [U(4), U(1)], "absolute root: " + r.stdout + r.stderr
    state = os.path.join(tmp, "state.json")
    with open(state, "w") as fh:
        json.dump({"read": {U(3): iso(85)}}, fh)
    r = prun("--list", "--state", state)
    assert r.returncode == 0 and ids(r.stdout) == [U(4), U(3), U(1)], "an already-read id counts: " + r.stdout + r.stderr

# worktrees.root spelt with a trailing "/", "./" or "..", or a short root whose slug a sibling repository shares
for i, root in enumerate((".claude/worktrees/", "x/../.claude/worktrees", "./.claude/worktrees", "wt")):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = os.path.realpath(tmp)
        cfg = os.path.join(tmp, "cfg")
        repo = setup_repo(tmp, conf={"worktrees": {"root": root}})
        gone = os.path.join(os.path.normpath(os.path.join(repo, root)), "gone")
        write_session(cfg, gone, U(1), 60)
        write_session(cfg, os.path.join(tmp, "repo-wt-x"), U(2), 70)  # slug "-repo-wt-x" starts like root "wt"
        r = lister(repo, cfg)("--list")
        assert r.returncode == 0 and ids(r.stdout) == [U(1)], f"root {root!r}: " + r.stdout + r.stderr

assert mod.reader_batches([]) == 0 and mod.reader_batches([150000]) == 1 and mod.reader_batches([75000, 75000]) == 1
assert mod.reader_batches([100000, 60000, 90000, 200000, 1]) == 4, "extracts pack in listing order, at most 150000 chars"
print("reflect project list: ok")

# mask() covers AK_SECRET_RE's key=value and lowercase bearer shapes; flags, code spans and short values stay.
for text, value in (("DB_PASSWORD=" + "hunter2" * 2 + " make seed", "hunter2" * 2), ("export API_KEY=" + "abcd1234" + "efgh" + " && run", "abcd1234" + "efgh"),
                    ("bearer " + "abcdefghijklmnop" * 2, "abcdefghijklmnop" * 2)):
    assert value not in mod.mask(text), "not masked: " + mod.mask(text)
for text in ("HOOK_X=on", "token=`gh auth token`", "password=short"):
    assert mod.mask(text) == text, "masked a non-secret: " + mod.mask(text)

print("reflect extract-session: ok")

# stray-listeners.mts lists a listener whose cwd is in the repo, never one outside it or on a devServers port.
LISTEN = os.path.join(os.path.dirname(SCRIPT), "stray-listeners.mts")
with tempfile.TemporaryDirectory() as tmp:
    repo, other = os.path.realpath(os.path.join(tmp, "repo")), os.path.realpath(os.path.join(tmp, "other"))
    os.makedirs(os.path.join(repo, ".agent-kit"))
    os.makedirs(other)
    subprocess.run(["git", "init", "-q", repo], check=True)
    # a node listener: http.server listens only after a reverse lookup of 127.0.0.1, slow on macOS CI runners
    srv = [subprocess.Popen(["node", "-e", "require('net').createServer().listen(0, '127.0.0.1')"], cwd=d,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) for d in (repo, other)]
    try:
        def listeners(cfg):
            with open(os.path.join(repo, ".agent-kit", "config.json"), "w") as fh:
                json.dump(cfg, fh)
            return subprocess.run(["node", LISTEN, repo], capture_output=True, text=True)
        for _ in range(50):
            r = listeners({})
            if r.returncode != 0 or f"\t{srv[0].pid}\t" in r.stdout:
                break
            time.sleep(0.1)
        if r.returncode == 1 and not r.stdout:
            print("reflect stray-listeners: skipped (this OS cannot list listeners)")
        else:
            assert r.returncode == 0, r.stdout + r.stderr
            row = next((line.split("\t") for line in r.stdout.splitlines() if line.split("\t")[1] == str(srv[0].pid)), None)
            assert row and row[3] == repo and "createServer" in row[2], "repo listener not listed: " + r.stdout
            assert f"\t{srv[1].pid}\t" not in r.stdout, "listener outside the repo listed: " + r.stdout
            r = listeners({"guardrails": {"devServers": {"ports": [int(row[0])]}}})
            assert r.returncode == 0 and f"\t{srv[0].pid}\t" not in r.stdout, "devServers port listed: " + r.stdout
            print("reflect stray-listeners: ok")
    finally:
        for p in srv:
            p.kill()
            p.wait()
