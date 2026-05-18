# CC-Gateway 详细说明书

## 1. 项目目标

CC-Gateway 是一个为 Claude Code 准备的本地多模型网关工具包，目标是：

- 用一个统一本地入口管理多家模型 API。
- 用系统钥匙串保存密钥，不把密钥写进仓库。
- 手动精确切换模型，不启用自动回退，避免不透明路由。

核心技术栈：
- LiteLLM（本地 Docker 服务）
- macOS Keychain（密钥存储）
- Claude Code `apiKeyHelper` + `ANTHROPIC_BASE_URL`

## 2. 架构概览

请求链路：

`Claude Code -> http://127.0.0.1:4000 (LiteLLM) -> AnyRouter / drqyq / DeepSeek`

其中：
- Claude Code 只连接本机网关。
- 网关根据模型名把请求转发到对应 provider。
- provider key 由网关启动脚本从钥匙串读取后注入环境变量。

## 3. 目录结构

```text
CC-Gateway/
  config/
    docker-compose.yaml
    litellm_config.yaml
  scripts/
    install_claude_gateway.sh
    validate_routes.sh
  docs/
    README.md
  README.md
```

## 4. 安装前准备

请确认：

1. macOS 可用（依赖 Keychain `security` 命令）。
2. Docker Desktop 已安装并可运行。
3. Claude Code CLI 已安装。
4. 你的 provider key 可用。

可选检查：

```bash
docker --version
docker compose version
claude --version
security -h | head -n 1
```

## 5. 一次性安装

在仓库目录执行：

```bash
DEEPSEEK_API_KEY_INPUT='sk-...'
ANYROUTER_API_KEY_1_INPUT='sk-...'
ANYROUTER_API_KEY_2_INPUT='sk-...'
DRQYQ_API_KEY_1_INPUT='sk-...'
./scripts/install_claude_gateway.sh
```

安装器做的事情：

1. 复制 `config/*` 到 `~/.config/claude-gateway/`。
2. 写入钥匙串条目：
   - `cc/provider/deepseek/api_key`
   - `cc/provider/anyrouter/key1`
   - `cc/provider/anyrouter/key2`
   - `cc/provider/drqyq/key1`
   - `cc/gateway/litellm/master_token`（若不存在则自动生成）
3. 生成运行脚本到 `~/.config/claude-gateway/bin/`。
4. 更新 `~/.claude/settings.json`：
   - `apiKeyHelper` 指向 `claude_api_key_helper.sh`
   - `ANTHROPIC_BASE_URL=http://127.0.0.1:4000`
   - `CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY=1`
5. 向 `~/.zshrc` 追加快捷命令（若不存在）：
   - `ccgw-up`
   - `ccgw-down`
   - `ccgw-models`
   - `ccm`

## 6. 日常使用

### 6.1 启动网关

```bash
source ~/.zshrc
ccgw-up
```

### 6.2 查看模型列表

```bash
ccgw-models
```

### 6.3 启动 Claude 并指定模型

```bash
ccm claude-anyrouter-opus-4-7
ccm claude-anyrouter-gpt-5.4
ccm claude-deepseek-v4-pro
```

`ccm` 本质是设置 `ANTHROPIC_MODEL=<model-id>` 后启动 `claude`。

### 6.4 关闭网关

```bash
ccgw-down
```

## 7. 模型与路由策略

当前配置逻辑：

1. DeepSeek 走官方地址。
2. AnyRouter 作为主路由。
3. drqyq 作为备用路由。
4. `gpt-5.3-codex`、`gpt-5.5` 保持显式配置，不做静默改名。

如果某模型在 provider 侧暂不可见或不可用，会在验证脚本里暴露。

## 8. 验证与验收

执行：

```bash
./scripts/validate_routes.sh
```

脚本行为：

1. 从本地网关拉取 `/v1/models`。
2. 对代表模型发最小请求。
3. 输出：
   - `PASS <model>`：可用
   - `FAIL <model>`：请求失败
   - `MISS <model>`：模型未出现在网关
   - `PENDING_VISIBLE` / `PENDING_HIDDEN`：pending 模型可见性

