#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# backup-firebase.sh
#
# Connects to a Firebase project with a service account and produces a single,
# timestamped, restorable backup artifact (a .zip) containing:
#   - Firebase Authentication users (always)
#   - Realtime Database contents        (optional: BACKUP_RTDB=true)
#   - Cloud Firestore export            (optional: BACKUP_FIRESTORE=true, needs a GCS bucket)
#
# Usage:
#   GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json \
#     ./backup-firebase.sh <firebase-project-id> [output-dir]
#
# Requirements: firebase-tools (npm i -g firebase-tools), zip, and for Firestore
# export the gcloud CLI. The service account needs the relevant read/export roles.
# -----------------------------------------------------------------------------
set -euo pipefail

PROJECT="${1:-}"
OUT_DIR="${2:-./backups}"
: "${BACKUP_RTDB:=false}"
: "${BACKUP_FIRESTORE:=false}"
: "${FIRESTORE_GCS_BUCKET:=}"   # gs://your-bucket, required when BACKUP_FIRESTORE=true

if [ -z "$PROJECT" ]; then
  echo "ERROR: Firebase project id is required."
  echo "Usage: GOOGLE_APPLICATION_CREDENTIALS=/path/to/sa.json ./backup-firebase.sh <project-id> [output-dir]"
  exit 1
fi
if [ -z "${GOOGLE_APPLICATION_CREDENTIALS:-}" ] || [ ! -f "$GOOGLE_APPLICATION_CREDENTIALS" ]; then
  echo "ERROR: GOOGLE_APPLICATION_CREDENTIALS must point to a valid service-account JSON file."
  exit 1
fi
command -v firebase >/dev/null 2>&1 || { echo "ERROR: firebase-tools not found (npm i -g firebase-tools)."; exit 1; }
command -v zip >/dev/null 2>&1 || { echo "ERROR: 'zip' not found."; exit 1; }

STAMP="$(date +%Y%m%d_%H%M%S%Z)"
NAME="${PROJECT}-${STAMP}"
WORK="${OUT_DIR}/${NAME}"
mkdir -p "$WORK"

echo "=============================================================================="
echo "Firebase backup"
echo "  Project    : $PROJECT"
echo "  Output     : ${OUT_DIR}/${NAME}.zip"
echo "  Started    : $STAMP"
echo "=============================================================================="

# The project is selected per-command with --project, so no Firebase project
# directory (firebase.json/.firebaserc) is required in the working directory.

# 1) Authentication users (always)
echo "-- Exporting Authentication users..."
firebase auth:export "$WORK/auth-users.json" --format=JSON --project "$PROJECT"
[ -s "$WORK/auth-users.json" ] || { echo "ERROR: auth export produced no file."; exit 1; }

# 2) Realtime Database (optional)
if [ "$BACKUP_RTDB" = "true" ]; then
  echo "-- Exporting Realtime Database..."
  firebase database:get / --project "$PROJECT" --output "$WORK/rtdb.json"
fi

# 3) Cloud Firestore (optional; exports to a GCS bucket, then records the location)
if [ "$BACKUP_FIRESTORE" = "true" ]; then
  if [ -z "$FIRESTORE_GCS_BUCKET" ]; then
    echo "ERROR: BACKUP_FIRESTORE=true requires FIRESTORE_GCS_BUCKET=gs://your-bucket"
    exit 1
  fi
  command -v gcloud >/dev/null 2>&1 || { echo "ERROR: gcloud CLI required for Firestore export."; exit 1; }
  echo "-- Exporting Cloud Firestore to ${FIRESTORE_GCS_BUCKET}/firestore-${STAMP} ..."
  gcloud firestore export "${FIRESTORE_GCS_BUCKET}/firestore-${STAMP}" --project "$PROJECT"
  echo "${FIRESTORE_GCS_BUCKET}/firestore-${STAMP}" > "$WORK/firestore-export-location.txt"
fi

# Record a small manifest
cat > "$WORK/manifest.json" <<EOF
{
  "project": "${PROJECT}",
  "created": "${STAMP}",
  "contents": {
    "auth": true,
    "rtdb": ${BACKUP_RTDB},
    "firestore": ${BACKUP_FIRESTORE}
  }
}
EOF

# Compress and clean up the working folder
( cd "$OUT_DIR" && zip -rX "${NAME}.zip" "$NAME" >/dev/null && rm -rf "$NAME" )

echo "=============================================================================="
echo "Backup complete: ${OUT_DIR}/${NAME}.zip"
echo "  Finished   : $(date +%Y%m%d_%H%M%S%Z)"
echo "=============================================================================="
