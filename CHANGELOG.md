# Changelog

## v0.1.0 — 2026-02-13

Initial release.

### Features

- `check` — Validate config against schema, Discord API, agent refs, permissions, secrets
- `diff` — Compare two config files with change detection
- `apply` — Validate + apply with confirmation and auto-snapshot
- `snapshot` — Save config snapshots with metadata
- `history` — List all snapshots
- `rollback` — Restore a previous snapshot

### Validation Rules

- Schema validation for known-bad/deprecated keys
- Discord channel existence check via REST API
- Agent reference integrity (binding → agents.list)
- File permission checks (600 for config, 700 for state dir)
- Inline credential detection in auth.profiles

### Safety

- Blocks removal of >3 channels without `--force`
- Blocks configs with zero enabled channels
- Auto-snapshots before apply
- Never modifies auth-profiles.json
