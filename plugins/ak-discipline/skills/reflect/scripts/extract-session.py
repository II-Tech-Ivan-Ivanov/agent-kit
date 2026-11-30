#!/usr/bin/env python3
"""Reduce a Claude Code session transcript (plus its teammates and subagents) to a reflect extract.

Usage: python3 extract-session.py [<session.jsonl|session-id>] [--out FILE] [--since ISO | --after ISO] [--facets]
       python3 extract-session.py --project (--list | --insights-status) [--state FILE] [--since ISO | --last N]
  No transcript: the newest *.jsonl of this folder's project dir (the current session, run from its start folder).
Output: Markdown with the transcript path and memory dir, the human exchange, corrections, skill loads and
missed-trigger candidates, agents, tool errors, hooks, git and server activity, compactions and gaps.
No model calls, secrets masked.
"""

import argparse
import glob
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta

# Key shapes ported from src/lib.ts SECRET_RE; keep both in step.
SECRET_RE = re.compile(
    r"(sb_secret_[A-Za-z0-9_-]+|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+|sk_(?:live|test)_[A-Za-z0-9]+"
    r"|sk-ant-[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{32,}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16}"
    r"|xox[abprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sbp_[a-f0-9]{40}|-----BEGIN [A-Z ]*PRIVATE KEY"
    r"|postgres(?:ql)?://[^\s'\"]+|[Bb]earer [A-Za-z0-9._~+/-]{16,}|token_hash=[A-Za-z0-9]+|\b\d{8,10}:AA[A-Za-z0-9_-]{30,}\b|\b[0-9a-f]{64}\b"
    r"|(?i:api[_-]?key|token|secret|passw(?:or)?d)\w*=(?!(?i:on|off|true|false)\b)[^\s$\"'`*()/.<{\[\]][^\s\"'`*()<>\[\]]{7,})"
)
CORRECTION_RE = re.compile(
    r"\b(must|should(?: not|n't)?|wrong|not what|again|why did|why you|don'?t|do not|stop|no[,.!]|remove this|fix them|not leave"
    r"|instead|i said|i told|told you|you forgot|you missed|did not get|not correct|rollback|revert)\b",
    re.I,
)
DISPOSITION_RE = re.compile(r"\b(pre-existing|out of scope|not fixed|noted, not|third-party|product decision|known issue)\b", re.I)
BUGWORD_RE = re.compile(r"\b(bug|error|warning|issue|fix|403|404|500|mismatch|race|fails?|broken|crash|leak)\b", re.I)
SKILL_PATH_RE = re.compile(r"Base directory for this skill: (\S+)")
TEAMMATE_RE = re.compile(r'<teammate-message teammate_id="([^"]+)"')
COMMAND_RE = re.compile(r"<command-name>(/[^<]+)</command-name>")
GAP_MINUTES = 20
RISKY_BASE = r"git stash|--no-verify|--force"


def dev_server_alts():
    # Dev-server commands come from the project's .agent-kit config (local overrides); none -> no flag.
    cmds = []
    for name in ("config.json", "config.local.json"):
        try:
            with open(os.path.join(".agent-kit", name)) as fh:
                got = ((json.load(fh).get("guardrails") or {}).get("devServers") or {}).get("commands")
            if isinstance(got, list):
                cmds = [c for c in got if isinstance(c, str) and c.strip()]
        except (OSError, ValueError, AttributeError):
            pass
    return "|".join(re.escape(c) for c in cmds)


DEV_ALTS = dev_server_alts()
# Lookarounds, not \b: a flag such as --force starts with a non-word character, so \b before it never matches.
# (?!\w) after keeps --force-with-lease flagged.
DEV_RE = re.compile(rf"(?<![\w-])({DEV_ALTS})(?!\w)") if DEV_ALTS else None
RISKY_RE = re.compile(r"(?<![\w-])(" + "|".join(filter(None, [RISKY_BASE, DEV_ALTS])) + r")(?!\w)")
# Servers an agent starts and the commands that stop them; /reflect pairs each start with a stop.
SERVER_START_RE = re.compile(r"http\.server|\bpreview\b|\blighthouse\b|\bPORT=\d+|\bserve\b")
SERVER_STOP_RE = re.compile(r"\b(kill|pkill|killall|fuser -k)\b")


def server_event(cmd):
    if SERVER_STOP_RE.search(cmd):
        return "SERVER STOP: " + short(cmd, 100)
    if SERVER_START_RE.search(cmd):
        return "SERVER START: " + short(cmd, 100)
    return None


SLUG_MAX = 200  # Claude Code cuts a longer folder name to 200 characters and appends "-<hash>"


def slug(path):
    # Claude Code's project folder name: every character of the absolute path but A-Z, a-z and 0-9 turned into
    # "-", per UTF-16 unit as JavaScript counts (an emoji gives "--"); past SLUG_MAX the name is hashed.
    return re.sub(r"[^A-Za-z0-9]", lambda m: "--" if ord(m.group()) > 0xFFFF else "-", path)


def obj(x):
    return x if isinstance(x, dict) else {}


