<div align="center">
  <img src="./assets/icon.png" width="72" height="72" alt="biliLive-monitor" />
  <h1>biliLive-monitor</h1>
  <p><a href="https://github.com/renmu123/biliLive-tools">biliLive-tools</a> 移动端客户端（Android / iOS）</p>
  <p>
    <a href="https://github.com/2211739979/biliLive-monitor/releases/latest"><img src="https://img.shields.io/github/v/release/2211739979/biliLive-monitor?color=2563eb&label=Release" alt="Release" /></a>
    <a href="https://github.com/2211739979/biliLive-monitor/releases"><img src="https://img.shields.io/github/downloads/2211739979/biliLive-monitor/total?color=0d9f6e&label=Downloads" alt="Downloads" /></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-64748b" alt="MIT License" /></a>
  </p>
</div>

`biliLive-monitor` 是基于 Flutter 开发的 `biliLive-tools` 移动端控制与看播客户端。应用直连用户自建的 `biliLive-tools` 后端服务，配置与凭据仅存储在本地设备，不经过第三方服务器。

## 界面预览

![核心界面预览](./docs/screenshots/showcase-main.png)

![登录、配色与更新预览](./docs/screenshots/showcase-details.png)

## 功能说明

| 模块 | 说明 |
| --- | --- |
| 直播间监控 | 支持 B站、抖音、斗鱼、虎牙房间状态监看；首页提供 2×3 监控墙，录制页支持渐隐列表与宫格视图切换 |
| 实时看播与回放 | 通过服务端代理播放直播流与往期录播，支持 SSE 实时弹幕、醒目留言筛选、横竖屏全屏、纯音频听播及 Android 画中画（PiP） |
| 录制与房间管理 | 支持跳过本场、停止/恢复录制、单房间配置（自动录制、仅录音频、开播提醒）及系统分享/剪贴板快速添加房间 |
| 任务队列与存储 | 实时查看转码、弹幕处理与 B站投稿进度，支持异常任务重试、成品清理与服务端磁盘空间监测 |
| 账号授权 | 支持 B站客户端本机授权（支持扫码兜底）与斗鱼扫码绑定/刷新，自动监测 Cookie 有效期 |
| 通用功能 | 同局域网服务端自动发现、开播/异常/低磁盘通知、云雾/暖杏/薄荷三套主题、应用内检测并覆盖更新 |

## 安装

从 [Releases](https://github.com/2211739979/biliLive-monitor/releases/latest) 下载对应平台安装包：

- **Android**：下载并安装 `biliLive-monitor-v*-arm64.apk`。后续版本支持在应用内自动检测并覆盖更新。
- **iOS**：下载 `biliLive-monitor-v*-ios-unsigned.ipa`，通过 AltStore、TrollStore 或 Sideloadly 自签安装。

## 连接配置

首次启动时需填写以下两项信息：

| 配置项 | 说明 |
| --- | --- |
| 服务器地址 | `biliLive-tools` 后端服务地址，默认端口为 `18010`（非 `3000` 网页端端口），例如 `http://192.168.1.10:18010`；改成自定义端口时必须写全，例如 `http://192.168.1.10:13000` |
| 访问密码 | `biliLive-tools` 登录密码；Docker 部署对应环境变量 `BILILIVE_TOOLS_PASSKEY` |

同一 Wi-Fi 环境下，登录页会自动扫描局域网内可用的服务端实例（同时探测 `18010` 与 `13000`）。如果手填的端口返回的是网页页面，客户端会自动再试一次 `地址/api`——全栈版 Docker 镜像的 Caddy 会把 `/api` 反代到 `18010`，所以 `http://IP:13000/api` 也能登录。若只填 IP，默认端口无响应时会自动尝试 `13000`，并把连通地址写回配置。

服务端必须监听局域网地址，手机才连得上：桌面版 / CLI 配置 `"host": "0.0.0.0"`，Docker 部署则把端口同时映射到宿主机，例如 `"13000:13000"`。

### 公网 / 远程服务器

客户端不限制地址类型，公网 IP、域名、自定义端口都能直接填，例如 `http://1.2.3.4:13000` 或 `https://live.example.com`。登录时若 http/https 或端口猜错，会自动换另一个协议与 `13000` 端口重试一次。要让它真的连得上，服务端需要满足：

1. 监听 `0.0.0.0`（Docker 镜像自带，桌面版/CLI 要在设置里改），并用 `ss -lntp | grep 13000` 确认显示 `0.0.0.0:13000` 或 `*:13000`。
2. 云服务器安全组、系统防火墙放行该端口：`ufw allow 13000/tcp`，或 `iptables -I INPUT -p tcp --dport 13000 -j ACCEPT`。
3. 家庭宽带要把路由器该端口转发到服务端内网 IP；运营商大内网（CGNAT）需改用 frp、Cloudflare Tunnel 之类隧道，客户端填隧道域名。
4. 从外网自测：`curl -H "Authorization: 你的密码" http://公网IP:13000/common/version`，返回版本号或 `401` 才算通；返回 HTML 说明这个端口是网页端，不是 API。
5. 用 HTTPS 反代（自签证书也行，客户端不校验证书链）时，记得反代要把 `Authorization` 头透传给后端，否则会一直提示密码不对。

版本变更记录见 [CHANGELOG.md](./CHANGELOG.md)。

## 从源码构建

环境要求：Flutter 3.x，Dart `>= 3.10`。

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64 --split-per-abi
```

## 许可证与致谢

- 服务端能力由 [renmu123/biliLive-tools](https://github.com/renmu123/biliLive-tools) 提供。
- 本项目基于 [MIT License](./LICENSE) 开源。
