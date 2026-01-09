# OpenWrt 校园网单线多拨与负载均衡自动登录脚本

本指南介绍如何在 OpenWrt 下通过 `macvlan` 批量创建虚拟网卡，实现单线多拨叠加带宽，并配合自动化脚本完成多账号认证。

## 一、 网络基础配置

为了确保脚本能准确识别接口，虚拟网卡与接口名称必须严格遵循 `veth{ID}` 与 `vwan{ID}` 的命名格式。

### 1. 批量创建虚拟网卡 (Device)

直接编辑 `/etc/config/network`，为每个拨号实例添加以下配置（MAC 地址需随机且唯一）：

Plaintext

```
config device 'veth0'
    option name 'veth0'
    option ifname 'wan'      # 物理 WAN 口名称
    option type 'macvlan'
    option macaddr '76:6F:7C:36:E0:aa'

config device 'veth1'
    option name 'veth1'
    option ifname 'wan'
    option type 'macvlan'
    option macaddr '76:6F:7C:36:E0:bb'
```

### 2. 批量创建逻辑接口 (Interface)

在 `/etc/config/network` 中继续添加接口定义。**注意：每个接口的 `metric` 必须唯一**，否则负载均衡无法生效。

Plaintext

```
config interface 'vwan0'
    option proto 'dhcp'
    option ifname 'veth0'
    option metric '10'

config interface 'vwan1'
    option proto 'dhcp'
    option ifname 'veth1'
    option metric '20'
```

*修改完成后，执行 `/etc/init.d/network restart` 重启网络服务。*

------

## 二、 自动化认证脚本部署

脚本将根据配置文件中的 `veth_id` 自动寻找对应的虚拟网卡 (`veth`) 和逻辑接口 (`vwan`)。

### 1. 创建配置文件 (`/usr/bin/cqupt_login/cqupt_login.conf`)

确保 `veth_id` 与上述网络配置中的后缀一致。

JSON

```
{
  "login_url": "http://192.168.200.2:801/eportal/",
  "accounts": [
    {
      "veth_id": "0",
      "is_pc": "0",
      "username": "统一ID",
      "company": "cmcc",
      "password": "your_password"
    },
    {
      "veth_id": "1",
      "is_pc": "1",
      "username": "统一ID",
      "company": "cmcc",
      "password": "your_password"
    }
  ]
}
```

### 2. 认证脚本逻辑说明

脚本核心逻辑通过 `--interface` 参数强制 `curl` 走指定的虚拟网卡，从而绕过 OpenWrt 默认路由，实现对特定物理线路的认证。

**脚本存储路径：** `/usr/bin/cqupt_login/cqupt_login.sh` (需 `chmod +x`)

------

## 三、 设置定时任务 (Cron)

根据您的要求，将自动认证任务设置为每天每 6 小时执行一次（0点、6点、12点、18点），以防止学校系统强制下线。

1. 在终端输入 `crontab -e` 或在 Web 界面进入 **系统 -> 计划任务**。
2. 添加以下配置：

Bash

```
# 每天 0, 6, 12, 18 点整执行认证脚本
0 0,6,12,18 * * * /usr/bin/cqupt_login/cqupt_login.sh
```

------

## 四、 负载均衡 (MWAN3) 关键点

配置好接口后，请在 `MWAN3` 插件中：

1. **添加接口：** 将 `vwan0`, `vwan1` 等加入 MWAN3 接口列表。
2. **追踪地址：** 设置可靠的 ping 测试地址（如 `223.5.5.5`），用于判断接口是否在线。
3. **分配权重：** 在 `Member` 设置中，如果带宽相同，将 `Weight` 均设为 `1`。
4. **策略：** 确保默认策略使用了包含所有 `vwan` 成员的负载均衡方案。

详细可以自行搜索教程。