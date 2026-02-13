#!/usr/bin/env bash
set -euo pipefail

# Discord API helpers for OC Config Guard

DISCORD_API_BASE="https://discord.com/api/v10"

# Get bot token from env or config
get_bot_token() {
  local config_file="${1:-}"

  if [[ -n "${DISCORD_BOT_TOKEN:-}" ]]; then
    echo "$DISCORD_BOT_TOKEN"
    return
  fi

  if [[ -n "$config_file" && -f "$config_file" ]]; then
    local token
    token=$(jq -r '.auth.profiles // {} | to_entries[] | select(.value.token != null) | .value.token' "$config_file" 2>/dev/null | head -1 || true)
    if [[ -n "$token" ]]; then
      echo "$token"
      return
    fi
  fi

  echo "" >&2
  echo "ERROR: No Discord bot token found." >&2
  echo "Set DISCORD_BOT_TOKEN env var or ensure token is in config." >&2
  return 1
}

# Check if a channel exists via Discord API
check_channel() {
  local channel_id="$1"
  local token="$2"

  local response
  local http_code
  http_code=$(curl -s -o /tmp/oc-guard-channel-resp.json -w "%{http_code}" \
    -H "Authorization: Bot ${token}" \
    "${DISCORD_API_BASE}/channels/${channel_id}" 2>/dev/null || echo "000")

  if [[ "$http_code" == "200" ]]; then
    local name guild_name
    name=$(jq -r '.name // "unknown"' /tmp/oc-guard-channel-resp.json)
    guild_name=$(jq -r '.guild_id // ""' /tmp/oc-guard-channel-resp.json)
    echo "exists|#${name}|${guild_name}"
  elif [[ "$http_code" == "404" ]]; then
    echo "not_found||"
  elif [[ "$http_code" == "403" ]]; then
    echo "no_access||"
  else
    echo "error|HTTP ${http_code}|"
  fi
}

# Validate all channels in config against Discord API
validate_channels() {
  local config_file="$1"
  local token

  # Source validate.sh for result helpers if not already loaded
  if ! type add_result &>/dev/null 2>&1; then
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/validate.sh"
  fi

  echo "" >&2
  echo "CHANNELS:" >&2

  token=$(get_bot_token "$config_file" 2>/dev/null || true)
  if [[ -z "$token" ]]; then
    print_result "warn" "No Discord bot token — skipping channel validation"
    add_result "channels" "warn" "No Discord bot token — skipping channel validation"
    return
  fi

  local channel_ids
  channel_ids=$(jq -r '
    .channels.discord.guilds // {} | to_entries[] | .value.channels // {} | keys[]
  ' "$config_file" 2>/dev/null || true)

  if [[ -z "$channel_ids" ]]; then
    print_result "pass" "No channel IDs to validate"
    add_result "channels" "pass" "No channel IDs to validate"
    return
  fi

  while IFS= read -r cid; do
    local result
    result=$(check_channel "$cid" "$token")
    local status name
    status=$(echo "$result" | cut -d'|' -f1)
    name=$(echo "$result" | cut -d'|' -f2)

    case "$status" in
      exists)
        print_result "pass" "${cid} → ${name} — exists"
        add_result "channels" "pass" "${cid} → ${name} — exists"
        ;;
      not_found)
        print_result "warn" "${cid} → NOT FOUND — stale channel ID"
        add_result "channels" "warn" "${cid} → NOT FOUND — stale channel ID"
        ;;
      no_access)
        print_result "warn" "${cid} → NO ACCESS — bot lacks permission"
        add_result "channels" "warn" "${cid} → NO ACCESS — bot lacks permission"
        ;;
      *)
        print_result "warn" "${cid} → ${name} — could not verify"
        add_result "channels" "warn" "${cid} → ${name} — could not verify"
        ;;
    esac
  done <<< "$channel_ids"
}
