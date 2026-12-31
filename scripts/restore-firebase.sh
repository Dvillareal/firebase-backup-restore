#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# restore-firebase.sh
#
# Restores a backup artifact produced by backup-firebase.sh into a Firebase
# project. Restores Authentication users and (if present) the Realtime Database.
# Firestore is restored with `gcloud firestore import` from the GCS location
# recorded in the artifact.
#
# !! This WRITES to the target project. Always restore into a NON-production
#    project first and verify before restoring to production.
#
# Usage:
#   GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json \
#     ./restore-firebase.sh <backup-artifact.zip> <target-firebase-project-id>
# -----------------------------------------------------------------------------
set -euo pipefail

ARTIFACT="${1:-}"
TARGET="${2:-}"
: "${RESTORE_RTDB:=false}"          # set true to also overwrite the Realtime Database
: "${HASH_ALGO:=}"                  # auth:import hash algo if your users have passwords (e.g. SCRYPT)

if [ -z "$ARTIFACT" ] || [ -z "$TARGET" ]; then
  echo "Usage: GOOGLE_APPLICATION_CREDENTIALS=/path/to/sa.json ./restore-firebase.sh <artifact.zip> <target-project-id>"
  exit 1
fi
[ -f "$ARTIFACT" ] || { echo "ERROR: artifact '$ARTIFACT' not found."; exit 1; }
if [ -z "${GOOGLE_APPLICATION_CREDENTIALS:-}" ] || [ ! -f "$GOOGLE_APPLICATION_CREDENTIALS" ]; then
  echo "ERROR: GOOGLE_APPLICATION_CREDENTIALS must point to a valid service-account JSON file."
  exit 1
fi
command -v firebase >/dev/null 2>&1 || { echo "ERROR: firebase-tools not found."; exit 1; }

echo "You are about to RESTORE into project: $TARGET"
read -r -p "Type the project id again to confirm: " CONFIRM
[ "$CONFIRM" = "$TARGET" ] || { echo "Confirmation did not match. Aborting."; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unzip -q "$ARTIFACT" -d "$TMP"
ROOT="$(find "$TMP" -maxdepth 1 -mindepth 1 -type d | head -1)"
[ -n "$ROOT" ] || ROOT="$TMP"

# The target project is passed per-command with --project; no Firebase project
# directory is required in the working directory.

# 1) Authentication users
if [ -f "$ROOT/auth-users.json" ]; then
  echo "-- Restoring Authentication users..."
  if [ -n "$HASH_ALGO" ]; then
    firebase auth:import "$ROOT/auth-users.json" --project "$TARGET" --hash-algo "$HASH_ALGO"
  else
    firebase auth:import "$ROOT/auth-users.json" --project "$TARGET"
  fi
fi

# 2) Realtime Database (optional; overwrites target data at /)
if [ "$RESTORE_RTDB" = "true" ] && [ -f "$ROOT/rtdb.json" ]; then
  echo "-- Restoring Realtime Database (overwrites /)..."
  firebase database:set / "$ROOT/rtdb.json" --project "$TARGET" --confirm
fi

# 3) Firestore (manual step — print the command)
if [ -f "$ROOT/firestore-export-location.txt" ]; then
  LOC="$(cat "$ROOT/firestore-export-location.txt")"
  echo "-- Firestore export recorded at: $LOC"
  echo "   To import it, run:"
  echo "     gcloud firestore import \"$LOC\" --project \"$TARGET\""
fi

echo "Restore complete for project: $TARGET"
