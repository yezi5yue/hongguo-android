#!/data/data/com.termux/files/usr/bin/bash
# 守护进程：node 崩溃 / 卡死 / 被系统冻结时自动重启 + 定时检查更新 + 唤醒锁
set -uo pipefail
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
PORT="${HG_PORT:-8787}"
INTERVAL_H="${HG_CHECK_INTERVAL_H:-6}"
PIDFILE="$TOOLS/service.pid"
SVCLOG="$TOOLS/service.log"

# 唤醒锁：需要 Termux:API 应用本体，缺失时 Android 会冻结后台进程
if command -v termux-wake-lock >/dev/null 2>&1; then
  termux-wake-lock >/dev/null 2>&1 || true
fi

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
    printf '[%s] 服务已启动 PID=%s\n' "$(date '+%F %T')" "$pid" >>"$SVCLOG"
  else
    # 启动失败（端口被占等）：尝试认领真实在跑的实例，避免写入已退出的 PID
    local real
    real=$(pgrep -f 'server/src/main.js' 2>/dev/null | head -1)
    if [ -n "$real" ]; then
      echo "$real" > "$PIDFILE"
      printf '[%s] 复用已有实例 PID=%s\n' "$(date '+%F %T')" "$real" >>"$SVCLOG"
    else
      rm -f "$PIDFILE"
      printf '[%s] 启动失败\n' "$(date '+%F %T')" >>"$SVCLOG"
    fi
  fi
}

# PID 在 且 health 有响应 才算健康
alive(){
  [ -f "$PIDFILE" ] || return 1
  kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || return 1
  if command -v curl >/dev/null 2>&1; then
    curl -fsS -m 3 -o /dev/null "http://127.0.0.1:$PORT/health" 2>/dev/null || return 1
  fi
  return 0
}

# 清掉不健康进程，否则它占着端口会让新进程 EADDRINUSE
reap(){
  if [ -f "$PIDFILE" ]; then
    kill -9 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
    rm -f "$PIDFILE"
  fi
  # 等内核释放监听端口，否则紧接着启动会 EADDRINUSE
  sleep 2
}

if [ -f "$PIDFILE" ] && ! alive; then reap; fi
alive || start_service
LAST_CHECK="$(date +%s)"

while true; do
  if ! alive; then
    printf '[%s] 服务无响应，重启\n' "$(date '+%F %T')" >>"$SVCLOG"
    reap
    start_service
    sleep 5
  fi
  NOW="$(date +%s)"
  if [ $(( NOW - LAST_CHECK )) -ge $(( INTERVAL_H * 3600 )) ]; then
    bash "$TOOLS/update.sh" >>"$TOOLS/update.log" 2>&1 || true
    LAST_CHECK="$(date +%s)"
  fi
  sleep 20
done
