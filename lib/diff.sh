#!/usr/bin/env bash
set -euo pipefail

# Config diff logic for OC Config Guard

# Source validate.sh for result helpers
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Diff two config files and report changes
diff_configs() {
  local old_file="$1"
  local new_file="$2"
  local force="${3:-false}"

  if [[ ! -f "$old_file" ]]; then
    echo "ERROR: Old config not found: ${old_file}" >&2
    return 1
  fi
  if [[ ! -f "$new_file" ]]; then
    echo "ERROR: New config not found: ${new_file}" >&2
    return 1
  fi

  echo "" >&2
  echo "=== OC Config Guard — Diff Report ===" >&2

  local old_config new_config
  old_config=$(cat "$old_file")
  new_config=$(cat "$new_file")

  # Channel diff
  echo "" >&2
  echo "CHANNELS:" >&2

  local old_channels new_channels
  old_channels=$(echo "$old_config" | jq -r '[.channels.discord.guilds // {} | to_entries[] | .value.channels // {} | keys[]] | sort | .[]' 2>/dev/null || true)
  new_channels=$(echo "$new_config" | jq -r '[.channels.discord.guilds // {} | to_entries[] | .value.channels // {} | keys[]] | sort | .[]' 2>/dev/null || true)

  local removed_channels=()
  local added_channels=()

  # Find removed channels
  while IFS= read -r ch; do
    [[ -z "$ch" ]] && continue
    if ! echo "$new_channels" | grep -qx "$ch"; then
      removed_channels+=("$ch")
      echo "  ⚠️  REMOVED: ${ch}" >&2
    fi
  done <<< "$old_channels"

  # Find added channels
  while IFS= read -r ch; do
    [[ -z "$ch" ]] && continue
    if ! echo "$old_channels" | grep -qx "$ch"; then
      added_channels+=("$ch")
      echo "  ✅ ADDED: ${ch}" >&2
    fi
  done <<< "$new_channels"

  if [[ ${#removed_channels[@]} -eq 0 && ${#added_channels[@]} -eq 0 ]]; then
    echo "  No channel changes" >&2
  fi

  # Safety: block removal of >3 channels without --force
  if [[ ${#removed_channels[@]} -gt 3 && "$force" != "true" ]]; then
    echo "" >&2
    echo "🔴 BLOCKED: Removing ${#removed_channels[@]} channels at once (max 3 without --force)" >&2
    return 2
  fi

  # Safety: check for zero enabled channels
  local new_enabled
  new_enabled=$(echo "$new_config" | jq '[.channels.discord.guilds // {} | to_entries[] | .value.channels // {} | to_entries[] | select(.value.allow == true)] | length' 2>/dev/null || echo "0")
  if [[ "$new_enabled" -eq 0 ]]; then
    echo "" >&2
    echo "🔴 BLOCKED: New config has zero enabled channels" >&2
    return 3
  fi

  # Agent diff
  echo "" >&2
  echo "AGENTS:" >&2

  local old_agents new_agents
  old_agents=$(echo "$old_config" | jq -r '.agents.list[]?.id // empty' 2>/dev/null | sort || true)
  new_agents=$(echo "$new_config" | jq -r '.agents.list[]?.id // empty' 2>/dev/null | sort || true)

  local agent_changes=0
  while IFS= read -r agent; do
    [[ -z "$agent" ]] && continue
    if ! echo "$new_agents" | grep -qx "$agent"; then
      echo "  ⚠️  REMOVED agent: ${agent}" >&2
      agent_changes=1
    fi
  done <<< "$old_agents"

  while IFS= read -r agent; do
    [[ -z "$agent" ]] && continue
    if ! echo "$old_agents" | grep -qx "$agent"; then
      echo "  ✅ ADDED agent: ${agent}" >&2
      agent_changes=1
    fi
  done <<< "$new_agents"

  if [[ "$agent_changes" -eq 0 ]]; then
    echo "  No agent changes" >&2
  fi

  # Model diff
  echo "" >&2
  echo "MODELS:" >&2
  local old_model new_model
  old_model=$(echo "$old_config" | jq -r '.agents.defaults.model.primary // "unset"' 2>/dev/null || echo "unset")
  new_model=$(echo "$new_config" | jq -r '.agents.defaults.model.primary // "unset"' 2>/dev/null || echo "unset")
  if [[ "$old_model" != "$new_model" ]]; then
    echo "  ⚠️  Model changed: ${old_model} → ${new_model}" >&2
  else
    echo "  No model changes" >&2
  fi

  # JSON output
  jq -n \
    --argjson removed "$(printf '%s\n' "${removed_channels[@]:-}" | jq -R . | jq -s .)" \
    --argjson added "$(printf '%s\n' "${added_channels[@]:-}" | jq -R . | jq -s .)" \
    --arg old_model "$old_model" \
    --arg new_model "$new_model" \
    '{channels: {removed: $removed, added: $added}, model: {old: $old_model, new: $new_model}}'
}