## 9. 故障排查

### 9.1 `ccgw-up: command not found`

原因：当前 shell 没加载到 `~/.zshrc` 中的快捷命令块。

处理：

```bash
source ~/.zshrc
```

若仍失败，直接执行绝对路径：

```bash
~/.config/claude-gateway/bin/ccgw-up.sh
```

### 9.2 `curl: (7) Failed to connect 127.0.0.1:4000`

原因：网关容器没启动。

处理：

```bash
docker ps
~/.config/claude-gateway/bin/ccgw-up.sh
docker logs claude-litellm-gateway --tail 120
```

### 9.3 `Cannot connect to the Docker daemon`

原因：Docker Desktop 未启动。

处理：
- 打开 Docker Desktop。
- 等状态变为 Running 后重试 `ccgw-up`。

### 9.6 `FAIL ... Empty or invalid response from LLM endpoint`（常见于聚合站）

现象：
- `validate_routes.sh` 里出现 `FAIL <model> :: ... Empty or invalid response ...`
- 错误详情中包含 HTML 片段（而不是 JSON API 错误）

原因：
- 上游没有返回 OpenAI 兼容 JSON，而是返回了网页/风控页面。
- 常见触发点是 base URL 配置少了 `/v1`，或该模型在该 key 下暂不可用。

处理：
1. 确认 `ccgw-env.sh` 中三条 base URL 都带 `/v1`：
   - `DEEPSEEK_BASE_URL=https://api.deepseek.com/v1`
   - `ANYROUTER_BASE_URL=https://anyrouter.top/v1`
   - `DRQYQ_BASE_URL=https://api.drqyq.com/v1`
2. 重启网关后再验：
```bash
ccgw-down
ccgw-up
./scripts/validate_routes.sh
```
3. 若只有某一路失败，通常是该 provider 对该模型临时不可用，切换到另一条已通过的路由。

### 9.4 `security ... could not be found in the keychain`

原因：钥匙串条目不存在或写入失败。

处理：
- 重新执行安装器。
- 或手动检查：

```bash
security find-generic-password -a "$USER" -s cc/provider/deepseek/api_key -w
```

### 9.5 模型可见但调用失败

可能原因：
- provider 不支持该模型 ID
- key 权限不覆盖该模型
- provider 侧临时限流/故障

建议：
1. 先试同 provider 另一模型。
2. 再跑 `validate_routes.sh` 看是否全线异常。
3. 检查 provider 控制台额度与模型授权。

## 10. 扩展新模型/新供应商

### 10.1 添加模型

编辑 `config/litellm_config.yaml` 中 `model_list`，新增条目：

```yaml
- model_name: claude-anyrouter-new-model
  litellm_params:
    model: openai/<upstream-model-id>
    api_base: os.environ/ANYROUTER_BASE_URL/v1
    api_key: os.environ/ANYROUTER_API_KEY_1
```

如需双 key 轮询，可复制一条仅替换 `api_key`。

### 10.2 添加新 provider

1. 在安装脚本里新增钥匙串条目与环境变量导出。
2. 在 compose 环境块中注入新变量。
3. 在 `litellm_config.yaml` 添加映射条目。
4. 更新 `validate_routes.sh` 加入探测模型。

## 11. 安全建议

1. 不要把真实 key 写入 Git 提交。
2. 只在受信机器运行安装器。
3. 轮换 key 后重新执行安装器即可覆盖钥匙串值。
4. 如需彻底清除：删除对应钥匙串条目 + 删除 `~/.config/claude-gateway`。

## 12. 快速命令清单

```bash
# 安装
./scripts/install_claude_gateway.sh

# 启动/停止
ccgw-up
ccgw-down

# 看模型
ccgw-models

# 指定模型启动 Claude
ccm <model-id>

# 验证
./scripts/validate_routes.sh
```
