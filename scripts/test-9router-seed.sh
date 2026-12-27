#!/usr/bin/env bash
# Test scripts/9router-seed against a fake curl (no network, no live gateway).
#
# Covers: missing entries are created, a PUT happens only on a real diff
# (kind null vs absent and model order are normalised), nothing is ever
# deleted, the token never appears in argv (it is read from stdin), and
# --dry-run writes nothing.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
seed="$root/scripts/9router-seed"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail=0
check() { # check DESC COMMAND...
	local d=$1
	shift
	if "$@"; then echo "ok   $d"; else
		echo "FAIL $d" >&2
		fail=1
	fi
}

mkdir -p "$tmp/bin" "$tmp/home/auth"
printf 'machine-xyz\n' >"$tmp/home/machine-id"
printf 'secret-abc\n' >"$tmp/home/auth/cli-secret"
expected_token="$(printf '%s' 'machine-xyz9r-cli-authsecret-abc' | sha256sum | cut -c1-16)"

# Fake curl: logs argv and the stdin config, serves fixtures, honours -o / -w.
cat >"$tmp/bin/curl" <<'SHIM'
#!/usr/bin/env bash
out="" method=GET url="" cfg=0 data=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
	case ${args[i]} in
	-o | --output) out=${args[++i]} ;;
	-X) method=${args[++i]} ;;
	--config) cfg=1; i++ ;;
	--data-binary) data=${args[++i]#@} ;;
	--write-out | --max-time | -H) i++ ;;
	http*) url=${args[i]} ;;
	esac
done
{
	printf 'ARGV %s\n' "$*"
	if [ "$cfg" = 1 ]; then sed 's/^/STDIN /'; fi
} >>"$FAKE_LOG"
path=${url#http://127.0.0.1:20128}
printf '%s %s\n' "$method" "$path" >>"$FAKE_REQS"
[ -n "$data" ] && { printf 'BODY %s\n' "$(cat "$data")" >>"$FAKE_REQS"; }
body='{}'
case "$method $path" in
"GET /api/models/custom") body=$(cat "$FAKE_DIR/models.json") ;;
"GET /api/combos") body=$(cat "$FAKE_DIR/combos.json") ;;
esac
if [ -n "$out" ]; then printf '%s' "$body" >"$out"; fi
printf '200'
SHIM
chmod +x "$tmp/bin/curl"

cat >"$tmp/declared.json" <<'JSON'
{
  "customModels": [
    {"providerAlias": "muse", "id": "m-new", "type": "llm", "name": "m-new"},
    {"providerAlias": "muse", "id": "m-old", "type": "llm", "name": "m-old"}
  ],
  "combos": [
    {"name": "missing", "kind": null, "models": ["a/x"]},
    {"name": "same-null-kind", "kind": null, "models": ["a/1", "b/2"]},
    {"name": "diff-order", "kind": null, "models": ["a/1", "b/2"]},
    {"name": "diff-kind", "kind": "webSearch", "models": ["s"]}
  ]
}
JSON
cat >"$tmp/models.json" <<'JSON'
{"models": [{"providerAlias": "muse", "id": "m-old", "type": "llm", "name": "m-old"},
            {"providerAlias": "gone", "id": "extra", "type": "llm", "name": "extra"}]}
JSON
cat >"$tmp/combos.json" <<'JSON'
{"combos": [
  {"id": "id-same", "name": "same-null-kind", "models": ["a/1", "b/2"]},
  {"id": "id-order", "name": "diff-order", "kind": null, "models": ["b/2", "a/1"]},
  {"id": "id-kind", "name": "diff-kind", "kind": null, "models": ["s"]},
  {"id": "id-extra", "name": "live-only", "kind": null, "models": ["z"]}
]}
JSON

run() { # run [args]
	: >"$tmp/log"
	: >"$tmp/reqs"
	PATH="$tmp/bin:$PATH" FAKE_DIR="$tmp" FAKE_LOG="$tmp/log" FAKE_REQS="$tmp/reqs" \
		NINEROUTER_HOME="$tmp/home" NINEROUTER_SEED_WAIT=2 \
		bash "$seed" --declared "$tmp/declared.json" "$@" >"$tmp/stdout" 2>&1
}

run
check "exit 0" test -s "$tmp/stdout"
check "creates missing custom model" grep -qx 'POST /api/models/custom' "$tmp/reqs"
check "custom model body is the missing one" grep -q 'BODY {.*"id":"m-new"' "$tmp/reqs"
check "existing custom model not re-posted" bash -c "! grep -q 'BODY.*m-old' '$tmp/reqs'"
check "creates missing combo" grep -qx 'POST /api/combos' "$tmp/reqs"
check "PUT on order diff" grep -qx 'PUT /api/combos/id-order' "$tmp/reqs"
check "PUT on kind diff" grep -qx 'PUT /api/combos/id-kind' "$tmp/reqs"
check "no PUT when only kind null vs absent" bash -c "! grep -q 'id-same' '$tmp/reqs'"
check "exactly 2 PUTs" test "$(grep -c '^PUT ' "$tmp/reqs")" = 2
check "never deletes" bash -c "! grep -q '^DELETE ' '$tmp/reqs'"
check "never touches the DB import route" bash -c "! grep -q 'settings/database' '$tmp/reqs'"
check "token not in any argv" bash -c "! grep '^ARGV' '$tmp/log' | grep -q '$expected_token'"
check "token not in output" bash -c "! grep -q '$expected_token' '$tmp/stdout'"
check "token passed on stdin config" grep -q "STDIN header = \"x-9r-cli-token: $expected_token\"" "$tmp/log"

# Dry run: same diff output, zero writes.
run --dry-run
check "dry-run reports pending changes" grep -q 'dry-run: 4 change' "$tmp/stdout"
check "dry-run issues only GETs" bash -c "! grep -E '^(POST|PUT|DELETE) ' '$tmp/reqs'"

# Converged state: nothing to do.
cat >"$tmp/models.json" <<'JSON'
{"models": [{"providerAlias": "muse", "id": "m-new", "type": "llm", "name": "m-new"},
            {"providerAlias": "muse", "id": "m-old", "type": "llm", "name": "m-old"}]}
JSON
cat >"$tmp/combos.json" <<'JSON'
{"combos": [
  {"id": "1", "name": "missing", "kind": null, "models": ["a/x"]},
  {"id": "2", "name": "same-null-kind", "models": ["a/1", "b/2"]},
  {"id": "3", "name": "diff-order", "kind": null, "models": ["a/1", "b/2"]},
  {"id": "4", "name": "diff-kind", "kind": "webSearch", "models": ["s"]}
]}
JSON
run
check "converged: no writes at all" bash -c "! grep -E '^(POST|PUT|DELETE) ' '$tmp/reqs'"

# The repository declaration routes each current Claude model to its own cc provider.
for model in claude-opus-5-6 claude-sonnet-5-6; do
	check "declared combo $model routes to cc/$model" jq -e --arg m "$model" '.combos[] | select(.name == $m) | .models == ["cc/" + $m]' "$root/config/9router/declared.json"
done

[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
