#!/usr/bin/env bash
set -euo pipefail

# Validation functions for OC Config Guard

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCHEMA_RULES="${SCRIPT_DIR}/schema-rules.json"

# Counters
PASS_COUNT=0
WARN_COUNT=0
ERROR_COUNT=0
JSON_RESULTS="[]"

add_result() {
  local category="$1" severity="$2" message="$3"
  case "$severity" in
    pass)  ((PASS_COUNT++)) || true ;;
    warn)  ((WARN_COUNT++)) || true ;;
    error) ((ERROR_COUNT++)) || true ;;
  esac
  JSON_RESULTS=$(echo "$JSON_RESULTS" | jq --arg cat "$category" --arg sev "$severity" --arg msg "$message" \
    '. + [{"category": $cat, "severity": $sev, "message": $msg}]')
}

print_result() {
  local severity="$1" message="$2"
  case "$severity" in
    pass)  echo "  ✅ ${message}" >&2 ;;
    warn)  echo "  ⚠️  ${message}" >&2 ;;
    error) echo "  🔴 ${message}" >&2 ;;
  esac
}

# Check for known-bad/deprecated keys
validate_schema() {
  local config_file="$1"
  local config
  config=$(cat "$config_file")
  local found_bad=0

  echo "" >&2
  echo "SCHEMA:" >&2

  # Check each deprecated key
  local keys
  keys=$(jq -r '.deprecated_keys[].path' "$SCHEMA_RULES")
  while IFS= read -r key_path; do
    local jq_path
    jq_path=$(echo "$key_path" | sed 's/\././g')
    # Convert dot notation to jq path
    local jq_expr=""
    IFS='.' read -ra parts <<< "$key_path"
    for part in "${parts[@]}"; do
      jq_expr="${jq_expr}.${part}"
    done

    local val
    val=$(echo "$config" | jq -r "${jq_expr} // empty" 2>/dev/null || true)
    if [[ -n "$val" ]]; then
      local msg
      msg=$(jq -r --arg p "$key_path" '.deprecated_keys[] | select(.path == $p) | .message' "$SCHEMA_RULES")
      print_result "error" "$msg"
      add_result "schema" "error" "$msg"
      found_bad=1
    fi
  done <<< "$keys"

  # Check auth.profiles for type field
  local auth_types
  auth_types=$(echo "$config" | jq -r '.auth.profiles // {} | to_entries[] | select(.value.type != null) | .key' 2>/dev/null || true)
  if [[ -n "$auth_types" ]]; then
    local msg="auth.profiles contains 'type' field — belongs in auth-profiles.json"
    print_result "warn" "$msg"
    add_result "schema" "warn" "$msg"
    found_bad=1
  fi

  if [[ "$found_bad" -eq 0 ]]; then
    print_result "pass" "No deprecated keys found"
    add_result "schema" "pass" "No deprecated keys found"
  fi
}

