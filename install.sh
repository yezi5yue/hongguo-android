#!/data/data/com.termux/files/usr/bin/bash
# ============================================================
#  红果短剧网页版 · Android / Termux 一键安装脚本
#  项目：sunnysky123/hongguo-web
#  用法：把本文件放到手机后，在 Termux 里执行  bash install.sh
#
#  做四件事：
#    1) 安装 Termux 依赖（Node.js LTS / curl / tar 等）
#    2) 从 GitHub 下载项目源码（不带 glibc Node，用 Termux 自带 Node）
#    3) 生成守护脚本 + 自动更新脚本 + 开机自启
#    4) 启动服务（监听 0.0.0.0:8787，热点下其他设备可访问）
# ============================================================
set -euo pipefail

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
LOG="$TOOLS/install.log"
REPO="sunnysky123/hongguo-web"
PORT="${HG_PORT:-8787}"
INTERVAL_H="${HG_CHECK_INTERVAL_H:-6}"     # 自动更新检查间隔（小时）
PROXY="${HG_PROXY:-}"                       # 可选代理，如 http://192.168.x.x:7890

mkdir -p "$TOOLS" "$HOME/.termux/boot"
: > "$LOG"

log()  { printf '[%s] %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOG"; }
die()  { log "ERROR: $*"; exit 1; }

# ---------- 0. 环境检测 ----------
[ -d "$PREFIX" ] || die "未检测到 Termux 环境（PREFIX=$PREFIX），请在 Termux 中运行"
[ "$(uname -s)" = "Linux" ] || die "本脚本仅用于 Termux/Android"

if [ -n "$PROXY" ]; then
  export http_proxy="$PROXY" https_proxy="$PROXY" HTTP_PROXY="$PROXY" HTTPS_PROXY="$PROXY"
  log "使用代理: $PROXY"
fi
log "安装开始 | 端口=$PORT | 更新检查间隔=${INTERVAL_H}小时"

# ---------- 1. 依赖 ----------
# 默认源在德国，国内直连极慢；先切到清华镜像（TUNA），失败则保留原源
SRC="$PREFIX/etc/apt/sources.list"
if ! grep -q 'tuna.tsinghua' "$SRC" 2>/dev/null; then
  cp "$SRC" "$SRC.bak" 2>/dev/null || true
  if printf 'deb https://mirrors.tuna.tsinghua.edu.cn/termux/apt/termux-main stable main\n' > "$SRC" 2>/dev/null; then
    log "已切换 Termux 源为清华镜像"
  else
    log "无法写入源配置，沿用默认源"
  fi
fi
log "安装依赖（首次约需 1-3 分钟）..."
pkg update -y >/dev/null 2>&1 || true
# 若清华源失败则回退官方源再试一次
if ! pkg install -y nodejs-lts curl tar ca-certificates >/dev/null 2>&1; then
  log "清华源安装失败，回退官方源重试..."
  [ -f "$SRC.bak" ] && cp "$SRC.bak" "$SRC" 2>/dev/null || true
  pkg update -y >/dev/null 2>&1 || true
  pkg install -y nodejs-lts curl tar ca-certificates >/dev/null 2>&1 \
    || die "依赖安装失败，请检查 Termux 源后重试"
fi
# 可选组件：失败不影响主流程
pkg install -y termux-api iproute2 >/dev/null 2>&1 || true

# 检查 Termux:API 应用本体（不是 pkg 包）是否安装。
# 只装客户端命令、没装 API 应用时，termux-wake-lock 静默失效，
# Android 会冻结后台 node 进程 —— 现象就是「进程还在，网页却打不开」。
if ! pm list packages 2>/dev/null | grep -q 'com.termux.api'; then
  log "⚠ 未检测到 Termux:API 应用（后台保活依赖它）"
  log "  下载安装: https://github.com/termux/termux-api/releases"
  log "  不装的话，切到后台一段时间后服务会被系统冻结"
fi

# 检查「显示在其他应用上层」权限。
# Android 10+ 禁止后台拉起界面，Termux 靠这个权限豁免；
# 没有它，点桌面一键图标会直接报 "Termux requires Display over other apps permission"。
OVERLAY_OK=$(cmd appops get com.termux SYSTEM_ALERT_WINDOW 2>/dev/null | grep -c 'allow')
if [ "${OVERLAY_OK:-0}" = "0" ]; then
  log "⚠ Termux 缺少「显示在其他应用上层（悬浮窗）」权限"
  log "  设置 → 应用管理 → Termux → 其他权限 → 悬浮窗 → 允许"
  log "  不给的话，桌面一键图标点了会报错、开不了终端会话"
fi

NODE_BIN="$PREFIX/bin/node"
[ -x "$NODE_BIN" ] || die "Node.js 未安装成功"
log "Node 版本: $($NODE_BIN -v)"

# ---------- 2. 查询最新版本 ----------
log "查询 $REPO 最新版本..."
LATEST_JSON="$(curl -fsSL --retry 3 --connect-timeout 15 -m 60 \
  "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null)" \
  || die "无法访问 GitHub API。若在国内网络，请设置代理：HG_PROXY=http://网关IP:端口 bash install.sh"
