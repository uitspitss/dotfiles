#!/usr/bin/env node
// Runs the Codex plugin's `adversarial-review` with a reasoning effort.
// The companion script accepts --effort only for `task`, so this keeps a patched
// copy of the installed plugin (per version and effort) and runs the review from it.
//
// Usage: node codex-review.mjs <none|minimal|low|medium|high|xhigh> [adversarial-review args...]

import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const EFFORTS = ["none", "minimal", "low", "medium", "high", "xhigh"];
const [effort, ...reviewArgs] = process.argv.slice(2);
if (!EFFORTS.includes(effort)) {
  console.error(`Unsupported effort "${effort}". Use one of: ${EFFORTS.join(", ")}.`);
  process.exit(2);
}

const pluginRoot = path.join(os.homedir(), ".claude/plugins/cache/openai-codex/codex");
const versions = fs.existsSync(pluginRoot)
  ? fs.readdirSync(pluginRoot).filter((v) => fs.existsSync(path.join(pluginRoot, v, "scripts/codex-companion.mjs")))
  : [];
if (versions.length === 0) {
  console.error("Codex plugin not found. Run /codex:setup.");
  process.exit(1);
}
const version = versions.sort((a, b) => a.localeCompare(b, undefined, { numeric: true })).at(-1);

// Persistent copy: the companion may start a broker from its own directory, so it must outlive this run.
const copyDir = path.join(os.homedir(), ".cache/codex-pr", `${version}-${effort}`);
const companion = path.join(copyDir, "scripts/codex-companion.mjs");
const marker = `effort: ${JSON.stringify(effort)}, // codex-pr`;

if (!fs.existsSync(companion) || !fs.readFileSync(companion, "utf8").includes(marker)) {
  fs.rmSync(copyDir, { recursive: true, force: true });
  fs.cpSync(path.join(pluginRoot, version), copyDir, { recursive: true });

  // The adversarial review's runAppServerTurn call; runAppServerTurn already forwards `effort` to turn/start.
  const anchor = 'sandbox: "read-only",\n    outputSchema: readOutputSchema(REVIEW_SCHEMA),';
  const source = fs.readFileSync(companion, "utf8");
  if (source.split(anchor).length !== 2) {
    fs.rmSync(copyDir, { recursive: true, force: true });
    console.error(`Codex plugin ${version} changed; update the patch anchor in ${import.meta.filename}.`);
    process.exit(1);
  }
  fs.writeFileSync(companion, source.replace(anchor, `${anchor}\n    ${marker}`));
}

const result = spawnSync(process.execPath, [companion, "adversarial-review", ...reviewArgs], { stdio: "inherit" });
process.exit(result.status ?? 1);
