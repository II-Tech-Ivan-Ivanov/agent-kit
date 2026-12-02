// timeout SECS cmd [args]: as coreutils timeout, run cmd; after SECS (a number, optional s/m/h/d suffix; at most
// 2147483, the longest Node timer) kill its process group and exit 124; else exit with cmd's status. 125 on bad usage, 126/127 when cmd cannot start.
import { killGroup, start, status } from "./proc.ts";

const [secs = "", cmd, ...args] = process.argv.slice(2);
const m = /^(\d+(?:\.\d+)?)([smhd]?)$/.exec(secs);
if (!m || !cmd) {
  process.stderr.write("usage: timeout SECS cmd [args]\n");
  process.exit(125);
}
const ms = Math.min(Number(m[1]) * { "": 1, s: 1, m: 60, h: 3600, d: 86400 }[m[2] as "" | "s" | "m" | "h" | "d"], 2147483) * 1000;
const c = start(cmd, args);
const t = ms > 0 ? setTimeout(() => { killGroup(c.pid); process.exit(124); }, ms) : undefined;
c.on("exit", (code, sig) => { clearTimeout(t); process.exit(status(code, sig)); });
