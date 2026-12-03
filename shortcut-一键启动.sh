#!/data/data/com.termux/files/usr/bin/bash
###############################################################################
# 红果短剧 · 一键更新并打开
# 由桌面图标（Termux:Widget）调用，必须放在 ~/.shortcuts/ 下
#
# 流程：保活锁 → 确保守护进程 → 检查/执行更新 → 等网页服务就绪 → 打开浏览器
# 设计原则：任何一步失败都不中断，最后一定尽力把网页打开
###############################################################################

export PATH=/data/data/com.termux/files/usr/bin:$PATH
export HOME=/data/data/com.termux/files/home

TOOLS="$HOME/hongguo-android"
PORT=8787
URL="http://127.0.0.1:$PORT/"
HEALTH="http://127.0.0.1:$PORT/health"

B=$'\033[1m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; D=$'\033[2m'; N=$'\033[0m'
title(){ printf '\n%s── %s ──%s\n' "$B" "$*" "$N"; }
ok(){   printf '%s✓%s %s\n' "$G" "$N" "$*"; }
warn(){ printf '%s!%s %s\n' "$Y" "$N" "$*"; }
err(){  printf '%s✗%s %s\n' "$R" "$N" "$*"; }
dim(){  printf '%s%s%s\n' "$D" "$*" "$N"; }

clear 2>/dev/null
printf '%s\n' "════════════════════════════════════"
printf '%s%s%s\n' "$B" "        红果短剧 · 一键启动" "$N"
printf '%s\n' "════════════════════════════════════"

# ---------- 1. 保活锁 ----------
# 没有 PARTIAL_WAKE_LOCK，Android 会在息屏后冻结后台 node，
# 表现为"进程还在但网页打不开"。这一步不能省。
if termux-wake-lock 2>/dev/null; then
  ok "已持有 CPU 保活锁"
else
  warn "保活锁申请失败（检查 Termux:API 是否安装）"
fi

# ---------- 2. 确保守护进程在跑 ----------
# update.sh 替换完代码后不自己启动服务，靠守护进程拉起新版；
# 守护进程不在的话，更新完会没服务。
if pgrep -f 'hongguo-android/daemon.sh' >/dev/null 2>&1; then
  ok "守护进程运行中"
else
  dim "守护进程未运行，正在启动…"
  nohup bash "$TOOLS/daemon.sh" >/dev/null 2>&1 &
  sleep 3
  if pgrep -f 'hongguo-android/daemon.sh' >/dev/null 2>&1; then
    ok "守护进程已启动"
  else
    warn "守护进程启动失败，稍后仍会尝试直接开服务"
  fi
fi

# ---------- 3. 检查更新 ----------
title "检查更新"
# 先做一次短超时探活：没网就别让 update.sh 在 4 个镜像上耗掉两三分钟
net_ok(){
  curl -fsS -m 5 -o /dev/null https://api.github.com/ 2>/dev/null && return 0
  curl -fsS -m 5 -o /dev/null https://gh-proxy.com/https://api.github.com/ 2>/dev/null && return 0
  return 1
}

if net_ok; then
  if bash "$TOOLS/update.sh"; then
    ok "版本检查完成"
  else
    warn "更新未完成，用当前版本继续"
  fi
else
  warn "网络不可达，跳过更新，直接用当前版本"
fi

# ---------- 4. 等网页服务就绪 ----------
title "等待服务就绪"
probe(){ curl -fsS -m 2 -o /dev/null "$HEALTH" 2>/dev/null; }
wait_health(){                       # $1 = 最多轮次，每轮 2 秒
  local n=$1 i=0
  while [ "$i" -lt "$n" ]; do
    probe && return 0
    printf '.'
    sleep 2
    i=$((i + 1))
  done
  return 1
}

ready=0
if probe; then
  ready=1
elif pgrep -f 'server/src/main.js' >/dev/null 2>&1; then
  # 进程在却不响应：可能刚启动，也可能被冻结。给它 10 秒，别急着杀
  dim "服务进程在，但暂未响应，稍等…"
  wait_health 5 && ready=1
fi

if [ "$ready" != "1" ]; then
  # 没有进程响应就立刻重启，不再空等。被「一键清理」杀掉后，
  # 原来这里要先轮询 40 秒才判定失败，白等了一段没意义的时间。
  warn "服务未运行，正在重启…"
  bash "$TOOLS/stop.sh" >/dev/null 2>&1 || true
  pkill -f 'hongguo-android/daemon.sh' >/dev/null 2>&1 || true
  sleep 3
  nohup bash "$TOOLS/daemon.sh" >/dev/null 2>&1 &
  wait_health 18 && ready=1
  printf '\n'
fi

if [ "$ready" = "1" ]; then
  ok "服务已就绪"
  bash "$TOOLS/status.sh" 2>/dev/null | sed -n '1,4p'
else
  err "服务仍未启动 —— 输入 hg log 查看日志"
fi

# ---------- 5. 打开网页 ----------
title "打开网页"
# 用 am start 而不用 termux-open-url：am 直接走系统 Intent，
# 比经 Termux:API 转发少一跳，实测在 OPPO/ColorOS 上更稳。
# 首次会弹「Termux 想要打开 Chrome」，勾选"始终允许打开"后就不再询问。
opened=0
if am start -a android.intent.action.VIEW -d "$URL" >/dev/null 2>&1; then
  opened=1
elif termux-open-url "$URL" >/dev/null 2>&1; then
  opened=1
fi

if [ "$opened" = "1" ]; then
  ok "已打开 $URL"
else
  err "浏览器没能自动打开，请手动访问 $URL"
fi

printf '\n%s\n' "────────────────────────────────────"
dim "本窗口可以关闭。"
