#!/usr/bin/env bash
# Fixture test for the Muse Code config in config/muse and rules/muse.
# Checks: settings.json keeps schema_version in permissions and has no top-level
# plugins/timezone/runtime_capabilities; the rules file carries the owner rules;
# the wrapper passes args through, adds --yolo, classifies exits, and resumes the
# same session. No network, no model calls.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$here/..
settings=$root/config/muse/settings.json
rules=$root/rules/muse/muse-swarm.md
wrapper=$root/config/muse/bin/muse-wrapper
fail=0
ok() { printf 'ok   %s\n' "$1"; }
bad() {
	printf 'FAIL %s\n' "$1"
	fail=1
}
chk() { # chk <name> <command...>
	local name=$1
	shift
	if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}

# --- settings.json ---
chk "settings: permissions.schema_version is 1" jq -e '.permissions.schema_version == 1' "$settings"
chk "settings: default_profile is :auto-review" jq -e '.permissions.default_profile == ":auto-review"' "$settings"
chk "settings: no top-level plugins" jq -e 'has("plugins") | not' "$settings"
chk "settings: no timezone" jq -e 'has("timezone") | not' "$settings"
chk "settings: runtime_capabilities present" jq -e 'has("runtime_capabilities")' "$settings"
chk "settings: no auth material" jq -e '[paths(scalars) | map(tostring) | join(".")] | map(test("auth|token|key|secret"; "i")) | any | not' "$settings"
chk "settings: provider_retry max_retries within Muse limit 31" jq -e '.provider_retry.max_retries <= 31' "$settings"
chk "settings: telemetry off" jq -e '.telemetry.enabled == false' "$settings"
chk "settings: local session messaging on" jq -e '.local_session_messaging.enabled == true' "$settings"

# --- rules ---
for needle in 'auth.json' '--no-verify' 'No cargo' 'devbox-eval.sh' 'No Python' 'Forgejo' 'ergo lane create' 'cc-fr-lau-0002' 'up but stuck' 'scratch' 'Source of truth' 'Outward acts gate' 'Timers and wakeups (consolidated)' 'ergo land resume' 'force merge #N' 'gpt-6.3-astra' 'Coordination v4 claim' 'never `ergo land`'; do
	chk "rules mention: $needle" grep -qF -- "$needle" "$rules"
done
chk "rules: no /tmp scratch advice" bash -c "! grep -E 'scratch.*in /tmp|use /tmp' '$rules'"
chk "rules: relayed approval never counts as yes" bash -c "! grep -F 'counts as approval' '$rules'"
chk "rules: no stale line-number references" bash -c "! grep -E 'L50/L97|governs lines' '$rules'"

# --- 9router profile ---
r9=$root/config/muse/9router/settings.json
chk "9router: schema_version 1" jq -e '.schema_version == 1' "$r9"
chk "9router: every catalog row has profile_id tbh" jq -e '.model_catalog | all(.profile_id == "tbh")' "$r9"
chk "9router: lists MiniMax-M4 and MiniMax-M3.1-Flash" jq -e '[.model_catalog[].model_id] | (index("MiniMax-M4") != null) and (index("MiniMax-M3.1-Flash") != null)' "$r9"
chk "9router: bearer from command, no key literal" jq -e '.endpoint_transport.auth == "command" and (tostring | test("sk-|Bearer [A-Za-z0-9]{8}") | not)' "$r9"
chk "9router: no top-level plugins" jq -e 'has("plugins") | not' "$r9"
chk "9router: flash agent pins MiniMax-M3.1-Flash" grep -qx 'model: MiniMax-M3.1-Flash' "$root/config/muse/9router/agents/flash.md"

# --- wrapper ---
# shellcheck source=/dev/null
source "$wrapper"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
eq() { # eq <name> <got> <want>
	if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi
}
printf 'stream error: attempt 10/10\n' >"$t/transient"
printf 'unauthorized: invalid api key\n' >"$t/auth"
printf 'unknown user permissions field\n' >"$t/config"
printf 'something odd\n' >"$t/odd"
eq "classify 0" "$(muse_classify 0 /dev/null)" "done"
eq "classify 2 usage" "$(muse_classify 2 /dev/null)" fatal
eq "classify 143" "$(muse_classify 143 /dev/null)" retry
eq "classify 130" "$(muse_classify 130 /dev/null)" retry
eq "classify 1 stream" "$(muse_classify 1 "$t/transient")" retry
eq "classify 1 auth" "$(muse_classify 1 "$t/auth")" fatal
eq "classify 1 config" "$(muse_classify 1 "$t/config")" fatal
eq "classify 1 unknown" "$(muse_classify 1 "$t/odd")" fatal
eq "backoff 1" "$(muse_backoff 1)" 5
eq "backoff 3" "$(muse_backoff 3)" 20
eq "backoff cap" "$(muse_backoff 20)" 300
eq "subcommand exec" "$(muse_first_subcommand --provider echo exec hi)" exec
eq "subcommand none" "$(muse_first_subcommand 'fix the bug')" ""
eq "subcommand sessions" "$(muse_first_subcommand sessions --json)" sessions
eq "strip prompt" "$(muse_strip_prompt --json --model m1 'do it' | tr '\n' ' ')" "--json --model m1 "
eq "strip session-id" "$(muse_strip_prompt --session-id abc 'do it' | tr '\n' ' ')" ""