TAG="$(printf '%s' "$LATEST_JSON" | grep -m1 '"tag_name"' | sed -E 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')"
[ -n "$TAG" ] || die "解析版本号失败"
VER="${TAG#v}"
log "最新版本: $TAG ($VER)"

# ---------- 3. 下载源码并解压 ----------
TARBALL="$TOOLS/hongguo-web-$TAG.tar.gz"
TMP="$TOOLS/_install_new"
if [ ! -s "$TARBALL" ]; then
  log "下载源码包 codeload..."
  curl -fsSL --retry 3 --connect-timeout 20 -m 300 \
    -o "$TARBALL" "https://codeload.github.com/$REPO/tar.gz/refs/tags/$TAG" \
    || die "源码下载失败（可尝试换网络或设置代理）"
fi
rm -rf "$TMP" && mkdir -p "$TMP"
tar -xzf "$TARBALL" -C "$TMP" --strip-components=1 \
  || die "解压失败（源码包可能损坏，请删除 $TARBALL 重试）"
[ -f "$TMP/server/src/main.js" ] || die "解压后未找到 server/src/main.js"

# 保留旧的设备身份 / 链路密钥（避免设备指纹跳变被风控）
if [ -f "$ROOT/server/config/apikeys.json" ]; then
  mkdir -p "$TMP/server/config"
  cp "$ROOT/server/config/apikeys.json" "$TMP/server/config/apikeys.json"
  log "已保留旧设备身份 apikeys.json"
fi

# ---------- 4. 替换目录 ----------
if [ -d "$ROOT" ]; then
  BAK="$TOOLS/backup-$(date +%Y%m%d-%H%M%S)"
  mv "$ROOT" "$BAK"
  log "旧版本已备份到 $BAK"
fi
mv "$TMP" "$ROOT"

# ---------- 5. 生成运行脚本 ----------
SELF_DIR="$(cd "$(dirname "$0" 2>/dev/null)" 2>/dev/null && pwd || echo "$HOME")"

if [ -f "$SELF_DIR/update.sh" ]; then
  cp "$SELF_DIR/update.sh" "$TOOLS/update.sh"
else
cat > "$TOOLS/update.sh" <<'UPDATE_EOF'
#!/data/data/com.termux/files/usr/bin/bash
# 自动更新：检查 GitHub release → 下载 → 备份 → 替换 → 由守护进程重启
set -uo pipefail
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
REPO="sunnysky123/hongguo-web"
LOG="$TOOLS/update.log"
LOCKDIR="$TOOLS/.update.lock"
PROXY="${HG_PROXY:-}"
[ -n "$PROXY" ] && export http_proxy="$PROXY" https_proxy="$PROXY"
log(){ printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }

# 文件锁，防止并发更新
if ! mkdir "$LOCKDIR" 2>/dev/null; then
  log "另一更新正在进行，跳过"
  exit 0
fi
trap 'rmdir "$LOCKDIR" 2>/dev/null' EXIT

LOCAL="$(grep -m1 '"version"' "$ROOT/package.json" 2>/dev/null | sed -E 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')"
LATEST_JSON="$(curl -fsSL --retry 3 --connect-timeout 15 -m 60 \
  "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null)" || {
  log "检查更新失败：GitHub API 不可达"; exit 1; }
TAG="$(printf '%s' "$LATEST_JSON" | grep -m1 '"tag_name"' | sed -E 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/')"
REMOTE="${TAG#v}"
[ -n "$REMOTE" ] || { log "解析远端版本失败"; exit 1; }

if [ "$LOCAL" = "$REMOTE" ]; then
  log "已是最新 $LOCAL"
  exit 0
fi
log "发现新版本 $LOCAL -> $REMOTE ($TAG)"

TARBALL="$TOOLS/hongguo-web-$TAG.tar.gz"
TMP="$TOOLS/_update_new"
if [ ! -s "$TARBALL" ]; then
  curl -fsSL --retry 3 --connect-timeout 20 -m 300 \
    -o "$TARBALL" "https://codeload.github.com/$REPO/tar.gz/refs/tags/$TAG" || {
    log "下载失败"; exit 1; }
