import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { chmodSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import test from "node:test";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const config = readFileSync(`${root}/config/opencode/opencode.json`, "utf8");
const aiTools = readFileSync(`${root}/home/modules/ai-tools.nix`, "utf8");
const secrets = readFileSync(`${root}/secrets/api-keys.yaml`, "utf8");
const checkoutSeed = { source: "config/opencode/opencode.json", target: "~/.config/opencode/opencode.json" };

test("OpenCode Exa auth is runtime-injected from SOPS", () => {
  assert.match(config, /exaApiKey=\{env:EXA_API_KEY\}/);
  assert.doesNotMatch(config, /exaApiKey=[0-9a-f-]{20,}/i);
  assert.match(aiTools, /exa_api_key\s*=\s*\{/);
  assert.match(aiTools, /key\s*=\s*"exa\/api_key"/);
  assert.match(aiTools, /export EXA_API_KEY=/);
  assert.match(secrets, /^exa:\s*$/m);
  assert.match(secrets, /api_key:\s*ENC\[/);
});

test("activation preserves OpenCode user settings and refuses invalid JSON", (t) => {
  const temp = mkdtempSync(join(tmpdir(), "opencode-merge-"));
  t.after(() => rmSync(temp, { recursive: true, force: true }));
  const target = join(temp, "opencode.json");
  const fragment = join(temp, "mcp.json");
  const registry = join(temp, "participants.json");
  const priorCheckout = join(temp, "prior-checkout");
  const seed = join(priorCheckout, checkoutSeed.source);
  mkdirSync(join(priorCheckout, "config/opencode"), { recursive: true });
  mkdirSync(join(priorCheckout, "profiles/default"), { recursive: true });
  writeFileSync(join(priorCheckout, "profiles/default/links.json"), JSON.stringify({
    links: { [checkoutSeed.target]: checkoutSeed.source },
  }));
  const user = {
    model: "kimi-code-plan-global/k3.1-pro",
    disabled_providers: ["anthropic"],
    theme: "system",
  };
  const staleServers = ["centralcloud-mcp-gateway"];
  const servers = { ccgw: { type: "remote", url: "http://mcp-gateway.svc/mcp" } };
  const managedBoard = { type: "local", command: ["current-board"], enabled: true };
  writeFileSync(fragment, JSON.stringify({
    key: ["mcp"], servers, staleServers, preserveBoard: true, checkoutSeed,
    board: { client: "opencode", server: managedBoard },
  }));
  writeFileSync(registry, '{"clients":{"opencode":"participant"},"invalid":01}');
  const merge = () =>
    spawnSync("bash", [join(root, "home/modules/merge-client-json.sh"), target, fragment, registry], {
      encoding: "utf8",
    });
  const board = { type: "local", command: ["legacy-board"] };
  const custom = { type: "local", command: ["custom-server"] };
  writeFileSync(seed, JSON.stringify({
    ...user,
    mcp: { shared_agent_board: board, "centralcloud-mcp-gateway": {}, custom },
  }));
  chmodSync(seed, 0o444);
  const before = readFileSync(seed, "utf8");
  symlinkSync(seed, target);
  let result = merge();
  assert.equal(lstatSync(target).isSymbolicLink(), false);
  assert.ok(lstatSync(target).mode & 0o200);
  assert.equal(readFileSync(seed, "utf8"), before);
  assert.equal(result.status, 0, result.stderr);
  const merged = readFileSync(target, "utf8");
  assert.deepEqual(JSON.parse(merged), {
    ...user, mcp: { ...servers, custom, shared_agent_board: board },
  });
  result = merge();
  assert.equal(result.status, 0, result.stderr);
  assert.equal(readFileSync(target, "utf8"), merged);

  writeFileSync(registry, '{"clients":{"opencode":"participant"}}');
  result = merge();
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(readFileSync(target, "utf8")), {
    ...user, mcp: { ...servers, custom, shared_agent_board: managedBoard },
  });

  const largeInteger = "1" + "0".repeat(309) + "7";
  writeFileSync(target, '{"unowned":' + largeInteger + ',"mcp":{}}');
  result = merge();
  assert.equal(result.status, 0, result.stderr);
  const withLargeInteger = readFileSync(target, "utf8");
  assert.ok(withLargeInteger.includes(largeInteger));
  assert.deepEqual(JSON.parse(withLargeInteger).mcp, { ...servers, shared_agent_board: managedBoard });

  for (const invalid of ["{not JSON", "", "[]", "{} {}", '{"n":01}', '{"n":NaN}', '{"n":1e1000000000}', '{"n":1e-9999999999}', '{"model":"\\udc00"}']) {
    writeFileSync(target, invalid);
    result = merge();
    assert.notEqual(result.status, 0, invalid);
    assert.ok(result.stderr.includes(target), result.stderr);
    assert.equal(readFileSync(target, "utf8"), invalid);
  }
});

test("MCP activation writes through other clients' writable symlinks", (t) => {
  const temp = mkdtempSync(join(tmpdir(), "mcp-link-"));
  t.after(() => rmSync(temp, { recursive: true, force: true }));
  const linked = join(temp, "gemini-settings.json");
  const target = join(temp, "shared-settings.json");
  const fragment = join(temp, "mcp.json");
  const ccgw = { url: "http://mcp-gateway.svc/mcp" };
  writeFileSync(target, '{"theme":"user"}');
  symlinkSync(target, linked);
  writeFileSync(fragment, JSON.stringify({ key: ["mcpServers"], servers: { ccgw } }));

  const result = spawnSync("bash", [join(root, "home/modules/merge-client-json.sh"), linked, fragment], {
    encoding: "utf8",
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(lstatSync(linked).isSymbolicLink(), true);
  assert.deepEqual(JSON.parse(readFileSync(target, "utf8")), { theme: "user", mcpServers: { ccgw } });
});

test("OpenCode activation retains a custom writable symlink", (t) => {
  const temp = mkdtempSync(join(tmpdir(), "opencode-link-"));
  t.after(() => rmSync(temp, { recursive: true, force: true }));
  const linked = join(temp, "opencode.json");
  const target = join(temp, "custom", checkoutSeed.source);
  mkdirSync(join(temp, "custom/config/opencode"), { recursive: true });
  const fragment = join(temp, "mcp.json");
  const ccgw = { type: "remote", url: "http://mcp-gateway.svc/mcp" };
  writeFileSync(target, '{"model":"user"}');
  symlinkSync(target, linked);
  writeFileSync(fragment, JSON.stringify({
    key: ["mcp"], servers: { ccgw }, checkoutSeed,
  }));

  const result = spawnSync("bash", [join(root, "home/modules/merge-client-json.sh"), linked, fragment], {
    encoding: "utf8",
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(lstatSync(linked).isSymbolicLink(), true);
  assert.deepEqual(JSON.parse(readFileSync(target, "utf8")), { model: "user", mcp: { ccgw } });
});

test("Qoder activation preserves neighboring MCP policy fields", (t) => {
  const temp = mkdtempSync(join(tmpdir(), "qoder-merge-"));
  t.after(() => rmSync(temp, { recursive: true, force: true }));
  const target = join(temp, "settings.json");
  const fragment = join(temp, "mcp.json");
  const policy = { enabledProjectMcpServers: [], disabledProjectMcpServers: [] };
  writeFileSync(target, JSON.stringify({
    mcp: { custom: true, enabledProjectMcpServers: ["stale"] },
    autoMemoryEnabled: true,
  }));
  writeFileSync(fragment, JSON.stringify({
    key: ["mcpServers"], servers: { ccgw: { url: "http://mcp-gateway.svc/mcp" } },
    extra: { mcp: policy, autoMemoryEnabled: false },
  }));

  const merge = () =>
    spawnSync("bash", [join(root, "home/modules/merge-client-json.sh"), target, fragment], {
      encoding: "utf8",
    });
  const result = merge();
  assert.equal(result.status, 0, result.stderr);
  const merged = readFileSync(target, "utf8");
  assert.deepEqual(JSON.parse(merged).mcp, { ...policy, custom: true });
  assert.equal(merge().status, 0);
  assert.equal(readFileSync(target, "utf8"), merged);
});
