# Multi-EasyGost v3 重写方案（放弃 v2）- 修订版

> 修订说明：根据红队审核（同会话）必改项 1-12 全量修正。

## 0. 目标 / 非目标

### 目标
- 放弃 gost v2（ginuerzh/gost），全面切换到 gost v3（go-gost/gost，稳定版线）。
- 保留本脚本的交互式菜单、rawconf 多规则管理、systemd 管理、定时重启、TLS 证书申请/上传能力。
- 保留 SS 由 `rockszq/Shadowsocks-Rust` 管理的现有决策（不回退 gost 内置 SS）。
- 在 v3 语义下等价覆盖现有功能：tcp+udp 转发、加密隧道转发（tls/ws/wss）、解密转发（tls/ws/wss）、socks5/http 代理、简单均衡负载、CDN 自选节点转发（ws/wss 等价；cdnno 降级说明见 3.6）。

### 非目标
- 不兼容 v2 的 config.json/ServeNodes/ChainNodes 格式。
- 不承诺 v2 客户端/服务端与 v3 端混跑互通（relay 协议/实现细节存在差异风险）；要求中转端与落地端**同步升级**。
- 不引入 gost v3 的高级新功能（限速、认证插件、API、观测等）到菜单；只做等价重写。
- 不自动迁移旧 `/etc/gost/config.json`（v2）内容到 v3；只保证 rawconf 可继续生成新 v3 配置。

## 1. 方案对比与最优解选择

| 方案 | 描述 | 优点 | 缺点 | 结论 |
|---|---|---|---|---|
| A. v3-only 重写（选） | rawconf 保留，生成器/安装/服务管理全部切 v3 | 语义清晰、维护成本低、无双栈分支 | 需要两端同步升级 | **最优** |
| B. v2/v3 双栈兼容 | 同时支持 v2/v3 | 理论兼容面大 | 分支爆炸、测试矩阵翻倍、rawconf 语义冲突、易出隐蔽 bug | 否 |
| C. 仅 bump v2 版本 | 升到 2.11.5/2.12.0 | 改动小 | 仍是停更线，用户已要求放弃 v2 | 否 |
| D. 原生 v3 YAML 手写，不保留 rawconf | 直接编辑 gost.yml | 更“v3 原生” | 破坏现有 show/delete/多规则工作流 | 否 |

**最优解 = A**：保留“rawconf 作为规则抽象 + 脚本生成运行配置”的既有产品形态，只替换底层内核到 v3。

## 2. 关键设计决策

### 2.1 rawconf 格式保持不变
- 继续使用：`flag_a/flag_b#flag_c#flag_d`（一行一规则）。
- 理由：`show_all_conf`/删除/已有用户习惯全部复用；生成器是唯一需要重写的边界。
- 兼容：旧 rawconf 可直接生成 v3 配置（字段语义不变）。**例外：`ss/...` 行**——v2 内置 SS 已被 ss-rust 替代，生成器遇到 `ss` 行时**跳过并输出醒目 warning**（提示用 Shadowsocks-Rust），不写入 gost 配置、不报 config error 崩溃；`show_all_conf` 将其显示为“ss(已废弃,请用SS-Rust)”。

### 2.2 运行配置输出 v3 JSON（`/etc/gost/gost.json`）
- 选择 JSON 而非 YAML：bash 生成稳定；v3 官方同时支持 JSON/YAML。
- 规范路径：`gost_conf_path=/etc/gost/gost.json`。
- 全量 touchpoint（必须一致）：`gost_conf_path` 变量、`Install_ct` 创建目录/写默认配置、`Install_ct` 成功校验、`Restart_ct` 重建配置、菜单 7 新增流程的 `rm -rf`/重建、菜单 9 删除流程的 `rm -rf`/重建、`check_nor_file` 清理、`checknew`（arch 映射/版本显示/二进制替换，不触碰配置与 rawconf）、repo 模板文件（`config.json` -> `gost.json`）、`gost.service` 的 `-C` 参数、README。
- 迁移：若存在旧 `/etc/gost/config.json`（v2）仅提示“检测到旧 v2 配置，需重新生成/重新安装”；**不自动转换、不删除**。旧文件保留不影响运行。

### 2.2.1 安装/清理契约（防止误删 rawconf）
- `Install_ct()`（全新安装/重装）：
  - 备份 `/etc/gost/rawconf`（若存在）到临时路径；执行安装；恢复 rawconf（保留用户规则）。
  - `gost.service`：始终从仓库 raw 下载/覆盖写入（URL 指向 `rockszq/Multi-EasyGost`），然后 `systemctl daemon-reload`。
  - `gost.json`：**不从仓库下载**；仅当 `/etc/gost/gost.json` 不存在时本地创建默认空模板 `{"services":[],"chains":[]}`；若已存在则保留不覆盖。
  - 不下载/不写旧 `config.json`；若检测到旧 `/etc/gost/config.json` 仅提示。
  - 成功校验使用 `/etc/gost/gost.json`。
