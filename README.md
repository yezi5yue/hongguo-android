# 红果短剧网页版 · Android 手机部署方案

把服务跑在一台 Android 手机上：手机本机可看，手机开热点后，连热点的其他手机/平板/电脑也能通过网页看；并支持定期自动更新。

## 相关项目

| 项目 | 地址 | 说明 |
|---|---|---|
| **部署脚本**（本仓库） | <https://github.com/yezi5yue/hongguo-android> | 就是你现在看的这份。只含部署脚本，不含上游源码 |
| **红果短剧网页版**（上游本体） | <https://github.com/sunnysky123/hongguo-web> | 纯 Node.js 自托管播放器，零第三方依赖。选剧、取播放地址、界面全在它里面 |
| **移动端增强补丁** | <https://github.com/yezi5yue/hongguo-mobile-patch> | 独立补丁层，只加 `mobile.css` + `mobile.js`，把上游套成手机界面，**不改上游源码** |
| Termux | <https://f-droid.org/packages/com.termux/> | Android 上的 Linux 终端环境（务必 F-Droid 版，Play 版已停更） |
| Termux:API | <https://github.com/termux/termux-api/releases> | 提供 `termux-wake-lock` / `termux-open-url` 等 |
| Termux:Boot | <https://github.com/termux/termux-boot/releases> | 开机自启 |
| Termux:Widget | <https://github.com/termux/termux-widget/releases> | 桌面一键图标 |

> **本部署方案是第三方社区方案，非上游官方发布。** 本目录（`hongguo-android/`）只放**部署脚本**（安装、守护、更新、状态），**不含上游源码**，也不分发任何视频内容。源码由 `install.sh` / `update.sh` 按上游 release 自动拉取，所以你不需要在这里手动下载任何代码。
>
> 移动端界面增强通过「补丁层」注入，而不是 fork 上游。原因：上游 27 天发了 10 个版本（v1.2.7 → v1.4.0），前端 4165 行；fork 的话每次发版都要手动解冲突，而补丁层只依赖 30 个稳定的 DOM 锚点（核心 6 个 id），上游改版基本不受影响。

---

## 一、方案原理与可行性