def text_of(x, key="text"):
    v = obj(x).get(key)
    return v if isinstance(v, str) else ""


def mask(text):
    return SECRET_RE.sub("[redacted]", text if isinstance(text, str) else "")


def when(text):
    """An ISO time as an aware datetime (a bare time is the user's local time), or None."""
    try:
        d = datetime.fromisoformat(str(text).replace("Z", "+00:00"))
    except ValueError:
        return None
    return d if d.tzinfo else d.astimezone()


def ts(rec):
    t = rec.get("timestamp")
    return when(t) if isinstance(t, str) else None


def hm(t):
    return f"{t:%m-%d %H:%M}" if t else "--:--"


def short(text, n):
    text = re.sub(r"\s+", " ", mask(text or "")).strip()
    return text if len(text) <= n else text[: n - 1] + "…"


def iter_records(path):
    """The transcript's records; a torn line or one that is no JSON object is skipped."""
    with open(path, errors="ignore") as fh:
        for line in fh:
            try:
                rec = json.loads(line)
            except (ValueError, RecursionError):
                continue
            if isinstance(rec, dict):
                yield rec


def blocks(rec):
    content = obj(rec.get("message")).get("content")
    if isinstance(content, str):
        return [{"type": "text", "text": content}]
    return [b for b in content if isinstance(b, dict)] if isinstance(content, list) else []


def human_text(rec):
    """Text the human typed, or None for tool results, meta, summaries and injected content."""
    if rec.get("type") != "user" or rec.get("isMeta") or rec.get("isCompactSummary"):
        return None
    texts = [text_of(b) for b in blocks(rec) if b.get("type") == "text"]
    if not texts or any(b.get("type") == "tool_result" for b in blocks(rec)):
        return None
    text = "\n".join(texts).strip()
    if text.startswith(("<system-reminder>", "<local-command", "<command-name>", "[Request interrupted", "<task-notification")):
        return None
    if TEAMMATE_RE.search(text):
        return None
    return text


def skill_name(path):
    m = re.search(r"/skills/([^/]+)", path)
    return m.group(1) if m else path


class Session:
    def __init__(self, path):
        self.path = path
        self.id = os.path.basename(path).replace(".jsonl", "")
        self.records = list(iter_records(path))
        self.first = next((ts(r) for r in self.records if ts(r)), None)
        self.last = next((ts(r) for r in reversed(self.records) if ts(r)), None)


def result_text(c):
    return c if isinstance(c, str) else " ".join(text_of(x) for x in c if isinstance(x, dict)) if isinstance(c, list) else ""


def skill_paths(text):
    return [skill_name(m.group(1)) for m in SKILL_PATH_RE.finditer(text)]


