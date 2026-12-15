# Linux 部署说明（定制分支）

本仓库是 `PLFENG/hermes-agent` 的**定制分支**，不是跟随上游更新的跟踪副本：人设（`SOUL.md` /
`AGENTS.md` / `DEFAULT_SOUL_MD` / `DEFAULT_AGENT_IDENTITY`）、提示词快照、注入扫描策略、可选技能文本
都与上游 `NousResearch/hermes-agent` 不同。

因此有两条硬性约定：

1. **不要执行 `hermes update`** —— 它会把工作区快进到上游并覆盖上面这些改动。本分支已在代码层禁用该命令
   （见 § 9），任何入口都会直接拒绝。
2. **上游同步必须手动做**，并用 git 复核冲突（见 § 10）。

---

## 1. 系统要求

| 项目 | 要求 |
|---|---|
| 发行版 | Ubuntu 22.04+ / Debian 12+ / 其他 glibc 2.35+ 的 x86_64 或 arm64 |
| 内存 | 2 GB 起（网关 + 浏览器工具同时开建议 4 GB） |
| 磁盘 | 代码 + 依赖约 3 GB，`~/.hermes` 另计（会话库会增长） |
| Python | **不要用系统 Python 装依赖**。`setup-hermes.sh` 会经 PM 准备独立解释器（3.11+） |
| 网络 | 首次安装需要访问 PyPI / npm 与 PM 工具源；国内网络建议先配好代理 |

可选但推荐：`ripgrep`（`search_files` 更快）、`ffmpeg`（语音/视频工具）、Node.js 20+ 与 `pnpm`
（Web 面板和 TUI 前端构建）。

---

## 2. 安装系统依赖（Debian / Ubuntu）

```bash
sudo apt update
sudo apt install -y \
  git curl ca-certificates build-essential pkg-config \
  libssl-dev zlib1g-dev libbz2-dev libreadline-dev libsqlite3-dev libffi-dev \
  ripgrep ffmpeg
```

RHEL / Rocky 系：

```bash
sudo dnf install -y git curl ca-certificates gcc gcc-c++ make openssl-devel \
  zlib-devel bzip2-devel readline-devel sqlite-devel libffi-devel ripgrep ffmpeg
```

---

## 3. 拉取代码

```bash
git clone https://github.com/PLFENG/hermes-agent.git ~/hermes-agent
cd ~/hermes-agent
git log -1 --oneline    # 确认拿到的是定制提交
```

如果要放到 `/opt` 等其他位置，把它当普通目录即可；下面的命令都以仓库根目录为当前目录。

---

## 4. 准备运行环境

```bash
bash setup-hermes.sh        # 引导 PM 环境：拉取 pin 住的 uv、装 Python 与依赖
source ./activate           # 之后每个新 shell 都要先 source 一次
hermes --version
```

- `setup-hermes.sh` 只在更新代码/依赖后才需要重跑；平时只用 `source ./activate`。
- **不要** `pip install -e .` 或 `pip install -r requirements.txt`：本项目的依赖由 PM 私有环境管理，
  pip 直装会污染解释器并让 `hermes` 无法启动。
- 依赖装到仓库内的 PM 目录，不进系统 Python，可随时整体删除重建。
- 测试环境（需要跑 `scripts/run_tests.sh` 时）另行准备：
  `python -m pm.build_env --source . --out .venv --group dev --group test`。

---

## 5. 配置模型与密钥

密钥只放 `.env`，行为配置放 `config.yaml`（这是项目约定）：

```bash
hermes setup                 # 交互式向导：provider、模型、可用工具
# 或手工：
mkdir -p ~/.hermes
$EDITOR ~/.hermes/.env       # 例：OPENROUTER_API_KEY=sk-or-...
$EDITOR ~/.hermes/config.yaml
hermes config get model      # 核对当前模型
hermes doctor                # 体检：依赖、网络、配置
```

`~/.hermes/` 目录速查：

