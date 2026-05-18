#!/usr/bin/env bash
set -euo pipefail

KEY="$(security find-generic-password -a "$USER" -s "cc/gateway/litellm/master_token" -w)"
BASE="http://127.0.0.1:4000"

list_models() {
  curl -fsS -H "Authorization: Bearer ${KEY}" "${BASE}/v1/models" | jq -r '.data[]?.id // empty' | sort -u
}

probe_model() {
  local model="$1"
  local payload
  payload="$(jq -n --arg m "$model" '{model: $m, messages: [{role:"user", content:"Reply with OK"}], max_tokens: 8}')"
  local body
  body="$(curl -sS -H "Authorization: Bearer ${KEY}" -H "Content-Type: application/json" \
    -d "$payload" "${BASE}/v1/chat/completions")"
  if jq -e 'has("error")' >/dev/null <<<"$body"; then
    local msg
    msg="$(jq -r '.error.message // "unknown error"' <<<"$body")"
    echo "$msg"
    return 1
  fi
  echo "OK"
  return 0
}

MODELS=(
  "claude-deepseek-v4-flash"
  "claude-anyrouter-opus-4-7"
  "claude-anyrouter-gpt-5.4"
  "claude-drqyq-opus-4-6"
)

list_models >/tmp/ccgw-models.txt

for m in "${MODELS[@]}"; do
  if grep -qx "$m" /tmp/ccgw-models.txt; then
    if reason="$(probe_model "$m")"; then
      echo "PASS $m"
    else
      echo "FAIL $m :: $reason"
    fi
  else
    echo "MISS $m"
  fi
done

for pending in claude-anyrouter-gpt-5.3-codex claude-anyrouter-gpt-5.5 claude-drqyq-gpt-5.3-codex claude-drqyq-gpt-5.5; do
  if grep -qx "$pending" /tmp/ccgw-models.txt; then
    echo "PENDING_VISIBLE $pending"
  else
    echo "PENDING_HIDDEN $pending"
  fi
done
