#!/bin/sh

# 依赖检查
command -v jq >/dev/null || { echo "请先安装jq: opkg update && opkg install jq"; exit 1; }
command -v curl >/dev/null || { echo "请先安装curl: opkg update && opkg install curl"; exit 1; }

CONFIG_FILE="/usr/bin/cqupt_login/cqupt_login.conf"
LOG_FILE="/usr/bin/cqupt_login/cqupt_login.log"
MAX_RETRY=3  # 最大重试次数

# 日志记录函数
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
  logger -t "CampusAuth" "$1"
}

# 获取接口IP（使用设备名）
get_interface_ip() {
  local device=$1
  ip -o -4 addr show dev "$device" | awk '{print $4}' | cut -d'/' -f1
}

# 主认证函数（核心逻辑）
do_auth() {
  local account=$1
  local base_url=$2
  
  # 自动生成设备名和接口名（veth1 <-> vwan1）
  local veth_id=$(echo "$account" | jq -r '.veth_id')
  local device="veth${veth_id}"
  local interface="vwan${veth_id}"
  
  # 初始IP获取
  local ipaddr=$(get_interface_ip "$device")
  [ -z "$ipaddr" ] && {
    log "错误：接口 $interface 无初始IP地址"
    return 1
  }

  # 构造基础请求参数（不含IP）
  local user_account=",$(echo "$account" | jq -r '.is_pc'),$(echo "$account" | jq -r '.username')@$(echo "$account" | jq -r '.company')"

  local base_params="
    c=Portal&
    a=login&
    callback=dr1003&
    login_method=1&
    wlan_user_ipv6=&
    wlan_user_mac=&
    wlan_ac_ip=&
    wlan_ac_name=&
    jsVersion=3.3.3&
    v=10048&
    user_account=$user_account&
    user_password=$(echo "$account" | jq -r '.password')&
    wlan_user_ip=
  "
  base_params=$(echo "$base_params" | tr -d '\n' | tr -d ' ')

  # 重试逻辑
  local retry_count=0
  while [ $retry_count -lt $MAX_RETRY ]; do
    # 每次重试都重新获取当前IP
    ipaddr=$(get_interface_ip "$device")
    [ -z "$ipaddr" ] && {
      log "错误：接口 $interface 无法获取IP"
      return 1
    }

    # 动态更新URL中的IP参数
    local auth_url="$base_url?${base_params}${ipaddr}"
    log "尝试认证接口 $interface (IP: $ipaddr, 重试: $retry_count)"

    # 发送请求
    response=$(curl -sG --connect-timeout 10 --interface "$device" "$auth_url")
    log "认证url: $auth_url"
    
    # 空响应处理
    if [ -z "$response" ]; then
      retry_count=$((retry_count + 1))
      log "第 $retry_count 次空响应，等待重新连接..."
      sleep 3
      continue
    fi

    # 成功响应判断
    if echo "$response" | grep -q -E 'dr1003\(\{"result":"0".*|\{"result":"1".*msg":"\\u8ba4\\u8bc1\\u6210\\u529f'; then
      log "$interface 认证成功 - 响应: $response"
      return 0
    else
      log "$interface 认证失败 - 响应: $response"
      retry_count=$((retry_count + 1))
      sleep 3
    fi
  done
  
  log "错误：接口 $interface 超过最大重试次数 ($MAX_RETRY)"
  return 1
}

# 主流程
main() {
  log "=== 开始校园网认证任务 ==="
  
  [ ! -f "$CONFIG_FILE" ] && {
    log "错误：配置文件 $CONFIG_FILE 不存在"
    exit 1
  }

  base_url=$(jq -r '.login_url' "$CONFIG_FILE")
  [ -z "$base_url" ] && {
    log "错误：未配置login_url"
    exit 1
  }

  jq -c '.accounts[]' "$CONFIG_FILE" | while read -r account; do
    do_auth "$account" "$base_url"
  done

  log "=== 认证任务完成 ==="
  log "==================="
}

main