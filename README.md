# CC-Gateway

A local multi-provider gateway toolkit for Claude Code, built on LiteLLM.

This project gives you:
- macOS Keychain-based secret storage (no plain API keys in repo files)
- One local gateway endpoint for Claude Code (`http://127.0.0.1:4000`)
- Manual, precise model switching across providers
- Validation scripts for route and model visibility checks

## Supported route layout (current)

- DeepSeek official endpoint (`https://api.deepseek.com`)
- AnyRouter primary route (`https://anyrouter.top`)
- drqyq backup route (`https://api.drqyq.com`)

Configured model groups include:
- DeepSeek: `deepseek-v4-flash`, `deepseek-v4-pro`
- Claude: `4.6`, `4.7` (mapped through AnyRouter/drqyq model IDs)
- GPT: `5.2`, `5.3-codex`, `5.4-mini`, `5.4`, `5.5`

## Quick start

1. Run installer:

```bash
DEEPSEEK_API_KEY_INPUT='sk-...'
ANYROUTER_API_KEY_1_INPUT='sk-...'
ANYROUTER_API_KEY_2_INPUT='sk-...'
DRQYQ_API_KEY_1_INPUT='sk-...'
./scripts/install_claude_gateway.sh
```

2. Reload shell and start gateway (make sure Docker Desktop is already running):

```bash
source ~/.zshrc
ccgw-up
ccgw-models
```

3. Switch model manually:

```bash
ccm claude-anyrouter-opus-4-7
ccm claude-anyrouter-gpt-5.4
ccm claude-deepseek-v4-pro
```

4. Validate routes:

```bash
./scripts/validate_routes.sh
```

`FAIL ... Empty or invalid response ...` usually means upstream returned an HTML page (not API JSON). Check `docs/README.md` section `9.6`.

## Docs

Detailed guide: [docs/README.md](docs/README.md)

## Files

- `config/litellm_config.yaml`: model routing definitions
- `config/docker-compose.yaml`: local gateway runtime
- `scripts/install_claude_gateway.sh`: one-shot installer
- `scripts/validate_routes.sh`: smoke checks for routes/models

## Security notes

- Secrets are written to macOS Keychain by installer.
- Installer updates `~/.claude/settings.json` to use local gateway and key helper.
- Keep this repo private if your provider topology itself is sensitive.
