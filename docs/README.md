# Claude Gateway Installer

这个目录提供 Claude Code 的本地多模型网关安装器（Keychain + LiteLLM + 本地切换命令）。

## 1) 一次性安装

在终端执行：

```bash
cd /Users/goodluck/toy/grw_literature_workflow
DEEPSEEK_API_KEY_INPUT='sk-...'
ANYROUTER_API_KEY_1_INPUT='sk-...'
ANYROUTER_API_KEY_2_INPUT='sk-...'
DRQYQ_API_KEY_1_INPUT='sk-...'
./tools/claude_gateway/scripts/install_claude_gateway.sh
```

说明：
- 密钥写入系统钥匙串，不写入仓库文件。
- 安装器会更新 `~/.claude/settings.json`：
  - `apiKeyHelper` 指向钥匙串读取脚本
  - `ANTHROPIC_BASE_URL=http://127.0.0.1:4000`
  - `CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY=1`

## 2) 启动与查看模型

```bash
source ~/.zshrc
ccgw-up
ccgw-models
```

## 3) 切换模型

```bash
ccm claude-anyrouter-opus-4-7
ccm claude-anyrouter-gpt-5.4
ccm claude-deepseek-v4-pro
```

## 4) 验证路由

```bash
./tools/claude_gateway/scripts/validate_routes.sh
```

这个验证会：
- 检查网关能列出模型
- 做 DeepSeek / AnyRouter / drqyq 最小请求
- 标记 `gpt-5.3-codex` 与 `gpt-5.5` 是否可见（不做静默改名）