def analyse(main, teammates, subagents, since, header=(), strict=False):
    """The extract of a Session; teammates are (name, path) and subagents paths, each loaded only while its
    summary is written (a lead may have a hundred teammates)."""
    out = []
    add = out.append

    def cut(records):
        # since: records at or after it; strict (a deep run's cut, the last record it read): only after it.
        # Teammate and subagent records take the same cut. A record without a time stays.
        if not since:
            return records
        return [r for r in records if not ts(r) or (ts(r) > since if strict else ts(r) >= since)]

    recs = cut(main.records)

    cwds = Counter(r.get("cwd") for r in recs if r.get("cwd"))
    branches = Counter(r.get("gitBranch") for r in recs if r.get("gitBranch"))
    models, compactions, aways, account_changes = [], 0, 0, 0
    for r in recs:
        if r.get("type") == "attachment":
            a = obj(r.get("attachment"))
            if a.get("type") == "model":
                mid = text_of(a.get("identity"), "modelId")
                if mid and (not models or models[-1][1] != mid):
                    models.append((ts(r), mid))
            elif a.get("type") == "remote_session_change":
                account_changes += 1
        elif r.get("type") == "system" and r.get("subtype") == "away_summary":
            aways += 1
        elif r.get("isCompactSummary"):
            compactions += 1

    add(f"# Session extract — {main.id}")
    add("")
    for line in header:
        add(line)
    add(f"- span: {main.first} → {main.last} ({(main.last - main.first) if main.first and main.last else 'n/a'})")
    add(f"- cwd: {', '.join(cwds)} ; branches: {', '.join(branches)}")
    model_counts = Counter(m for _, m in models)
    add(f"- models seen (switch count): {', '.join(f'{m}×{c}' for m, c in model_counts.most_common()) or 'n/a'} ; compactions: {compactions} ; away/resume events: {aways} ; remote-session changes: {account_changes}")

    # ---- walk the main transcript once ----
    human, corrections, assistant_texts = [], [], []
    tool_uses, tool_errors, skill_loads, commands = [], [], [], []
    spawns, stops, teammate_msgs, sends = {}, {}, defaultdict(list), Counter()
    git_events, hook_errors, hook_asks, gaps = [], [], [], []
    last_assistant, last_ts, idle_then_reply = "", None, []
    pending_idle = None

    for r in recs:
        t = ts(r)
        if t and last_ts and t - last_ts > timedelta(minutes=GAP_MINUTES):
            gaps.append((last_ts, t))
        if t:
            last_ts = t
        rtype = r.get("type")

        if rtype == "attachment":
            a = obj(r.get("attachment"))
            if a.get("type") == "hook_non_blocking_error":
                hook_errors.append((t, a.get("hookName"), short(a.get("stderr") or a.get("stdout"), 160)))
            continue
        if rtype == "system" and r.get("subtype") == "local_command":
            for m in COMMAND_RE.finditer(text_of(r, "content")):
                commands.append((t, m.group(1)))
            continue
        if rtype == "user":
            text = human_text(r)
            if text is not None:
                human.append((t, text, last_assistant))
                if CORRECTION_RE.search(text):
                    corrections.append((t, text, last_assistant))
                pending_idle = None
            for b in blocks(r):
                if b.get("type") == "text":
                    for m in TEAMMATE_RE.finditer(text_of(b)):
                        body = text_of(b)
                        idle = '"idle_notification"' in body
                        teammate_msgs[m.group(1)].append((t, idle, short(body, 140)))
                        pending_idle = (t, m.group(1)) if idle else None
                    for m in COMMAND_RE.finditer(text_of(b)):
                        commands.append((t, m.group(1)))
                    for name in skill_paths(text_of(b)):
                        skill_loads.append((t, name, "loaded"))
                if b.get("type") == "tool_result" and b.get("is_error"):
                    txt = result_text(b.get("content"))
                    tool_errors.append((t, str(b.get("tool_use_id")), short(txt, 200)))
                    if "[careful]" in txt or "hook" in txt.lower() and ("block" in txt.lower() or "denied" in txt.lower()):
                        hook_asks.append((t, short(txt, 160)))
            continue
        if rtype != "assistant":
            continue

        texts = []
        for b in blocks(r):
            if b.get("type") == "text":
                texts.append(text_of(b))
                for name in skill_paths(text_of(b)):
                    skill_loads.append((t, name, "loaded"))
            elif b.get("type") == "tool_use":
                name, inp = text_of(b, "name") or "?", obj(b.get("input"))
                tool_uses.append((t, name, str(b.get("id"))))
                if name == "Skill":
                    skill_loads.append((t, text_of(inp, "skill") or "?", "invoked"))
                elif name == "Agent":
                    key = text_of(inp, "name") or f"anon-{len(spawns) + 1}"
                    spawns[key] = {"t": t, "model": inp.get("model"), "type": inp.get("subagent_type"), "desc": inp.get("description"), "prompt_len": len(text_of(inp, "prompt"))}
                elif name == "TaskStop":
                    task = str(inp.get("task_id") or inp.get("shell_id"))
                    stops[task] = t
                    git_events.append((t, f"SERVER STOP: TaskStop {task}"))
                elif name == "SendMessage":
                    sends[str(inp.get("to"))] += 1
                elif name == "Bash":
                    cmd = text_of(inp, "command")
                    if re.search(r"git (commit|push|revert|merge)|(gh|ak-forge) pr (create|merge)|--amend|git stash", cmd):
                        subj = re.search(r'-m\s+"([^"]{3,90})', cmd)
                        git_events.append((t, short(subj.group(1) if subj else cmd.split("&&")[-1], 110)))
                    if DEV_RE and DEV_RE.search(cmd):
                        git_events.append((t, "DEV SERVER COMMAND: " + short(cmd, 100)))
                    ev = server_event(cmd)
                    if ev:
                        git_events.append((t, ev))
        has_tool = any(b.get("type") == "tool_use" for b in blocks(r))
        if texts:
            joined = "\n".join(texts)
            last_assistant = joined
            assistant_texts.append((t, joined))
            # A short text-only turn right after an idle notice is the "still waiting" filler.
            if pending_idle and joined.strip() and not has_tool and len(joined) < 400:
                idle_then_reply.append((t, pending_idle[1], short(joined, 120)))
        if has_tool:
            pending_idle = None

    # ---- sections ----
    add("")
    add(f"## Human messages ({len(human)}), corrections flagged ({len(corrections)})")
    add("Each line: time | what the assistant had just said | **what the human wrote**. `!` marks a correction candidate.")
    corr_ts = {c[0] for c in corrections}
    for t, text, prev in human:
        flag = "!" if t in corr_ts else " "
        add(f"- {flag} {hm(t)} | {short(prev, 160)} | **{short(text, 260)}**")

    add("")
    add(f"## Skills ({len(skill_loads)} loads, {len(set(n for _, n, _ in skill_loads))} distinct) and local commands ({len(commands)})")
    by_skill = Counter(n for _, n, _ in skill_loads)
    add("- loads: " + ", ".join(f"{n}×{c}" for n, c in by_skill.most_common()))
    add("- commands: " + ", ".join(f"{c}×{n}" for c, n in Counter(c for _, c in commands).most_common()))
    add("")
    add("### Missed-trigger candidates (heuristic, judge each)")
    cands = 0
    disp = []
    for t, text in assistant_texts:
        m = DISPOSITION_RE.search(text)
        if not m:
            continue
        window = text[max(0, m.start() - 160): m.end() + 160]
        if not BUGWORD_RE.search(window):
            continue
        if any(n == "fixing-found-bugs" and lt and t and lt >= t for lt, n, _ in skill_loads):
            continue
        disp.append((t, m.group(0), short(window, 170)))
    for t, word, ctx in disp[:20]:
        add(f"- {hm(t)} assistant wrote '{word}' next to a bug word, no `fixing-found-bugs` load afterwards: {ctx}")
    if len(disp) > 20:
        add(f"- … {len(disp) - 20} more disposition candidates")
    cands += len(disp)
    for name, s in spawns.items():
        if s["model"] not in ("opus", "sonnet", "haiku"):
            add(f"- {hm(s['t'])} agent `{name}` spawned with model={s['model']!r} (rule: always pass an explicit opus, sonnet or haiku; spawn-team-with-command-model)")
            cands += 1
    for t, who, reply in idle_then_reply[:15]:
        add(f"- {hm(t)} text-only turn after an idle notice from `{who}`: {reply}")
    if len(idle_then_reply) > 15:
        add(f"- … {len(idle_then_reply) - 15} more text-only turns after idle notices")
    cands += len(idle_then_reply)
    if not cands:
        add("- none")

    add("")
    add(f"## Agents ({len(spawns)} spawns, {len(stops)} TaskStop calls, {sum(sends.values())} SendMessage)")
    add("name | model | type | spawned | prompt chars | msgs (idle) | description")
    for name, s in spawns.items():
        msgs = teammate_msgs.get(name, [])
        idle = sum(1 for _, i, _ in msgs if i)
        add(f"- {name} | {s['model']} | {s['type'] or 'named'} | {hm(s['t'])} | {s['prompt_len']} | {len(msgs)} ({idle}) | {short(s['desc'], 70)}")
    stray = [n for n in teammate_msgs if n not in spawns]
    if stray:
        add(f"- messages from agents not spawned in this window: {', '.join(stray)}")

    friction = []

    def agent_summary(label, path):
        sess = Session(path)
        records = cut(sess.records)
        turns = sum(1 for r in records if r.get("type") == "assistant")
        tools = Counter()
        errs, skills, risky, servers, last_text = [], set(), [], [], ""
        for r in records:
            for b in blocks(r):
                if b.get("type") == "tool_use":
                    tools[text_of(b, "name") or "?"] += 1
                    inp = obj(b.get("input"))
                    msg = text_of(inp, "message") or text_of(inp, "prompt")
                    if b.get("name") == "SendMessage" and "FRICTION:" in msg:
                        friction.append((label, short(msg[msg.index("FRICTION:"):], 400)))
                    cmd = text_of(inp, "command")
                    if RISKY_RE.search(cmd):
                        risky.append(short(cmd, 90))
                    if b.get("name") == "Bash":
                        ev = server_event(cmd)
                    elif b.get("name") == "TaskStop":
                        ev = f"SERVER STOP: TaskStop {inp.get('task_id') or inp.get('shell_id')}"
                    else:
                        ev = None
                    if ev:
                        servers.append(ev)
                    if b.get("name") == "Skill":
                        skills.add(text_of(inp, "skill"))
                elif b.get("type") == "tool_result" and b.get("is_error"):
                    errs.append(short(result_text(b.get("content")), 120))
                elif b.get("type") == "text" and r.get("type") == "assistant":
                    last_text = text_of(b)
                    if "FRICTION:" in last_text:
                        friction.append((label, short(last_text[last_text.index("FRICTION:"):], 400)))
                    skills.update(skill_paths(last_text))
        dur = (sess.last - sess.first) if sess.first and sess.last else "n/a"
        add(f"### {label} — {turns} turns, {dur}, tools {dict(tools.most_common(6))}")
        if skills:
            add(f"- skills: {', '.join(sorted(s for s in skills if s))}")
        if risky:
            add(f"- risky commands: {'; '.join(risky[:5])}")
        for ev in servers[:10]:
            add(f"- {ev}")
        for e in errs[:6]:
            add(f"- tool error: {e}")
        if len(errs) > 6:
            add(f"- … {len(errs) - 6} more tool errors")
        add(f"- last words: {short(last_text, 220)}")

    add("")
    add(f"## Teammate transcripts ({len(teammates)}) and subagents ({len(subagents)})")
    for name, path in teammates:
        agent_summary(f"teammate `{name}` ({os.path.basename(path)[:8]})", path)
    for path in subagents:
        agent_summary(f"subagent {os.path.basename(path)[: -len('.jsonl')]}", path)

    add("")
    add(f"## Agent friction blocks ({len(friction)})")
    seen = set()
    for label, txt in friction:
        if (label, txt) in seen:
            continue
        seen.add((label, txt))
        add(f"- {label}: {txt}")
    if not friction:
        add("- none sent")

    add("")
    add(f"## Tool errors in the lead session ({len(tool_errors)})")
    id_to_name = {i: n for _, n, i in tool_uses}
    for t, tid, txt in tool_errors[:60]:
        add(f"- {hm(t)} {id_to_name.get(tid, '?')}: {txt}")
    if len(tool_errors) > 60:
        add(f"- … {len(tool_errors) - 60} more")

    add("")
    add(f"## Hooks: non-blocking errors ({len(hook_errors)}), asks/blocks seen in tool results ({len(hook_asks)})")
    for t, name, txt in hook_errors[:20]:
        add(f"- {hm(t)} {name}: {txt}")
    for t, txt in hook_asks[:20]:
        add(f"- {hm(t)} {txt}")

    add("")
    add(f"## Git, PR and server activity ({len(git_events)})")
    for t, e in git_events:
        add(f"- {hm(t)} {e}")

    add("")
    add(f"## Compactions ({compactions}) and gaps over {GAP_MINUTES} min ({len(gaps)})")
    for a, b in gaps:
        add(f"- {a:%m-%d %H:%M} → {b:%m-%d %H:%M} ({b - a})")

    add("")
    add("## Tool usage (lead)")
    add("- " + ", ".join(f"{n}×{c}" for n, c in Counter(n for _, n, _ in tool_uses).most_common(20)))
    return "\n".join(out)


