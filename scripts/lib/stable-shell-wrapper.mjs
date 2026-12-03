// Returns the reasons `text` is not a safely executable wrapper. Pure over the
// text plus an executable-file predicate, so it is exercised by the fixtures
// below whether or not a deployed wrapper exists on this host.
export function wrapperDefects(text, isExecutable) {
  const defects = [];
  const [shebang = ""] = text.split("\n", 1);
  if (!shebang.startsWith("#!")) {
    defects.push("no shebang");
  } else {
    const interp = shebang.slice(2).trim().split(/\s+/)[0] ?? "";
    if (!interp.startsWith("/")) defects.push(`relative interpreter: ${interp}`);
    else if (!isExecutable(interp)) defects.push(`interpreter not executable: ${interp}`);
  }
  // The final exec hands off to the real bash; a relative target re-enters the
  // wrapper through PATH instead of leaving it.
  const execLine = text
    .split("\n")
    .filter((l) => /^\s*exec\s/.test(l))
    .pop();
  if (!execLine) defects.push("no exec line");
  else {
    const target = (execLine.match(/^\s*exec\s+"?([^"\s]+)"?/) ?? [])[1] ?? "";
    if (!target.startsWith("/")) defects.push(`relative exec target: ${target}`);
  }
  return defects;
}