# Fake real launcher: logs argv; behavior driven by $FAKE_MODE and a counter file.
cat >"$t/fake-muse" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_LOG"
n=$(($(cat "$FAKE_COUNT" 2>/dev/null || echo 0) + 1))
echo "$n" >"$FAKE_COUNT"
case $FAKE_MODE in
ok) exit 0 ;;
xdg) echo "$XDG_CONFIG_HOME $XDG_DATA_HOME" >>"$FAKE_LOG"; exit 0 ;;
flaky) if ((n == 1)); then echo "stream error: attempt 10/10" >&2; exit 143; fi; exit 0 ;;
auth) echo "unauthorized: invalid api key" >&2; exit 1 ;;
usage) exit 2 ;;
esac
EOF
chmod +x "$t/fake-muse"
export HOME=$t/home FAKE_LOG=$t/log FAKE_COUNT=$t/count MUSE_REAL=$t/fake-muse MUSE_RETRY_LOG=$t/retry.log MUSE_RETRY_BASE_SECS=0
mkdir -p "$HOME"
run() { # run <mode> <args...> ; prints exit code
	local mode=$1
	shift
	: >"$FAKE_LOG"
	rm -f "$FAKE_COUNT"
	(FAKE_MODE=$mode bash "$wrapper" "$@" >/dev/null 2>&1)
	echo $?
}
eq "tui passes --yolo and args" "$(
	run ok 'hello' >/dev/null
	cat "$FAKE_LOG"
)" "--yolo hello"
run ok sessions --json >/dev/null
eq "subcommand passthrough has no --yolo" "$(cat "$FAKE_LOG")" "sessions --json"
run ok config status --json >/dev/null
eq "config passthrough" "$(cat "$FAKE_LOG")" "config status --json"
eq "exec ok exit" "$(run ok exec --json 'task')" 0
eq "exec adds --yolo and a session id" "$(sed -E 's/[0-9a-f-]{36}/UUID/' "$FAKE_LOG")" "exec --yolo --session-id UUID --json task"
eq "exec flaky exit" "$(run flaky exec 'task')" 0
eq "exec flaky resumed twice" "$(wc -l <"$FAKE_LOG" | tr -d ' ')" 2
sid1=$(sed -n 1p "$FAKE_LOG" | grep -oE '[0-9a-f-]{36}')
sid2=$(sed -n 2p "$FAKE_LOG" | grep -oE '[0-9a-f-]{36}')
eq "exec resume keeps session id" "$sid1" "$sid2"
eq "exec retry replaces prompt" "$(sed -n 2p "$FAKE_LOG" | grep -c 'Continue the task')" 1
eq "exec auth is not retried" "$(run auth exec 'task')" 1
eq "exec auth ran once" "$(wc -l <"$FAKE_LOG" | tr -d ' ')" 1
eq "exec usage exit 2 not retried" "$(run usage exec 'task')" 2
eq "exec retry log written" "$(grep -c 'retry 1' "$MUSE_RETRY_LOG")" 1
eq "exec honours user session id" "$(
	run ok exec --session-id 11111111-1111-1111-1111-111111111111 'x' >/dev/null
	cat "$FAKE_LOG"
)" "exec --yolo --session-id 11111111-1111-1111-1111-111111111111 x"
eq "bypass passes through" "$(
	MUSE_WRAPPER_BYPASS=1 FAKE_MODE=ok bash "$wrapper" exec 'x' >/dev/null 2>&1
	tail -1 "$FAKE_LOG"
)" "exec x"

run xdg --9router hello >/dev/null
eq "--9router sets both XDG dirs" "$(tail -1 "$FAKE_LOG")" "$HOME/.config/muse-9router $HOME/.local/share/muse-9router"
eq "9router profile still gets --yolo" "$(
	run ok --9router hello >/dev/null
	cat "$FAKE_LOG"
)" "--yolo hello"
chk "9router: default model is the muse-ember-1.1 combo and is_default row matches" jq -e ".model == \"muse-ember-1.1\" and ([.model_catalog[] | select(.is_default) | .model_id] == [.model])" "$r9"
# shellcheck disable=SC2016 # jq variables, not shell
chk "9router: all muse and minimax rows present" jq -e '[.model_catalog[].model_id] as $m | ($m | length) == ($m | unique | length) and (["muse-ember-1.1","muse-ember-1.0","muse-wonder-1.0","muse-spark-1.3","muse/muse-ember-1.1","muse/muse-ember-1.0","muse/muse-wonder-1.0","MiniMax-M4","MiniMax-M3.1-Flash"] | all(. as $x | $m | index($x) != null))' "$r9"
chk "9router: m4 agent pins MiniMax-M4" grep -qx "model: MiniMax-M4" "$root/config/muse/9router/agents/m4.md"
exit "$fail"
