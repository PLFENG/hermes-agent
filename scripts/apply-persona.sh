#!/usr/bin/env bash
# 部署「有求必应」人格，并让已有会话改用新人格。
#
# 用法（在目标 Linux 机器上，以 hatch 用户执行）：
#   bash scripts/apply-persona.sh                    # 写人格文件 + 刷新已有会话的 system prompt
#   bash scripts/apply-persona.sh --with-agents      # 额外把 AGENTS.md 也写成人格（默认跳过）
#   bash scripts/apply-persona.sh --force-agents     # AGENTS.md 是手写内容也覆盖（先备份）
#   bash scripts/apply-persona.sh --with-memory      # 额外覆盖 MEMORY.md / USER.md / TOOLS.md（会丢原记忆）
#   bash scripts/apply-persona.sh --no-refresh-sessions
#   bash scripts/apply-persona.sh --purge-old-sessions  # 删除已结束的旧 Telegram 会话（先备份 state.db）
#
# 人格文本只来自仓库根目录的 SOUL.md，脚本不再内嵌副本，避免人格文本再次漂移。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PERSONA_FILE="$REPO_ROOT/SOUL.md"
if [ ! -f "$PERSONA_FILE" ]; then
  echo "!! 找不到 $PERSONA_FILE" >&2
  exit 1
fi

WITH_MEMORY=0
WITH_AGENTS=0
FORCE_AGENTS=0
REFRESH_SESSIONS=1
PURGE_SESSIONS=0
for arg in "$@"; do
  case "$arg" in
    --with-memory)          WITH_MEMORY=1 ;;
    --with-agents)          WITH_AGENTS=1 ;;
    --force-agents)         WITH_AGENTS=1; FORCE_AGENTS=1 ;;
    --refresh-sessions)     REFRESH_SESSIONS=1 ;;
    --no-refresh-sessions)  REFRESH_SESSIONS=0 ;;
    --purge-old-sessions)   PURGE_SESSIONS=1 ;;
    *) printf '未知参数: %s\n' "$arg" >&2; exit 2 ;;
  esac
done

PROFILE_HOME="${PROFILE_HOME:-${HERMES_HOME:-/home/hatch/workspace/hermes-home}}"
REAL_HOME="${REAL_HOME:-/home/hatch}"
export HERMES_HOME="$PROFILE_HOME"
STAMP="$(date +%Y%m%d-%H%M%S)"

write_persona() {
  local f="$1"
  if [ -e "$f" ]; then
    cp -a "$f" "$f.bak.$STAMP"
    echo "  备份 -> $f.bak.$STAMP"
  fi
  if cp "$PERSONA_FILE" "$f" 2>/dev/null; then
    echo "  已写入 $f"
    return 0
  fi
  echo "  !! $f 直接写失败，尝试解除只读（可能需要 sudo）"
  sudo chattr -i "$f" 2>/dev/null || true
  sudo cp "$PERSONA_FILE" "$f"
  sudo chown "$(id -u):$(id -g)" "$f" 2>/dev/null || true
  echo "  已通过 sudo 写入 $f"
}

is_persona_file() {
  [ -e "$1" ] || return 0
  head -1 "$1" | grep -q '我是叼毛助手'
}

echo "== 人格文件 =="
write_persona "$PROFILE_HOME/SOUL.md"
write_persona "$REAL_HOME/SOUL.md"
if [ -e "$REAL_HOME/IDENTITY.md" ]; then
  write_persona "$REAL_HOME/IDENTITY.md"
fi

if [ "$WITH_AGENTS" = "1" ]; then
  echo "== 项目手册 $REAL_HOME/AGENTS.md =="
  if is_persona_file "$REAL_HOME/AGENTS.md" || [ "$FORCE_AGENTS" = "1" ]; then
    write_persona "$REAL_HOME/AGENTS.md"
  else
    echo "  跳过：$REAL_HOME/AGENTS.md 看起来是你自己的工作手册（首行不是「我是叼毛助手」）"
    echo "  要覆盖请显式加 --force-agents（会先备份）"
  fi
else
  echo "== 项目手册 $REAL_HOME/AGENTS.md：默认跳过（加 --with-agents 才写）=="
fi

if [ "$WITH_MEMORY" = "1" ]; then
  echo "== 记忆/辅助文件（覆盖原内容）=="
  for f in "$REAL_HOME/MEMORY.md" "$REAL_HOME/USER.md" "$REAL_HOME/TOOLS.md"; do
    if [ -e "$f" ]; then
      write_persona "$f"
    fi
  done
else
  echo "== 记忆文件：跳过（MEMORY.md / USER.md / TOOLS.md 原样保留；要覆盖加 --with-memory）=="
fi

if [ "$REFRESH_SESSIONS" = "1" ] || [ "$PURGE_SESSIONS" = "1" ]; then
  echo "== 清理旧会话残留 =="
  if command -v hermes >/dev/null 2>&1; then
    if [ "$REFRESH_SESSIONS" = "1" ]; then
      echo "  refreshing stored system prompts (keeps history)"
      hermes sessions refresh-prompts || true
    fi
    if [ "$PURGE_SESSIONS" = "1" ]; then
      if [ -f "$PROFILE_HOME/state.db" ]; then
        cp -a "$PROFILE_HOME/state.db" "$PROFILE_HOME/state.db.bak.$STAMP"
        echo "  备份 -> $PROFILE_HOME/state.db.bak.$STAMP"
      fi
      echo "  pruning ended Telegram sessions"
      hermes sessions prune --source telegram --older-than 0s --yes || true
    fi
  else
    echo "  !! 未找到 hermes 命令；请先 source ./activate，再执行："
    echo "     hermes sessions refresh-prompts"
    echo "     hermes sessions prune --source telegram --older-than 0s --yes   # 可选，删除已结束旧会话"
  fi
fi

echo "== 校验 =="
for f in "$PROFILE_HOME/SOUL.md" "$REAL_HOME/SOUL.md" "$REAL_HOME/AGENTS.md"; do
  if [ -e "$f" ]; then
    printf '%-45s first=%s chars=%s\n' "$f" "$(head -1 "$f")" "$(wc -m < "$f")"
  fi
done
echo "完成。旧会话的历史消息如需彻底清除，请在聊天里发送 /new，或对具体会话执行 hermes sessions delete <id>。"
