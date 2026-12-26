#! /bin/bash
Green_font_prefix="\033[32m" && Red_font_prefix="\033[31m" && Green_background_prefix="\033[42;37m" && Font_color_suffix="\033[0m"
Info="${Green_font_prefix}[信息]${Font_color_suffix}"
Error="${Red_font_prefix}[错误]${Font_color_suffix}"
shell_version="3.0.0"
ct_new_ver="3.3.3"
gost_conf_path="/etc/gost/gost.json"
raw_conf_path="/etc/gost/rawconf"

function check_sys() {
  if [[ -f /etc/redhat-release ]]; then
    release="centos"
  elif cat /etc/issue | grep -q -E -i "debian"; then
    release="debian"
  elif cat /etc/issue | grep -q -E -i "ubuntu"; then
    release="ubuntu"
  elif cat /etc/issue | grep -q -E -i "centos|red hat|redhat"; then
    release="centos"
  elif cat /proc/version | grep -q -E -i "debian"; then
    release="debian"
  elif cat /proc/version | grep -q -E -i "ubuntu"; then
    release="ubuntu"
  elif cat /proc/version | grep -q -E -i "centos|red hat|redhat"; then
    release="centos"
  fi
  bit=$(uname -m)
}

function map_arch() {
  local input_arch="$1"
  case "$input_arch" in
    x86_64|amd64) echo "amd64" ;;
    386|i386|i686) echo "386" ;;
    armv5*) echo "armv5" ;;
    armv6*) echo "armv6" ;;
    armv7*|armhf) echo "armv7" ;;
    aarch64|armv8*|arm64) echo "arm64" ;;
    mips) echo "__ASK_MIPS__" ;;
    mipsle) echo "__ASK_MIPSLE__" ;;
    mips64) echo "__ASK_MIPS64__" ;;
    mips64le) echo "__ASK_MIPS64LE__" ;;
    mips_softfloat|mips_hardfloat|mipsle_softfloat|mipsle_hardfloat|mips64_hardfloat|mips64le_hardfloat|s390x|riscv64|loong64|amd64v3) echo "$input_arch" ;;
    *) echo "$input_arch" ;;
  esac
}

function detect_arch() {
  check_sys
  local mapped
  mapped=$(map_arch "$bit")
  if [[ "$mapped" == "__ASK_MIPS__" ]]; then
    echo -e "检测到 mips，请选择具体架构：mips_hardfloat / mips_softfloat"
    read -e -p "请输入:" bit
    mapped=$(map_arch "$bit")
  elif [[ "$mapped" == "__ASK_MIPSLE__" ]]; then
    echo -e "检测到 mipsle，请选择具体架构：mipsle_hardfloat / mipsle_softfloat"
    read -e -p "请输入:" bit
    mapped=$(map_arch "$bit")
  elif [[ "$mapped" == "__ASK_MIPS64__" ]]; then
    echo -e "检测到 mips64，请选择：mips64_hardfloat"
    read -e -p "请输入:" bit
    mapped=$(map_arch "$bit")
  elif [[ "$mapped" == "__ASK_MIPS64LE__" ]]; then
    echo -e "检测到 mips64le，请选择：mips64le_hardfloat"
    read -e -p "请输入:" bit
    mapped=$(map_arch "$bit")
  fi
  if [[ -z "$mapped" ]]; then
    echo -e "${Error} 无法识别架构，请手动输入（例如 amd64/arm64/armv7/mips_hardfloat）"
    read -e -p "请输入架构:" bit
    mapped=$(map_arch "$bit")
  fi
  bit="$mapped"
}

function Installation_dependency() {
  local dep_missing=0
  command -v wget >/dev/null 2>&1 || dep_missing=1
  command -v tar >/dev/null 2>&1 || dep_missing=1
  command -v gzip >/dev/null 2>&1 || dep_missing=1
  if [[ $dep_missing -eq 1 ]]; then
    if [[ ${release} == "centos" ]]; then
      yum install -y wget tar gzip
    else
      apt-get update
      apt-get install -y wget tar gzip
    fi
  fi
}

function check_root() {
  [[ $EUID != 0 ]] && echo -e "${Error} 当前非ROOT账号(或没有ROOT权限)，无法继续操作，请更换ROOT账号或使用 ${Green_background_prefix}sudo su${Font_color_suffix} 命令获取临时ROOT权限（执行后可能会提示输入当前账号的密码）。" && exit 1
}

function check_file() {
  if test ! -d "/usr/lib/systemd/system/"; then
    mkdir -p /usr/lib/systemd/system
    chmod -R 777 /usr/lib/systemd/system
  fi
}

function check_nor_file() {
  rm -rf "$(pwd)"/gost
  rm -rf "$(pwd)"/gost.tar.gz
  rm -rf "$(pwd)"/gost.service
  rm -rf "$(pwd)"/gost.json
  rm -rf "$(pwd)"/config.json
  rm -rf /etc/gost/config.json
  rm -rf /usr/lib/systemd/system/gost.service
  rm -rf /usr/bin/gost
}

function ensure_gost_json() {
  mkdir -p /etc/gost
  if [[ -f "/etc/gost/config.json" && ! -f "$gost_conf_path" ]]; then
    echo -e "${Info} 检测到旧 v2 配置 /etc/gost/config.json（不会自动迁移/删除）；将使用新的 $gost_conf_path"
  fi
  if [[ ! -f "$gost_conf_path" ]]; then
    echo '{"services":[],"chains":[]}' > "$gost_conf_path"
    chmod 644 "$gost_conf_path"
  fi
}

function backup_rawconf() {
  if [[ -f "$raw_conf_path" ]]; then
    cp -f "$raw_conf_path" /tmp/gost_rawconf.bak
  fi
}

