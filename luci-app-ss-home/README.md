# luci-app-ss-home

A small LuCI app that runs a [shadowsocks-rust](https://github.com/shadowsocks/shadowsocks-rust)
server (`ssserver`) on an OpenWrt / ImmortalWrt router, so phones and laptops
outside can "come home": reach devices on the LAN and use the router as their
internet exit (including whatever transparent proxy the router itself runs).

[中文说明](#中文说明)

## Features

- One page under **Services → SS Home**: enable, port, method, key, TCP/UDP.
- SS-2022 methods (`2022-blake3-aes-128-gcm` by default) plus legacy AEAD ones;
  key length is validated and a random key can be generated in the browser.
- A random key is seeded on first install.
- The listening port is opened in the `wan` zone through procd service data
  while the service runs; fw4 drops the rule as soon as it stops. No
  `/etc/config/firewall` edits.
- Listens on `[::]` (IPv4 + IPv6).
- Client import: a SIP002 `ss://` link and a Clash / Mihomo snippet that routes
  the router's LAN subnet (read from `network.lan`) through the node.
- English and Simplified Chinese.

## Requirements

- OpenWrt / ImmortalWrt with `firewall4` (23.05 or newer).
- `shadowsocks-rust-ssserver` — available in the ImmortalWrt `packages` feed.

## Build

In an OpenWrt / ImmortalWrt SDK or buildroot with the `luci` feed installed:

```sh
git clone https://github.com/stkevintan/luci-app-ss-home.git package/luci-app-ss-home
./scripts/feeds install luci-base shadowsocks-rust
make menuconfig   # LuCI → Applications → luci-app-ss-home
make package/luci-app-ss-home/compile V=s
```

Prebuilt packages (architecture independent) are attached to the
[releases](https://github.com/stkevintan/luci-app-ss-home/releases).

## Configuration

`/etc/config/ss-home`:

```
config ss_home 'config'
	option enabled '1'
	option port '38443'
	option method '2022-blake3-aes-128-gcm'
	option password '<base64 key>'
	option mode 'tcp_and_udp'      # or tcp_only
	option host 'home.example.com' # only used for the import link
```

## Security notes

Anyone holding the key can reach your LAN and use your connection. Share it
only with devices you own; rotate the key if a device is lost.

## 中文说明

在路由器上跑一个 shadowsocks-rust 服务端，外网手机/电脑把它当普通节点加进小火箭、Surge、Clash 等，
即可访问家里内网，出外网时也复用路由器自身的透明代理。

- 菜单：**服务 → SS 回家代理**，可设置启用、端口、加密方式、密钥、传输协议；
- 首次安装自动生成随机密钥；SS-2022 密钥长度会校验，可一键生成；
- 服务运行时自动在 `wan` 区域放行端口（procd 服务数据），停止后自动撤回，不改 `/etc/config/firewall`；
- 自动生成 `ss://` 导入链接和 Clash / Mihomo 片段（自动带上 LAN 网段分流规则）。

依赖 `shadowsocks-rust-ssserver`（ImmortalWrt packages 源已提供）和 `firewall4`。

## License

Apache-2.0
