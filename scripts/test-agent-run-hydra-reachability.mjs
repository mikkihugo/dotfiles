import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";

const root = path.resolve(import.meta.dirname, "..");

const flake = fs.readFileSync(path.join(root, "flake.nix"), "utf8");

test("checks.x86_64-linux register agent-run derivations", () => {
  assert.match(flake, /agent-run-vm = import \.\/nix\/tests\/agent-run-vm\.nix/);
  assert.match(
    flake,
    /agent-run-vm-killmode-falsifier[\s\S]*import \.\/nix\/tests\/agent-run-vm-killmode-falsifier\.nix/,
  );
  assert.match(flake, /agent-run-wrap[\s\S]*test-agent-run-wrap\.mjs/);
});

test("hydraJobs inherit checks (KVM VM tests build on Hydra, not on max-jobs=0 hosts)", () => {
  const hydraBlock = flake.match(/hydraJobs = lib\.genAttrs \["x86_64-linux"\][\s\S]*?};/);
  assert.ok(hydraBlock, "hydraJobs block");
  assert.match(hydraBlock[0], /checks = checks\.\$\{system\}/);
});

test("killmode-negative stays out of checks (manual expected-fail package)", () => {
  assert.match(flake, /agent-run-vm-killmode-negative/);
  const checksOptional = flake.match(
    /lib\.optionalAttrs \(sys == "x86_64-linux"\) \{[\s\S]*?agent-cli-path/,
  );
  assert.ok(checksOptional, "x86_64-linux checks block");
  assert.doesNotMatch(checksOptional[0], /killmode-negative/);
});

test("Hydra job attrs (build on fleet via scripts/org2nix.sh, not go2nix/crate2nix)", () => {
  const org2nix = fs.readFileSync(path.join(root, "scripts/org2nix.sh"), "utf8");
  assert.match(org2nix, /flake[\s\S]*build/);
  assert.match(flake, /agent-run-wrap/);
  assert.match(flake, /agent-run-vm-killmode-falsifier/);
});