TEAM_REF_RE = re.compile(r'"team_name"\s*:\s*"session-([0-9a-f]{8})')


def team_info(path):
    """(team id8, agent name, team id8s its tool results name) of one transcript. The team is the first top-level
    teamName "session-<id8>": a team keeps the id of the session that created it."""
    team = name = None
    refs = set()
    with open(path, errors="ignore") as fh:
        for line in fh:
            if team is None and '"teamName"' in line:
                try:
                    rec = obj(json.loads(line))
                except (ValueError, RecursionError):
                    rec = {}
                t = rec.get("teamName")
                if isinstance(t, str) and t.startswith("session-"):
                    team, name = t[len("session-"):][:8], rec.get("agentName")
            if '"team_name"' in line:
                refs.update(TEAM_REF_RE.findall(line))
    return team, name if isinstance(name, str) else None, refs


def team_links(paths):
    """({lead path: [(name, teammate path)]}, teammate paths, orphans) over the given transcripts. A file whose
    records carry another session's teamName is a teammate, never a session. Its lead is the file whose id
    starts with that id8, else the file whose tool results name the team (a lead that went on in a file with
    another id, which never carries teamName). A teammate with neither is an orphan: counted, never listed."""
    info = {p: team_info(p) for p in paths}
    base = os.path.basename
    mates = {p for p in paths if info[p][0] and not base(p).startswith(info[p][0])}
    by8 = defaultdict(list)
    for p in paths:
        if p not in mates:
            by8[base(p)[:8]].append(p)
    links, orphans = defaultdict(list), 0
    for p in paths:
        if p not in mates:
            continue
        team, name, _ = info[p]
        # Two leads may share an id8: the one that carries the team (its own teamName, or the team named in its
        # tool results) wins, then the one in the teammate's folder.
        carries = lambda q: info[q][0] == team or team in info[q][2]
        lead = max(by8.get(team, []), key=lambda q: (carries(q), os.path.dirname(q) == os.path.dirname(p)), default=None)
        lead = lead or next((q for q in paths if q not in mates and team in info[q][2]), None)
        if lead:
            links[lead].append((name or base(p)[:8], p))
        else:
            orphans += 1
    return links, mates, orphans