fi
rm -rf "$TMP" && mkdir -p "$TMP"
tar -xzf "$TARBALL" -C "$TMP" --strip-components=1 || { log "解压失败"; exit 1; }
[ -f "$TMP/server/src/main.js" ] || { log "源码结构异常"; exit 1; }

# 保留设备身份与链路密钥
if [ -f "$ROOT/server/config/apikeys.json" ]; then
  mkdir -p "$TMP/server/config"
  cp "$ROOT/server/config/apikeys.json" "$TMP/server/config/apikeys.json"
fi
# 停掉旧进程（守护进程会在 20 秒内自动拉起新版）
PIDFILE="$TOOLS/service.pid"
if [ -f "$PIDFILE" ]; then
  OLDPID="$(cat "$PIDFILE" 2>/dev/null || true)"
  [ -n "$OLDPID" ] && kill "$OLDPID" 2>/dev/null || true
fi
BAK="$TOOLS/backup-$(date +%Y%m%d-%H%M%S)"
mv "$ROOT" "$BAK"
mv "$TMP" "$ROOT"
# 只保留最近 3 个备份
ls -1d "$TOOLS"/backup-* 2>/dev/null | sort | head -n -3 | xargs -r rm -rf
# 关键：上游 index.html 是新版，需重新注入移动端增强层
MPATCH="$HOME/hongguo-mobile/mpatch.sh"
if [ -f "$MPATCH" ]; then
  if bash "$MPATCH" "$ROOT" >>"$TOOLS/update.log" 2>&1; then
    log "已重新注入移动端增强"
  else
    log "警告：移动端增强注入失败"
  fi
fi
log "更新完成 $LOCAL -> $REMOTE，备份 $BAK，等待守护进程重启"
UPDATE_EOF
fi
chmod +x "$TOOLS/update.sh"

# 部署快捷命令 hg（hg update / status / restart ...）
if [ -f "$SELF_DIR/hg" ]; then
  cp "$SELF_DIR/hg" "$PREFIX/bin/hg" 2>/dev/null && chmod 755 "$PREFIX/bin/hg" \
    && log "已安装快捷命令 hg（试试：hg status）"
fi

# 部署桌面一键图标脚本（Termux:Widget 从 ~/.shortcuts/ 读取）
if [ -f "$SELF_DIR/shortcut-一键启动.sh" ]; then
  mkdir -p "$HOME/.shortcuts"
  cp "$SELF_DIR/shortcut-一键启动.sh" "$HOME/.shortcuts/红果短剧"
  chmod 755 "$HOME/.shortcuts/红果短剧"
  if pm list packages 2>/dev/null | grep -q 'com.termux.widget'; then
    log "已部署一键图标脚本（长按桌面 → 小部件 → Termux:Widget 添加）"
  else
    log "已部署一键图标脚本；但未装 Termux:Widget，桌面图标无法显示"
  fi
fi

if [ -f "$SELF_DIR/daemon.sh" ]; then
  cp "$SELF_DIR/daemon.sh" "$TOOLS/daemon.sh"
else
cat > "$TOOLS/daemon.sh" <<'DAEMON_EOF'
#!/data/data/com.termux/files/usr/bin/bash
# 守护进程： node 崩溃自动重启 + 定时检查更新 + 唤醒锁
set -uo pipefail
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
PORT="${HG_PORT:-8787}"
INTERVAL_H="${HG_CHECK_INTERVAL_H:-6}"
PIDFILE="$TOOLS/service.pid"
SVCLOG="$TOOLS/service.log"

# 唤醒锁（防止 Android 休眠/冻结后台进程）
# 注意：termux-wake-lock 命令来自 Termux:API，必须同时安装 Termux:API app 才真正生效。
# 只装了客户端命令而没装 API app 时，Android 仍会冻结后台进程，表现为「进程在但网页打不开」。
if command -v termux-wake-lock >/dev/null 2>&1; then
  termux-wake-lock >/dev/null 2>&1 || true
fi

start_service(){
  cd "$ROOT" || return 1
  BIND_HOST=0.0.0.0 PORT="$PORT" HG_OPEN_BROWSER=0 \
    nohup "$PREFIX/bin/node" server/src/main.js >>"$SVCLOG" 2>&1 &
  echo $! > "$PIDFILE"
  printf '[%s] 服务已启动 PID=%s\n' "$(date '+%F %T')" "$!" >>"$SVCLOG"
}

