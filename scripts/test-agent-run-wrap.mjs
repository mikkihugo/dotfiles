import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";

const root = path.resolve(import.meta.dirname, "..");

test("agent-run module is imported from home.nix", () => {
  const home = fs.readFileSync(path.join(root, "home/home.nix"), "utf8");
  assert.match(home, /\.\/modules\/agent-run\.nix/);
});

test("ai-tools exec paths route through agent-run", () => {
  const ai = fs.readFileSync(path.join(root, "home/modules/ai-tools.nix"), "utf8");
  assert.match(ai, /agentRunLib\.wrapAgentRun/);
  assert.match(ai, /agentRunLib\.wrapExecVar/);
  assert.match(ai, /codexEntrypoint/);
});

test("agent-run defines agents.slice", () => {
  const mod = fs.readFileSync(path.join(root, "home/modules/agent-run.nix"), "utf8");
  assert.match(mod, /systemd\.user\.slices\.agents/);
});