import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";

// Compare exact decimal values without converting jq's decimal literals to doubles.
function canonicalDecimal(literal) {
  const match = /^(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$/.exec(literal);
  if (!match) return null;
  const [, sign, whole, fraction = "", exponent = "0"] = match;
  const digits = (whole + fraction).replace(/^0+/, "");
  if (!digits) return "0";
  const significant = digits.replace(/0+$/, "");
  const scale = BigInt(exponent) + BigInt(digits.length - significant.length - fraction.length);
  return sign + significant + "e" + scale;
}

function jqPreservesNumber(literal) {
  const result = spawnSync("jq", ["-ce", "."], { input: literal, encoding: "utf8" });
  return result.status === 0 && canonicalDecimal(literal) === canonicalDecimal(result.stdout.trim());
}

// jq accepts extensions to JSON and can rewrite unpaired surrogate escapes.
// Reject lossy inputs before either mutable JSON writer invokes jq.
const decoder = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });
JSON.parse(decoder.decode(readFileSync(process.argv[2])), (key, value, context) => {
  if (!key.isWellFormed() || (typeof value === "string" && !value.isWellFormed())) {
    throw new Error("JSON contains an unpaired surrogate");
  }
  if (typeof value === "number") {
    const significand = context.source.split(/[eE]/, 1)[0];
    const outsideDoubleRange = !Number.isFinite(value) || (value === 0 && /[1-9]/.test(significand));
    if (outsideDoubleRange && !jqPreservesNumber(context.source)) {
      throw new Error("JSON number is outside the supported numeric range");
    }
  }
  return value;
});