def find_teammates(cfg, worktrees, path):
    """[(name, path)] of a transcript's teammates, by team_links over its own folder and this repository's
    folders (a teammate may sit in another worktree's folder, its lead in a newer file)."""
    files = [p for p, _ in covered_files([(os.path.dirname(path), None), *project_dirs(cfg, worktrees[0], worktrees[1:])])]
    links, _, _ = team_links(files if path in files else [path, *files])
    return links.get(path, [])


LIVE_MINUTES = 30  # a session whose last record is newer than this is still running: left for the next run


def git_worktrees():
    """Paths of `git worktree list`, the primary checkout first; [cwd] outside a repository."""
    try:
        wt = subprocess.run(["git", "worktree", "list", "--porcelain"], capture_output=True, text=True, check=False)
    except OSError:
        return [os.getcwd()]
    paths = [ln[len("worktree "):] for ln in wt.stdout.splitlines() if ln.startswith("worktree ")]
    return paths if wt.returncode == 0 and paths else [os.getcwd()]


def kit_config(primary):
    """.agent-kit/config.json with config.local.json merged over it: objects merge key by key, arrays replace.
    reflect.extraSessionPaths counts only from config.local.json: the paths are this machine's (user decision)."""
    def merge(a, b):
        if not (isinstance(a, dict) and isinstance(b, dict)):
            return b
        out = dict(a)
        for k, v in b.items():
            out[k] = merge(a.get(k), v)
        return out
    conf = {}
    for name in ("config.json", "config.local.json"):
        data = read_json(os.path.join(primary, ".agent-kit", name))
        if data is None:
            continue
        if name == "config.json" and isinstance(data.get("reflect"), dict):
            data = dict(data, reflect={k: v for k, v in data["reflect"].items() if k != "extraSessionPaths"})
        conf = merge(conf, data)
    return conf


