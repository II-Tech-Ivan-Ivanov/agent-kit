#!/usr/bin/env node
// Stand-in for $ORCA_CLI_COMMAND in resolver tests: FAKE_ORCA_MODE=up|down, FAKE_ORCA_REPOS=one path per line.
if ((process.env.FAKE_ORCA_MODE || "down") !== "up") { console.error("orca is not running"); process.exit(1); }
const a = process.argv[2];
if (a === "--version") console.log("fake-orca 0.0.0");
else if (a === "repo") console.log(JSON.stringify({ result: { repos: (process.env.FAKE_ORCA_REPOS ?? "").split("\n").filter((p) => p !== "").map((path) => ({ path })) } }));
else process.exit(2);
