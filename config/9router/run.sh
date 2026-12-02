#!/usr/bin/env bash
# Launcher shim: 9router.service WorkingDirectory points here, but the live
# gateway is the npm-installed CLI (~/.npm-global/lib/node_modules/9router,
# v0.5.112). The old source tree was quarantined 2026-11-07 as
# ~/.local/share/.9router-stale-0.5.111-20261107 after it stopped being the
# running binary on 2026-10-28.
set -euo pipefail
set -a; source ~/.config/9router/env; set +a
exec 9router --host 127.0.0.1 --port 20128 --no-browser --skip-update --log "$@"
