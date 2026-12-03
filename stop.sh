#!/data/data/com.termux/files/usr/bin/bash
# 停止服务与守护进程
TOOLS="$HOME/hongguo-android"
PIDFILE="$TOOLS/service.pid"

# 先停守护进程，否则它会在 20 秒内把服务重新拉起来
pkill -f 'hongguo-android/daemon.sh' 2>/dev/null || true

# 停服务进程：PID 文件可能因历史重启而失真，再用进程名兜底
if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
fi
pkill -f 'server/src/main.js' 2>/dev/null || true
sleep 2
pkill -9 -f 'server/src/main.js' 2>/dev/null || true

rm -f "$PIDFILE"
command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock >/dev/null 2>&1 || true
echo "已停止"
