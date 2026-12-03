#!/data/data/com.termux/files/usr/bin/bash
# 守护进程：node 崩溃 / 卡死 / 被系统冻结时自动重启 + 定时检查更新 + 维持唤醒锁
set -uo pipefail
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
PORT="${HG_PORT:-8787}"
INTERVAL_H="${HG_CHECK_INTERVAL_H:-6}"
PIDFILE="$TOOLS/service.pid"
SVCLOG="$TOOLS/service.log"
HB="$TOOLS/daemon.hb"                  # 心跳：status.sh 靠它判断守护进程本身是否也被冻结
RESTART_N=0

mkdir -p "$TOOLS"
ts(){ date '+%F %T'; }
note(){ printf '[%s] %s\n' "$(ts)" "$*" >>"$SVCLOG"; }

# ── 唤醒锁 ───────────────────────────────────────────────────────────────
# Android 会把长时间没有前台界面的进程冻结（cached app freezer）。termux-wake-lock
# 通过 Termux:API 持一个 PARTIAL_WAKE_LOCK 并挂出前台通知；有这条通知，系统才不会
# 把 Termux 当可回收进程。锁会因 Termux 服务重启、通知权限变更而丢失，所以不能只在
# 启动时申请一次 —— 下面每轮都会补一次（该命令幂等，重复调用不会叠加）。
# 若申请失败，多半是 Termux:API 应用没装，或它的通知权限被拒。
WL_FAILED=0
wake(){
  command -v termux-wake-lock >/dev/null 2>&1 || { WL_FAILED=1; return 1; }
  if termux-wake-lock >/dev/null 2>&1; then WL_FAILED=0; return 0; fi
  WL_FAILED=1
  return 1
}
wake || note "警告：唤醒锁申请失败（Termux:API 未安装，或其通知权限被拒绝）——后台会被系统冻结"

start_service(){
  cd "$ROOT" || return 1
  # 已有实例在跑就直接复用，别重复启动（重复启动会 EADDRINUSE，还会把 PID 文件写脏）
  local exist
  exist=$(pgrep -f 'server/src/main.js' 2>/dev/null | head -1)
  if [ -n "$exist" ]; then
    echo "$exist" > "$PIDFILE"
    return 0
  fi
  BIND_HOST=0.0.0.0 PORT="$PORT" HG_OPEN_BROWSER=0 \
    nohup "$PREFIX/bin/node" server/src/main.js >>"$SVCLOG" 2>&1 &
  local pid=$!
  sleep 3
  if kill -0 "$pid" 2>/dev/null; then
    echo "$pid" > "$PIDFILE"
    note "服务已启动 PID=$pid"
  else
    # 启动失败（端口被占等）：尝试认领真实在跑的实例，避免写入已退出的 PID
    local real
    real=$(pgrep -f 'server/src/main.js' 2>/dev/null | head -1)
    if [ -n "$real" ]; then
      echo "$real" > "$PIDFILE"
      note "复用已有实例 PID=$real"
    else
      rm -f "$PIDFILE"
      note "启动失败"
    fi
  fi
}

# PID 在 且 health 有响应 才算健康。
# 只看 PID 是不够的：被系统冻结时进程还在（状态 do_epoll_wait），但端口不响应，
# 这正是「页面打不开但 ps 能看到 node」的成因。
alive(){
  [ -f "$PIDFILE" ] || return 1
  kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || return 1
  if command -v curl >/dev/null 2>&1; then
    curl -fsS -m 3 -o /dev/null "http://127.0.0.1:$PORT/health" 2>/dev/null || return 1
  fi
  return 0
}

# 清掉不健康进程，否则它占着端口会让新进程 EADDRINUSE。
# 必须按进程名兜底：PID 文件可能因历史重启而失真，只杀文件里的 PID 会留下
# 真正占端口的孤儿进程，导致「杀了但起不来」。
reap(){
  if [ -f "$PIDFILE" ]; then
    kill -9 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
  fi
  pkill -f 'server/src/main.js' 2>/dev/null || true
  sleep 2
  pkill -9 -f 'server/src/main.js' 2>/dev/null || true
  rm -f "$PIDFILE"
  sleep 1                              # 等内核释放监听端口
}

if [ -f "$PIDFILE" ] && ! alive; then reap; fi
alive || start_service
LAST_CHECK="$(date +%s)"
LAST_WAKE="$(date +%s)"
: > "$HB"

while true; do
  # 心跳：每轮刷新。status.sh 若发现它很旧，说明守护进程自己也被冻结了。
  date +%s > "$HB"

  # 每 5 分钟补一次唤醒锁（锁可能被系统收回）
  NOW="$(date +%s)"
  if [ $(( NOW - LAST_WAKE )) -ge 300 ]; then
    wake || note "警告：唤醒锁续期失败"
    LAST_WAKE="$NOW"
  fi

  if ! alive; then
    RESTART_N=$((RESTART_N + 1))
    note "服务无响应，第 $RESTART_N 次重启"
    reap
    start_service
    sleep 5
    continue
  fi

  NOW="$(date +%s)"
  if [ $(( NOW - LAST_CHECK )) -ge $(( INTERVAL_H * 3600 )) ]; then
    bash "$TOOLS/update.sh" >>"$TOOLS/update.log" 2>&1 || true
    LAST_CHECK="$(date +%s)"
  fi
  sleep 20
done
