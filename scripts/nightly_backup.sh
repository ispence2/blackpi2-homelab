#!/usr/bin/env bash
# Nightly off-USB backup -> SD card. Runs as root via homelab-backup.service.
# Backs up Vaultwarden, the Immich Postgres DB, and Gracie's SQLite DB; keeps 7 days.
# Edit OWNER / USB for your Pi.
set -euo pipefail
umask 077
OWNER=pi
HOME_DIR="/home/$OWNER"
USB=/mnt/usbdata
ROOT="$HOME_DIR/homelab/backups/nightly"
DEST="$ROOT/$(date +%F)"
mkdir -p "$DEST"
chmod 700 "$ROOT" "$DEST"
log(){ echo "[$(date '+%F %T')] $*"; }

# WAL-safe online SQLite copy: sqlite_backup <src.db> <dest.db>
sqlite_backup() {
  python3 - "$1" "$2" <<'PY'
import sqlite3, sys
src = sqlite3.connect("file:%s?mode=ro" % sys.argv[1], uri=True)
dst = sqlite3.connect(sys.argv[2]); src.backup(dst); dst.close(); src.close()
PY
}

# 1) Vaultwarden: consistent SQLite snapshot + full data folder tarball
if [ -d "$USB/vaultwarden" ]; then
  if [ -f "$USB/vaultwarden/db.sqlite3" ]; then
    sqlite_backup "$USB/vaultwarden/db.sqlite3" "$DEST/vaultwarden-db.sqlite3"
    gzip -f "$DEST/vaultwarden-db.sqlite3"
  fi
  tar -czf "$DEST/vaultwarden.tar.gz" -C "$USB" vaultwarden
  log "vaultwarden ok"
else
  log "vaultwarden folder missing - skipped"
fi

# 2) Immich Postgres (logical dump; user comes from DB_USERNAME in the stack's .env)
if docker ps --format '{{.Names}}' | grep -qx immich_postgres; then
  docker exec immich_postgres pg_dumpall --clean --if-exists -U postgres | gzip > "$DEST/immich-postgres.sql.gz"
  log "immich postgres ok"
else
  log "immich_postgres not running - skipped"; exit 1
fi

# 3) Gracie SQLite (falls back to the old gabriel.db name)
GRACIE_DB=""
if [ -f "$HOME_DIR/homelab/gracie/gracie.db" ]; then
  GRACIE_DB="$HOME_DIR/homelab/gracie/gracie.db"
elif [ -f "$HOME_DIR/homelab/gabriel/gabriel.db" ]; then
  GRACIE_DB="$HOME_DIR/homelab/gabriel/gabriel.db"
fi
if [ -n "$GRACIE_DB" ]; then
  DB_NAME="$(basename "$GRACIE_DB" .db)"
  sqlite_backup "$GRACIE_DB" "$DEST/$DB_NAME.db"
  gzip -f "$DEST/$DB_NAME.db"
  log "gracie ok"
fi

chmod 600 "$DEST"/*
chown -R "$OWNER:$OWNER" "$ROOT"
# Keep 7 days
find "$ROOT" -maxdepth 1 -mindepth 1 -type d -mtime +7 -exec rm -rf {} +
ls -la "$DEST"
