// ak-switch against a stub claude: the list reads `claude plugin configure <id> --json` for each user-scope kit plugin
// whose manifest declares userConfig and names env overrides; a save goes through --values-stdin only. Plus the
// doctor's hook-switch override line.
import { copyFileSync, existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fakeBin } from "../../scripts/lib/fakes.ts";
import { check, Doc, json, KIT, md, PATH0, pre, rm } from "./_doctor.ts";

const d = new Doc();
const { cfg, proj } = d;
// the state the old script had reached here
json(join(cfg, "settings.json"), { autoCompactEnabled: false });

const guard = d.at("guard");
const newcore = md(d.tmp, "newcore");
md(guard, ".claude-plugin");
copyFileSync(join(KIT, "plugins", "ak-guard", ".claude-plugin", "plugin.json"), join(guard, ".claude-plugin", "plugin.json"));
json(join(cfg, "plugins", "installed_plugins.json"), { plugins: {
  "ak-guard@agent-kit": [{ scope: "user", installPath: guard }], "ak-core@agent-kit": [{ scope: "user", installPath: newcore }] } });
const userConfig = JSON.parse(readFileSync(join(guard, ".claude-plugin", "plugin.json"), "utf8")).userConfig as Record<string, { default?: unknown }>;
// jq's `.default | tostring`: a string as is, anything else (a missing default is null) as JSON
const tostring = (v: unknown): string => (typeof v === "string" ? v : JSON.stringify(v ?? null));
const guardJson = d.at("guard.json");
json(guardJson, { pluginId: "ak-guard@agent-kit", schema: userConfig, configured: ["hook_careful"],
  inputs: { ...Object.fromEntries(Object.entries(userConfig).map(([k, o]) => [k, tostring(o.default)])), hook_careful: "false" } });
const claude2Log = d.at("claude2.log");
const valuesLog = d.at("values.log");
const stub2 = d.at("stub2");
fakeBin(stub2, "claude", `const fs = require("fs"), a = process.argv.slice(2).join(" ");
fs.appendFileSync(${JSON.stringify(claude2Log)}, a + "\\n");
if (a === "plugin configure ak-guard@agent-kit --json") process.stdout.write(fs.readFileSync(${JSON.stringify(guardJson)}));
else if (a === "plugin configure ak-guard@agent-kit --values-stdin") {
  fs.appendFileSync(${JSON.stringify(valuesLog)}, fs.readFileSync(0));
  console.log("Configuration saved. Restart Claude Code to apply it.");
} else process.exitCode = 1;`);
const SW = join(KIT, "plugins", "ak-discipline", "bin", "ak-switch");
const sw = (...args: string[]): string => d.exec(proj, SW, args, d.env({ HOOK_CAREFUL: undefined, PATH: pre(stub2, PATH0) }));

d.out = sw();
d.has("switch list: a value you set reads user", "hook_careful                   off  user     Careful destructive commands (ak-guard)");
d.has("switch list: an unset option reads its default", "hook_secret_notice             on   default  Secret notice on Bash output (ak-guard)");
d.has("switch list: names /config as the menu", "Change: /config");
check("switch list skips plugins without userConfig", !readFileSync(claude2Log, "utf8").includes("ak-core"), "switch list asked claude about a plugin without userConfig");
d.out = d.run();
d.has("hook switches: no override is ok", "ok  hook switches — no HOOK_* settings env value overrides a kit switch option");
json(d.p(".claude/settings.json"), { env: { HOOK_CAREFUL: "on" } });
d.out = sw();
d.has("switch list: a settings env value is named as the override", "  overridden: HOOK_CAREFUL=on in .claude/settings.json env");
d.out = d.run();
d.has("hook switches: the doctor names the env override", "warn  hook switches — switch hook_careful overridden by HOOK_CAREFUL=on in .claude/settings.json env");
d.out = sw("hook_careful", "off");
d.has("switch save: says when it applies and names the override", "hook_careful: off for every project (ak-guard@agent-kit). Applies after /reload-plugins or in the next session.");
d.has("switch save: names the env value that still wins", "Note: HOOK_CAREFUL=on in .claude/settings.json env wins over this");
const sent = existsSync(valuesLog) ? readFileSync(valuesLog, "utf8").replace(/\n+$/, "") : "";
check("switch save writes through --values-stdin", sent === '{"hook_careful":"false"}', `switch save sent: ${sent}`);
rm(d.p(".claude/settings.json"), valuesLog);
d.out = sw("hook_nope", "on");
d.has("switch save: an unknown id is refused", "ak-switch: no installed agent-kit plugin has the switch 'hook_nope'");
d.out = sw("hook_careful", "maybe");
d.has("switch save: a value other than on|off is refused", "usage: ak-switch [<id> on|off]");
check("refused switch calls save nothing", !existsSync(valuesLog), "a refused switch call still saved");
