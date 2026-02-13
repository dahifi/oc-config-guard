#!/usr/bin/env bash
set -euo pipefail

# Snapshot management for OC Config Guard

SNAPSHOT_DIR="${OC_SNAPSHOT_DIR:-${HOME}/.openclaw/config-snapshots}"

ensure_snapshot_dir() {
  mkdir -p "$SNAPSHOT_DIR"
  chmod 700 "$SNAPSHOT_DIR"
}

# Create a snapshot of a config file
create_snapshot() {
  local config_file="$1"
  local reason="${2:-manual snapshot}"

  ensure_snapshot_dir

  local timestamp
  timestamp=$(date -u +"%Y-%m-%dT%H-%M-%SZ")
  local hash
  hash=$(shasum -a 256 "$config_file" | cut -d' ' -f1)
  local user
  user=$(whoami)

  local snap_file="${SNAPSHOT_DIR}/${timestamp}.json"
  local meta_file="${SNAPSHOT_DIR}/${timestamp}.meta.json"

  cp "$config_file" "$snap_file"
  chmod 600 "$snap_file"

  jq -n \
    --arg reason "$reason" \
    --arg hash "$hash" \
    --arg user "$user" \
    --arg timestamp "$timestamp" \
    --arg source "$(realpath "$config_file")" \
    '{reason: $reason, hash: $hash, user: $user, timestamp: $timestamp, source: $source}' \
    > "$meta_file"

  echo "$timestamp"
}

# List all snapshots
list_snapshots() {
  ensure_snapshot_dir

  local snapshots
  snapshots=$(find "$SNAPSHOT_DIR" -name "*.meta.json" -type f 2>/dev/null | sort -r)

  if [[ -z "$snapshots" ]]; then
    echo "No snapshots found." >&2
    return
  fi

  echo "" >&2
  echo "=== Config Snapshots ===" >&2
  echo "" >&2

  local json_arr="[]"

  while IFS= read -r meta_file; do
    local ts reason hash
    ts=$(jq -r '.timestamp' "$meta_file")
    reason=$(jq -r '.reason' "$meta_file")
    hash=$(jq -r '.hash' "$meta_file")
    printf "  %-24s  %-40s  %.8s\n" "$ts" "$reason" "$hash" >&2
    json_arr=$(echo "$json_arr" | jq --arg ts "$ts" --arg reason "$reason" --arg hash "$hash" \
      '. + [{"id": $ts, "reason": $reason, "hash": $hash}]')
  done <<< "$snapshots"

  echo "$json_arr"
}

# Rollback to a snapshot
rollback_snapshot() {
  local snapshot_id="$1"
  local target_config="$2"

  ensure_snapshot_dir

  local snap_file="${SNAPSHOT_DIR}/${snapshot_id}.json"
  local meta_file="${SNAPSHOT_DIR}/${snapshot_id}.meta.json"

  if [[ ! -f "$snap_file" ]]; then
    echo "ERROR: Snapshot '${snapshot_id}' not found." >&2
    return 1
  fi

  # Snapshot current before rollback
  if [[ -f "$target_config" ]]; then
    local pre_rollback_id
    pre_rollback_id=$(create_snapshot "$target_config" "pre-rollback backup")
    echo "Pre-rollback snapshot: ${pre_rollback_id}" >&2
  fi

  cp "$snap_file" "$target_config"
  chmod 600 "$target_config"

  echo "Rolled back to snapshot: ${snapshot_id}" >&2
  echo "$snapshot_id"
}