- `check_nor_file()`（清理函数）：**不得删除 `/etc/gost/rawconf`**。仅清理二进制/服务文件/旧 config 残留（`/usr/bin/gost`、`/usr/lib/systemd/system/gost.service`、可清理旧 `/etc/gost/config.json` 残留）；不删除现有 `/etc/gost/gost.json`（由 Install_ct 按“缺失才创建”规则处理）。`rawconf` 只在用户明确卸载（Uninstall_ct）时随 `/etc/gost` 一并删除。
- `Uninstall_ct()`：保持全清理（含 `/etc/gost`），但输出提示“将删除 rawconf 规则”。

### 2.3 安装源与版本
- 仓库：`go-gost/gost`（替换 `ginuerzh/gost`）。
- 默认版本：`ct_new_ver="3.3.3"`（稳定版，固定默认）。
- 资产命名：`gost_${ct_new_ver}_linux_${arch}.tar.gz`。
- 架构映射：
  - `x86_64`(uname) -> `amd64`
  - 用户手输透传前先做已知别名归一：`386->386`、`armv5->armv5`、`armv6->armv6`、`armv7->armv7`、`armv8/arm64->arm64`、`amd64->amd64`、`amd64v3->amd64v3`、`s390x/riscv64/loong64` 原样、`mips_hardfloat/mips_softfloat/mipsle_hardfloat/mipsle_softfloat/mips64_hardfloat/mips64le_hardfloat` 原样。
  - 对 `mips/mipsle/mips64/mips64le` 这类不完整输入：提示用户选择具体 v3 资产名（hardfloat/softfloat），不盲目透传。
- 解压：`tar -xzf gost_${ct_new_ver}_linux_${arch}.tar.gz gost`（仅解出二进制；若 tar 不支持该写法则解压后 mv gost 二进制）。校验二进制存在后 `mv gost /usr/bin/gost && chmod +x /usr/bin/gost`。
- 安装后清理下载包与解压残留。

### 2.4 systemd / 路径
- `gost.service`：`ExecStart=/usr/bin/gost -C /etc/gost/gost.json`，保留 `Restart=on-failure`、`LimitNOFILE=65536`。
- 安装时覆盖写入 `/usr/lib/systemd/system/gost.service`，随后 `systemctl daemon-reload`，再 `systemctl enable gost && systemctl restart gost`。
- 安装成功校验：`/usr/bin/gost` + `/usr/lib/systemd/system/gost.service` + `/etc/gost/gost.json`。

### 2.5 checknew() / 更新
- `checknew()` 仅做**二进制更新**（不调用会清配置的 Install_ct 全流程）。
- 流程：显示当前 `gost -V` 原始输出；提示确认；复用与 Install_ct 相同的 arch 检测/映射函数 + `ct_new_ver`（默认 3.3.3，可后续手动改变量/升级脚本版本）下载 `gost_${ct_new_ver}_linux_${arch}.tar.gz`；解压替换 `/usr/bin/gost`；`systemctl restart gost`；**不触碰 `/etc/gost/gost.json` 与 `/etc/gost/rawconf`**。
- 版本比较：若能从 `gost -V` 解析出版本则显示，否则显示“无法解析版本号，按确认结果继续”。
- 删除/不再使用 `check_new_ver()` 的 ginuerzh API 逻辑（死代码清理）。

## 3. v3 配置映射（逐类型）

> 约定：每条 rawconf 规则展开为 1~N 个 service（和 0~1 个 chain）。命名：service=`svc-<line>-tcp|udp|socks|http|relay`，chain=`chain-<line>`。

### 3.1 不加密转发（nonencrypt）
rawconf: `nonencrypt/<s_port>#<d_ip>#<d_port>`
- 2 个 service：
  - tcp: `{name:"svc-<i>-tcp", addr:":<s_port>", handler:{type:"tcp"}, listener:{type:"tcp"}, forwarder:{nodes:[{name:"target-0",addr:"<d_ip>:<d_port>"}]}}`
  - udp: 同上 type=udp

### 3.2 加密隧道转发 client（encrypttls/encryptws/encryptwss）
rawconf: `encrypt{tls|ws|wss}/<s_port>#<d_ip>#<d_port_raw>`（d_port_raw 可能含 `?secure=true`）
- 语义（与 v2 一致）：本地监听 tcp/udp，**通过 relay 链转发到远端 relay 服务**；最终目标由远端 decrypt 侧决定。**client 侧无 forwarder**。
- 解析（显式规则）：`d_port = d_port_raw` 按 `?` 分割取第一段（纯端口）；`secure = (d_port_raw 包含 "secure=true")`；否则 `secure=false`。rawconf 原样保留后缀，**仅生成 v3 配置时归一化**；v3 `addr` 中绝不带原始 query string。
- 2 个 service（入口）：
  - tcp: `{name:"svc-<i>-tcp",addr:":<s_port>",handler:{type:"tcp",chain:"chain-<i>"},listener:{type:"tcp"}}`
  - udp: `{name:"svc-<i>-udp",addr:":<s_port>",handler:{type:"udp",chain:"chain-<i>"},listener:{type:"udp"}}`
