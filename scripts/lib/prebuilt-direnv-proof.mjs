import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { accessSync, chmodSync, constants, existsSync, mkdirSync, mkdtempSync,
  readFileSync, readdirSync, renameSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";

function executable(name) {
  for (const dir of process.env.PATH.split(":")) {
    const file = join(dir, name);
    try {
      accessSync(file, constants.X_OK);
      if (statSync(file).isFile()) return file;
    } catch {}
  }
  throw new Error("Missing test tool: " + name);
}

const source = resolve(process.argv[2]);
const base = mkdtempSync(join(tmpdir(), "prebuilt-proof-"));
const bash = executable("bash");
const zsh = executable("zsh");
const root = join(base, "root");
const runtime = join(base, "run");
const cache = join(runtime, "agent-direnv");
const home = join(base, "home");
const bin = join(base, "bin");
const calls = join(base, "calls");
const helper = join(home, ".dotfiles/shell/bash/agent-direnv-prebuilt-apply.sh");
const loader = join(base, "loader");
const strip = join(bin, "strip");
const state = join(base, "state");
const write = (file, contents, mode) => writeFileSync(file, contents, { mode });
const read = file => readFileSync(file, "utf8");
const digest = value => createHash("sha256").update(value).digest("hex");
const clear = () => write(calls, "");
const noLocalExecution = () => read(calls) === "";
const now = () => Math.floor(Date.now() / 1000);

for (const dir of [root, cache, bin, dirname(helper)]) mkdirSync(dir, { recursive: true });
clear();
for (const tool of ["direnv", "nix", "systemctl", "sleep", "setsid"]) {
  write(join(bin, tool), "#!" + bash + "\nprintf '%s\\n' " + tool + ' >> "$SENTINEL"\nexit 1\n', 0o755);
}
write(strip, "#!" + bash + '\nif [ "${1:-}" = --validate ]; then cat >/dev/null; else cat; fi\n', 0o755);
for (const file of [".envrc", "flake.nix", "flake.lock"]) write(join(root, file), "fixture\n");
const inputs = join(root, ".agent-direnv-inputs");
const declaredInput = join(root, "input.txt");
write(inputs, "input.txt\n");
write(declaredInput, "declared fixture\n");

function rewrite(path) {
  return read(join(source, path))
    .replaceAll("/home/mhugo/code/singularity-engine", join(base, "missing-engine"))
    .replaceAll("/home/mhugo/code/jcode", root)
    .replaceAll("/srv/infra", join(base, "missing-infra"));
}
write(helper, rewrite("shell/bash/agent-direnv-prebuilt-apply.sh"));
// The legacy-consumer fixture represents a host without a managed queue.
write(loader, rewrite("shell/bash/agent-direnv-export.sh")
  .replaceAll("/run/nix-eval-queue", join(base, "no-host-queue"))
  .replace("command -v nix-eval-queue", "command -v no-host-queue-fixture"));

const env = {
  HOME: home, PATH: bin + ":" + process.env.PATH, XDG_RUNTIME_DIR: runtime, AGENT_DIRENV_STATE: state,
  SENTINEL: calls, STRIP_AGENT_DIRENV_SNAPSHOT: strip, AGENT_DIRENV_PREBUILT_ONLY: "1", TMPDIR: base,
};
const call = (script, args = [], overrides = {}) =>
  spawnSync(bash, ["--noprofile", "--norc", "-c", script, "bash", ...args], {
    cwd: root, env: { ...env, ...overrides }, encoding: "utf8",
  });
const load = () => call('. "$1"; printf "loaded=%s shell=%s path=%s\\n" "${FIXTURE_LOADED:-no}" "${IN_NIX_SHELL:-unset}" "$PATH"', [loader]);
const snapshot = out => call('. "$1"; agent_direnv_prebuilt_write_snapshot "$2" "$3"', [helper, root, out]);
const loaded = result => result.status === 0 && result.stdout.includes("loaded=yes");
const missed = result => result.status === 0 && result.stdout.includes("loaded=no shell=unset") && noLocalExecution();
const setModeAndWrite = (file, transform) => {
  chmodSync(file, 0o644);
  write(file, transform(read(file)));
  chmodSync(file, 0o444);
};

function fixture(declared = "input.txt") {
  let material = "repo:jcode\nsystem:x86_64-linux\ndevShell:default\n";
  for (const file of [".envrc", "flake.lock", "flake.nix"]) {
    material += file + ":" + digest(readFileSync(join(root, file))) + "\n";
  }
  material += "inputs:" + digest(readFileSync(inputs)) + "\ninput:" + declared + ":";
  material += digest(readFileSync(join(root, declared))) + "\nrebind:-\n";
  const key = digest(material);
  const dump = join(cache, key + ".bash");
  const metadata = join(cache, key + ".meta");
  rmSync(dump, { force: true });
  rmSync(metadata, { force: true });
  write(dump, "# agent-direnv-prebuilt repo=jcode key=" + key + " system=x86_64-linux devshell=default rebind=-\n" +
    "export FIXTURE_LOADED=yes\nexport PATH=/prebuilt/bin\n", 0o444);
  const created = now();
  write(metadata, "schema=centralcloud.agent-direnv/prebuilt\nrepo=jcode\nkey=" + key +
    "\nsystem=x86_64-linux\ndevshell=default\nrebind=-\ncreated_at=" + created + "\nexpires_at=" + (created + 7200) + "\n", 0o444);
  return [dump, metadata];
}

const failures = [];
function check(name, passed, result) {
  if (!passed) {
    failures.push(name);
    console.error(name, { status: result?.status, stdout: result?.stdout?.replaceAll(process.env.PATH, "<inherited PATH>"),
      stderr: result?.stderr?.replaceAll(process.env.PATH, "<inherited PATH>"), calls: read(calls) });
  } else console.log("PASS " + name);
}

let result = load();
check("missing prebuilt fails open without local execution", missed(result), result);
const raw = join(base, "instant-export");
write(raw, 'export DIRENV_DIR="' + root + '"\nexport FIXTURE_LOADED=yes\n');
env.__DIRENV_INSTANT_ENV_FILE = raw;
result = load();
delete env.__DIRENV_INSTANT_ENV_FILE;
check("raw instant export rejected without local execution", missed(result), result);

let [dump, metadata] = fixture();
result = load();
check("valid prebuilt and caller PATH", loaded(result) && result.stdout.includes(bin) && noLocalExecution(), result);
setModeAndWrite(metadata, text => text.replace(/expires_at=\d+/, "expires_at=1"));
clear();
result = load();
check("expired prebuilt rejected", missed(result), result);
[dump, metadata] = fixture();
setModeAndWrite(dump, () => "malformed\nexport FIXTURE_LOADED=yes\n");
clear();
result = load();
check("malformed prebuilt rejected", missed(result), result);
fixture();
write(declaredInput, "changed bytes\n");
clear();
result = load();
check("changed declared input rejected", missed(result), result);
write(declaredInput, "declared fixture\n");
fixture();

const out = join(base, "snapshot");
result = snapshot(out);
check("declared input snapshot produced", result.status === 0 && existsSync(join(out, "fingerprint")), result);
mkdirSync(state, { recursive: true });
const destination = join(state, digest(root));
if (existsSync(out)) renameSync(out, destination);
clear();
result = existsSync(destination)
  ? call('. "$1"; printf "loaded=%s\\n" "${FIXTURE_LOADED:-no}"', [loader], { AGENT_DIRENV_PREBUILT_ONLY: "0" })
  : load();
check("snapshot accepted by actual legacy consumer without local profile", loaded(result) && noLocalExecution(), result);
write(join(root, ".envrc"), "legacy changed\n");
for (const name of readdirSync(cache).filter(name => name.endsWith(".bash"))) {
  const file = join(cache, name);
  if (/^# agent-direnv-(envrc-)?root:/.test(read(file))) rmSync(file);
}
clear();
result = call('. "$1"; printf done', [loader], { AGENT_DIRENV_PREBUILT_ONLY: "0" });
check("policy off retains legacy export", read(calls).includes("direnv"), result);

const pkgs = join(base, "pkgs");
mkdirSync(join(pkgs, "bin"), { recursive: true });
for (const tool of ["sha256sum", "tail", "mktemp", "sed"]) symlinkSync(executable(tool), join(pkgs, "bin", tool));
const agent = join(base, "agent");
const agentSource = read(join(source, "home/modules/agent-direnv.nix"))
  .split('pkgs.writeShellScriptBin "direnv-agent" \'\'\n')[1].split("\n  '';")[0]
  .replaceAll("''${", "${")
  .replaceAll('${lib.optionalString prebuiltOnly "1"}', "1")
  .replaceAll("${pkgs.coreutils}", pkgs).replaceAll("${pkgs.gnused}", pkgs)
  .replaceAll("${pkgs.direnv}", join(base, "no-real-direnv"));
write(agent, agentSource);
const runAgent = () => call('source "$1" "$2"', [agent, root]);
const agentMiss = r => r.status === 75 && !r.stdout && !read(calls).includes("direnv");
clear();
result = runAgent();
check("generated agent miss nonzero empty stdout", agentMiss(result) && !read(calls).includes("sleep"), result);
write(join(root, ".envrc"), "fixture\n");
fixture();
clear();
result = runAgent();
check("generated agent valid prebuilt hit", result.status === 0 && result.stdout.includes("FIXTURE_LOADED=yes") && noLocalExecution(), result);
for (const [label, change] of [
  ["expired", () => setModeAndWrite(metadata, text => text.replace(/expires_at=\d+/, "expires_at=1"))],
  ["malformed", () => setModeAndWrite(dump, () => "malformed\n")],
  ["changed input", () => write(declaredInput, "different\n")],
]) {
  [dump, metadata] = fixture();
  change();
  clear();
  result = runAgent();
  check("generated agent rejects " + label + (label === "changed input" ? "" : " producer"), agentMiss(result), result);
}

const outside = join(base, "outside");
mkdirSync(outside);
write(join(outside, "input.txt"), "outside bytes\n");
symlinkSync(outside, join(root, "link"));
write(inputs, "link/input.txt\n");
fixture("link/input.txt");
clear();
const escaped = join(base, "escape-snapshot");
result = snapshot(escaped);
check("parent symlink escape rejected", result.status !== 0 && !existsSync(join(escaped, "env")), result);
result = load();
check("loader rejects parent symlink escape", result.stdout.includes("loaded=no") && noLocalExecution(), result);

write(inputs, "input.txt\n");
[dump] = fixture();
setModeAndWrite(dump, text => text.replace("rebind=-", "rebind=foreign"));
clear();
result = load();
check("foreign header rebind rejected by loader", result.stdout.includes("loaded=no") && noLocalExecution(), result);
const badHeader = join(base, "bad-header");
result = snapshot(badHeader);
check("foreign header rebind rejected by snapshot", result.status !== 0 && !existsSync(join(badHeader, "env")), result);
fixture();
const blocked = join(base, "blocked");
const locked = join(base, "unwritable");
write(blocked, "owned file");
mkdirSync(locked, { mode: 0o500 });
for (const [name, dir] of [["snapshot destination failure reported", blocked], ["unwritable snapshot directory rejected", locked]]) {
  result = call('. "$1"; if agent_direnv_prebuilt_write_snapshot "$2" "$3"; then printf false-success; else printf rejected; fi', [helper, root, dir]);
  check(name, result.status === 0 && result.stdout === "rejected" && !existsSync(join(dir, "env")), result);
}
clear();
result = call('. "$1"; printf "%s" "$IN_NIX_SHELL"', [loader], { IN_NIX_SHELL: "impure", DIRENV_DIR: "-" + root });
check("matching inherited shell preserved", result.stdout === "impure" && noLocalExecution(), result);
clear();
result = spawnSync(zsh, ["-f", "-c", 'PATH=$TEST_PATH; export PATH; . "$1"; printf "loaded=%s path=%s\\n" "${FIXTURE_LOADED:-no}" "$PATH"', "zsh", loader], {
  cwd: root, env: { ...env, TEST_PATH: env.PATH }, encoding: "utf8",
});
check("zsh prebuilt hit and caller PATH", loaded(result) && result.stdout.includes(bin) && noLocalExecution(), result);

[, metadata] = fixture();
const baseline = read(metadata);
for (const [label, changed] of [
  ["missing creation", baseline.replace(/created_at=\d+\n/, "")],
  ["future creation", baseline.replace(/created_at=\d+/, "created_at=" + (now() + 100))],
  ["invalid lifetime", baseline.replace(/expires_at=\d+/, "expires_at=" + (now() + 8000))],
]) {
  setModeAndWrite(metadata, () => changed);
  result = load();
  check(label + " rejected by loader", result.stdout.includes("loaded=no"), result);
  result = snapshot(join(base, "invalid-date"));
  check(label + " rejected by snapshot", result.status !== 0, result);
}
assert.deepEqual(failures, [], "Prebuilt fixture failures (" + base + ")");
chmodSync(locked, 0o700);
rmSync(base, { recursive: true, force: true });
