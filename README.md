# Multi-EasyGost 一键脚本使用指南（v3）

> 本仓库为 `rockszq/Multi-EasyGost`（fork of `KANIKIG/Multi-EasyGost`），用于个人维护。
> 当前版本基于 **gost v3（go-gost/gost）**，不兼容 gost v2 配置/链路。

## 特性
- 使用 systemd 管理 gost v3（`/etc/gost/gost.json`），支持多条转发规则。
- 支持 tcp+udp 不加密转发、加密隧道转发（tls/ws/wss）、解密对接转发。
- Shadowsocks 由 [Shadowsocks-Rust](https://github.com/rockszq/Shadowsocks-Rust) 管理（支持 SS2022/AEAD，替代 gost 内置落后 SS）。
- socks5/http 代理仍由 gost v3 提供。
- 支持简单均衡负载、CDN 节点转发、自定义 TLS 证书、定时重启。

## 重要说明
- **v3 与 v2 不互通**：中转端与落地端必须同步使用本脚本（v3）。
- 脚本保留 `rawconf` 规则管理；升级后请重新生成配置（不会自动迁移旧 v2 `config.json`）。
- `cdnno`（不加密转发 CDN）在 v3 中不支持 host 注入：脚本会降级为普通转发并给出警告，建议使用 `cdnws/cdnwss`。

## 启动脚本
```bash
wget --no-check-certificate -O gost.sh https://raw.githubusercontent.com/rockszq/Multi-EasyGost/master/gost.sh && chmod +x gost.sh && ./gost.sh
```
再次运行：`./gost.sh`

## 参考
- gost v3: https://github.com/go-gost/gost
- gost v3 文档: https://gost.run/
- Shadowsocks-Rust 管理脚本: https://github.com/rockszq/Shadowsocks-Rust
- 上游原项目: https://github.com/KANIKIG/Multi-EasyGost