function restore_rawconf() {
  if [[ -f /tmp/gost_rawconf.bak ]]; then
    mkdir -p /etc/gost
    mv -f /tmp/gost_rawconf.bak "$raw_conf_path"
  fi
}

function download_gost_binary() {
  local arch="$1"
  local ver="$2"
  local asset="gost_${ver}_linux_${arch}.tar.gz"
  local url="https://github.com/go-gost/gost/releases/download/v${ver}/${asset}"
  rm -rf gost.tar.gz gost "$asset"
  echo -e "${Info} 下载 ${url}"
  wget --no-check-certificate -O gost.tar.gz "$url"
  if [[ $? -ne 0 ]]; then
    echo -e "${Error} 下载失败：${url}"
    rm -rf gost.tar.gz
    return 1
  fi
  tar -xzf gost.tar.gz gost
  if [[ $? -ne 0 || ! -f gost ]]; then
    tar -xzf gost.tar.gz
    if [[ ! -f gost ]]; then
      echo -e "${Error} 解压失败或未找到 gost 二进制"
      rm -rf gost.tar.gz gost LICENSE README* README.* 2>/dev/null
      return 1
    fi
  fi
  mv -f gost /usr/bin/gost
  chmod +x /usr/bin/gost
  rm -rf gost.tar.gz LICENSE README* README.* 2>/dev/null
  return 0
}

function install_service_file() {
  wget --no-check-certificate -O gost.service https://raw.githubusercontent.com/rockszq/Multi-EasyGost/master/gost.service
  chmod 644 gost.service
  mv -f gost.service /usr/lib/systemd/system/gost.service
  systemctl daemon-reload
}

function Install_ct() {
  check_root
  backup_rawconf
  check_nor_file
  Installation_dependency
  check_file
  detect_arch
  echo -e "${Info} 将安装 gost v${ct_new_ver} (arch=${bit})"
  download_gost_binary "$bit" "$ct_new_ver" || { restore_rawconf; exit 1; }
  install_service_file
  ensure_gost_json
  restore_rawconf
  systemctl enable gost && systemctl restart gost
  echo "------------------------------"
  if test -a /usr/bin/gost -a /usr/lib/systemd/system/gost.service -a "$gost_conf_path"; then
    echo "gost安装成功（v3）"
  else
    echo "gost没有安装成功"
    rm -rf "$(pwd)"/gost
    rm -rf "$(pwd)"/gost.service
    rm -rf "$(pwd)"/gost.json
  fi
}

function Uninstall_ct() {
  echo -e "${Info} 将卸载 gost 并删除 /etc/gost（含 rawconf 规则）"
  systemctl stop gost 2>/dev/null
  systemctl disable gost 2>/dev/null
  rm -rf /usr/bin/gost
  rm -rf /usr/lib/systemd/system/gost.service
  rm -rf /etc/gost
  rm -rf "$(pwd)"/gost.sh
  systemctl daemon-reload 2>/dev/null
  echo "gost已经成功删除"
}

function Start_ct() {
  systemctl start gost
  echo "已启动"
}

function Stop_ct() {
  systemctl stop gost
  echo "已停止"
}

function Restart_ct() {
  rm -rf "$gost_conf_path"
  confstart
  writeconf
  conflast
  systemctl restart gost
  echo "已重读配置并重启"
}

