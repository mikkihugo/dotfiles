import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";

const root = path.resolve(import.meta.dirname, "..");

test("agent-run module is imported from home.nix", () => {
  const home = fs.readFileSync(path.join(root, "home/home.nix"), "utf8");
  assert.match(home, /\.\/modules\/agent-run\.nix/);
});

test("agentRun.wrapLaunchers option exists", () => {
  const mod = fs.readFileSync(path.join(root, "home/modules/agent-run.nix"), "utf8");
  assert.match(mod, /wrapLaunchers/);
});

test("ai-tools exec paths route through agent-run when wrap enabled", () => {
  const ai = fs.readFileSync(path.join(root, "home/modules/ai-tools.nix"), "utf8");
  assert.match(ai, /agentRunWrap = config\.agentRun\.wrapLaunchers/);
  assert.match(ai, /mkWrapAgentRun agentRunWrap/);
});

test("agent-run forwards cwd and env via systemd-run", () => {
  const lib = fs.readFileSync(path.join(root, "home/lib/agent-run.nix"), "utf8");
  assert.match(lib, /--same-dir/);
  assert.match(lib, /env -0/);
  assert.match(lib, /run_args\+=\(-E/);
  assert.match(lib, /--pty/);
  assert.match(lib, /--pipe/);
  assert.match(lib, /--wait/);
});