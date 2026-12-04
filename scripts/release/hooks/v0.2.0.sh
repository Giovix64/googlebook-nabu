#!/usr/bin/env bash
# v0.2.0 (vendor): servizio di aggiornamento aggiornato (versione per l'app, stato dopo il riavvio).
# Usato da rebase_google.sh tramite HOOK=...
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
[ "$2" = vendor ] && bash "$ROOT/scripts/update/install_ota.sh" "$1"
