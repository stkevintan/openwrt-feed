# stkevintan/openwrt-feed

个人 OpenWrt / ImmortalWrt 第三方软件包源（同时提供 **签名二进制源** 与 **`feeds.conf` 源码源**），托管于 GitHub Pages：

- 站点与软件源主页：**https://openwrt.divcat.net/**
- OpenWrt 25.12+（`apk` / ECDSA P-256 签名）：`https://openwrt.divcat.net/25.12/noarch/packages.adb`
- OpenWrt 24.10（`opkg` / `usign` 签名）：`https://openwrt.divcat.net/24.10/all`
- 支持架构：所有架构（所含包均为纯脚本/前端的 `all` / `noarch` 包）

## 包含软件包

| 软件包 | 中文语言包 | 当前版本 | 上游仓库 | 简介 |
| --- | --- | --- | --- | --- |
| `luci-app-homepage` | `luci-i18n-homepage-zh-cn` | `0.1.3-r1` | [stkevintan/luci-app-homepage](https://github.com/stkevintan/luci-app-homepage) | 轻量纯静态 Homepage 风格书签与服务导航面板 |
| `luci-app-ss-home` | `luci-i18n-ss-home-zh-cn` | `1.0.0-r1` | [stkevintan/luci-app-ss-home](https://github.com/stkevintan/luci-app-ss-home) | LuCI Shadowsocks-rust 回家服务端配置界面 |
| `luci-app-dothub-sync` | `luci-i18n-dothub-sync-zh-cn` | `0.1.1-r1` | [stkevintan/luci-app-dothub-sync](https://github.com/stkevintan/luci-app-dothub-sync) | 轻量无常驻 DotHub Dotfiles 清单与直连 URL/订阅配置拉取客户端 |

## 一键接入（路由器终端执行）

脚本会自动识别 OpenWrt 25.12+（`apk`）或 24.10（`opkg`），安装签名公钥、写入自定义源并执行验签更新：

```sh
wget -qO- https://openwrt.divcat.net/install.sh | sh
```

移除本源与公钥：

```sh
wget -qO- https://openwrt.divcat.net/install.sh | sh -s -- --uninstall
```

## 手动接入

### OpenWrt / ImmortalWrt 25.12+（`apk`）

```sh
wget -qO /etc/apk/keys/openwrt-divcat-net.pem \
  https://openwrt.divcat.net/keys/openwrt-divcat-net.pem

echo "https://openwrt.divcat.net/25.12/noarch/packages.adb" \
  >> /etc/apk/repositories.d/customfeeds.list

apk update
apk add luci-app-homepage luci-i18n-homepage-zh-cn
# 或安装 luci-app-ss-home：
apk add luci-app-ss-home luci-i18n-ss-home-zh-cn
```

### OpenWrt / ImmortalWrt 24.10（`opkg`）

```sh
wget -qO /etc/opkg/keys/3e534129aa674fc5 \
  https://openwrt.divcat.net/keys/3e534129aa674fc5

echo "src/gz stkevintan https://openwrt.divcat.net/24.10/all" \
  >> /etc/opkg/customfeeds.conf

opkg update
opkg install luci-app-homepage luci-i18n-homepage-zh-cn
# 或安装 luci-app-ss-home：
opkg install luci-app-ss-home luci-i18n-ss-home-zh-cn
```

## 作为源码 Feed 编译固件（`feeds.conf`）

```sh
echo "src-git stkevintan https://github.com/stkevintan/openwrt-feed.git" >> feeds.conf.default
./scripts/feeds update stkevintan
./scripts/feeds install -a -p stkevintan
```

## 维护与更新流程

- **新增包**：在 `packages.json` 的 `packages` 数组中登记上游仓库与 tag，运行 `bash scripts/sync-packages.sh --force`（或手动触发 `Sync Upstream Packages` workflow），合入 `main` 后自动编译、签名并发布到 `https://openwrt.divcat.net/`。
- **上游发新版本**：每日定时工作流 `Sync Upstream Packages` 会自动检测上游新 Release / Tag 并提 PR；合入后自动重建并发布。
- **签名密钥**：
  - `apk` 公钥：`keys/openwrt-divcat-net.pem`（私钥保存在 GitHub Actions Secret `APK_SIGN_PRIV_KEY`）
  - `opkg` `usign` 公钥：`keys/3e534129aa674fc5`（私钥保存在 GitHub Actions Secret `OPKG_USIGN_SEC_KEY`）

## License

Apache-2.0