def under(path, root):
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def project_dirs(cfg, primary, worktrees=(), conf=None, read=()):
    """[(folder, accept)]: this repository's transcript folders, the current checkout's first, so a moved
    repository's byte-identical copies lose to them. accept(id, first cwd, folder name) confirms that a session
    of a folder matched by prefix or by a hashed long name is this repository's: a slug maps "/" and "-" alike,
    so a sibling `<repo>-x` shares the prefix. A session counts when its first cwd is a live worktree or under
    the checkout (its subfolders, worktrees.root inside it, removed worktrees too), or when it was copied in with
    a moved repository (its cwd names another folder and ends in this folder's path below the checkout).
    None takes every session. The folders: the primary checkout and the live worktrees, each with its
    subfolders; for a worktrees.root outside the primary (shared by other repositories) only ids already read
    (`read`); each reflect.extraSessionPaths entry with its subfolders."""
    conf = kit_config(primary) if conf is None else conf
    root = obj(conf.get("worktrees")).get("root")
    root = root if isinstance(root, str) and root.strip() else ".claude/worktrees"
    extra = obj(conf.get("reflect")).get("extraSessionPaths")
    extra = [os.path.realpath(os.path.expanduser(e)) for e in extra if isinstance(e, str) and e.strip()] if isinstance(extra, list) else []
    base = os.path.join(cfg, "projects")
    names = sorted(os.listdir(base)) if os.path.isdir(base) else []
    live = {os.path.normpath(p) for p in [primary, *worktrees]}
    out = []

    def started_in(cwd, n):  # Claude Code would name folder n for a session started at cwd
        s = slug(cwd)
        return s == n or (len(s) > SLUG_MAX and n.startswith(s[:SLUG_MAX] + "-"))

    def moved_in(cwd, n, p):  # cwd names another folder and ends in n's path below p: a moved repository's copy
        rest = n[len(slug(p)):]
        return not started_in(cwd, n) and any(slug(cwd[i:]) == rest for i in range(len(cwd)) if cwd[i] == os.sep)

    def exact(p):
        s = slug(p)
        out.extend((os.path.join(base, n), None) for n in names if n == s)
        if len(s) > SLUG_MAX:
            accept = lambda sid, cwd, n, p=p: bool(cwd) and under(cwd, p)
            out.extend((os.path.join(base, n), accept) for n in names if n.startswith(s[:SLUG_MAX] + "-"))

    def tree(p):
        s = slug(p)
        if len(s) < SLUG_MAX:
            accept = lambda sid, cwd, n, p=p: bool(cwd) and (cwd in live or under(cwd, p) or moved_in(cwd, n, p))
            out.extend((os.path.join(base, n), accept) for n in names if n.startswith(s + "-"))

    for p in [primary, *worktrees]:
        exact(os.path.normpath(p))
    for p in [primary, *worktrees]:
        tree(os.path.normpath(p))
    r = os.path.normpath(os.path.join(primary, os.path.expanduser(root)))
    if not under(r, os.path.normpath(primary)):
        out.extend((os.path.join(base, n), lambda sid, cwd, n: sid in read) for n in names if n.startswith((slug(r) + "-")[:SLUG_MAX]))
    for p in extra:
        exact(p)
        tree(p)
    return out


def first_cwd(path):
    for rec in iter_records(path):
        c = rec.get("cwd")
        if isinstance(c, str) and c:
            return os.path.normpath(c)
    return None


def covered_files(dirs):
    """(path, folder) of each top-level transcript the folders hold that their accept takes, once per session
    id: the first folder wins."""
    out, seen = [], set()
    for d, accept in dirs:
        for p in sorted(glob.glob(os.path.join(glob.escape(d), "*.jsonl"))):
            sid = os.path.basename(p)[: -len(".jsonl")]
            if sid.startswith("agent-"):  # an old-layout subagent sidechain beside the sessions, never one
                continue
            if sid in seen or (accept and not accept(sid, first_cwd(p), os.path.basename(d))):
                continue
            seen.add(sid)
            out.append((p, d))
    return out


def scan(path):
    """(first time, last time, human messages) of a transcript, records not kept: a project's run to gigabytes."""
    first = last = None
    humans = 0
    for rec in iter_records(path):
        t = ts(rec)
        if t:
            first, last = first or t, t
        if human_text(rec) is not None:
            humans += 1
    return first, last, humans


READER_BATCH = 150000  # extract characters one reader takes; the cost estimate counts readers by it


