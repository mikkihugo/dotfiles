#!/usr/bin/env bash
# Contract: config/9router/bin/claude-9router starts `claude` against the local
# 9router gateway with the token from ~/.config/claude-9router/env, never with
# credentials or model pins inherited from the parent session (a Remote
# Control session exports its Anthropic credentials, which override the
# 9router token and fail with 401), and maps every model alias to a 9router
# model.
#
# Falsifier: an inherited ANTHROPIC_API_KEY, CLAUDE_CODE_OAUTH_TOKEN,
# ANTHROPIC_CUSTOM_HEADERS or CLAUDE_CODE_SUBAGENT_MODEL reaches `claude`; the
# token the env file sets does not reach it; an alias maps to another model;
# or a missing env file still starts `claude`.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
wrapper="$root/config/9router/bin/claude-9router"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
failures=0

readonly FAKE_ROUTER_TOKEN="fake-9router-token"
readonly INHERITED_BOGUS_VALUE="inherited-bogus"

[[ -x "$wrapper" ]] || {
	printf 'FAIL: %s is missing or not executable\n' "$wrapper" >&2
	exit 1
}

# A stand-in `claude` that records its environment instead of calling a model.
mkdir -p "$tmp/bin" "$tmp/home/.config/claude-9router"
cat >"$tmp/bin/claude" <<'FAKE'
#!/usr/bin/env bash
env >"$CLAUDE_9ROUTER_TEST_ENV_OUT"
FAKE
chmod +x "$tmp/bin/claude"
printf 'export ANTHROPIC_AUTH_TOKEN=%s\n' "$FAKE_ROUTER_TOKEN" >"$tmp/home/.config/claude-9router/env"

run_wrapper_with_inherited_credentials() {
	env -i \
		HOME="$tmp/home" \
		PATH="$tmp/bin:/usr/bin:/bin:${PATH}" \
		CLAUDE_9ROUTER_TEST_ENV_OUT="$tmp/env.out" \
		ANTHROPIC_API_KEY="$INHERITED_BOGUS_VALUE" \
		CLAUDE_CODE_OAUTH_TOKEN="$INHERITED_BOGUS_VALUE" \
		ANTHROPIC_CUSTOM_HEADERS="x-inherited: $INHERITED_BOGUS_VALUE" \
		CLAUDE_CODE_SUBAGENT_MODEL="$INHERITED_BOGUS_VALUE" \
		"$wrapper" -p probe
}

assert_variable_absent() {
	local test_name="$1" variable="$2"
	if grep -q "^${variable}=" "$tmp/env.out"; then
		printf 'FAIL: %s: %s reached claude\n' "$test_name" "$variable" >&2
		failures=$((failures + 1))
	fi
}

assert_variable_equals() {
	local test_name="$1" variable="$2" expected="$3"
	if ! grep -qx "${variable}=${expected}" "$tmp/env.out"; then
		printf 'FAIL: %s: expected %s=%s\n' "$test_name" "$variable" "$expected" >&2
		failures=$((failures + 1))
	fi
}

run_wrapper_with_inherited_credentials

assert_variable_absent test_api_key_when_inherited_is_unset ANTHROPIC_API_KEY
assert_variable_absent test_oauth_token_when_inherited_is_unset CLAUDE_CODE_OAUTH_TOKEN
assert_variable_absent test_custom_headers_when_inherited_are_unset ANTHROPIC_CUSTOM_HEADERS
assert_variable_absent test_subagent_model_when_inherited_is_unset CLAUDE_CODE_SUBAGENT_MODEL
assert_variable_equals test_router_token_when_env_file_sets_it_reaches_claude ANTHROPIC_AUTH_TOKEN "$FAKE_ROUTER_TOKEN"
assert_variable_equals test_base_url_when_started_is_local_9router ANTHROPIC_BASE_URL "http://127.0.0.1:20128"
assert_variable_equals test_default_model_when_started_is_minimax_m4 ANTHROPIC_MODEL "MiniMax-M4"
assert_variable_equals test_sonnet_alias_when_started_is_minimax_m4 ANTHROPIC_DEFAULT_SONNET_MODEL "MiniMax-M4"
assert_variable_equals test_opus_alias_when_started_is_kimi ANTHROPIC_DEFAULT_OPUS_MODEL "kimi-k3.1-pro"
assert_variable_equals test_haiku_alias_when_started_is_minimax_flash ANTHROPIC_DEFAULT_HAIKU_MODEL "MiniMax-M3.1-Flash"
assert_variable_equals test_fable_alias_when_started_is_gpt_6_2_sol ANTHROPIC_DEFAULT_FABLE_MODEL "gpt-6.2-sol"
assert_variable_equals test_auto_compact_window_when_started_is_400000 CLAUDE_CODE_AUTO_COMPACT_WINDOW "400000"
assert_variable_equals test_nonessential_traffic_when_started_is_disabled CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC "1"

# test_start_when_env_file_missing_fails
rm -f "$tmp/env.out"
if env -i HOME="$tmp/no-home" PATH="$tmp/bin:/usr/bin:/bin:${PATH}" \
	CLAUDE_9ROUTER_TEST_ENV_OUT="$tmp/env.out" "$wrapper" -p probe 2>/dev/null ||
	[[ -e "$tmp/env.out" ]]; then
	printf 'FAIL: test_start_when_env_file_missing_fails: claude started without the env file\n' >&2
	failures=$((failures + 1))
fi

if ((failures > 0)); then
	printf '%d claude-9router test(s) failed\n' "$failures" >&2
	exit 1
fi
echo "claude-9router: all tests passed"
