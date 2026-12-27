# 记录时光 · iOS 壳

把「记录时光」家庭账本网页封成 iPhone / iPad 通用 App 的 WKWebView 壳（支持 iPad mini 7 等 iPad），后端指向阿里云入口 `http://60.205.178.145:8765/`。

## 功能

- 全屏 WKWebView 加载手机版页面（视口宽度 = 手机，自动命中 ≤900px 手机版式）
- 首次启动：原生登录页填服务器地址 / 用户名 / 密码，凭据存本机钥匙串，之后自动 Basic 认证
- 下拉刷新；从后台回到前台超过 90 秒自动刷新（页面弹窗/输入中不打断）
- 连不上服务器时显示错误层（重试 / 改地址）
- 站外链接、`target=_blank` 用系统 Safari 打开
- iPhone 仅竖屏；iPad（含 iPad mini 7）支持横竖屏与旋转；顶部避开灵动岛，底部交给页面 `env(safe-area-inset-bottom)`。竖屏 iPad 命中网页手机版式，横屏按宽度自动切到宽屏版式

## 构建

Windows 上没有 Xcode，构建走 GitHub Actions（`macos-15`）：

- push 到 `main` 或手动触发 `build-ipa` 工作流
- 产物为**未签名** ipa，命名 `Shiguang-<版本>-b<构建号>-<YYYYMMDD-HHMMSS>.ipa`（如 `Shiguang-1.0.2-b3-20261226-193512.ipa`），发布在 Releases 的 `edge` 预发布里（每次构建覆盖）
- 图标由 `tools/make_icons.py`（Pillow 绘制，图案对应网页 favicon）在构建前生成，仓库里只存脚本

本地目录对应关系见 `project.yml`（XcodeGen 生成工程，bundle id `com.zuo.shiguang`，iOS 16.0+）。

## 本地构建（macOS + Xcode）

```bash
./build.sh      # 产物 dist/Shiguang-<版本>-b<构建号>-<YYYYMMDD-HHMMSS>.ipa（未签名）
```

需要：Xcode（已同意许可协议）、`brew install xcodegen`、`python3`（缺 Pillow 时脚本自动装）。

## 安装（未签名 ipa → 自签）

1. 电脑装 [爱思助手](https://www.i4.cn/)（或用 Sideloadly / AltStore）
2. 数据线连 iPhone / iPad，信任电脑
3. 爱思助手 → 我的设备 → 应用游戏 → 导入安装，选对应的 `Shiguang-<版本>-b<构建号>-<日期>.ipa`，按提示用 Apple ID 签名
4. 首次安装后需在 iPhone「设置 → 通用 → VPN与设备管理」里信任描述文件
5. 免费 Apple ID 签名 7 天过期，过期后重新签一次即可

## 注意

- 本仓库为公开仓库：默认服务器地址、登录页文案可见；**密码未写入代码**，只存在手机钥匙串
- 二进制图标不入库，构建时按 `tools/make_icons.py` 重新画
