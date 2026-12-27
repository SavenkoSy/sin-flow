#!/bin/bash
set -uo pipefail
exec > >(tee -a /var/log/flow-setup.log) 2>&1

browsers() {
  export PLAYWRIGHT_BROWSERS_PATH=/opt/pw-browsers
  mkdir -p /opt/flow/playwright && cd /opt/flow/playwright && npm init -y >/dev/null &&
    npm install --silent playwright && npx playwright install --with-deps chromium >/dev/null
}

if browsers; then echo "browsers: ready"; else echo "browsers: FAILED"; fi
exit 0