def project_sessions(dirs, since, last, now, read=None, build=True, strict=False):
    """(rows, counts): top-level sessions of the folders, oldest first. Teammate files count under their lead
    (team_links). Skipped and counted: a session live within LIVE_MINUTES (its lead, a teammate or a subagent
    wrote then), a probe (at most one human message); counts also holds the orphan teammates. since keeps those
    that ended after it; read ({id: datetime} from an earlier deep run) drops a session read up to its last
    record and gives one that went on after it that cut as "since"; last keeps the N most recent. build: each
    row carries its extract size (False leaves 0 and builds nothing)."""
    read = read or {}
    files = covered_files(dirs)
    links, mates, orphans = team_links([p for p, _ in files])
    counts = Counter(live=0, probes=0, orphans=orphans, untimed=0)
    horizon = now - timedelta(minutes=LIVE_MINUTES)
    wrote_late = lambda f: os.path.getmtime(f) > horizon.timestamp() and (scan(f)[1] or horizon) > horizon
    cands = []
    for p, d in files:
        if p in mates:
            continue
        sid = os.path.basename(p)[: -len(".jsonl")]
        first, end, humans = scan(p)
        if end is None:  # empty, or no record with a time
            counts["untimed"] += 1
            continue
        team = links.get(p, [])
        subs = sorted(glob.glob(os.path.join(glob.escape(d), glob.escape(sid), "subagents", "**", "*.jsonl"), recursive=True))
        if end > horizon or any(wrote_late(f) for f in [*(m for _, m in team), *subs]):
            counts["live"] += 1
            continue
        if since and end <= since:
            continue
        cut = read.get(sid)
        if cut and end <= cut:
            continue
        if humans <= 1:
            counts["probes"] += 1
            continue
        cands.append((end, sid, first, p, d, team, subs, cut))
    cands.sort(key=lambda c: c[0])
    if last:
        cands = cands[-last:]
    rows = []
    for end, sid, first, p, d, team, subs, cut in cands:
        # one session at a time: its records (and each teammate's in turn) are freed before the next
        size = len(analyse(Session(p), team, subs, cut or since, (), strict=bool(cut) or strict)) if build else 0
        rows.append({"id": sid, "folder": os.path.basename(d), "first": first.isoformat(), "last": end.isoformat(),
                     "teammates": len(team), "subagents": len(subs),
                     "bytes": sum(os.path.getsize(f) for f in [p, *(m for _, m in team), *subs]), "path": p,
                     "extract": size, "since": cut.isoformat() if cut else "-"})
    return rows, counts


def reader_batches(sizes):
    """Readers a deep run starts: extracts packed in listing order into batches of at most READER_BATCH
    characters (one larger extract is a batch of its own)."""
    n, room = 0, 0
    for size in sizes:
        if n == 0 or size > room:
            n, room = n + 1, READER_BATCH
        room -= size
    return n


def read_json(path):
    """A JSON object from path, or None when the file is missing, broken or not an object (best effort:
    the /insights cache layout is not documented)."""
    try:
        with open(path) as fh:
            data = json.load(fh)
    except (OSError, ValueError, RecursionError):
        return None
    return data if isinstance(data, dict) else None


def insights_view(cfg, sid):
    """The /insights data of one session (usage-data facets and session-meta JSON, never the HTML), or ''."""
    usage = os.path.join(cfg, "usage-data")
    facet = read_json(os.path.join(usage, "facets", sid + ".json"))
    meta = read_json(os.path.join(usage, "session-meta", sid + ".json"))
    kv = lambda d: ", ".join(f"{k}={v}" for k, v in d.items()) if isinstance(d, dict) else str(d)
    lines = []
    empty = (None, "", [], {})
    for key in ("outcome", "friction_counts", "friction_detail", "brief_summary"):
        if facet and facet.get(key) not in empty:
            lines.append(f"- {key}: {short(kv(facet[key]) if key == 'friction_counts' else str(facet[key]), 600)}")
    if meta:
        nums = {k: meta[k] for k in ("tool_errors", "tool_error_categories", "user_interruptions", "user_message_count") if meta.get(k) not in empty}
        if nums:
            lines.append("- session numbers: " + short(", ".join(f"{k}={kv(v) if isinstance(v, dict) else v}" for k, v in nums.items()), 600))
    if not lines:  # no file, or only keys this extractor does not know
        return ""
    return "\n".join(["", "## /insights view (a generic model's judgement)", "", *lines]) + "\n"


