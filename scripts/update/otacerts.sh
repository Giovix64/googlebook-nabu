#!/usr/bin/env bash
# Crea otacerts.zip con il solo certificato OTA del progetto: update_engine accetterà solo i nostri pacchetti.
# Uso: otacerts.sh <file di uscita>
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
python3 -I - "$ROOT/scripts/update/ota_cert.x509.pem" "$1" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[2], "w") as z:
    i = zipfile.ZipInfo("gbos_ota.x509.pem", (2009, 1, 1, 0, 0, 0)); i.external_attr = 0o644 << 16
    z.writestr(i, open(sys.argv[1], "rb").read())
PY
