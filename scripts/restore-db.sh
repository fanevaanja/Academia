#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "Usage : $0 <fichier-sauvegarde.db.gz|fichier.db> [--yes]" >&2
  exit 1
fi

BACKUP_FILE="$1"
AUTO_YES="${2:-}"
SQLITE_DB_PATH="${SQLITE_DB_PATH:-data/academia.db}"

if [[ "$AUTO_YES" != "" && "$AUTO_YES" != "--yes" ]]; then
  echo "Erreur : option inconnue ($AUTO_YES)." >&2
  exit 1
fi
if [[ ! -f "$BACKUP_FILE" || ! -r "$BACKUP_FILE" ]]; then
  echo "Erreur : fichier de sauvegarde introuvable ou illisible ($BACKUP_FILE)." >&2
  exit 1
fi

if [[ "$AUTO_YES" != "--yes" ]]; then
  echo "ATTENTION : arrêtez Academia avant restauration. La base $SQLITE_DB_PATH sera remplacée par : $BACKUP_FILE"
  read -r -p "Tapez CONFIRMER pour poursuivre : " CONFIRMATION
  if [[ "$CONFIRMATION" != "CONFIRMER" ]]; then
    echo "Restauration annulée."
    exit 1
  fi
fi

mkdir -p "$(dirname "$SQLITE_DB_PATH")"
TMP_RESTORE="$(mktemp "${SQLITE_DB_PATH}.restore.XXXXXX")"
SAFE_BACKUP=""
cleanup() {
  [[ -z "$TMP_RESTORE" || ! -e "$TMP_RESTORE" ]] || rm -f "$TMP_RESTORE"
}
trap cleanup EXIT

if [[ "$BACKUP_FILE" == *.gz ]]; then
  if ! gunzip -c -- "$BACKUP_FILE" > "$TMP_RESTORE"; then
    echo "Erreur : archive gzip invalide." >&2
    exit 1
  fi
else
  cp -- "$BACKUP_FILE" "$TMP_RESTORE"
fi

# Validate the candidate before touching the live database.
python3 - "$TMP_RESTORE" <<'PY'
import sqlite3, sys
path = sys.argv[1]
try:
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True, timeout=5)
    integrity = con.execute("PRAGMA integrity_check").fetchone()
    if not integrity or integrity[0] != "ok":
        raise RuntimeError(f"integrity_check: {integrity[0] if integrity else 'no result'}")
    fk_errors = con.execute("PRAGMA foreign_key_check").fetchmany(5)
    if fk_errors:
        raise RuntimeError(f"foreign_key_check failed ({len(fk_errors)}+ rows)")
    tables = {row[0] for row in con.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    if not {"users", "school_settings"}.issubset(tables):
        raise RuntimeError("fichier SQLite non reconnu comme une base Academia")
    con.close()
except Exception as exc:
    print(f"Erreur : sauvegarde SQLite invalide : {exc}", file=sys.stderr)
    sys.exit(1)
PY

chmod 600 "$TMP_RESTORE"

# Preserve a transactionally consistent snapshot of the current database, including WAL state.
if [[ -f "$SQLITE_DB_PATH" ]]; then
  SAFE_BACKUP="${SQLITE_DB_PATH}.pre-restore.$(date -u +%Y%m%dT%H%M%SZ).bak"
  python3 - "$SQLITE_DB_PATH" "$SAFE_BACKUP" <<'PY'
import os, sqlite3, sys
source_path, backup_path = sys.argv[1:]
try:
    source = sqlite3.connect(f"file:{source_path}?mode=ro", uri=True, timeout=10)
    target = sqlite3.connect(backup_path, timeout=10)
    source.backup(target)
    result = target.execute("PRAGMA integrity_check").fetchone()
    target.close()
    source.close()
    if not result or result[0] != "ok":
        raise RuntimeError("la sauvegarde de secours n’est pas intègre")
    os.chmod(backup_path, 0o600)
except Exception as exc:
    try:
        os.unlink(backup_path)
    except FileNotFoundError:
        pass
    print(f"Erreur : impossible de créer la sauvegarde de secours : {exc}", file=sys.stderr)
    sys.exit(1)
PY
fi

# Keep replacement on the same filesystem so the final rename is atomic.
rm -f "${SQLITE_DB_PATH}-wal" "${SQLITE_DB_PATH}-shm"
mv -f -- "$TMP_RESTORE" "$SQLITE_DB_PATH"
TMP_RESTORE=""
chmod 600 "$SQLITE_DB_PATH"

if [[ -n "$SAFE_BACKUP" ]]; then
  echo "Sauvegarde de secours conservée : $SAFE_BACKUP"
fi
echo "Restauration SQLite terminée sur $SQLITE_DB_PATH (intégrité et clés étrangères vérifiées)."