def insights_status(cfg, rows):
    """(line, passed): how many listed sessions /insights saw (a non-empty session-meta or facet; stale when the
    session-meta's transcript_mtime is older than the session's last record: /insights read it before it
    ended). It passes when nothing is stale and it saw them all, or its last run (newest session-meta or facet
    file) came after the newest listed session ended: /insights skips short and old sessions, so another run
    would not cover the rest."""
    usage = os.path.join(cfg, "usage-data")
    load = lambda kind, sid: read_json(os.path.join(usage, kind, sid + ".json")) or {}
    facets, unseen, stale = 0, [], 0
    for x in rows:
        facet, meta = load("facets", x["id"]), load("session-meta", x["id"])
        facets += bool(facet)
        mtime = meta.get("transcript_mtime")
        old = isinstance(mtime, (int, float)) and mtime / 1000 < when(x["last"]).timestamp()
        stale += old
        if old or not (facet or meta):
            unseen.append(x["id"][:8])
    stamps = [os.path.getmtime(f) for kind in ("facets", "session-meta") for f in glob.glob(os.path.join(glob.escape(usage), kind, "*.json"))]
    ran = datetime.fromtimestamp(int(max(stamps))).astimezone() if stamps else None
    newest = max((when(x["last"]) for x in rows), default=None)
    gaps = ", ".join(unseen[:10]) + (f" … +{len(unseen) - 10} more" if len(unseen) > 10 else "") if unseen else "none"
    line = (f"insights: saw {len(rows) - len(unseen)} of {len(rows)} sessions (facets for {facets}) · "
            f"last /insights run {ran.isoformat() if ran else '-'} · unseen: {gaps} · stale: {stale}")
    return line, not stale and (not unseen or bool(ran and newest and ran > newest))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("transcript", nargs="?")
    ap.add_argument("--out")
    ap.add_argument("--since", help="ISO time: only analyse records at or after it")
    ap.add_argument("--after", help="ISO time: only analyse records after it (a deep run's since column)")
    ap.add_argument("--project", action="store_true", help="work on this repository's sessions (with --list)")
    ap.add_argument("--list", action="store_true", help="with --project: one tab-separated line per session")
    ap.add_argument("--last", type=int, help="with --project: the N most recent finished sessions")
    ap.add_argument("--insights-status", action="store_true", help="with --project: how many sessions /insights covers")
    ap.add_argument("--facets", action="store_true", help="append the session's /insights data to the extract")
    ap.add_argument("--state", help="with --project: the deep run's state file (relative: to the primary checkout); its read sessions are skipped")
    args = ap.parse_args()
    if args.last is not None and args.last < 1:
        ap.error("--last needs a number of sessions, 1 or more")
    if sum(x is not None for x in (args.since, args.after, args.last)) > 1:
        ap.error("--since, --after and --last exclude each other")
    if args.facets and args.project:
        ap.error("--facets belongs to one session's extract, not --project")
    if (args.list or args.last or args.insights_status) and not args.project:
        ap.error("--list, --last and --insights-status need --project")
    if args.project and args.list == args.insights_status:
        ap.error("--project needs one of --list or --insights-status")
    since = when(args.since or args.after) if args.since or args.after else None
    if (args.since or args.after) and since is None:
        ap.error(f"not an ISO time: {args.since or args.after}")
    strict = bool(args.after)

    cfg = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    wts = git_worktrees()
    if args.project:
        state = read_json(os.path.join(wts[0], args.state)) if args.state else None
        read = {}
        for sid, t in obj(obj(state).get("read")).items():
            if when(t):
                read[sid] = when(t)
        now = datetime.now().astimezone()
        rows, counts = project_sessions(project_dirs(cfg, wts[0], wts[1:], read=read), since, args.last, now, read,
                                        build=not args.insights_status, strict=strict)
        if args.insights_status:
            line, passed = insights_status(cfg, rows)
            print(line)
            sys.exit(0 if passed else 3)
        for x in rows:
            print("\t".join(str(x[k]) for k in ("id", "folder", "first", "last", "teammates", "subagents", "bytes", "path", "extract", "since")))
        ext = sum(x["extract"] for x in rows)
        print(f"sessions: {len(rows)} · bytes: {sum(x['bytes'] for x in rows)} · extract chars: {ext} · "
              f"readers: {reader_batches(x['extract'] for x in rows)} · est tokens: {ext // 4} · live skipped: {counts['live']} · "
              f"probes skipped: {counts['probes']} · orphan teammates: {counts['orphans']} · no timestamps: {counts['untimed']} · "
              f"primary: {wts[0]}")
        return
    path = args.transcript
    if path is None:
        # shortcut: the newest transcript is this session's unless a teammate wrote one later; the header names it.
        here = os.path.join(cfg, "projects", slug(os.getcwd()))
        found = sorted(glob.glob(os.path.join(glob.escape(here), "*.jsonl")), key=os.path.getmtime)
        if not found:
            sys.exit(f"no transcript in {here}: run from the session's start folder or pass the transcript path")
        path = found[-1]
    elif not path.endswith(".jsonl"):
        matches = glob.glob(os.path.join(glob.escape(cfg), "projects", "*", glob.escape(path) + "*.jsonl"))
        if not matches:
            sys.exit(f"no transcript found for {path}")
        path = matches[0]
    path = os.path.abspath(path)
    main_s = Session(path)
    sub_dir = os.path.join(os.path.dirname(path), main_s.id, "subagents")
    subagents = sorted(glob.glob(os.path.join(glob.escape(sub_dir), "**", "*.jsonl"), recursive=True))
    teammates = find_teammates(cfg, wts, path)
    # the memory dir belongs to the primary checkout (the first worktree), shared by every worktree
    header = [f"- transcript: {path}", f"- memory dir: {os.path.join(cfg, 'projects', slug(wts[0]), 'memory')}"]
    text = analyse(main_s, teammates, subagents, since, header, strict=strict)
    if args.facets:
        view = insights_view(cfg, main_s.id)
        if view:
            text = text.rstrip("\n") + "\n" + view
    if args.out:
        with open(args.out, "w") as fh:
            fh.write(text)
        print(f"wrote {args.out}: {len(text.splitlines())} lines, {len(text)} chars, teammates={len(teammates)}, subagents={len(subagents)}")
    else:
        print(text)


if __name__ == "__main__":
    main()