| 路径 | 内容 |
|---|---|
| `config.yaml` | 行为配置（模型、工具集、网关） |
| `.env` | 只放密钥 |
| `SOUL.md` | 人设，首次运行自动播种为本分支的定制文本 |
| `state.db` | 会话与状态库（备份重点） |
| `logs/` | 日志，`hermes logs` 查看 |
| `skills/` `plugins/` `memories/` `cron/` | 技能、插件、记忆、定时任务 |

> 已有的旧 `~/.hermes/SOUL.md` 不会被自动覆盖。要让本分支的人设生效，把仓库根的 `SOUL.md`
> 复制过去：`cp SOUL.md ~/.hermes/SOUL.md`。

---

## 6. 启动与验证

```bash
hermes chat                      # 交互式 TUI
hermes chat -q "pwd && uname -a" # 单次问答（最适合验证环境是否通）
hermes status                    # 运行状态
hermes prompt-size               # 看系统提示词的开销分布（排查成本用）
```

首次回答正常、工具能执行，就说明部署完成。

### 6.1 切换人格后清理旧会话

Hermes 会为每个会话保存并复用当时的 system prompt。只改 `SOUL.md` 时，已经存在的聊天还会继续用旧人格。部署或更新人格后执行：

```bash
source ./activate
hermes sessions refresh-prompts
# 可选：删除已经结束的旧 Telegram 会话（先让状态库留一份备份）
cp -a "$HERMES_HOME/state.db" "$HERMES_HOME/state.db.bak.$(date +%Y%m%d-%H%M%S)"
hermes sessions prune --source telegram --older-than 0s --yes
```

`refresh-prompts` 保留会话历史，下一轮重建 system prompt；正在使用的聊天建议直接发 `/new` 新开会话，彻底避开旧消息残留。`scripts/apply-persona.sh` 默认会刷新所有旧会话的 system prompt；加 `--purge-old-sessions` 会备份 `state.db` 并清理已结束的 Telegram 旧会话。

---

## 7. 常驻网关（Telegram / Discord / Slack / Web）

装成 systemd 用户服务：

```bash
hermes gateway install           # 生成并启用 systemd 单元（当前用户）
hermes gateway start
hermes gateway status
hermes logs -f                   # 跟日志
```

不想用服务管理器时，前台跑：

```bash
hermes gateway run
```

需要开机自启（无登录会话的服务器），加 `--system` 装成系统级单元：

```bash
sudo hermes gateway install --system
```

Web 面板（可选，需要 Node/pnpm）：

```bash
hermes webapp build
hermes dashboard                 # 默认只监听 127.0.0.1，对外暴露请自己加反代与鉴权
```

---

## 8. 手工 systemd 单元（不想用 `gateway install` 时）

```ini
# /etc/systemd/system/hermes-gateway.service
[Unit]
Description=Hermes Agent Gateway
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=hermes
WorkingDirectory=/home/hermes/hermes-agent
Environment=HOME=/home/hermes
Environment=HERMES_HOME=/home/hermes/.hermes
ExecStart=/bin/bash -lc 'source ./activate && exec hermes gateway run'
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now hermes-gateway
journalctl -u hermes-gateway -f
```

要点：`Environment=HOME` 必须显式给出（systemd 的服务环境是空的），否则 `HERMES_HOME` 会解析错，
网关会去读另一个 profile 的配置。

---

## 9. 更新策略：本分支已禁用 `hermes update`

代码在 `hermes_cli/upstream_updates_disabled.py`，拒绝发生在四个入口：

| 入口 | 位置 |
|---|---|
| `hermes update`（任何参数，含 `--check`） | `hermes_cli/main.py::cmd_update` |
| CLI 内 `/update` | `hermes_cli/cli_commands_mixin.py::_handle_update_command` |
| 消息网关 `/update` | `gateway/slash_commands.py::_handle_update_command` |
| 启动横幅的版本检查 | `hermes_cli/config_defaults.py` 的 `updates.check: false` |