- 1 个 chain：
  - `name:"chain-<i>", hops:[{name:"hop-<i>", nodes:[{name:"node-0", addr:"<d_ip>:<d_port>", connector:{type:"relay"}, dialer:{type:"tls"|"ws"|"wss"}}]}]}`
- dialer.tls（仅当 secure=true）：`dialer.tls={secure:true, serverName:"<d_ip>"}`（与 dialer.type 同级；serverName 取 d_ip，d_ip 为域名时即域名）。secure=false 时不输出 tls 对象。

### 3.3 解密转发 server（decrypttls/decryptws/decryptwss）
rawconf: `decrypt{tls|ws|wss}/<s_port>#<d_ip>#<d_port>`
- 语义：本机 relay 服务接收隧道流量并转发到目标（target 在本侧）。
- 1 个 service：
  - `{name:"svc-<i>-relay", addr:":<s_port>", handler:{type:"relay"}, listener:{type:"tls|ws|wss"}, forwarder:{nodes:[{name:"target-0",addr:"<d_ip>:<d_port>"}]}}`
- 证书条件（显式，替代旧“目录存在”判断）：当 listener 为 tls 或 wss 时，若 `/root/gost_cert/cert.pem` 与 `/root/gost_cert/key.pem` **同时存在** -> `listener.tls={certFile:"/root/gost_cert/cert.pem", keyFile:"/root/gost_cert/key.pem"}`；若目录存在但文件不全 -> 输出 warning 并不设置 tls（避免半配置）；若都不存在 -> 不设置 tls。

### 3.4 socks5/http 代理（gost 内置部分保留）
rawconf: `socks/<s_port>#<d_ip>#<d_port>`、`http/<s_port>#<d_ip>#<d_port>`（沿用既有字段语义：s_port=password, d_ip=username, d_port=listen port）
- socks5：`{name:"svc-<i>-socks5", addr:":<d_port>", handler:{type:"socks5", auth:{username:"<d_ip>", password:"<s_port>"}, metadata:{udp:true, udpBufferSize:4096}}, listener:{type:"tcp"}}`
- http：`{name:"svc-<i>-http", addr:":<d_port>", handler:{type:"http", auth:{username:"<d_ip>", password:"<s_port>"}}, listener:{type:"tcp"}}`

### 3.5 均衡负载（peerno/peertls/peerws/peerwss）
rawconf: `peer*/<s_port>#<iplist_file>#<strategy>`
- selector.strategy 映射：`round->round, random->rand, fifo->fifo`；未知值告警并回退 `round`。
- iplist：读取 `/root/<iplist_file>.txt`，每行一个 `ip:port`，忽略空行/注释行；为空则告警并跳过该规则。
- peerno（本地转发均衡，无隧道）：2 个 service（`handler/listener`=tcp|udp），`forwarder.nodes` 展开为节点列表，`forwarder.selector={strategy:"<mapped>"}`。
- peertls/peerws/peerwss（隧道均衡，client 侧）：2 个 service tcp/udp 带 `handler.chain`，**无 forwarder**；1 个 chain，hop.selector={strategy:"<mapped>"}，hop.nodes 为 iplist 展开（每节点 `addr=<ip:port>, connector:{type:"relay"}, dialer:{type:"tls|ws|wss"}`）。

### 3.6 CDN 转发（cdnno/cdnws/cdnwss）
rawconf: `cdn*/<s_port>#<d_ip>#<d_port_host>`（现有语义：d_ip 存 `ip:port`，d_port_host 存 host/domain；d_port_host **不是端口**）
- cdnws/cdnwss（等价主路径）：2 个 service tcp/udp + chain，**无 forwarder**；chain node `addr="<d_ip>"`, `connector.type=relay`, `dialer.type=ws|wss`, `dialer.metadata.host="<d_port_host>"`。
- cdnno（降级，显式映射）：
  - 生成时输出 warning：“cdnno 在 v3 中不支持 host 注入，已降级为普通 tcp/udp 转发（忽略 host）；建议改用 cdnws/cdnwss”。
  - 2 个 service：`svc-<i>-tcp` / `svc-<i>-udp`，`handler.type=tcp|udp`，`listener.type=tcp|udp`，`forwarder.nodes=[{name:"target-0",addr:"<d_ip>"}]`（**addr 使用 raw `d_ip` 原值，即 ip:port；绝不拼接 d_port_host**），无 chain。
  - `d_port_host` 仅读取用于 warning/展示，不进入 v3 配置。