alive(){
  [ -f "$PIDFILE" ] || return 1
  kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || return 1
  # 仅看 PID 不够：进程可能处于 STOP/僵死/被系统冻结状态，PID 还在但完全不响应。
  # 再探测本机 health 接口，不通就判死。
  if command -v curl >/dev/null 2>&1; then
    curl -fsS -m 3 -o /dev/null "http://127.0.0.1:$PORT/health" 2>/dev/null || return 1
  fi
  return 0
}

# 强制清掉不健康进程，否则它占着端口会让新进程 EADDRINUSE 启动失败
reap(){
  if [ -f "$PIDFILE" ]; then
    kill -9 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
    rm -f "$PIDFILE"
  fi
}

# 首次启动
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
DAEMON_EOF
fi
chmod +x "$TOOLS/daemon.sh"

# 若安装包同目录带有 status.sh / daemon.sh，直接用它，保证与开发版一致；
# 否则回退到内嵌模板（单文件分发时仍可用）。
SELF_DIR="$(cd "$(dirname "$0" 2>/dev/null)" 2>/dev/null && pwd || echo "$HOME")"

if [ -f "$SELF_DIR/status.sh" ]; then
  cp "$SELF_DIR/status.sh" "$TOOLS/status.sh"
else
cat > "$TOOLS/status.sh" <<'STATUS_EOF'
#!/data/data/com.termux/files/usr/bin/bash
ROOT="$HOME/hongguo-web"
TOOLS="$HOME/hongguo-android"
PORT="${HG_PORT:-8787}"
PIDFILE="$TOOLS/service.pid"
echo "=== 红果短剧网页版 状态 ==="
echo "版本: $(grep -m1 '"version"' "$ROOT/package.json" 2>/dev/null | sed -E 's/.*: *"([^"]+)".*/\1/')"
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; then
  echo "服务: 运行中 (PID $(cat "$PIDFILE"))"
else
  echo "服务: 未运行"
fi
echo "守护: $(pgrep -f 'hongguo-android/daemon.sh' >/dev/null 2>&1 && echo 运行中 || echo 未运行)"
echo "--- 访问地址 ---"
echo "本机浏览器:  http://127.0.0.1:$PORT"
# 热点地址：各家 ROM 网段不同（原生 Android 是 192.168.43.x，OPPO 是 192.168.224.x），
# 所以必须动态读 ap0 的实际 IP，不能写死。
AP_IP=""
if command -v ip >/dev/null 2>&1; then
  AP_IP=$(ip -4 addr show ap0 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -1)
  [ -z "$AP_IP" ] && AP_IP=$(ip -4 addr show 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 \
    | grep -E '^192\.168\.(43|224|232|49|42)\.' | head -1)
fi
if [ -n "$AP_IP" ]; then
  echo "热点设备用:  http://$AP_IP:$PORT   （连本机热点的手机/平板填这个）"
else
  echo "热点:        未开启（开启个人热点后重跑本脚本）"
fi
# 连路由器 WiFi 时另外给出的局域网地址
if command -v ip >/dev/null 2>&1; then
  for addr in $(ip -4 addr show wlan0 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1); do
    [ "$addr" = "$AP_IP" ] || echo "同一WiFi用:  http://$addr:$PORT"
  done
fi
echo "提示: 已连热点的设备若打不开，先确认它拿到的网关段与本机热点一致"
echo "      （另一台手机看 WiFi 详情页里的「网关」地址）"
echo "--- 最近更新检查 ---"
tail -5 "$TOOLS/update.log" 2>/dev/null || echo "(暂无)"
echo "--- 最近服务日志 ---"
tail -5 "$TOOLS/service.log" 2>/dev/null || echo "(暂无)"
STATUS_EOF
fi
chmod +x "$TOOLS/status.sh"

if [ -f "$SELF_DIR/stop.sh" ]; then
  cp "$SELF_DIR/stop.sh" "$TOOLS/stop.sh"
else
cat > "$TOOLS/stop.sh" <<'STOP_EOF'
#!/data/data/com.termux/files/usr/bin/bash
TOOLS="$HOME/hongguo-android"
PIDFILE="$TOOLS/service.pid"
pkill -f 'hongguo-android/daemon.sh' 2>/dev/null || true
[ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null || true
pkill -f 'server/src/main.js' 2>/dev/null || true
sleep 2
pkill -9 -f 'server/src/main.js' 2>/dev/null || true
rm -f "$PIDFILE"
command -v termux-wake-unlock >/dev/null 2>&1 && termux-wake-unlock >/dev/null 2>&1 || true
echo "已停止"
STOP_EOF
fi
chmod +x "$TOOLS/stop.sh"

# 开机自启（需安装 Termux:Boot app 并至少打开一次）
cat > "$HOME/.termux/boot/hongguo-web" <<'BOOT_EOF'
#!/data/data/com.termux/files/usr/bin/sh
# Termux:Boot 开机自启：等待网络就绪后拉起守护进程
sleep 15
command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock >/dev/null 2>&1 || true
nohup bash "$HOME/hongguo-android/daemon.sh" >/dev/null 2>&1 &
BOOT_EOF
chmod +x "$HOME/.termux/boot/hongguo-web"
log "已配置开机自启脚本 ~/.termux/boot/hongguo-web（需 Termux:Boot）"

# ---------- 6. 部署并注入移动端增强 ----------
# 增强层是独立补丁（不修改上游源码），升级后由 update.sh 自动重新注入。
# 若安装脚本同目录 / HOME / 下载目录带有补丁三件套，自动部署到 ~/hongguo-mobile/
SELF_DIR="$(cd "$(dirname "$0" 2>/dev/null)" 2>/dev/null && pwd || echo "$HOME")"
for d in "$SELF_DIR" "$HOME" "/sdcard/Download"; do
  if [ -f "$d/mobile.css" ] && [ -f "$d/mobile.js" ] && [ -f "$d/mpatch.sh" ]; then
    mkdir -p "$HOME/hongguo-mobile"
    cp "$d/mobile.css" "$d/mobile.js" "$d/mpatch.sh" "$HOME/hongguo-mobile/" 2>/dev/null || true
    log "已部署移动端增强补丁（来源 $d）"
    break
  fi
done

MPATCH="$HOME/hongguo-mobile/mpatch.sh"

# 本地没有补丁时，直接从补丁仓库拉一份。
# 这样 clone 本仓库后 `bash install.sh` 一条命令就能全自动，不用再手动跑 i.sh。
PATCH_REPO="yezi5yue/hongguo-mobile-patch"
PATCH_REFS=(
  "https://cdn.jsdelivr.net/gh/$PATCH_REPO@main"
  "https://raw.githubusercontent.com/$PATCH_REPO/main"
  "https://gh-proxy.com/https://raw.githubusercontent.com/$PATCH_REPO/main"
)
if [ ! -f "$MPATCH" ]; then
  log "本机无移动端补丁，尝试从 $PATCH_REPO 获取"
  mkdir -p "$HOME/hongguo-mobile"
  for base in "${PATCH_REFS[@]}"; do
    if curl -fsSL -m 25 -o "$HOME/hongguo-mobile/mobile.css" "$base/mobile.css" 2>/dev/null \
    && curl -fsSL -m 25 -o "$HOME/hongguo-mobile/mobile.js"  "$base/mobile.js"  2>/dev/null \
    && curl -fsSL -m 25 -o "$HOME/hongguo-mobile/mpatch.sh"  "$base/mpatch.sh"  2>/dev/null; then
      chmod +x "$HOME/hongguo-mobile/mpatch.sh"
      log "补丁已下载（来源 $(printf '%s' "$base" | sed -E 's#https?://([^/]+)/.*#\1#')）"
      break
    fi
  done
fi

if [ -f "$MPATCH" ]; then
  bash "$MPATCH" "$ROOT" >>"$LOG" 2>&1 && log "已注入移动端增强层" \
    || log "警告：移动端增强注入失败"
else
  log "未获取到移动端增强补丁，界面将保持桌面版布局（不影响使用）"
  log "  手动补装: curl -fsSL https://cdn.jsdelivr.net/gh/$PATCH_REPO@main/i.sh | bash"
fi

# ---------- 7. 启动 ----------
if pgrep -f 'hongguo-android/daemon.sh' >/dev/null 2>&1; then
  log "守护进程已在运行，跳过启动"
else
  nohup bash "$TOOLS/daemon.sh" >/dev/null 2>&1 &
  log "守护进程已启动"
fi
sleep 6

# ---------- 7. 结果 ----------
log "=== 安装完成 ==="
bash "$TOOLS/status.sh" | tee -a "$LOG"
echo
log "常用命令："
echo "  查看状态:  bash ~/hongguo-android/status.sh"
echo "  手动更新:  bash ~/hongguo-android/update.sh"
echo "  停止服务:  bash ~/hongguo-android/stop.sh"
echo "  查看日志:  tail -f ~/hongguo-android/service.log"
