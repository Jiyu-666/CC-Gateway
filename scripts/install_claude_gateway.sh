#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_DIR="${HOME}/.config/claude-gateway"
BIN_DIR="${TARGET_DIR}/bin"
CFG_DIR="${TARGET_DIR}"
SETTINGS_FILE="${HOME}/.claude/settings.json"

mkdir -p "${BIN_DIR}" "${HOME}/.claude/backups"
chmod 700 "${HOME}/.config" "${TARGET_DIR}" "${BIN_DIR}" 2>/dev/null || true

copy_cfg() {
  cp "${ROOT_DIR}/config/litellm_config.yaml" "${CFG_DIR}/litellm_config.yaml"
  cp "${ROOT_DIR}/config/docker-compose.yaml" "${CFG_DIR}/docker-compose.yaml"
  chmod 600 "${CFG_DIR}/litellm_config.yaml" "${CFG_DIR}/docker-compose.yaml"
}

ensure_keychain_item() {
  local service="$1"
  local value="$2"
  security add-generic-password -a "$USER" -s "$service" -w "$value" -U >/dev/null
}

read_keychain_item() {
  local service="$1"
  security find-generic-password -a "$USER" -s "$service" -w
}

init_keychain_values() {
  local deepseek_key="${DEEPSEEK_API_KEY_INPUT:-}"
  local anyrouter_key_1="${ANYROUTER_API_KEY_1_INPUT:-}"
  local anyrouter_key_2="${ANYROUTER_API_KEY_2_INPUT:-}"
  local drqyq_key_1="${DRQYQ_API_KEY_1_INPUT:-}"

  if [[ -z "$deepseek_key" || -z "$anyrouter_key_1" || -z "$anyrouter_key_2" || -z "$drqyq_key_1" ]]; then
    echo "Missing one or more *_INPUT env vars for keys" >&2
    echo "Required: DEEPSEEK_API_KEY_INPUT ANYROUTER_API_KEY_1_INPUT ANYROUTER_API_KEY_2_INPUT DRQYQ_API_KEY_1_INPUT" >&2
    exit 2
  fi

  ensure_keychain_item "cc/provider/deepseek/api_key" "$deepseek_key"
  ensure_keychain_item "cc/provider/anyrouter/key1" "$anyrouter_key_1"
  ensure_keychain_item "cc/provider/anyrouter/key2" "$anyrouter_key_2"
  ensure_keychain_item "cc/provider/drqyq/key1" "$drqyq_key_1"

  if ! read_keychain_item "cc/gateway/litellm/master_token" >/dev/null 2>&1; then
    ensure_keychain_item "cc/gateway/litellm/master_token" "sk-gw-$(openssl rand -hex 24)"
  fi
}