| 项目 | 结论 |
|---|---|
| 运行环境 | Termux（Android 上的 Linux 终端），需 **F-Droid 版**（Play 商店版已停更） |
| Node 版本 | Termux `nodejs-lts` 提供 Node 24，项目要求 ≥18，满足 |
| 为何不用 Mac 上的发行包 | 发行包内置的是 **glibc** 版 Node，Android 是 **bionic** libc，不兼容；因此下载 GitHub **源码包**，用 Termux 自带 Node 运行 |
| 项目依赖 | 零第三方依赖，纯 Node 代码，无 ffmpeg 等外部程序，**完全可在 Termux 跑** |
| 监听地址 | `0.0.0.0:8787`（关键：这样热点里的其他设备才能访问） |
| 保活 | Termux:Boot 开机自启 + 守护进程崩溃重启 + 唤醒锁 + 关闭电池优化 |
| 自动更新 | 守护进程每 6 小时检查 [`sunnysky123/hongguo-web`](https://github.com/sunnysky123/hongguo-web/releases) 的 release，发现新版自动下载/备份/替换/重启 |


---

## 二、手机端安装步骤

### 1. 安装 Termux（务必 F-Droid 版）

- 先装 F-Droid：`https://f-droid.org`
- 在 F-Droid 里装三个 App：
  - **Termux**（必需）
  - **Termux:API**（**必需**）—— 提供 `termux-wake-lock`。缺它会出典型症状：**node 进程明明在，但网页打不开**。原因是 Android 把后台进程冻结了，加个唤醒锁才能保住。
  - **Termux:Boot**（强烈建议）—— 重启手机后自动拉起服务，否则每次开机都要手动跑一次 `daemon.sh`。
- ⚠️ 三者必须同一来源安装（签名一致才能互相通信），混装会让 API/Boot **静默失效**，且没有任何报错。

### 2. 把 `install.sh` 传到手机

**最省事：直接在手机 Termux 里 clone 整个仓库**（顺带拿到 `hg`、`daemon.sh` 等全部脚本，以后 `git pull` 就能更新）：

```bash
pkg install -y git
git clone https://github.com/yezi5yue/hongguo-android.git
cd hongguo-android
bash install.sh
```

`install.sh` 会检测到自己和那些脚本在同一个目录，优先使用它们，而不是用内嵌的兜底版本。

**或者只传单个文件**，任选一种：
- 用微信/QQ 把 `install.sh` 发到手机，保存到「下载」目录；
- 或用 `adb push install.sh /sdcard/Download/`；
- 或在 Termux 里 `curl -fsSLO https://raw.githubusercontent.com/yezi5yue/hongguo-android/main/install.sh`。

用后三种方式的话，先授予存储权限并找到文件：

```bash
termux-setup-storage          # 首次会弹权限确认，点允许
ls ~/storage/downloads/       # 微信保存的文件通常在这里（或 ~/storage/shared/Download）
```

> 国内网络 clone 慢可以把域名换成镜像：`https://gh-proxy.com/https://github.com/yezi5yue/hongguo-android.git`

### 3. 执行一键安装

```bash
bash ~/storage/downloads/install.sh
```

脚本会自动完成：装依赖 → 查最新版 → 下载源码 → 生成守护/更新/状态脚本 → 配置开机自启 → 启动服务。首次约 1–3 分钟。

安装结束会打印状态，看到类似即成功：

```
=== 红果短剧网页版 状态 ===
版本: 1.4.0
服务: 运行中 (PID xxxx)
守护: 运行中
本机:      http://127.0.0.1:8787
热点设备用:  http://192.168.224.xx:8787   （以你手机上 status.sh 实际打印为准）
```

### 4. 移动端界面增强（已自动完成）

上游是桌面版布局，手机上要横向拖动才能看全。手机界面由独立的补丁层提供：
[`yezi5yue/hongguo-mobile-patch`](https://github.com/yezi5yue/hongguo-mobile-patch)。

**`install.sh` 会自动处理**：本地已有 `~/hongguo-mobile/` 就沿用，没有就从补丁仓库拉（jsDelivr → raw.githubusercontent → gh-proxy 三源回退），然后注入上游 `web/index.html`。正常情况下你不用做任何事。

装完落在 `~/hongguo-mobile/`（`mobile.css` / `mobile.js` / `mpatch.sh`），注入方式是在 `index.html` 里插两行带版本指纹的引用（`mobile.css?v=xxxxxxxx`、`mobile.js?v=xxxxxxxx`），原文件备份为 `index.html.orig`，**不改上游任何逻辑代码**。

只有在这两种情况才需要手动补：

```bash
# ① install.sh 提示"未获取到补丁"（网络问题）→ 手动跑一次
curl -fsSL https://cdn.jsdelivr.net/gh/yezi5yue/hongguo-mobile-patch@main/i.sh | bash

# ② 补丁仓库更新了，想立即用上（否则等下次自动更新）
hg mobile
```

浏览器强制刷新后，顶栏变成「两行式」、列表变成双列卡片，即为生效。上游发新版后 `update.sh` 会自动重新注入，不会退回桌面版。

### 5. 防清理设置（关键，否则闲置一会儿就掉线）

Android 在内存紧张或「一键清理」时会结束后台进程。Termux 一旦被杀，node 和守护进程会**一起消失**——页面只剩下浏览器缓存的框架，接口报 `Failed to fetch`。

**① 关闭电池优化**

设置 → 应用管理 → Termux → 电池（耗电管理）→ **不受限制 / 允许后台运行**。

**② 加入手机管家清理白名单（最重要）**

ColorOS / OPPO 的实际路径：

```
手机管家 → 清理存储 → 右上角 ⋮ → 应用清理白名单 → 添加应用 → 勾选 Termux → 加入白名单
```

页面会写明「白名单中的应用将不会被扫描、清理」。实测加白后跑「一键优化」和「系统加速」，服务 PID 未变、接口正常。

**③ 尽量避免这些操作**

- 最近任务底部的「清除」—— 会结束所有卡片对应的进程
- 桌面清理悬浮球 / 一键加速小组件
- 「系统加速」里会自动勾上 `Termux:Boot` / `Termux:Widget` / `Termux:API`（不动主应用，影响有限，但能取消就取消）

> 各家 ROM 位置不同：小米在「安全中心 → 清理垃圾 → 设置 → 白名单」，华为在「手机管家 → 清理加速 → 设置 → 忽略名单」。

> **怎么判断是不是被清理杀的**：用 adb 查进程死亡记录，`external kill` 就是被外部强制结束（清理/加速），
> 而 `low memory` 才是内存不足回收：
> ```bash
> adb logcat -d -b events | grep -iE 'am_kill' | grep termux
> ```

### 6. 打开 Termux:Boot 一次

安装后**手动打开一次 Termux:Boot App**（Android 要求至少启动一次才允许开机自启），之后不用再管。

### 7. 授予 Termux「显示在其他应用上层」权限（必需）

**Android 10 及以上，没有这个权限，任何插件（Termux:Widget / Termux:API）都无法从后台拉起终端会话**，点桌面图标会直接弹：

> Termux requires "Display over other apps" permission to start terminal sessions from background on Android >= 10.

开启路径：设置 → 应用管理 → Termux → 其他权限 / 高级 → **悬浮窗（显示在其他应用上层）** → 允许。

也可以直接跳到该页面：设置 → 应用 → 特殊权限 → 悬浮窗 → Termux。

> 用 adb 授权通常无效：`cmd appops set com.termux SYSTEM_ALERT_WINDOW allow` 需要 `MANAGE_APP_OPS_MODES`，普通 shell（uid 2000）在 ColorOS 上会被拒绝。老实手动拨开关。

### 8. 装 Termux:Widget（想要桌面一键图标才需要）

见 [第五节](#五桌面一键图标点一下--更新--启动--打开)，装完可以把「更新 + 启动 + 打开网页」压成一个桌面图标。

---

## 三、两种访问方式

### 方式 A：手机本机看

手机浏览器打开：

```
http://127.0.0.1:8787
```

### 方式 B：开热点，其他设备看

1. 手机打开「个人热点」。
2. 其他手机/平板/电脑连接这个热点。
3. 在 Termux 里查当前热点地址：

```bash
bash ~/hongguo-android/status.sh
```

  输出里「热点设备用」那一行就是要填的地址，例如：

```
热点设备用:  http://192.168.224.xx:8787   （连本机热点的手机/平板填这个）
```

> **不要照抄网上的 `192.168.43.1`。** 那是 Android 原生默认值，各家定制系统完全不一样：
> - OPPO / 一加 / realme：`192.168.224.x`（本机实测，主机号各家不同）
> - 小米：常见 `192.168.43.1`
> - 部分华为/荣耀：`192.168.137.1`
> - 三星：`192.168.43.1` 或 `192.168.49.1`
>
> 判断方法有三种，任选：① `status.sh` 的「热点设备用」；② 连热点的设备看 WiFi 详情里的「**网关**」（它就是手机热点地址）；③ Termux 里 `ifconfig | grep -A1 ap0`。

**首次打开网页会要求配置链路密钥**：网页底部有「修改/获取」入口，点一下自动从本机服务取密钥即可（这是项目自带的本机鉴权，防止局域网陌生人访问）。

### ⚠️ 如果连热点的设备打不开

按顺序排查：

1. **确认监听地址是 0.0.0.0**：`bash ~/hongguo-android/status.sh` 看服务运行中；脚本已设 `BIND_HOST=0.0.0.0`，正常不会是这个问题。
2. **地址写错（最常见）**：必须用**热点接口的 IP**，不是 `127.0.0.1`（后者在任何设备上都指「自己」），也不是网上的 `192.168.43.1`（那是原生 Android 的值）。用 `status.sh` 打印的「热点设备用」地址。
3. **热点 AP 隔离**：部分机型热点设置里有「设备隔离 / AP 隔离 / 允许设备互相访问」开关，若有请**关闭**。
   - 小米：设置 → 个人热点 → 高级设置 → 设备间隔离（关）
   - 华为：设置 → 移动网络 → 个人热点 → 更多设置 → AP 隔离（关）
   - OPPO：设置 → 其他无线连接 → 个人热点 → 高级 → 客户端隔离（关）
4. **VPN / Clash TUN 干扰（最常见）**：手机开着代理/VPN（尤其 TUN 模式，会建 `tun0` 网卡）时，局域网设备访问手机 IP 会被拦截——表现为能 ping 通但网页打不开/超时。
   - **解决办法：在看剧时关掉手机 VPN**。本项目上游接口在国内可直连（实测手机不开 VPN 时取剧集正常），无需 VPN。
   - 若必须开着 VPN，在代理 App 里开启「允许局域网连接 / 绕过局域网」并把 `192.168.x.x`、`172.16.x.x` 加入直连规则。
   - 排查命令：`ip -4 addr show` 若看到 `tun0` 且地址是 `198.18.x.x`，就是 TUN fake-ip 在作祟。
5. **本地网络权限**：部分定制系统首次会问 Termux「允许本地网络访问吗」，选允许。

> 实测记录（2026-12-03，OPPO Android 14）：
> - 不开 VPN：电脑访问 `http://192.168.x.x:8787/health` → HTTP 200，正常。
> - 开 VPN（TUN 模式，出现 `tun0` 198.18.0.1）：同样地址超时，ping 通但 TCP 不通。
> - 关掉 TUN 后若仍不通，多半是 VPN App 的 **kill-switch / 防火墙规则残留**——需在 VPN App 里彻底「断开连接」（不是只关 TUN 开关），必要时重启手机。
> 结论：VPN 完全断开后即可，服务本身无问题。看剧期间建议全程不开 VPN（上游接口国内可直连）。

---

## 四、定期更新（可完全脱离电脑）

守护进程默认**每 6 小时**检查一次上游版本；发现新版会自动下载 → 备份 → 替换 → 重新注入手机界面增强 → 拉起服务。**全程在手机本地完成，不需要电脑参与。**

手动一键更新：

```bash
hg update
```

其他常用（`hg` 是安装时自动装好的快捷命令）：

```bash
hg status     # 版本 / 运行状态 / 当前访问地址
hg restart    # 重启服务
hg stop       # 停止服务
hg mobile     # 只重新注入手机界面增强
hg open       # 在浏览器打开网页
hg log        # 最近服务日志
```

更新过程的关键行为：

- **多源下载**：依次尝试直连 `codeload.github.com` 与 3 个公共镜像，任一成功即可。国内网络时段性波动也能过，不必再挂代理。
- **备份**：旧版移到 `~/hongguo-android/backup-时间戳`，保留最近 3 份，随时可回滚。
- **保留身份**：`server/config/apikeys.json` 及本地 config 会复制到新版，不会因升级触发风控。
- **自动恢复手机界面**：上游 `index.html` 被替换后会重新执行 `mpatch.sh` 注入 `mobile.css/mobile.js`，不会退回桌面版布局。
- **自动重启**：杀掉旧进程后由守护进程在 20 秒内拉起新版。

更新记录见 `~/hongguo-android/update.log`。想改检查间隔：编辑 `~/hongguo-android/daemon.sh` 里的 `INTERVAL_H`，然后 `hg restart`。

> 实测（2026-12-04，OPPO + 联通 4G）：直连 `api.github.com` 与 `codeload.github.com` 均 200，下载 894KB 源码包速度约 780KB/s。
> 完整跑过一次「1.3.0 → 1.4.0」升级：版本回流、界面注入保留、备份生成、服务自动恢复，全部正常。

---

## 五、桌面一键图标：点一下 = 更新 + 启动 + 打开

把整套流程压成一个桌面图标：**点一下 → 检查更新 → 保证服务在跑 → 自动打开浏览器上的短剧页面**。之后完全不用开终端敲命令。

### 1. 装 Termux:Widget

必须和 Termux **同源同签名**，否则它读不到 `~/.shortcuts/`，添加小部件时列表是空的。

```bash
# 电脑上，手机已连 USB 调试
adb install -r termux-widget.apk
```

或手机浏览器打开 <https://github.com/termux/termux-widget/releases>，下 `termux-widget-app_v0.15.0+github.debug.apk`（10.8MB）安装。

### 2. 脚本已在 `~/.shortcuts/红果短剧`

`install.sh` 会自动部署。若缺失，手动补：

```bash
mkdir -p ~/.shortcuts
cp ~/hongguo-android/shortcut-一键启动.sh ~/.shortcuts/红果短剧
chmod 755 ~/.shortcuts/红果短剧
```

先单独跑一次确认正常：

```bash
bash ~/.shortcuts/红果短剧
```

### 3. 添加到桌面（只能手动做）

长按桌面空白处 → **小部件 / 卡片** → 找到 **Termux:Widget** → 拖到桌面 → 在弹出列表里选 **红果短剧**。

- OPPO / ColorOS：长按桌面 → 「卡片」→ 第三方卡片 → Termux:Widget
- 若只想要一个图标：把部件缩到 1×1，即变成单图标样式

> Android 不允许命令行往桌面加小部件，这一步必须手动点。

### 4. 两个一次性授权

**① 「显示在其他应用上层」——必须先给，否则点了直接报错**

没这个权限，点图标会弹：

> Termux requires "Display over other apps" permission to start terminal sessions from background on Android >= 10.

去设置 → 应用管理 → Termux → 其他权限 → **悬浮窗** → 允许（详见第二节第 7 步）。

**② 「Termux 想要打开 Chrome」——首次点图标时会弹**

勾上「始终允许打开」再点「打开」。授权一次后永久生效，之后点图标直接落到页面。

### 脚本做了什么

| 步骤 | 行为 |
|---|---|
| 保活锁 | `termux-wake-lock`，防息屏后进程被冻结 |
| 守护进程 | 没在跑就拉起（更新完靠它重启新版服务） |
| 检查更新 | 先做 5 秒网络探活，没网直接跳过不会卡；已是最新版 2~3 秒返回 |
| 等就绪 | 轮询 `/health` 最多 40 秒，失败则强制重启一次再等 30 秒 |
| 打开网页 | `am start` 拉起 Chrome 打开 `http://127.0.0.1:8787/` |

任一环节失败都不中断，最后一定尽力把页面打开。实测：**冷启动**（服务与守护进程全部停止）到页面出现约 20 秒；**已运行时**约 2.5 秒。

---

## 六、网络问题

脚本已内置多源回退，正常情况无需干预。若全部源都不可达（提示「所有接口源均不可达」），再临时借用电脑代理：

```bash
HG_PROXY=http://192.168.x.x:7890 hg update
```

例如 Mac 上 Clash 的局域网地址是 `192.168.x.x:7890`（需 Clash 开启「允许 LAN 连接」），手机与 Mac 在同一 WiFi 时可用。没有代理就换个网络或稍后重试。

---

## 七、文件清单

### 仓库里有什么

| 文件 | 作用 |
|---|---|
| `install.sh` | 一键安装：装依赖 → 拉源码 → 生成脚本 → 配开机自启 → 起服务 |
| `daemon.sh` | 守护进程：健康探测、崩溃重启、定时检查更新、维持唤醒锁 |
| `update.sh` | 更新逻辑：多源拉 release → 备份 → 替换 → 重新注入补丁 → 重启 |
| `status.sh` | 打印版本、进程状态、访问地址、最近日志 |
| `stop.sh` | 停止服务与守护进程 |
| `hg` | 快捷命令（装到 `$PREFIX/bin/hg`），`hg help` 看全部子命令 |
| `shortcut-一键启动.sh` | 桌面一键图标的脚本源，部署到 `~/.shortcuts/` |
| `sources.list` | 可选：Termux 清华镜像源，国内装包快很多 |
| `test.sh` | 端到端自测：拉一集的播放地址，验证取址链路是否通 |

### 部署后在手机上生成的

| 路径 | 来源 |
|---|---|
| `~/hongguo-web/` | `install.sh` 按上游 release 拉取，即项目本体 |
| `~/hongguo-mobile/` | [补丁仓库](https://github.com/yezi5yue/hongguo-mobile-patch) 的 `i.sh` 或 `install.sh` 部署 |
| `~/.shortcuts/红果短剧` | `install.sh` 从 `shortcut-一键启动.sh` 复制 |
| `~/.termux/boot/hongguo-web` | `install.sh` 写入的开机自启脚本 |
| `~/hongguo-android/backup-*` | 每次更新前的旧版本，保留最近 3 份 |
| `~/hongguo-android/update.log` | 更新与运行日志 |

配套 Android 应用：**Termux**、**Termux:API**、**Termux:Boot**、**Termux:Widget**（四个都必须同源同签名）。

> 仓库里**不含** `mobile.css` / `mobile.js` / `mpatch.sh`（由补丁仓库维护，避免两处版本漂移），也**不含**任何 APK（请从各自官方 releases 下载）。

---

## 八、常见故障

### 症状：点桌面图标，弹 "Termux requires Display over other apps permission"

原文：

> Termux requires "Display over other apps" permission to start terminal sessions from background on Android >= 10. Grants it from Settings -> Apps -> Termux -> Advanced

**这不是脚本问题，是 Termux 缺悬浮窗权限。** Android 10 起禁止应用从后台拉起界面（BAL 限制），Termux 拿「悬浮窗」权限作为豁免，没有它就连终端会话都开不起来。

开启：设置 → 应用管理 → Termux → 其他权限 → **悬浮窗** → 允许。
验证：`cmd appops get com.termux SYSTEM_ALERT_WINDOW` 应输出 `allow`。

> `adb shell cmd appops set com.termux SYSTEM_ALERT_WINDOW allow` 一般行不通——ColorOS 上 shell（uid 2000）没有 `MANAGE_APP_OPS_MODES`，会报 SecurityException。`pm grant` 同理。这个开关只能手动拨。

### 症状：网页打不开，但 `ps` 看到 node 进程还在

**这是 Android 冻结后台进程造成的，不是服务崩溃。** 典型特征：进程状态看似正常（`do_epoll_wait`），但 `/health` 请求超时；此时新进程再启动会报 `EADDRINUSE`。

排查顺序：

1. 确认 Termux:API 已安装（不是 `pkg install termux-api` 那个包，是 APK 应用）：
   ```bash
   pm list packages | grep com.termux.api
   ```
   没有输出 → 装 `https://github.com/termux/termux-api/releases`，装完重跑 `daemon.sh`。
2. 确认唤醒锁已生效：
   ```bash
   dumpsys power | grep termux
   ```
   应能看到 `PARTIAL_WAKE_LOCK 'termux:service-wakelock'`。
3. 给 Termux 关掉电池优化（见第二节第 5 步）。

新版 `daemon.sh` 每 20 秒做一次 health 探测，发现不响应会 `kill -9` 掉僵尸进程再重启，所以即使偶发冻结也能自愈。

### 症状：改了样式但手机没变化

补丁注入时会给资源加内容指纹（`mobile.css?v=xxxxxxx`），正常刷新即可生效。若仍是旧样式，说明浏览器缓存了 HTML，强制刷新一次或清一下 Chrome 缓存。

---

## 九、已知限制

- Termux 无法保证和服务器一样的 24/7 在线；电池优化、系统杀后台、手机重启都可能中断，脚本已尽力规避但不能 100% 保证。
- 短剧播放取址依赖红果官方 App 接口。接口一旦改版，得等上游 [`sunnysky123/hongguo-web`](https://github.com/sunnysky123/hongguo-web) 的作者发新版，本机的自动更新会跟着拉下来——**在作者发版之前，任何人都无法自行修复，这不是本部署方案能解决的问题**。
- 手机界面增强依赖上游页面的 DOM 结构（约 30 个锚点，核心 6 个 id）。若上游大改版导致锚点消失，[补丁仓库](https://github.com/yezi5yue/hongguo-mobile-patch) 需要跟进适配，期间界面会退回桌面版布局（播放功能不受影响）。
- 热点共享仅限连接该热点的设备；外网访问需内网穿透（本项目未包含）。
- 本项目只是**部署脚本**，不分发任何视频内容，也不绕过上游的取址逻辑；内容版权与合规责任在使用者自身。
