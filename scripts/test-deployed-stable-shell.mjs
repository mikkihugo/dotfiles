import assert from "node:assert/strict";
import { accessSync, constants, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { wrapperDefects } from "./lib/stable-shell-wrapper.mjs";

test("the deployed agent-shell wrapper is executable on this host", () => {
  const stable = join(homedir(), ".local/share/stable-shell/bash");
  accessSync(stable, constants.X_OK);
  const defects = wrapperDefects(readFileSync(stable, "utf8"), (path) => {
    try {
      accessSync(path, constants.X_OK);
      return true;
    } catch {
      return false;
    }
  });
  assert.deepEqual(defects, [], `${stable} is not safely executable`);
});
