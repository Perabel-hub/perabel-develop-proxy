#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  master) site=perabel.net; game=game.perabel.net ;;
  develop) site=develop.perabel.net; game=develop.perabel.net ;;
  *) exit 2 ;;
esac
request=(curl --fail --silent --show-error --max-time 15 --retry 3)
"${request[@]}" "https://$site/api/auth/session" |
  node -e 'const data = require("fs").readFileSync(0, "utf8"); process.exitCode = JSON.parse(data).authenticated === false ? 0 : 1'
"${request[@]}" "https://$game/socket.io/?EIO=4&transport=polling" |
  node -e 'const data = require("fs").readFileSync(0, "utf8"); const packet = JSON.parse(data.slice(1)); process.exitCode = data[0] === "0" && typeof packet.sid === "string" && packet.upgrades.includes("websocket") ? 0 : 1'