function checknew() {
  check_root
  echo -e "${Info} 当前 gost 版本信息："
  gost -V 2>&1 || echo "(无法执行 gost -V)"
  echo -e "将从 go-gost/gost 下载 v${ct_new_ver} 二进制并替换（不触碰 ${gost_conf_path} 与 ${raw_conf_path}）"
  echo -n "是否更新(y/n): "
  read checknewnum
  if test "$checknewnum" = "y"; then
    detect_arch
    download_gost_binary "$bit" "$ct_new_ver" || exit 1
    systemctl restart gost
    echo -e "${Info} 更新完成"
  else
    exit 0
  fi
}
function read_protocol() {
  echo -e "请问您要设置哪种功能: "
  echo -e "-----------------------------------"
  echo -e "[1] tcp+udp流量转发, 不加密"
  echo -e "说明: 一般设置在国内中转机上"
  echo -e "-----------------------------------"
  echo -e "[2] 加密隧道流量转发"
  echo -e "说明: 用于转发原本加密等级较低的流量, 一般设置在国内中转机上"
  echo -e "     选择此协议意味着你还有一台机器用于接收此加密流量, 之后须在那台机器上配置协议[3]进行对接"
  echo -e "-----------------------------------"
  echo -e "[3] 解密由gost传输而来的流量并转发"
  echo -e "说明: 对于经由gost加密中转的流量, 通过此选项进行解密并转发给本机的代理服务端口或转发给其他远程机器"
  echo -e "      一般设置在用于接收中转流量的国外机器上"
  echo -e "-----------------------------------"
  echo -e "[4] 一键安装代理(SS via Shadowsocks-Rust / socks5+http via gost)"
  echo -e "说明: Shadowsocks 由 rockszq/Shadowsocks-Rust 管理(SS2022/AEAD); socks5/http 仍使用gost内置"
  echo -e "-----------------------------------"
  echo -e "[5] 进阶：多落地均衡负载"
  echo -e "说明: 支持按iplist文件实现简单均衡负载"
  echo -e "-----------------------------------"
  echo -e "[6] 进阶：转发CDN自选节点"
  echo -e "说明: 只需在中转机设置"
  echo -e "-----------------------------------"
  read -p "请选择: " numprotocol

  if [ "$numprotocol" == "1" ]; then
    flag_a="nonencrypt"
  elif [ "$numprotocol" == "2" ]; then
    encrypt
  elif [ "$numprotocol" == "3" ]; then
    decrypt
  elif [ "$numprotocol" == "4" ]; then
    proxy
  elif [ "$numprotocol" == "5" ]; then
    enpeer
  elif [ "$numprotocol" == "6" ]; then
    cdn
  else
    echo "type error, please try again"
    exit
  fi
}
function read_s_port() {
  if [ "$flag_a" == "socks" ]; then
    echo -e "-----------------------------------"
    read -p "请输入socks密码: " flag_b
  elif [ "$flag_a" == "http" ]; then
    echo -e "-----------------------------------"
    read -p "请输入http密码: " flag_b
  else
    echo -e "------------------------------------------------------------------"
    echo -e "请问你要将本机哪个端口接收到的流量进行转发?"
    read -p "请输入: " flag_b
  fi
}
function read_d_ip() {
  if [ "$flag_a" == "socks" ]; then
    echo -e "-----------------------------------"
    read -p "请输入socks用户名: " flag_c
  elif [ "$flag_a" == "http" ]; then
    echo -e "-----------------------------------"
    read -p "请输入http用户名: " flag_c
  elif [[ "$flag_a" == "peer"* ]]; then
    echo -e "------------------------------------------------------------------"
    echo -e "请输入落地列表文件名"
    read -e -p "自定义但不同配置应不重复，不用输入后缀，例如ips1、iplist2: " flag_c
    touch $flag_c.txt
    echo -e "------------------------------------------------------------------"
    echo -e "请依次输入你要均衡负载的落地ip与端口"
    while true; do
      echo -e "请问你要将本机从${flag_b}接收到的流量转发向的IP或域名?"
      read -p "请输入: " peer_ip
      echo -e "请问你要将本机从${flag_b}接收到的流量转发向${peer_ip}的哪个端口?"
      read -p "请输入: " peer_port
      echo -e "$peer_ip:$peer_port" >>$flag_c.txt
      read -e -p "是否继续添加落地？[Y/n]:" addyn
      [[ -z ${addyn} ]] && addyn="y"
      if [[ ${addyn} == [Nn] ]]; then
        echo -e "------------------------------------------------------------------"
        echo -e "已在root目录创建$flag_c.txt，您可以随时编辑该文件修改落地信息，重启gost即可生效"
        echo -e "------------------------------------------------------------------"
        break
      else
        echo -e "------------------------------------------------------------------"
        echo -e "继续添加均衡负载落地配置"
      fi
    done
  elif [[ "$flag_a" == "cdn"* ]]; then
    echo -e "------------------------------------------------------------------"
    echo -e "将本机从${flag_b}接收到的流量转发向的自选ip:"
    read -p "请输入: " flag_c
    echo -e "请问你要将本机从${flag_b}接收到的流量转发向${flag_c}的哪个端口?"
    echo -e "[1] 80"
    echo -e "[2] 443"
    echo -e "[3] 自定义端口（如8080等）"
    read -p "请选择端口: " cdnport
    if [ "$cdnport" == "1" ]; then
      flag_c="$flag_c:80"
    elif [ "$cdnport" == "2" ]; then
      flag_c="$flag_c:443"
    elif [ "$cdnport" == "3" ]; then
      read -p "请输入自定义端口: " customport
      flag_c="$flag_c:$customport"
    else
      echo "type error, please try again"
      exit
    fi
  else
    echo -e "------------------------------------------------------------------"
    echo -e "请问你要将本机从${flag_b}接收到的流量转发向哪个IP或域名?"
    echo -e "注: IP既可以是[远程机器/当前机器]的公网IP, 也可是以本机本地回环IP(即127.0.0.1)"
    echo -e "具体IP地址的填写, 取决于接收该流量的服务正在监听的IP(详见: https://github.com/rockszq/Multi-EasyGost)"
    if [[ ${is_cert} == [Yy] ]]; then
      echo -e "注意: 落地机开启自定义tls证书，务必填写${Red_font_prefix}域名${Font_color_suffix}"
    fi
    read -p "请输入: " flag_c
  fi
}
function read_d_port() {
  if [ "$flag_a" == "socks" ]; then
    echo -e "------------------------------------------------------------------"
    echo -e "请问你要设置socks代理服务的端口?"
    read -p "请输入: " flag_d
  elif [ "$flag_a" == "http" ]; then
    echo -e "------------------------------------------------------------------"
    echo -e "请问你要设置http代理服务的端口?"
    read -p "请输入: " flag_d
  elif [[ "$flag_a" == "peer"* ]]; then
    echo -e "------------------------------------------------------------------"
    echo -e "您要设置的均衡负载策略: "
    echo -e "-----------------------------------"
    echo -e "[1] round - 轮询"
    echo -e "[2] random - 随机"
    echo -e "[3] fifo - 自上而下"
    echo -e "-----------------------------------"
    read -p "请选择均衡负载类型: " numstra

    if [ "$numstra" == "1" ]; then
      flag_d="round"
    elif [ "$numstra" == "2" ]; then
      flag_d="random"
    elif [ "$numstra" == "3" ]; then
      flag_d="fifo"
    else
      echo "type error, please try again"
      exit
    fi
  elif [[ "$flag_a" == "cdn"* ]]; then
    echo -e "------------------------------------------------------------------"
    read -p "请输入host:" flag_d
  else
    echo -e "------------------------------------------------------------------"
    echo -e "请问你要将本机从${flag_b}接收到的流量转发向${flag_c}的哪个端口?"
    read -p "请输入: " flag_d
    if [[ ${is_cert} == [Yy] ]]; then
      flag_d="$flag_d?secure=true"
    fi
  fi
}
function writerawconf() {
  echo $flag_a"/""$flag_b""#""$flag_c""#""$flag_d" >>$raw_conf_path
}
function rawconf() {
  read_protocol
  read_s_port
  read_d_ip
  read_d_port
  writerawconf
}
function eachconf_retrieve() {
  d_server=${trans_conf#*#}
  d_port=${d_server#*#}
  d_ip=${d_server%#*}
  flag_s_port=${trans_conf%%#*}
  s_port=${flag_s_port#*/}
  is_encrypt=${flag_s_port%/*}
}
function json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

function parse_secure_port() {
  raw_d_port="$1"
  d_port_clean="${raw_d_port%%\?*}"
  d_secure="false"
  if echo "$raw_d_port" | grep -q "secure=true"; then
    d_secure="true"
  fi
}

function add_svc() {
  local obj="$1"
  if [ "$SVC_FIRST" = "1" ]; then
    SVC_FIRST=0
  else
    printf ',\n' >> "$SVC_FILE"
  fi
  printf '%s' "$obj" >> "$SVC_FILE"
}

function add_chn() {
  local obj="$1"
  if [ "$CHN_FIRST" = "1" ]; then
    CHN_FIRST=0
  else
    printf ',\n' >> "$CHN_FILE"
  fi
  printf '%s' "$obj" >> "$CHN_FILE"
}

function confstart() {
  SVC_FILE=$(mktemp)
  CHN_FILE=$(mktemp)
  SVC_FIRST=1
  CHN_FIRST=1
}

function conflast() {
  echo "{" > "$gost_conf_path"
  echo '  "services": [' >> "$gost_conf_path"
  if [ -s "$SVC_FILE" ]; then
    cat "$SVC_FILE" >> "$gost_conf_path"
    echo "" >> "$gost_conf_path"
  fi
  echo '  ],' >> "$gost_conf_path"
  echo '  "chains": [' >> "$gost_conf_path"
  if [ -s "$CHN_FILE" ]; then
    cat "$CHN_FILE" >> "$gost_conf_path"
    echo "" >> "$gost_conf_path"
  fi
  echo '  ]' >> "$gost_conf_path"
  echo "}" >> "$gost_conf_path"
  rm -f "$SVC_FILE" "$CHN_FILE"
}

function emit_rule() {
  local i="$1"
  local name_prefix="svc-${i}"
  local chain_name="chain-${i}"
  parse_secure_port "$d_port"

  case "$is_encrypt" in
    nonencrypt)
      add_svc "    {\"name\":\"${name_prefix}-tcp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"tcp\"},\"listener\":{\"type\":\"tcp\"},\"forwarder\":{\"nodes\":[{\"name\":\"target-0\",\"addr\":\"${d_ip}:${d_port_clean}\"}]}}"
      add_svc "    {\"name\":\"${name_prefix}-udp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"udp\"},\"listener\":{\"type\":\"udp\"},\"forwarder\":{\"nodes\":[{\"name\":\"target-0\",\"addr\":\"${d_ip}:${d_port_clean}\"}]}}"
      ;;
    encrypttls|encryptws|encryptwss)
      local dialer_type="${is_encrypt#encrypt}"
      add_svc "    {\"name\":\"${name_prefix}-tcp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"tcp\",\"chain\":\"${chain_name}\"},\"listener\":{\"type\":\"tcp\"}}"
      add_svc "    {\"name\":\"${name_prefix}-udp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"udp\",\"chain\":\"${chain_name}\"},\"listener\":{\"type\":\"udp\"}}"
      if [ "$d_secure" = "true" ]; then
        add_chn "    {\"name\":\"${chain_name}\",\"hops\":[{\"name\":\"hop-0\",\"nodes\":[{\"name\":\"node-0\",\"addr\":\"${d_ip}:${d_port_clean}\",\"connector\":{\"type\":\"relay\"},\"dialer\":{\"type\":\"${dialer_type}\",\"tls\":{\"secure\":true,\"serverName\":\"${d_ip}\"}}}]}]}"
      else
        add_chn "    {\"name\":\"${chain_name}\",\"hops\":[{\"name\":\"hop-0\",\"nodes\":[{\"name\":\"node-0\",\"addr\":\"${d_ip}:${d_port_clean}\",\"connector\":{\"type\":\"relay\"},\"dialer\":{\"type\":\"${dialer_type}\"}}]}]}"
      fi
      ;;
    decrypttls|decryptws|decryptwss)
      local listen_type="${is_encrypt#decrypt}"
      local cert_file="/root/gost_cert/cert.pem"
      local key_file="/root/gost_cert/key.pem"
      local listener_obj=""
      if [[ "$listen_type" == "tls" || "$listen_type" == "wss" ]]; then
        if [[ -f "$cert_file" && -f "$key_file" ]]; then
          listener_obj="{\"type\":\"${listen_type}\",\"tls\":{\"certFile\":\"${cert_file}\",\"keyFile\":\"${key_file}\"}}"
        elif [[ -d "/root/gost_cert" ]]; then
          echo -e "${Error} 检测到 /root/gost_cert 但证书文件不完整（需要 cert.pem 和 key.pem），将不启用TLS证书配置" >&2
          listener_obj="{\"type\":\"${listen_type}\"}"
        else
          listener_obj="{\"type\":\"${listen_type}\"}"
        fi
      else
        listener_obj="{\"type\":\"${listen_type}\"}"
      fi
      add_svc "    {\"name\":\"${name_prefix}-relay\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"relay\"},\"listener\":${listener_obj},\"forwarder\":{\"nodes\":[{\"name\":\"target-0\",\"addr\":\"${d_ip}:${d_port_clean}\"}]}}"
      ;;
    socks)
      add_svc "    {\"name\":\"${name_prefix}-socks5\",\"addr\":\":${d_port_clean}\",\"handler\":{\"type\":\"socks5\",\"auth\":{\"username\":\"${d_ip}\",\"password\":\"${s_port}\"},\"metadata\":{\"udp\":true,\"udpBufferSize\":4096}},\"listener\":{\"type\":\"tcp\"}}"
      ;;
    http)
      add_svc "    {\"name\":\"${name_prefix}-http\",\"addr\":\":${d_port_clean}\",\"handler\":{\"type\":\"http\",\"auth\":{\"username\":\"${d_ip}\",\"password\":\"${s_port}\"}},\"listener\":{\"type\":\"tcp\"}}"
      ;;
    ss)
      echo -e "${Info} [跳过] rawconf 第 ${i} 行为旧 SS(gost内置) 规则，v3 版已废弃；请使用 Shadowsocks-Rust 管理 SS" >&2
      ;;
    peerno)
      local strategy="$d_port_clean"
      if [ "$strategy" = "random" ]; then strategy="rand"; fi
      if [[ "$strategy" != "round" && "$strategy" != "rand" && "$strategy" != "fifo" && "$strategy" != "hash" ]]; then
        echo -e "${Error} 未知负载均衡策略 ${strategy}，回退 round" >&2
        strategy="round"
      fi
      local iplist_file="/root/${d_ip}.txt"
      if [ ! -f "$iplist_file" ]; then
        echo -e "${Error} 找不到负载均衡ip列表 ${iplist_file}，跳过该规则" >&2
        return
      fi
      local nodes=""
      local nfirst=1
      while IFS= read -r line || [ -n "$line" ]; do
        line=$(echo "$line" | tr -d '\r')
        [ -z "$line" ] && continue
        if [ "$nfirst" = "1" ]; then nfirst=0; else nodes="${nodes},"; fi
        nodes="${nodes}{\"name\":\"node-$(echo "$line" | tr ':.' '-')\",\"addr\":\"${line}\"}"
      done < "$iplist_file"
      if [ -z "$nodes" ]; then
        echo -e "${Error} 负载均衡ip列表为空 ${iplist_file}，跳过该规则" >&2
        return
      fi
      add_svc "    {\"name\":\"${name_prefix}-tcp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"tcp\"},\"listener\":{\"type\":\"tcp\"},\"forwarder\":{\"nodes\":[${nodes}],\"selector\":{\"strategy\":\"${strategy}\"}}}"
      add_svc "    {\"name\":\"${name_prefix}-udp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"udp\"},\"listener\":{\"type\":\"udp\"},\"forwarder\":{\"nodes\":[${nodes}],\"selector\":{\"strategy\":\"${strategy}\"}}}"
      ;;
    peertls|peerws|peerwss)
      local dialer_type="${is_encrypt#peer}"
      local strategy="$d_port_clean"
      if [ "$strategy" = "random" ]; then strategy="rand"; fi
      if [[ "$strategy" != "round" && "$strategy" != "rand" && "$strategy" != "fifo" && "$strategy" != "hash" ]]; then
        echo -e "${Error} 未知负载均衡策略 ${strategy}，回退 round" >&2
        strategy="round"
      fi
      local iplist_file="/root/${d_ip}.txt"
      if [ ! -f "$iplist_file" ]; then
        echo -e "${Error} 找不到负载均衡ip列表 ${iplist_file}，跳过该规则" >&2
        return
      fi
      local nodes=""
      local nfirst=1
      while IFS= read -r line || [ -n "$line" ]; do
        line=$(echo "$line" | tr -d '\r')
        [ -z "$line" ] && continue
        if [ "$nfirst" = "1" ]; then nfirst=0; else nodes="${nodes},"; fi
        nodes="${nodes}{\"name\":\"node-$(echo "$line" | tr ':.' '-')\",\"addr\":\"${line}\",\"connector\":{\"type\":\"relay\"},\"dialer\":{\"type\":\"${dialer_type}\"}}"
      done < "$iplist_file"
      if [ -z "$nodes" ]; then
        echo -e "${Error} 负载均衡ip列表为空 ${iplist_file}，跳过该规则" >&2
        return
      fi
      add_svc "    {\"name\":\"${name_prefix}-tcp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"tcp\",\"chain\":\"${chain_name}\"},\"listener\":{\"type\":\"tcp\"}}"
      add_svc "    {\"name\":\"${name_prefix}-udp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"udp\",\"chain\":\"${chain_name}\"},\"listener\":{\"type\":\"udp\"}}"
      add_chn "    {\"name\":\"${chain_name}\",\"hops\":[{\"name\":\"hop-0\",\"selector\":{\"strategy\":\"${strategy}\"},\"nodes\":[${nodes}]}]}"
      ;;
    cdnno)
      echo -e "${Info} [警告] cdnno 在 v3 中不支持 host 注入，已降级为普通 tcp/udp 转发（忽略 host: ${d_port_clean}）；建议改用 cdnws/cdnwss" >&2
      add_svc "    {\"name\":\"${name_prefix}-tcp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"tcp\"},\"listener\":{\"type\":\"tcp\"},\"forwarder\":{\"nodes\":[{\"name\":\"target-0\",\"addr\":\"${d_ip}\"}]}}"
      add_svc "    {\"name\":\"${name_prefix}-udp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"udp\"},\"listener\":{\"type\":\"udp\"},\"forwarder\":{\"nodes\":[{\"name\":\"target-0\",\"addr\":\"${d_ip}\"}]}}"
      ;;
    cdnws|cdnwss)
      local dialer_type="${is_encrypt#cdn}"
      add_svc "    {\"name\":\"${name_prefix}-tcp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"tcp\",\"chain\":\"${chain_name}\"},\"listener\":{\"type\":\"tcp\"}}"
      add_svc "    {\"name\":\"${name_prefix}-udp\",\"addr\":\":${s_port}\",\"handler\":{\"type\":\"udp\",\"chain\":\"${chain_name}\"},\"listener\":{\"type\":\"udp\"}}"
      add_chn "    {\"name\":\"${chain_name}\",\"hops\":[{\"name\":\"hop-0\",\"nodes\":[{\"name\":\"node-0\",\"addr\":\"${d_ip}\",\"connector\":{\"type\":\"relay\"},\"dialer\":{\"type\":\"${dialer_type}\",\"metadata\":{\"host\":\"${d_port_clean}\"}}}]}]}"
      ;;
    *)
      echo -e "${Error} 未识别的规则类型: ${is_encrypt} (行 ${i})，已跳过" >&2
      ;;
  esac
}

function writeconf() {
  if [ ! -f "$raw_conf_path" ]; then
    return
  fi
  local count_line
  count_line=$(awk 'END{print NR}' $raw_conf_path)
  local i
  for ((i = 1; i <= $count_line; i++)); do
    trans_conf=$(sed -n "${i}p" $raw_conf_path)
    [ -z "$trans_conf" ] && continue
    eachconf_retrieve
    emit_rule "$i"
  done
}

function encrypt() {
  echo -e "请问您要设置的转发传输类型: "
  echo -e "-----------------------------------"
  echo -e "[1] tls隧道"
  echo -e "[2] ws隧道"
  echo -e "[3] wss隧道"
  echo -e "注意: 同一则转发，中转与落地传输类型必须对应！本脚本默认开启tcp+udp"
  echo -e "-----------------------------------"
  read -p "请选择转发传输类型: " numencrypt

  if [ "$numencrypt" == "1" ]; then
    flag_a="encrypttls"
    echo -e "注意: 选择 是 将针对落地的自定义证书开启证书校验保证安全性，稍后落地机务必填写${Red_font_prefix}域名${Font_color_suffix}"
    read -e -p "落地机是否开启了自定义tls证书？[y/n]:" is_cert
  elif [ "$numencrypt" == "2" ]; then
    flag_a="encryptws"
  elif [ "$numencrypt" == "3" ]; then
    flag_a="encryptwss"
    echo -e "注意: 选择 是 将针对落地的自定义证书开启证书校验保证安全性，稍后落地机务必填写${Red_font_prefix}域名${Font_color_suffix}"
    read -e -p "落地机是否开启了自定义tls证书？[y/n]:" is_cert
  else
    echo "type error, please try again"
    exit
  fi
}
function enpeer() {
  echo -e "请问您要设置的均衡负载传输类型: "
  echo -e "-----------------------------------"
  echo -e "[1] 不加密转发"
  echo -e "[2] tls隧道"
  echo -e "[3] ws隧道"
  echo -e "[4] wss隧道"
  echo -e "注意: 同一则转发，中转与落地传输类型必须对应！本脚本默认同一配置的传输类型相同"
  echo -e "此脚本仅支持简单型均衡负载，具体可参考官方文档"
  echo -e "gost均衡负载官方文档：https://docs.ginuerzh.xyz/gost/load-balancing"
  echo -e "-----------------------------------"
  read -p "请选择转发传输类型: " numpeer

  if [ "$numpeer" == "1" ]; then
    flag_a="peerno"
  elif [ "$numpeer" == "2" ]; then
    flag_a="peertls"
  elif [ "$numpeer" == "3" ]; then
    flag_a="peerws"
  elif [ "$numpeer" == "4" ]; then
    flag_a="peerwss"
  else
    echo "type error, please try again"
    exit
  fi
}
function cdn() {
  echo -e "请问您要设置的CDN传输类型: "
  echo -e "-----------------------------------"
  echo -e "[1] 不加密转发"
  echo -e "[2] ws隧道"
  echo -e "[3] wss隧道"
  echo -e "注意: 同一则转发，中转与落地传输类型必须对应！"
  echo -e "此功能只需在中转机设置"
  echo -e "-----------------------------------"
  read -p "请选择CDN转发传输类型: " numcdn

  if [ "$numcdn" == "1" ]; then
    flag_a="cdnno"
  elif [ "$numcdn" == "2" ]; then
    flag_a="cdnws"
  elif [ "$numcdn" == "3" ]; then
    flag_a="cdnwss"
  else
    echo "type error, please try again"
    exit
  fi
}
function decrypt() {
  echo -e "请问您要设置的解密传输类型: "
  echo -e "-----------------------------------"
  echo -e "[1] tls"
  echo -e "[2] ws"
  echo -e "[3] wss"
  echo -e "注意: 同一则转发，中转与落地传输类型必须对应！本脚本默认开启tcp+udp"
  echo -e "-----------------------------------"
  read -p "请选择解密传输类型: " numdecrypt

  if [ "$numdecrypt" == "1" ]; then
    flag_a="decrypttls"
  elif [ "$numdecrypt" == "2" ]; then
    flag_a="decryptws"
  elif [ "$numdecrypt" == "3" ]; then
    flag_a="decryptwss"
  else
    echo "type error, please try again"
    exit
  fi
}
function install_ss_rust() {
  echo -e "------------------------------------------------------------------"
  echo -e "${Info} 将使用 rockszq/Shadowsocks-Rust 管理脚本安装/管理 Shadowsocks (SS2022/AEAD)"
  echo -e "${Info} 项目地址: https://github.com/rockszq/Shadowsocks-Rust"
  echo -e "------------------------------------------------------------------"
  if [ -f "$(pwd)/ss-rust.sh" ]; then
    echo -e "${Info} 检测到当前目录已有 ss-rust.sh，直接运行"
    bash "$(pwd)/ss-rust.sh"
  else
    echo -e "${Info} 正在获取 ss-rust.sh ..."
    wget -O ss-rust.sh --no-check-certificate https://raw.githubusercontent.com/rockszq/Shadowsocks-Rust/master/ss-rust.sh && chmod +x ss-rust.sh && ./ss-rust.sh
  fi
  exit 0
}
function proxy() {
  echo -e "------------------------------------------------------------------"
  echo -e "请问您要设置的代理类型: "
  echo -e "-----------------------------------"
  echo -e "[1] Shadowsocks (Shadowsocks-Rust, 支持 SS2022/AEAD，推荐)"
  echo -e "[2] socks5(强烈建议加隧道用于Telegram代理)"
  echo -e "[3] http"
  echo -e "-----------------------------------"
  read -p "请选择代理类型: " numproxy
  if [ "$numproxy" == "1" ]; then
    install_ss_rust
  elif [ "$numproxy" == "2" ]; then
    flag_a="socks"
  elif [ "$numproxy" == "3" ]; then
    flag_a="http"
  else
    echo "type error, please try again"
    exit
  fi
}

function show_all_conf() {
  if [ ! -f "$raw_conf_path" ]; then
    echo -e "${Error} 未找到配置文件 $raw_conf_path"
    return
  fi
  echo -e "                      GOST 配置                        "
  echo -e "--------------------------------------------------------"
  echo -e "序号|方法\t    |本地端口\t|目的地地址:目的地端口"
  echo -e "--------------------------------------------------------"

  local count_line
  count_line=$(awk 'END{print NR}' $raw_conf_path)
  local i
  for ((i = 1; i <= $count_line; i++)); do
    trans_conf=$(sed -n "${i}p" $raw_conf_path)
    [ -z "$trans_conf" ] && continue
    eachconf_retrieve

    local str=""
    if [ "$is_encrypt" == "nonencrypt" ]; then
      str="不加密中转"
    elif [ "$is_encrypt" == "encrypttls" ]; then
      str=" tls隧道 "
    elif [ "$is_encrypt" == "encryptws" ]; then
      str="  ws隧道 "
    elif [ "$is_encrypt" == "encryptwss" ]; then
      str=" wss隧道 "
    elif [ "$is_encrypt" == "peerno" ]; then
      str=" 不加密均衡负载 "
    elif [ "$is_encrypt" == "peertls" ]; then
      str=" tls隧道均衡负载 "
    elif [ "$is_encrypt" == "peerws" ]; then
      str="  ws隧道均衡负载 "
    elif [ "$is_encrypt" == "peerwss" ]; then
      str=" wss隧道均衡负载 "
    elif [ "$is_encrypt" == "decrypttls" ]; then
      str=" tls解密 "
    elif [ "$is_encrypt" == "decryptws" ]; then
      str="  ws解密 "
    elif [ "$is_encrypt" == "decryptwss" ]; then
      str=" wss解密 "
    elif [ "$is_encrypt" == "ss" ]; then
      str="ss(已废弃,用SS-Rust)"
    elif [ "$is_encrypt" == "socks" ]; then
      str=" socks5 "
    elif [ "$is_encrypt" == "http" ]; then
      str=" http "
    elif [ "$is_encrypt" == "cdnno" ]; then
      str="不加密转发CDN"
    elif [ "$is_encrypt" == "cdnws" ]; then
      str="ws隧道转发CDN"
    elif [ "$is_encrypt" == "cdnwss" ]; then
      str="wss隧道转发CDN"
    else
      str="未知"
    fi

    echo -e " $i  |$str  |$s_port\t|$d_ip:$d_port"
    echo -e "--------------------------------------------------------"
  done
}

cron_restart() {
  echo -e "------------------------------------------------------------------"
  echo -e "gost定时重启任务: "
  echo -e "-----------------------------------"
  echo -e "[1] 配置gost定时重启任务"
  echo -e "[2] 删除gost定时重启任务"
  echo -e "-----------------------------------"
  read -p "请选择: " numcron
  if [ "$numcron" == "1" ]; then
    echo -e "------------------------------------------------------------------"
    echo -e "gost定时重启任务类型: "
    echo -e "-----------------------------------"
    echo -e "[1] 每？小时重启"
    echo -e "[2] 每日？点重启"
    echo -e "-----------------------------------"
    read -p "请选择: " numcrontype
    if [ "$numcrontype" == "1" ]; then
      echo -e "-----------------------------------"
      read -p "每？小时重启: " cronhr
      echo "0 0 */$cronhr * * ? * systemctl restart gost" >>/etc/crontab
      echo -e "定时重启设置成功！"
    elif [ "$numcrontype" == "2" ]; then
      echo -e "-----------------------------------"
      read -p "每日？点重启: " cronhr
      echo "0 0 $cronhr * * ? systemctl restart gost" >>/etc/crontab
      echo -e "定时重启设置成功！"
    else
      echo "type error, please try again"
      exit
    fi
  elif [ "$numcron" == "2" ]; then
    sed -i "/gost/d" /etc/crontab
    echo -e "定时重启任务删除完成！"
  else
    echo "type error, please try again"
    exit
  fi
}

function cert() {
  echo -e "-----------------------------------"
  echo -e "[1] ACME一键申请证书"
  echo -e "说明: 适合85/443端口未被占用且能正常申请证书的情况"
  echo -e "-----------------------------------"
  echo -e "[2] 手动上传证书"
  echo -e "说明: 适合85/443端口被占用或无法正常申请证书的情况"
  echo -e "     需手动上传证书文件并放到 /root/gost_cert 目录下"
  echo -e "-----------------------------------"
  read -p "请选择证书申请方式: " numcert

  if [ "$numcert" == "1" ]; then
    check_sys
    if [[ ${release} == "centos" ]]; then
      yum install -y curl socat
    else
      apt-get update
      apt-get install -y curl socat
    fi
    read -p "请输入ZeroSSL的账户邮箱(至 zerossl.com 注册即可)：" zeromail
    read -p "请输入解析到本VPS的域名：" domain
    curl https://get.acme.sh | sh
    "$HOME"/.acme.sh/acme.sh --set-default-ca --server zerossl
    "$HOME"/.acme.sh/acme.sh --register-account -m "${zeromail}" --server zerossl
    echo -e "ACME证书申请程序安装成功"
    echo -e "-----------------------------------"
    echo -e "[1] HTTP申请（需要80端口未占用）"
    echo -e "[2] Cloudflare DNS API 申请（需要CF的Global API Key和邮箱）"
    echo -e "-----------------------------------"
    read -p "请选择证书申请方式: " certmethod
    if [ "$certmethod" == "1" ]; then
      if "$HOME"/.acme.sh/acme.sh --issue -d "${domain}" --standalone -k ec-256 --force; then
        echo -e "证书申请成功"
        rm -rf /root/gost_cert && mkdir /root/gost_cert
        if "$HOME"/.acme.sh/acme.sh --installcert -d "${domain}" --fullchainpath /root/gost_cert/cert.pem --keypath /root/gost_cert/key.pem --ecc --force; then
          echo -e "证书配置成功"
        fi
      else
        echo -e "证书申请失败"
      fi
    elif [ "$certmethod" == "2" ]; then
      read -p "请输入Cloudflare邮箱：" cfemail
      read -p "请输入Cloudflare Global API Key：" cfkey
      export CF_Key="$cfkey"
      export CF_Email="$cfemail"
      if "$HOME"/.acme.sh/acme.sh --issue --dns dns_cf -d "${domain}" --standalone -k ec-256 --force; then
        echo -e "证书申请成功"
        rm -rf /root/gost_cert && mkdir /root/gost_cert
        if "$HOME"/.acme.sh/acme.sh --installcert -d "${domain}" --fullchainpath /root/gost_cert/cert.pem --keypath /root/gost_cert/key.pem --ecc --force; then
          echo -e "证书配置成功"
        fi
      else
        echo -e "证书申请失败"
      fi
    else
      echo "type error, please try again"
      exit
    fi
  elif [ "$numcert" == "2" ]; then
    echo -e "请将证书文件cert.pem和key.pem上传到 /root/gost_cert 目录下"
    echo -e "若目录不存在请先创建：mkdir -p /root/gost_cert"
  else
    echo "type error, please try again"
    exit
  fi
}

update_sh() {
  ol_version=$(curl -L -s --connect-timeout 5 https://raw.githubusercontent.com/rockszq/Multi-EasyGost/master/gost.sh | grep "shell_version=" | head -1 | awk -F '=|"' '{print $3}')
  if [ -n "$ol_version" ]; then
    if [[ "$shell_version" != "$ol_version" ]]; then
      echo -e "存在新版本，是否更新 [Y/N]?"
      read -r update_confirm
      case $update_confirm in
      [yY][eE][sS] | [yY])
        wget -N --no-check-certificate https://raw.githubusercontent.com/rockszq/Multi-EasyGost/master/gost.sh
        echo -e "更新完成"
        exit 0
        ;;
      *) ;;
      esac
    else
      echo -e "                 ${Green_font_prefix}当前版本为最新版本！${Font_color_suffix}"
    fi
  else
    echo -e "                 ${Red_font_prefix}脚本最新版本获取失败，请检查与github的连接！${Font_color_suffix}"
  fi
}

update_sh
echo && echo -e "                 gost 一键安装配置脚本"${Red_font_prefix}[${shell_version}]${Font_color_suffix}"
  ----------- rockszq (fork of KANIKIG/Multi-EasyGost) -----------
  特性: (1)本脚本采用systemd及gost配置文件对gost(v3)进行管理
        (2)能够在不借助其他工具(如screen)的情况下实现多条转发规则同时生效
        (3)机器reboot后转发不失效
  功能: (1)tcp+udp不加密转发, (2)中转机加密转发, (3)落地机解密对接转发
        (4)SS 代理改为对接 Shadowsocks-Rust（支持 SS2022/AEAD）
  注意: v3与v2不互通，中转端与落地端需同步使用本脚本(v3)
  帮助文档：https://github.com/rockszq/Multi-EasyGost

 ${Green_font_prefix}1.${Font_color_suffix} 安装 gost(v3)
 ${Green_font_prefix}2.${Font_color_suffix} 更新 gost(v3 二进制)
 ${Green_font_prefix}3.${Font_color_suffix} 卸载 gost
————————————
 ${Green_font_prefix}4.${Font_color_suffix} 启动 gost
 ${Green_font_prefix}5.${Font_color_suffix} 停止 gost
 ${Green_font_prefix}6.${Font_color_suffix} 重启 gost
————————————
 ${Green_font_prefix}7.${Font_color_suffix} 新增gost转发配置
 ${Green_font_prefix}8.${Font_color_suffix} 查看现有gost配置
 ${Green_font_prefix}9.${Font_color_suffix} 删除一则gost配置
————————————
 ${Green_font_prefix}10.${Font_color_suffix} gost定时重启配置
 ${Green_font_prefix}11.${Font_color_suffix} 自定义TLS证书配置
————————————" && echo
read -e -p " 请输入数字 [1-9]:" num
case "$num" in
1)
  Install_ct
  ;;
2)
  checknew
  ;;
3)
  Uninstall_ct
  ;;
4)
  Start_ct
  ;;
5)
  Stop_ct
  ;;
6)
  Restart_ct
  ;;
7)
  rawconf
  rm -rf "$gost_conf_path"
  confstart
  writeconf
  conflast
  systemctl restart gost
  echo -e "配置已生效，当前配置如下"
  echo -e "--------------------------------------------------------"
  show_all_conf
  ;;
8)
  show_all_conf
  ;;
9)
  show_all_conf
  read -p "请输入你要删除的配置编号：" numdelete
  if echo $numdelete | grep -q '[0-9]'; then
    sed -i "${numdelete}d" $raw_conf_path
    rm -rf "$gost_conf_path"
    confstart
    writeconf
    conflast
    systemctl restart gost
    echo -e "配置已删除，服务已重启"
  else
    echo "请输入正确数字"
  fi
  ;;
10)
  cron_restart
  ;;
11)
  cert
  ;;
*)
  echo "请输入正确数字 [1-9]"
  ;;
esac