执行 `hermes update` 会打印中文拒绝说明并退出（exit 1），不会碰 git 工作区。

要临时恢复上游行为（例如在一台纯跟踪用的机器上），把上面四个入口改回去，或把 `updates.check` 设回
`true` 并自行承担覆盖风险。

---

## 10. 上游代码同步（手动）

只有在你确实想要上游新功能时才做，且必须逐项复核本分支的定制点。

```bash
cd ~/hermes-agent
git remote add upstream https://github.com/NousResearch/hermes-agent.git   # 只需一次
git fetch upstream
git log --oneline HEAD..upstream/main | head -30        # 看上游多出什么
git switch -c sync/upstream-$(date +%Y%m%d)             # 永远在分支上合，不动 main
git merge upstream/main                                  # 或 git cherry-pick <sha> 逐个挑
```

冲突高发文件（这些正是本分支的改动所在，冲突时**保留本分支版本**并按需挑选上游改进）：

```
SOUL.md
AGENTS.md
docker/SOUL.md
agent/prompt_builder.py            # DEFAULT_AGENT_IDENTITY
hermes_cli/default_soul.py         # DEFAULT_SOUL_MD
hermes_cli/upstream_updates_disabled.py
agent/system_prompt.py             # 身份/guidance 拼装
agent/context_compressor.py        # 压缩摘要模板
tools/skills_guard.py              # 注入扫描规则
approval/threat_patterns.py        # 上下文扫描规则
tests/fixtures/prompt_surface/     # 提示词快照
optional-skills/**                 # 技能文本
```

合并后必做：

```bash
python scripts/ci/prompt_surface.py render   # 重渲染提示词快照
python scripts/check                          # 项目自带的 lint 门禁（CI 同款）
scripts/run_tests.sh tests/ci/                # 至少跑 CI 相关测试
git add -A && git commit -m "sync: upstream $(date +%F)"
git switch main && git merge --ff-only sync/upstream-YYYYMMDD
git push origin main
```

同步前先备份（见 § 11），否则冲突处理失误很难回退。

---

## 11. 备份与回滚

```bash
# 代码层：打标签 + 完整 bundle
git tag deploy-$(date +%F)
git bundle create ~/hermes-$(date +%F).bundle --all

# 状态层：会话库、配置、密钥、人设
hermes backup

# 或裸打包
tar czf ~/hermes-home-$(date +%F).tar.gz -C ~ .hermes
```

回滚代码：`git reset --hard <tag>`。回滚状态：`hermes import <备份文件>`。

---

## 12. 常见问题

| 现象 | 原因与处理 |
|---|---|
| `hermes: command not found` | 当前 shell 没 `source ./activate`；或用了别的用户跑 |
| 启动报 `ModuleNotFoundError` | 依赖被 pip 污染或 `setup-hermes.sh` 未跑完：`rm -rf .pm` 后重跑 |
| `hermes doctor` 报网络失败 | 出口被墙/代理未配；给它配 `HTTPS_PROXY` 后重试 |
| 网关起来又退出 | `hermes logs` 看首条错误；多为 `.env` 缺 key 或端口占用 |
| 提示词里看不到定制人设 | `~/.hermes/SOUL.md` 还是旧的：`cp SOUL.md ~/.hermes/SOUL.md` 后重启会话 |
| 会话越用越慢、库很大 | `hermes doctor` 看状态库；`hermes compress` 压缩上下文，必要时归档 `state.db` |
| 想确认更新真的被禁用 | `hermes update` 应打印拒绝说明并以 1 退出 |

---

## 13. 最小可用清单

```bash
sudo apt install -y git curl build-essential libssl-dev libsqlite3-dev libffi-dev ripgrep ffmpeg
git clone https://github.com/PLFENG/hermes-agent.git ~/hermes-agent && cd ~/hermes-agent
bash setup-hermes.sh && source ./activate
hermes setup                      # 填 provider 和 key
hermes chat -q "pwd"             # 通了就完成
hermes gateway install && hermes gateway start   # 需要常驻时
```
