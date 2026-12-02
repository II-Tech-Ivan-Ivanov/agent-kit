#!/usr/bin/env python3
# Runs ak-context-audit on the synthetic fixture (session.jsonl, copied as 20 sessions) and asserts the
# schema-2 JSON keys: headroom, categories, MCP servers, skills, savings rules and plugin dedupe.
# Copy 0 alone holds the tool_addition blob (the schema cache must merge sessions) and one malformed
# attachment (it must count as a bad line); a 21st transcript starts with a compaction (no boot).
import json
import os
import re
import statistics
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "..", "..", "plugins", "ak-quality", "bin", "ak-context-audit")

with tempfile.TemporaryDirectory() as tmp:
    tmp = os.path.realpath(tmp)
    repo, cfg = os.path.join(tmp, "repo"), os.path.join(tmp, "cfg")
    os.makedirs(os.path.join(repo, ".claude", "skills", "demo-skill"))
    subprocess.run(["git", "init", "-q", repo], check=True)
    folder = os.path.join(cfg, "projects", re.sub(r"[^a-zA-Z0-9]", "-", repo))
    os.makedirs(folder)
    with open(os.path.join(HERE, "session.jsonl")) as fh:
        lines = fh.readlines()
    recs = [json.loads(x) for x in lines]
    bad = json.dumps({"type": "attachment", "version": "2.1.325", "attachment": {"type": "agent_listing_delta", "addedTypes": 5}})
    for i in range(20):
        body = [bad + "\n"] + lines if i == 0 else [x for x in lines if '"tool_addition"' not in x]
        with open(os.path.join(folder, f"00000000-0000-0000-0000-{i:012d}.jsonl"), "w") as fh:
            fh.writelines(body)
    resumed = [{"type": "system", "subtype": "compact_boundary", "version": "2.1.325", "timestamp": "2026-01-05T11:00:00.000Z",
                "compactMetadata": {"trigger": "manual", "preTokens": 1}},
               {"type": "assistant", "version": "2.1.325", "timestamp": "2026-01-05T11:00:01.000Z",
                "message": {"id": "msg_r", "model": "claude-opus-5-5", "content": [],
                            "usage": {"input_tokens": 142000, "output_tokens": 1}}}]
    with open(os.path.join(folder, "00000000-0000-0000-0000-000000000099.jsonl"), "w") as fh:
        fh.writelines(json.dumps(x) + "\n" for x in resumed)
    with open(os.path.join(cfg, "settings.json"), "w") as fh:
        json.dump({"enabledPlugins": {"toolkit@market": True}}, fh)
    os.makedirs(os.path.join(cfg, "plugins"))
    inst = os.path.join(tmp, "inst")  # the user-scope entry wins over another project's install
    with open(os.path.join(cfg, "plugins", "installed_plugins.json"), "w") as fh:
        json.dump({"plugins": {"toolkit@market": [{"scope": "user", "installPath": inst},
                                                  {"scope": "project", "projectPath": "/elsewhere", "installPath": "/x"}]}}, fh)
    env = dict(os.environ, CLAUDE_CONFIG_DIR=cfg, HOME=tmp)
    run = lambda *a: subprocess.run([sys.executable, SCRIPT, *a], cwd=repo, env=env, capture_output=True, text=True)
    r = run("--json")
    assert r.returncode == 0, r.stdout + r.stderr
    d = json.loads(r.stdout)

    assert d["schema"] == 2 and "2.9 chars/token" in d["estimate_note"]
    assert d["coverage"]["bad_lines"] == 1, d["coverage"]  # the malformed attachment, not a failed report
    assert d["coverage"]["unknown_types"] == {}, d["coverage"]  # data-flow-records (2.1.33x) carry no usage
    b = d["boot"]
    assert b["sessions"] == 20, b["sessions"]  # the transcript starting with a compaction is no boot
    assert b["median_boot_tokens"] == 5100, b["median_boot_tokens"]  # anchored after the listing, not msg_0
    assert b["usd_per_1k_boot_tokens"] > 0
    h = b["headroom"]
    assert (h["model"], h["window_tokens"], h["window_source"]) == ("opus-5-5", 400_000, "observed"), h
    assert (h["autocompact_trigger_tokens"], h["trigger_source"], h["autocompact_buffer_tokens"]) == \
        (250_000, "measured", 150_000), h
    assert h["free_before_autocompact_tokens"] == 250_000 - h["boot_tokens"]

    # Expected sizes straight from the fixture, at 2.9 chars/token.
    shape = next(x for x in recs if x["type"] == "api-request-shape")["shape"]
    att = {x["attachment"]["type"]: x for x in recs if x["type"] == "attachment"}
    delta = att["deferred_tools_delta"]
    header = len(delta["rendered"][0]["content"]) - sum(len(n) + 1 for n in delta["attachment"]["addedNames"])
    pong = len(json.dumps(next(x for x in recs if x["type"] == "api-request-blob")["message"]["content"][0]["tool"]["definition"]))
    cache = [len(json.dumps(t)) for t in shape["tools"]] + [pong] + \
        [len(json.dumps(x["definition"])) for x in delta["attachment"]["surfacedDefinitions"]]
    demo_instr = len(att["mcp_instructions_delta"]["attachment"]["addedBlocks"][0])

    cats = {c["category"]: c for c in b["categories"]}
    assert cats["system prompt"]["median_tokens"] == round(sum(len(json.dumps(x)) for x in shape["system"]) / 2.9)
    assert cats["other"]["median_tokens"] == round(header / 2.9), cats["other"]  # the deferred listing's header
    # Deferred, not loaded: ping (server median = pong), pong (measured), go (global median); read is loaded.
    assert cats["MCP tools deferred"]["tokens_if_all_loaded"] == round((2 * pong + statistics.median(cache)) / 2.9)
    assert (cats["system tools"]["count"], cats["MCP tools"]["count"]) == (3, 1), cats
    assert (cats["MCP tools deferred"]["count"], cats["system tools deferred"]["count"]) == (4, 1), cats
    assert cats["MCP tools deferred"]["state"] == "deferred" and cats["MCP tools deferred"]["if_loaded_estimated"]
    assert cats["skills"]["count"] == 2 and cats["custom agents"]["count"] == 1
    assert [c["state"] for c in b["categories"]][-2:] == ["deferred", "deferred"]

    ms = b["mcp_servers"]
    assert (ms["schemas_measured"], ms["schemas_total"]) == (2, 4), ms  # pong (tool_addition) + surfaced read
    srv = {r["server"]: r for r in ms["rows"]}
    assert set(srv) == {"demo_srv", "Notes", "kitsrv"}, srv
    assert (srv["demo_srv"]["source"], srv["demo_srv"]["calls"], srv["demo_srv"]["flag"]) == ("user/project MCP", 20, "")
    assert (srv["demo_srv"]["tools_loaded"], srv["demo_srv"]["tools_deferred"]) == (0, 2)
    assert (srv["Notes"]["source"], srv["Notes"]["flag"], srv["Notes"]["tools_loaded"]) == ("claude.ai", "unused", 1)
    assert (srv["kitsrv"]["source"], srv["kitsrv"]["plugin"]) == ("plugin toolkit", "toolkit@market")
    assert srv["Notes"]["instructions_tokens"] > 0 and srv["Notes"]["sessions_loaded"] == 20
    assert srv["demo_srv"]["tokens_if_all_loaded"] == round((demo_instr + 2 * pong) / 2.9), srv["demo_srv"]
    unloaded = sum(r["tokens_if_all_loaded"] - r["instructions_tokens"] - r["loaded_schema_tokens"] for r in ms["rows"])
    assert abs(unloaded - cats["MCP tools deferred"]["tokens_if_all_loaded"]) <= len(ms["rows"])  # tables agree

    sk = b["skills"]
    rows = {r["skill"]: r for r in sk["rows"]}
    assert (rows["demo-skill"]["source"], rows["demo-skill"]["flag"]) == ("project .claude/skills", "unused")
    assert rows["toolkit:helper"]["source"] == "plugin toolkit" and sk["tail"]["count"] == 0

    items = d["top_savings"]["by_usd"]
    by = {(x["section"], x["what"].split("'")[1]): x for x in items if "'" in x["what"]}
    assert by[("MCP servers", "Notes")]["rule"] == 9 and by[("MCP servers", "Notes")]["potential_tokens"] > 0
    assert "account-wide" in by[("MCP servers", "Notes")]["what"] and "for this project" not in by[("MCP servers", "Notes")]["what"]
    assert all(x["what"].split("'")[1] in cats for x in items if x["section"] == "Session-start context")
    assert by[("Skills", "demo-skill")]["rule"] == 2
    assert by[("Plugin usage", "toolkit@market")]["covers"] == {"skills": 1, "servers": 1}
    assert {r["plugin"]: r["install_path"] for r in d["plugin_usage"]["rows"]}["toolkit@market"] == inst
    assert ("MCP servers", "kitsrv") not in by and ("Skills", "toolkit:helper") not in by  # covered by the plugin item
    assert all("rule" in x for x in items + d["top_savings"]["by_count"])

    r = run()
    assert r.returncode == 0, r.stdout + r.stderr
    for anchor in ("Estimates from past transcripts", "## Session-start context", "## MCP servers", "## Skills",
                   "skill listing by source", "instructions by file", "All invocations", "Lower-model candidates",
                   "boot cost vs uses", "of the room before compaction", "rule 9]"):
        assert anchor in r.stdout, anchor
    assert f"  skill files: toolkit@market {inst}/skills/*/SKILL.md" in r.stdout
print("context-audit fixture: all assertions passed")