# Check auth.profiles for inline credentials
validate_secrets() {
  local config_file="$1"
  local config
  config=$(cat "$config_file")

  echo "" >&2
  echo "SECRETS:" >&2

  local bad_keys
  bad_keys=$(jq -r '.auth_profile_bad_keys[]' "$SCHEMA_RULES")
  local found_secret=0

  while IFS= read -r bad_key; do
    local matches
    matches=$(echo "$config" | jq -r --arg k "$bad_key" '
      [.auth.profiles // {} | to_entries[] | select(.value[$k] != null) | .key] | .[]
    ' 2>/dev/null || true)
    if [[ -n "$matches" ]]; then
      while IFS= read -r profile; do
        local msg="auth.profiles.${profile} contains inline '${bad_key}' — move to auth-profiles.json"
        print_result "error" "$msg"
        add_result "secrets" "error" "$msg"
        found_secret=1
      done <<< "$matches"
    fi
  done <<< "$bad_keys"

  # Check auth.profiles.*.mode
  local bad_modes
  bad_modes=$(echo "$config" | jq -r '
    .auth.profiles // {} | to_entries[] | select(.value.mode != null and .value.mode != "token") | "\(.key): mode=\(.value.mode)"
  ' 2>/dev/null || true)
  if [[ -n "$bad_modes" ]]; then
    while IFS= read -r line; do
      local msg="auth.profiles.${line} — mode must be \"token\" (not \"api_key\")"
      print_result "warn" "$msg"
      add_result "secrets" "warn" "$msg"
      found_secret=1
    done <<< "$bad_modes"
  fi

  if [[ "$found_secret" -eq 0 ]]; then
    print_result "pass" "No inline credentials found"
    add_result "secrets" "pass" "No inline credentials found"
  fi
}

# Check agent references
validate_agents() {
  local config_file="$1"
  local config
  config=$(cat "$config_file")

  echo "" >&2
  echo "AGENTS:" >&2

  # Get all agent IDs from agents.list
  local agent_ids
  agent_ids=$(echo "$config" | jq -r '.agents.list[]?.id // empty' 2>/dev/null || true)

  # Get all agentId references from channel bindings
  local referenced_agents
  referenced_agents=$(echo "$config" | jq -r '
    [.channels.discord.guilds // {} | to_entries[] | .value.channels // {} | to_entries[] | .value.agentId // empty] | unique | .[]
  ' 2>/dev/null || true)

  if [[ -z "$referenced_agents" ]]; then
    print_result "pass" "No agent bindings to check"
    add_result "agents" "pass" "No agent bindings to check"
    return
  fi

  while IFS= read -r agent_ref; do
    if echo "$agent_ids" | grep -qx "$agent_ref"; then
      print_result "pass" "${agent_ref} — defined in agents.list"
      add_result "agents" "pass" "${agent_ref} — defined in agents.list"
    else
      print_result "warn" "${agent_ref} — referenced in binding, not in agents.list"
      add_result "agents" "warn" "${agent_ref} — referenced in binding, not in agents.list"
    fi
  done <<< "$referenced_agents"
}

# Check file permissions
validate_permissions() {
  local config_file="$1"

  echo "" >&2
  echo "PERMISSIONS:" >&2

  # Check config file mode
  local file_mode
  if [[ "$(uname)" == "Darwin" ]]; then
    file_mode=$(stat -f "%Lp" "$config_file" 2>/dev/null || echo "unknown")
  else
    file_mode=$(stat -c "%a" "$config_file" 2>/dev/null || echo "unknown")
  fi

  if [[ "$file_mode" == "600" ]]; then
    print_result "pass" "$(basename "$config_file") — mode 600"
    add_result "permissions" "pass" "$(basename "$config_file") — mode 600"
  else
    print_result "warn" "$(basename "$config_file") — mode ${file_mode}, should be 600"
    add_result "permissions" "warn" "$(basename "$config_file") — mode ${file_mode}, should be 600"
  fi

  # Check state dir
  local config_dir
  config_dir=$(dirname "$config_file")
  local state_dir="${config_dir}/state"
  if [[ -d "$state_dir" ]]; then
    local dir_mode
    if [[ "$(uname)" == "Darwin" ]]; then
      dir_mode=$(stat -f "%Lp" "$state_dir" 2>/dev/null || echo "unknown")
    else
      dir_mode=$(stat -c "%a" "$state_dir" 2>/dev/null || echo "unknown")
    fi

    if [[ "$dir_mode" == "700" ]]; then
      print_result "pass" "state dir — mode 700"
      add_result "permissions" "pass" "state dir — mode 700"
    else
      print_result "warn" "state dir — mode ${dir_mode}, should be 700"
      add_result "permissions" "warn" "state dir — mode ${dir_mode}, should be 700"
    fi
  fi
}

# Print summary
print_summary() {
  echo "" >&2
  echo "Summary: ${PASS_COUNT} pass, ${WARN_COUNT} warn, ${ERROR_COUNT} error" >&2
}

get_json_results() {
  echo "$JSON_RESULTS" | jq '{results: ., summary: {pass: '"$PASS_COUNT"', warn: '"$WARN_COUNT"', error: '"$ERROR_COUNT"'}}'
}

reset_counters() {
  PASS_COUNT=0
  WARN_COUNT=0
  ERROR_COUNT=0
  JSON_RESULTS="[]"
}
