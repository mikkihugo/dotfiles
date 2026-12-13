#!/usr/bin/env bash
# shell/bash/otel-env.sh — export CentralCloud OTLP env for coding CLIs
#
# Prefer in-cluster otel-collector (no auth). Fall back to public
# otel-ingest.centralcloud.net with BasicAuth from OpenBao
# kv/tenants/shared/otel-ingest-client (same shape as llm-gateway-client).
#
# Sourced from shell/bash/bashrc after SOPS load. Idempotent and silent.
#
# Consumers: claude, codex, cursor-agent, droid/factory, kimi, qoder, goose,
# and any other process that honors OTEL_EXPORTER_OTLP_*.
#
# Excluded:
# - muse: excluded; it rejects non-Meta OTLP destinations and must not receive
#   our credentials. The muse() wrapper at the end of this file runs it with
#   every OTEL_* variable plus OTEL_INGEST_USER/OTEL_INGEST_PASSWORD unset.

_cc_otel_resolve() {
	local name="$1"
	if command -v "$name" >/dev/null 2>&1; then
		command -v "$name"
		return 0
	fi
	local dir
	for dir in /run/current-system/sw/bin /usr/bin /bin; do
		if [ -x "$dir/$name" ]; then
			printf '%s\n' "$dir/$name"
			return 0
		fi
	done
	return 1
}