write_runtime_scripts() {
  cat > "${BIN_DIR}/claude_api_key_helper.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
security find-generic-password -a "$USER" -s "cc/gateway/litellm/master_token" -w
EOS

  cat > "${BIN_DIR}/ccgw-env.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
get_secret() {
  security find-generic-password -a "$USER" -s "$1" -w
}
export DEEPSEEK_API_KEY="$(get_secret cc/provider/deepseek/api_key)"
export ANYROUTER_API_KEY_1="$(get_secret cc/provider/anyrouter/key1)"
export ANYROUTER_API_KEY_2="$(get_secret cc/provider/anyrouter/key2)"
export DRQYQ_API_KEY_1="$(get_secret cc/provider/drqyq/key1)"
export LITELLM_MASTER_KEY="$(get_secret cc/gateway/litellm/master_token)"
export DEEPSEEK_BASE_URL="https://api.deepseek.com/v1"
export ANYROUTER_BASE_URL="https://anyrouter.top/v1"
export DRQYQ_BASE_URL="https://api.drqyq.com/v1"
# Ensure upstream compatibility over HTTPS in some local environments where
# provider endpoints may fail ALPN/TLS negotiation with HTTP/2.
export LITELLM_DISABLE_HTTP2="true"
EOS

  cat > "${BIN_DIR}/ccgw-up.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
BASE="$HOME/.config/claude-gateway"
source "$BASE/bin/ccgw-env.sh"
docker compose -f "$BASE/docker-compose.yaml" up -d
EOS

  cat > "${BIN_DIR}/ccgw-down.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
BASE="$HOME/.config/claude-gateway"
source "$BASE/bin/ccgw-env.sh"
docker compose -f "$BASE/docker-compose.yaml" down
EOS

  cat > "${BIN_DIR}/ccgw-models.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
KEY="$(security find-generic-password -a "$USER" -s "cc/gateway/litellm/master_token" -w)"
curl -fsS -H "Authorization: Bearer ${KEY}" "http://127.0.0.1:4000/v1/models" | jq -r '.data[]?.id // empty' | sort -u
EOS

  cat > "${BIN_DIR}/ccm.sh" <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
if [[ $# -lt 1 ]]; then
  echo "usage: ccm <model-id> [claude-args...]" >&2
  exit 2
fi
model="$1"
shift
ANTHROPIC_MODEL="$model" claude "$@"
EOS

  # Create direct command shims so users do not depend on alias expansion.
  cat > "${BIN_DIR}/ccgw-up" <<'EOS'
#!/usr/bin/env bash
exec "$HOME/.config/claude-gateway/bin/ccgw-up.sh" "$@"
EOS

  cat > "${BIN_DIR}/ccgw-down" <<'EOS'
#!/usr/bin/env bash
exec "$HOME/.config/claude-gateway/bin/ccgw-down.sh" "$@"
EOS

  cat > "${BIN_DIR}/ccgw-models" <<'EOS'
#!/usr/bin/env bash
exec "$HOME/.config/claude-gateway/bin/ccgw-models.sh" "$@"
EOS

  cat > "${BIN_DIR}/ccm" <<'EOS'
#!/usr/bin/env bash
exec "$HOME/.config/claude-gateway/bin/ccm.sh" "$@"
EOS

  chmod 700 "${BIN_DIR}"/*.sh "${BIN_DIR}"/ccgw-up "${BIN_DIR}"/ccgw-down "${BIN_DIR}"/ccgw-models "${BIN_DIR}"/ccm
}

configure_claude_settings() {
  if [[ ! -f "${SETTINGS_FILE}" ]]; then
    echo '{}' > "${SETTINGS_FILE}"
  fi
  cp "${SETTINGS_FILE}" "${HOME}/.claude/backups/settings.json.backup.$(date +%s)"

  local tmp
  tmp="$(mktemp)"
  jq --arg helper "${BIN_DIR}/claude_api_key_helper.sh" \
    '. + {apiKeyHelper: $helper}
     | .env = ((.env // {}) + {
         "ANTHROPIC_BASE_URL": "http://127.0.0.1:4000",
         "CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY": "1"
       })' "${SETTINGS_FILE}" > "$tmp"
  mv "$tmp" "${SETTINGS_FILE}"
  chmod 600 "${SETTINGS_FILE}"
}

append_shell_aliases() {
  local zshrc="${HOME}/.zshrc"
  local marker="# >>> claude-gateway shortcuts >>>"
  if [[ ! -f "$zshrc" ]]; then
    touch "$zshrc"
  fi

  if ! grep -q "$marker" "$zshrc"; then
    cat >> "$zshrc" <<'EOS'

# >>> claude-gateway shortcuts >>>
export PATH="$HOME/.config/claude-gateway/bin:$PATH"
alias ccgw-up="$HOME/.config/claude-gateway/bin/ccgw-up.sh"
alias ccgw-down="$HOME/.config/claude-gateway/bin/ccgw-down.sh"
alias ccgw-models="$HOME/.config/claude-gateway/bin/ccgw-models.sh"
alias ccm="$HOME/.config/claude-gateway/bin/ccm.sh"
# <<< claude-gateway shortcuts <<<
EOS
  fi
}

main() {
  copy_cfg
  init_keychain_values
  write_runtime_scripts
  configure_claude_settings
  append_shell_aliases

  echo "Install complete."
  echo "Next: source ~/.zshrc && ccgw-up && ccgw-models"
}

main "$@"