### 3.7 多规则聚合 / JSON 骨架
- 顶层：`{"services":[...], "chains":[...]}`
- 聚合规则：遍历 rawconf 每行；每行产出 `svc_objs[]` 和可选 `chain_obj`；追加到总数组。无 chain 时输出 `"chains":[]` 或省略（选固定输出空数组，稳定）。
- 逗号控制：沿用现有“首元素特殊处理”的写法，但改为围绕 JSON 数组元素；每插入一个对象前根据是否首个决定逗号。
- 最小合法空配置：`{"services":[],"chains":[]}`

## 4. 需要修改的文件

- `gost.sh`：版本/仓库/arch/下载解压/校验；checknew 重写为二进制更新；config 路径全量切换；生成器重写（confstart/writeconf/method/multiconf*）为 v3 JSON；ss 行 warning；socks5 udp metadata；selector random->rand；文案；版本号提升到 `3.0.0`（标识 v3 内核切换）。
- `gost.service`：`ExecStart=/usr/bin/gost -C /etc/gost/gost.json`。
- `config.json` -> 新增/替换为 `gost.json`（v3 空模板：`{"services":[],"chains":[]}`）；脚本不再引用 `config.json`。
- `README.md`：标注 v3（go-gost/gost）、两端同步升级、cdnno 降级说明、SS 由 ss-rust 管理。
- `docs/v3-rewrite-plan.md`：本方案。

## 5. 风险与缓解

| 风险 | 影响 | 缓解 |
|---|---|---|
| v2/v3 relay 不互通 | 混部隧道失败 | README/脚本显著提示“两端必须同为 v3”；版本号 3.0.0 |
| ws/wss host、tls secure/serverName 字段位置错误 | CDN/证书校验失败 | 按 gost v3 docs 映射：dialer.metadata.host、dialer.tls.secure/serverName、listener.tls.certFile/keyFile |
| 资产命名/arch 映射遗漏 | 某些架构安装失败 | 显式映射表 + mips 细分提示 |
| 旧 rawconf 中 ss 行 | 生成异常/误导 | 显式 warning+跳过（不 silent drop） |
| systemd 旧服务文件指向 config.json | 启动失败 | 安装覆盖 service + daemon-reload |
| checknew 误走 v2 逻辑 | 降级/破坏 | checknew 重写为 v3 二进制-only 更新 |

## 6. 验证计划（实施后）

静态（本地）：
- `bash -n gost.sh` 语法检查。
- 样例 rawconf 渲染 `gost.json`，python 校验 JSON 合法并断言关键结构：
  - nonencrypt => 2 services(tcp/udp) + forwarder + 无 chain
  - encrypttls/ws/wss => 2 services(tcp/udp) + chain + **无 forwarder**（红队 #1）
  - decrypttls/wss+cert => 1 relay service + forwarder + listener.tls.certFile/keyFile（#4）
  - socks5 => handler.metadata.udp=true（#6）
  - peertls + random => hop.selector.strategy=rand，无 forwarder（#3/#11）
  - cdnws => dialer.metadata.host 存在，无 forwarder（#2）
  - cdnno => forwarder.addr == raw d_ip（ip:port），**不包含 host**（#10复核）
  - ss 行 => 被跳过并有 warning（#7）
  - `?secure=true` => dialer.tls.secure=true + serverName，且 addr 不含 query（#1/#4/#3复核）
  - checknew/Install_ct 不删除 rawconf（代码审查断言）
- grep 确认脚本逻辑无 `ginuerzh/gost`、无 `/etc/gost/config.json` 引用（历史注释除外）。

实机冒烟（用户 VPS）：
- 新装：v3 二进制安装、daemon-reload、systemd 启动成功、`gost -V`。
- tcp+udp 转发通。
- tls/ws/wss 隧道：中转+落地两端同 v3 通（含 wss+证书）。
- socks5（含 UDP）/http 代理通。
- 均衡负载 round/rand/fifo 生效。
- CDN ws/wss host 转发通；cdnno 降级 warning 可见。
- 删除规则/重启/定时重启/证书申请后配置生效。
- checknew 仅更新二进制、不破坏 gost.json/rawconf。

## 7. 实施顺序

1. 改 `gost.service` + 新 `gost.json` 模板（删除/替换 config.json 引用）。
2. 重写 `gost.sh`：版本/仓库/arch/下载解压/daemon-reload/checknew；配置生成器（v3 JSON 骨架）与映射；文案/版本 3.0.0。
3. 更新 `README.md`。
4. 静态自检 + 样例渲染。
5. 提交推送（用户已授权）。
