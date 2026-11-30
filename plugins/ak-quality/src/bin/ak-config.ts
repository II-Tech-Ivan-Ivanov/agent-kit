// ak-config <jq-filter>: the filter over .agent-kit/config.json (config.local.json merged over it), found walking up from $PWD; nothing when absent.
// The filter is jq's language, so jq still runs it, with the same arguments the bash ak_config passed.
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as path from "node:path";
import { configDir, onPath } from "../lib.ts";

const args = process.argv.slice(2);
if (args.length !== 1) {
  process.stderr.write("usage: ak-config <jq-filter>\n");
  process.exit(2);
}
if (!onPath("jq")) {
  process.stderr.write("ak-config: jq required\n");
  process.exit(1);
}
const dir = configDir();
if (dir) {
  const base = path.join(dir, ".agent-kit", "config.json");
  const local = path.join(dir, ".agent-kit", "config.local.json");
  const bin = process.platform === "win32" ? ["-b"] : []; // jq.exe writes CRLF without it
  const jq = fs.existsSync(local) && fs.statSync(local).isFile()
    ? [...bin, "-rs", `(.[0] // {}) * (.[1] // {}) | (${args[0]}) // empty`, base, local]
    : [...bin, "-r", `(${args[0]}) // empty`, base];
  spawnSync("jq", jq, { stdio: ["ignore", "inherit", "ignore"] }); // a failing filter prints nothing, exit 0
}
