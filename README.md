# OC Config Guard

> `terraform plan` for OpenClaw configs.

A CLI tool that validates OpenClaw configuration files before they're applied. Catches misconfigurations, stale channel IDs, orphan agent bindings, and permission issues before they cause problems.

## Quick Start

```bash
# Validate your current config
oc-config-guard check

# Validate a specific file
oc-config-guard check /path/to/openclaw.json

# Compare two configs
oc-config-guard diff old.json new.json

# Apply with validation + snapshot
oc-config-guard apply new-config.json
```

## Installation

```bash
git clone https://github.com/dahifi/oc-config-guard.git
cd oc-config-guard
# Add to PATH
export PATH="$PWD/bin:$PATH"
```

**Requirements:** `bash`, `jq`, `curl` (no OpenClaw installation needed)

## Commands

| Command | Description |
|---------|-------------|
| `check [config]` | Validate config against schema + live Discord |
| `diff <old> <new>` | Show what changed between two configs |
| `apply <new>` | Validate, diff, snapshot, then apply with confirmation |
| `snapshot [config]` | Save current config snapshot |
| `history` | List all snapshots |
| `rollback <id>` | Restore a previous snapshot |

## Options

- `--json` — Output JSON to stdout (human output goes to stderr)
- `--force` — Override safety checks
- `--config PATH` — Config file path (default: `~/.openclaw/openclaw.json`)

## Environment Variables

- `DISCORD_BOT_TOKEN` — Bot token for channel validation (recommended)
- `OC_CONFIG_PATH` — Default config file path
- `OC_SNAPSHOT_DIR` — Snapshot directory (default: `~/.openclaw/config-snapshots`)

## What It Checks

### Schema Validation

Catches known-bad keys that OpenClaw rejects:

| Bad Key | Fix |
|---------|-----|
| `meta.version` | Remove — not recognized |
| `models.default` | Use `agents.defaults.model.primary` |
| `agents.main` | Use `agents.list[]` |
| `channels.discord.requireMention` | Remove — not valid |
| `channels.discord.allowlist` | Use `guilds.<id>.channels.<id>.allow: true` |
| `auth.profiles.*.type` | Move to `auth-profiles.json` |

### Channel Existence

Verifies each channel ID in config exists via Discord REST API. Catches stale/deleted channels.

### Agent Reference Integrity

Every `agentId` in a channel binding must exist in `agents.list[].id`.

### Permission Check

- Config file should be mode `600`
- State directory should be mode `700`

### Credential Leak Detection

Warns if `auth.profiles` contains inline `token`, `apiKey`, or `secret` fields. Credentials belong in `agents/*/agent/auth-profiles.json`.

## Safety Rules

- **Channel removal limit:** Blocks removal of >3 channels without `--force`
- **Zero-channel guard:** Blocks configs that would leave zero enabled channels
- **Auto-snapshot:** Always snapshots before `apply`
- **Read-only auth:** Never modifies `auth-profiles.json`

## Snapshots

Stored in `~/.openclaw/config-snapshots/`:

```
2026-02-13T18-30-00Z.json        # config backup
2026-02-13T18-30-00Z.meta.json   # {reason, hash, user, timestamp, source}
```

## Best Practices (Learned the Hard Way)

These are encoded in the validation rules:

1. **`auth.profiles.*.mode` must be `"token"`** — not `"api_key"` despite what some docs say
2. **Credentials go in `agents/main/agent/auth-profiles.json`** — not the main config
3. **Use `DISCORD_BOT_TOKEN` env var** — don't put tokens in config files
4. **`openclaw` container user is UID 1001** — files from `docker cp` need `chown 1001:1001`
5. **Volume mounts on remote Docker hosts resolve on the remote filesystem** — use `docker cp` instead
6. **Correct allowlist format:** `channels.discord.guilds.<id>.channels.<id>.allow: true` (NOT `channels.discord.allowlist`)

## Output

Human-readable to stderr:

```
=== OC Config Guard — Validation Report ===

SCHEMA:
  ✅ No deprecated keys found

CHANNELS:
  ✅ 1184192463766831158 → #general — exists
  ⚠️  1469885568719786209 → NOT FOUND — stale channel ID

AGENTS:
  ✅ main — defined in agents.list

PERMISSIONS:
  ✅ openclaw.json — mode 600

SECRETS:
  ✅ No inline credentials found

Summary: 4 pass, 1 warn, 0 error
```

JSON to stdout with `--json`:

```json
{
  "results": [...],
  "summary": {"pass": 4, "warn": 1, "error": 0}
}
```

## License

MIT