_cc_otel_env_load() {
	# Never trace this function: it expands a Bao-fetched OTLP password and the
	# base64 Authorization header built from it, and it is invoked bare (no
	# redirection) from shell/bash/bashrc. Same rule and same zsh caveat as
	# _load_sops_secrets -- see the long note there.
	[ -n "${BASH_VERSION:-}" ] && local -
	[ -n "${ZSH_VERSION:-}" ] && setopt localoptions
	set +x

	if [ -n "${CENTRALCLOUD_OTEL_SKIP:-}" ]; then
		return 0
	fi

	# Devbox fleet ingest: prefer the OpenBao-rendered env file (see
	# opencode-otel-ingest timer + ~/.agents/host/observability-otel-devbox.md).
	# Runs before the explicit-endpoint early return so an inherited in-cluster
	# OTEL_EXPORTER_OTLP_ENDPOINT from otel-env's old probe cannot block it.
	local ingest_env="${HOME}/.config/centralcloud/otel-ingest.env"
	if [ -r "$ingest_env" ]; then
		set -a
		# shellcheck disable=SC1090
		. "$ingest_env"
		set +a
		if [ -n "${OTEL_EXPORTER_OTLP_TRACES_ENDPOINT:-}" ]; then
			export OTEL_EXPORTER_OTLP_ENDPOINT="${OTEL_EXPORTER_OTLP_TRACES_ENDPOINT%/v1/traces}"
		fi
		export OTEL_TRACES_EXPORTER=otlp
		export OTEL_METRICS_EXPORTER=otlp
		export OTEL_LOGS_EXPORTER=otlp
		export OTEL_SERVICE_NAME="${OTEL_SERVICE_NAME:-centralcloud-devbox}"
		export OTEL_RESOURCE_ATTRIBUTES="${OTEL_RESOURCE_ATTRIBUTES:-deployment.environment=prod,service.namespace=devbox}"
		export CLAUDE_CODE_ENABLE_TELEMETRY=1
		export CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1
		return 0
	fi

	# Respect an explicit operator override when no rendered ingest file exists.
	if [ -n "${OTEL_EXPORTER_OTLP_ENDPOINT:-}" ]; then
		return 0
	fi

	local curl_bin base64_bin bao_bin
	curl_bin="$(_cc_otel_resolve curl 2>/dev/null || true)"
	base64_bin="$(_cc_otel_resolve base64 2>/dev/null || true)"
	bao_bin="$(_cc_otel_resolve bao 2>/dev/null || true)"

	local collector_http="http://otel-collector.monitoring.svc.cluster.local:4318"
	local collector_grpc="http://otel-collector.monitoring.svc.cluster.local:4317"
	local public_http="https://otel-ingest.centralcloud.net"
	local endpoint="" protocol="" headers=""

	# Fast path: cluster collector HTTP (this host is usually on the mesh).
	if [ -n "$curl_bin" ] && "$curl_bin" -skS --max-time 1 -o /dev/null -w '' \
		-X POST "${collector_http}/v1/traces" \
		-H 'Content-Type: application/x-protobuf' \
		--data-binary '' >/dev/null 2>&1; then
		endpoint="$collector_http"
		protocol="http/protobuf"
	elif [ -n "$curl_bin" ] && "$curl_bin" -skS --max-time 1 -o /dev/null "${collector_grpc}" >/dev/null 2>&1; then
		endpoint="$collector_grpc"
		protocol="grpc"
	else
		# Public Edge Gateway → Envoy → Traefik BasicAuth → collector.
		local user pass
		user=""
		pass=""
		if [ -n "$bao_bin" ]; then
			user="$(
				BAO_ADDR="${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
					"$bao_bin" kv get -field=username -mount=kv tenants/shared/otel-ingest-client 2>/dev/null || true
			)"
			pass="$(
				BAO_ADDR="${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
					"$bao_bin" kv get -field=password -mount=kv tenants/shared/otel-ingest-client 2>/dev/null || true
			)"
			endpoint="$(
				BAO_ADDR="${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
					"$bao_bin" kv get -field=endpoint -mount=kv tenants/shared/otel-ingest-client 2>/dev/null || true
			)"
			protocol="$(
				BAO_ADDR="${BAO_ADDR:-http://vault-active.vault.svc.cluster.local:8200}" \
					"$bao_bin" kv get -field=protocol -mount=kv tenants/shared/otel-ingest-client 2>/dev/null || true
			)"
		fi
		endpoint="${endpoint:-$public_http}"
		protocol="${protocol:-http/protobuf}"
		if [ -n "$user" ] && [ -n "$pass" ] && [ -n "$base64_bin" ]; then
			headers="Authorization=Basic $(printf '%s:%s' "$user" "$pass" | "$base64_bin" -w0 2>/dev/null || printf '%s:%s' "$user" "$pass" | "$base64_bin")"
		fi
	fi

	[ -n "$endpoint" ] || return 0

	export OTEL_EXPORTER_OTLP_ENDPOINT="$endpoint"
	export OTEL_EXPORTER_OTLP_PROTOCOL="$protocol"
	export OTEL_TRACES_EXPORTER=otlp
	export OTEL_METRICS_EXPORTER=otlp
	export OTEL_LOGS_EXPORTER=otlp
	export OTEL_SERVICE_NAME="${OTEL_SERVICE_NAME:-centralcloud-devbox}"
	export OTEL_RESOURCE_ATTRIBUTES="${OTEL_RESOURCE_ATTRIBUTES:-deployment.environment=prod,service.namespace=devbox}"

	# Claude Code / Agent SDK
	export CLAUDE_CODE_ENABLE_TELEMETRY=1
	export CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1

	if [ -n "$headers" ]; then
		export OTEL_EXPORTER_OTLP_HEADERS="$headers"
	fi
}

_cc_otel_env_load
unset -f _cc_otel_env_load _cc_otel_resolve

# muse (Meta Muse Code CLI) only accepts Meta's own telemetry destination: it
# prints "telemetry export DISABLED" when it sees ours, and our Basic-auth
# header / ingest password must not be handed to a third-party tool anyway.
# Run it in a subshell with every OTEL_* variable and the ingest credentials
# unset. Works in bash and zsh; only variable names are listed, never values.
muse() {
	(
		for _cc_otel_var in $(
			if [ -n "${BASH_VERSION:-}" ]; then
				compgen -e
			else
				env | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p'
			fi | grep '^OTEL_'
		) OTEL_INGEST_USER OTEL_INGEST_PASSWORD; do
			unset "$_cc_otel_var"
		done
		unset _cc_otel_var
		command muse "$@"
	)
}
