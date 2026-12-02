// Runs `claude plugin eval <args>` from the folder that holds plugins/ (the eval target `.`) with the PATH the agent
// needs. The eval session (Claude Code 2.1.334) puts no plugin bin/ on its Bash PATH, so the agent finds only what it
// inherits: started from a session that enables the kit, those are the installed copies, whose src/ the eval sandbox
// cannot read (ERR_MODULE_NOT_FOUND). So every plugin bin folder leaves PATH and ./plugins/*/bin goes first. The eval
// sandbox lets the agent read a PATH folder, but a plugin's src/ only when the case loads that plugin, so only the
// loaded plugins' bins run (the no-plugin arm gets ERR_MODULE_NOT_FOUND, as before).
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync } from "node:fs";
import path from "node:path";

const isPluginBin = (d: string) => existsSync(path.join(d, "..", ".claude-plugin", "plugin.json"));
const own = readdirSync("plugins").map((p) => path.resolve("plugins", p, "bin")).filter(existsSync);
const rest = (process.env.PATH ?? "").split(path.delimiter).filter((d) => d && !isPluginBin(d));
const r = spawnSync("claude", ["plugin", "eval", ...process.argv.slice(2)], {
  stdio: "inherit",
  env: { ...process.env, PATH: [...own, ...rest].join(path.delimiter) },
});
if (r.error) console.error(r.error.message);
process.exit(r.status ?? 1);
