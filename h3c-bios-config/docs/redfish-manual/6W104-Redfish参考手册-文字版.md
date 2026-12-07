<!-- 生成信息: 源文件 H3C G3&G5系列服务器 HDM Redfish参考手册-6W104-整本手册.pdf | PDF 页数 549 | 提取工具 tools/extract_pdfs.py | 编码 UTF-8 -->
<!-- 说明: 本文件为可搜索文字版，由原书目录识别章节标题（#/##/###），供对照表与 API 文档等后续任务消费。 -->
<!-- PDF 第 1 页 -->
系列服务器
H3C G3&G5 HDM
参考手册
Redfish
新华三技术有限公司
http://www.h3c.com
资料版本：V3.53
产品版本：HDM-3.50及以上版本、HDM-6.17及以上版本

<!-- PDF 第 2 页 -->
Copyright © 2025 新华三技术有限公司及其许可者 版权所有，保留一切权利。
未经本公司书面许可，任何单位和个人不得擅自摘抄、复制本书内容的部分或全部，并不得以任何
形式传播。
除新华三技术有限公司的商标外，本手册中出现的其它公司的商标、产品标识及商品名称，由各自
权利人拥有。
由于产品版本升级或其他原因，本手册内容有可能变更。H3C保留在没有任何通知或者提示的情况
下对本手册的内容进行修改的权利。本手册仅作为使用指导，H3C尽全力在本手册中提供准确的信
息，但是 H3C 并不确保手册内容完全没有错误，本手册中的所有陈述、信息和建议也不构成任何
明示或暗示的担保。

# 目录

<!-- PDF 第 3 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 4 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 5 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 6 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 7 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 8 页 -->（目录页，内容已结构化为本节条目）
- 1 Redfish概述
- 2 Redfish接口通用说明
  - 2.1 命令格式说明
  - 2.2 ODATA属性说明
  - 2.3 状态码说明
  - 2.4 健康状态说明
  - 2.5 接口权限说明
  - 2.6 各资源主要功能说明
  - 2.7 支持产品
  - 2.8 其它说明
- 3 使用方式
  - 3.1 环境安装
- 4 Redfish接口
  - 4.1 公共固定资源的操作
    - 4.1.1 查询Redfish版本信息
    - 4.1.2 查询当前根服务资源
    - 4.1.3 查询Metadata文档
    - 4.1.4 查询服务器当前所有资源的Schema文件
    - 4.1.5 查询所有归档资源
    - 4.1.6 查询单个归档资源
    - 4.1.7 查询OData服务文档
  - 4.2 Chassis 资源的操作
    - 4.2.1 查询机箱集合资源信息
    - 4.2.2 查询设备信息
    - 4.2.3 设置UID灯
    - 4.2.4 获取所有物理盘集合信息
    - 4.2.5 查询指定物理盘信息
    - 4.2.6 设置指定物理盘属性
    - 4.2.7 查询指定机箱散热资源信息
    - 4.2.8 设置风扇模式
    - 4.2.9 查询进风口历史温度资源信息
    - 4.2.10 查询电源信息
    - 4.2.11 设置电源信息
    - 4.2.12 查询历史功率资源信息
    - 4.2.13 查询扩展卡列表
    - 4.2.14 查询指定扩展卡信息
    - 4.2.15 查询PCIE卡列表
    - 4.2.16 查询指定PCIE卡设备信息
    - 4.2.17 查询指定PCIE卡功能信息
    - 4.2.18 查询网络适配器集合资源信息
    - 4.2.19 查询网络适配器单个资源信息
    - 4.2.20 查询网络端口集合资源信息
    - 4.2.21 查询网络端口单个资源信息
    - 4.2.22 设置网络端口单个资源信息
    - 4.2.23 获取存储介质告警水线
    - 4.2.24 设置存储介质告警水线
  - 4.3 Systems 资源的操作
    - 4.3.1 查询系统集合资源信息
    - 4.3.2 查询指定系统资源信息
    - 4.3.3 修改指定系统资源属性
    - 4.3.4 服务器电源操作
    - 4.3.5 查询CPU列表
    - 4.3.6 设置CPU占用率警告门限
    - 4.3.7 查询指定CPU信息
    - 4.3.8 查询内存列表
    - 4.3.9 查询指定内存条信息
    - 4.3.10 查询RAID卡列表
    - 4.3.11 查询指定RAID卡信息
    - 4.3.12 修改指定RAID卡信息
    - 4.3.13 查询逻辑盘列表
    - 4.3.14 创建逻辑盘
    - 4.3.15 删除指定逻辑盘
    - 4.3.16 查询指定逻辑盘信息
    - 4.3.17 修改指定逻辑盘属性
    - 4.3.18 查询BIOS选项列表
    - 4.3.19 查询待生效的BIOS选项信息
    - 4.3.20 设置指定的BIOS选项
    - 4.3.21 修改BIOS密码
    - 4.3.22 恢复BIOS属性默认值
    - 4.3.23 创建KVM资源信息
    - 4.3.24 查询事件日志服务集合资源信息
    - 4.3.25 查询指定事件日志服务集合资源信息
    - 4.3.26 查询事件日志集合资源信息
    - 4.3.27 查询事件日志资源信息
    - 4.3.28 清空事件日志信息
    - 4.3.29 查询GPU信息
    - 4.3.30 设置GPU信息
    - 4.3.31 查询主机资源监控信息
    - 4.3.32 查询内存占用率资源信息
    - 4.3.33 查询磁盘占用率资源信息
    - 4.3.34 清除指定RAID卡下物理盘Foreign状态
    - 4.3.35 清除指定RAID卡的所有配置
  - 4.4 Managers 资源的操作
    - 4.4.1 查询管理集合资源
    - 4.4.2 查询指定管理资源信息
    - 4.4.3 修改服务器指定管理资源信息
    - 4.4.4 查询NTP信息
    - 4.4.5 设置NTP信息
    - 4.4.6 查询SNMP信息
    - 4.4.7 设置SNMP信息
    - 4.4.8 发送SNMP测试警报
    - 4.4.9 查询SMTP信息
    - 4.4.10 设置SMTP信息
    - 4.4.11 发送SMTP测试警报
    - 4.4.12 查询SYSLOG信息
    - 4.4.13 设置SYSLOG信息
    - 4.4.14 SYSLOG发送测试事件
    - 4.4.15 导入Syslog根证书
    - 4.4.16 导入本地证书
    - 4.4.17 导入私钥证书
    - 4.4.18 查询服务信息
    - 4.4.19 设置服务信息
    - 4.4.20 HDM重启
    - 4.4.21 HDM主备切换
    - 4.4.22 查询网口列表
    - 4.4.23 设置网口模式
    - 4.4.24 查询指定网口信息
    - 4.4.25 设置网口信息
    - 4.4.26 查询虚拟媒体集合资源
    - 4.4.27 查询虚拟媒体CD资源
    - 4.4.28 查询虚拟媒体HD资源
    - 4.4.29 连接虚拟媒体CD
    - 4.4.30 连接虚拟媒体HD
    - 4.4.31 断开虚拟媒体CD
    - 4.4.32 断开虚拟媒体HD
    - 4.4.33 查询日志服务集合资源信息
    - 4.4.34 查询指定日志服务资源信息
    - 4.4.35 查询日志集合资源信息
    - 4.4.36 查询日志资源信息
    - 4.4.37 查询VNC信息
    - 4.4.38 设置VNC信息
    - 4.4.39 查询KVM信息
    - 4.4.40 设置KVM信息
    - 4.4.41 查询串口列表
    - 4.4.42 查询指定串口信息
    - 4.4.43 查询LLDP服务配置资源信息
    - 4.4.44 修改LLDP服务资源属性
    - 4.4.45 查询无线管理资源信息
    - 4.4.46 修改无线管理属性
    - 4.4.47 导入BIOS、BMC和RAID控制器配置
    - 4.4.48 导出BIOS、BMC和RAID控制器配置
    - 4.4.49 获取串口日志服务器配置
    - 4.4.50 设置串口日志服务器配置
    - 4.4.51 获取SDR日志服务器配置
    - 4.4.52 设置SDR日志服务器配置
    - 4.4.53 导出BIOS固件
    - 4.4.54 导出日志
  - 4.5 AccountService 资源的操作
    - 4.5.1 查询用户服务信息
    - 4.5.2 修改用户服务信息
    - 4.5.3 查询用户列表信息
    - 4.5.4 查询指定用户信息
    - 4.5.5 添加用户信息
    - 4.5.6 修改用户信息
    - 4.5.7 删除用户信息
    - 4.5.8 查询角色集合资源信息
    - 4.5.9 查询指定角色信息
    - 4.5.10 修改指定角色信息
    - 4.5.11 查询角色名称
    - 4.5.12 修改角色名称
    - 4.5.13 导入弱口令字典
    - 4.5.14 导出弱口令字典
  - 4.6 SessionService 资源的操作
    - 4.6.1 创建会话
    - 4.6.2 查询会话集合资源信息
    - 4.6.3 查询指定会话资源信息
    - 4.6.4 删除指定会话
    - 4.6.5 查询会话服务信息
    - 4.6.6 修改会话服务信息
  - 4.7 UpdateService 资源的操作
    - 4.7.1 查询服务器当前升级服务资源的信息
    - 4.7.2 查询可升级固件集合资源信息
    - 4.7.3 查询指定的可升级固件资源的信息
    - 4.7.4 升级固件
  - 4.8 TaskService 资源的操作
    - 4.8.1 查询服务器当前任务服务资源的信息
    - 4.8.2 查询服务器当前任务集合资源的信息
    - 4.8.3 查询服务器指定任务资源的信息
    - 4.8.4 删除服务器指定任务资源
  - 4.9 EventService 资源操作
    - 4.9.1 查询事件服务资源
    - 4.9.2 创建事件订阅资源
    - 4.9.3 查询事件订阅资源集合
    - 4.9.4 查询事件订阅资源信息
    - 4.9.5 修改事件订阅资源
    - 4.9.6 删除事件订阅资源
    - 4.9.7 故障告警上报接口
- 5 BIOS选项参数及说明
  - 5.1 G3服务器BIOS选项参数及说明
    - 5.1.1 Advanced 相关BIOS选项参数及说明
    - 5.1.2 Platform Configuration的BIOS选项参数及说明
    - 5.1.3 Socket Configuration的BIOS选项参数及说明
    - 5.1.4 BOOT相关的BIOS选项参数及说明
    - 5.1.5 Security相关的BIOS选项参数及说明
    - 5.1.6 Server Mgmt相关的BIOS选项参数及说明
    - 5.1.7 PCI相关的BIOS选项参数及说明
    - 5.1.8 Intel VMD相关的BIOS选项参数及说明
    - 5.1.9 G3服务器BIOS选项应答示例
  - 5.2 G5(Intel)服务器BIOS选项参数及说明
    - 5.2.1 Advanced 相关BIOS选项参数及说明
    - 5.2.2 BOOT相关的BIOS选项参数及说明
    - 5.2.3 Security相关的BIOS选项参数及说明
    - 5.2.4 Server Mgmt相关的BIOS选项参数及说明
    - 5.2.5 Main相关的BIOS选项参数及说明
    - 5.2.6 G5(Intel)服务器BIOS选项应答示例
  - 5.3 G5(AMD)服务器BIOS选项参数及说明
    - 5.3.1 Advanced 相关BIOS选项参数及说明
    - 5.3.2 Server的BIOS选项参数及说明
    - 5.3.3 Security的BIOS选项参数及说明
    - 5.3.4 BOOT相关的BIOS选项参数及说明
    - 5.3.5 G5(AMD)服务器BIOS选项应答示例
  - 5.4 G5(Hygon)服务器BIOS选项参数及说明
    - 5.4.1 Main的BIOS选项参数及说明
    - 5.4.2 Device的BIOS选项参数及说明
    - 5.4.3 Advanced的BIOS选项参数及说明
    - 5.4.4 Security的BIOS选项参数及说明
    - 5.4.5 BOOT相关的BIOS选项参数及说明
    - 5.4.6 G5(Hygon)服务器BIOS选项应答示例
- 6 使用案例
  - 6.1 使用postman查询当前根服务资源信息

<!-- PDF 第 9 页 -->

<!-- PDF 第 10 页 -->
修订记录
本手册修订及版本配套表情况：
修订时
版本 HDM版本号 接口名称 接口更改内容
间
2019-5-
V1.3 HDM-1.11.27 首次发布版本
15
创建逻辑盘 接口新增
删除指定逻辑盘 接口新增
查询RAID卡列表 接口路径由storage修改成storages
2019-5-
V1.4 HDM-1.11.28 查询指定RAID卡信息 接口路径由storage修改成storages
24
查询逻辑盘列表 接口路径由storage修改成storages
查询指定逻辑盘信息 接口路径由storage修改成storages
查询指定物理盘信息 接口路径由storage修改成storages
2019-5-
V1.5 HDM-1.11.28 文字描述修改
29
查询指定内存条信息 字段名称VendorID修改成Manufacturer
2019-6-
V1.6 HDM-1.11.29
5
查询指定逻辑盘信息 增加字段BootDrive
启动设备修改成："None"， "Hdd"， "Pxe"，
查询指定系统资源信息
"BiosSetup"， "Cd"
2019-7- HDM-1.11.31P
V1.8 设置网口信息 增加字段AddressOrigin
5 03
字段BootDrive修改成BootEnable，
查询指定逻辑盘信息
DiskCachePolicy 修改成DriveCache
2019-7- HDM-1.11.32P 字段DiskCachePolicy 修改成
V1.9 创建逻辑盘
30 01 DriveCache
新增对PMC卡支持，增加字段
创建逻辑盘
AccelerationMethod
2019-7- 查询SNMP信息 接口删除
V2.0 HDM-1.12.05
22
设置SNMP信息 接口删除
发送SNMP测试警报 接口删除
查询指定系统资源信息 新增字段Oem.Public.PowerOnStrategy
查询指定网口信息 新增字段Oem.Public.AdaptiveFlag
增加字段
2019-8- 查询指定逻辑盘信息 NumDrivePerSpan,
V2.1 15 HDM-1.30.06 SpanNumber
连接虚拟媒体 协议新增CIFS支持
接口新增，相对B02版本主要修改：新增
查询SNMP信息
字段AlarmSeverity，支持4个TrapServer

<!-- PDF 第 11 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
接口新增，相对B02版本主要修改：新增
字段AlarmSeverity，将TrapServerPort
设置SNMP信息
放到各个TrapServer配置下，支持4个
TrapServer。
接口新增，相对B02版本修改：新增字段
发送SNMP测试警报
MemberId
返回值Oem.Public新增字段
SnmpV3Enable、
查询指定用户信息 SnmpV3AccessPermission、
SnmpV3AuthProtocol、
SnmpV3PrivProtocol
请求体Oem.Public新增字段
IPMIEnable、WebEnable、
SnmpV3Enable 、
添加用户信息
SnmpV3AccessPermission、
SnmpV3AuthProtocol、
SnmpV3PrivProtocol
请求体Oem.Public新增字段
IPMIEnable、WebEnable、
SnmpV3Enable 、
修改用户信息
SnmpV3AccessPermission、
SnmpV3AuthProtocol、
SnmpV3PrivProtocol
查询指定角色信息 增加字段OemPrivileges
查询日志服务集合资源信息 接口新增
查询指定日志服务集合资源
接口新增
信息
查询日志集合资源信息 接口新增
查询日志资源信息 接口新增
清空日志信息 接口新增
新增字段
查询电源信息 PowerSupplies.Oem.Public.PowerCurr
entWatts
增加字段Oem.Public.FirmwareStatus；
查询指定物理盘信息 字段MediaType拆分成MediaType,
Protocol, NegotiatedSpeedGbs
查询服务器当前任务服务资
接口新增
源的信息
查询服务器当前任务集合资
接口新增
源的信息
查询服务器指定任务资源的
接口新增
信息
V2.2 2019-9- HDM-1.30.07 查询电源信息 新增字段Oem.Public及内部字段

<!-- PDF 第 12 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
10 升级固件 传输协议支持SFTP升级
新增字段
查询CPU列表
Oem.Public.CpuUsageRate(%)
设置CPU占用率警告门限 接口新增
设置网口模式 接口新增
查询指定系统资源信息 新增字段
SerialNumber
查询设备信息 新增对象字段Drives
获取所有物理盘集合信息 接口新增
接口新增，替代原有Systems下查询指定
查询指定物理盘信息
物理盘信息接口，支持查询NVMe盘信息
Systems下查询指定物理盘信
接口删除
息
AccelerationMethod字段新增值“IO
创建逻辑盘
Bypass”
查询指定CPU信息 增加字段PPIN
查询指定内存条信息 增加字段SerialNumber
查询指定PCIE卡功能信息 增加字段PartNumber，SerialNumber
设置电源信息 LimitInWatts最大值从1800修改到10000
2019-10
V2.3 HDM-1.30.08
-10
查询SMTP信息 新增字段AlarmSeverity
设置SMTP信息 新增字段AlarmSeverity
查询SYSLOG信息 接口不可用
设置SYSLOG信息 接口不可用
获取存储介质告警水线 接口新增
设置存储介质告警水线 接口新增
新增字段PowerSupplies.MemberId;
ReadingVolts、Voltages下所
查询电源信息 Voltages.
有Threshold字段没有就显示N/A；删除字
段Oem.Public及内部字段
V2.4
2
-2
0
5
1 9-10
HDM-1.30.09
查询SNMP信息 字
字
段
符
T
串
ra
修
p
改
Se
成
rv
数
er.
值
Tr apServerPort类型从
字段TrapServer.TrapServerAddress，新
设置SNMP信息
增IPv6支持；
查询VNC信息 接口新增
设置VNC信息 接口新增
查询SYSLOG信息
适应新Syslog需求，接口功能恢复，但变
动较大，需重新适配；此接口后续有修改，

<!-- PDF 第 13 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
请从后续版本适配。
适应新Syslog需求，接口功能恢复，但变
设置SYSLOG信息 动较大，需重新适配；此接口后续有修改，
请从后续版本适配。
新增字段Oem.Public{BusNumber,
查询指定PCIE卡功能信息 DeviceClass，DeviceNumber，
FunctionNumber}
删除根资源下oem字段及内部内容、删除
所有Threshold字段；新增
查询指定机箱散热资源信息 Temperatures.MemberId、
FanSummary、Fans{oem、PartNumber、
ReadingUnits}字段
新增字段HTTP、Remote-Xdp、Solssh、
查询服务信息 Fd-Media、Cd-Media、Hd-Media、Telnet、
VNC、FQDN
修改指定系统资源属性 接口新增
查询指定会话资源信息 接口新增
修改会话服务信息 修改响应码为200，增加响应体
发送SNMP测试警报 增加响应体
字段AlarmSeverity值取值为：
查询SMTP信息
"Critical","Warning+Critical","ALL"
字段AlarmSeverity值取值为：
设置SMTP信息
"Critical","Warning+Critical","ALL"
查询串口列表 接口新增
查询指定串口信息 接口新增
查询历史功率资源信息 接口新增
查询进风口历史温度资源信
接口新增
息
查询GPU信息 接口新增
查询当前根服务资源 新增字段JsonSchemas
查询Metadata文档 接口新增
查询服务器当前所有资源的
接口新增
Schema文件
查询所有归档资源 接口新增
查询单个归档资源 接口新增
查询OData服务文档 接口新增
查询网口列表 调整网口集合显示
新增字段
查询指定网口信息
Link.Oem.Public.EthernetInterface和

<!-- PDF 第 14 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
IPv6StaticAddresses
新增字段IPv6StaticAddresses、
设置网口信息 IPv6DefaultGateway、HostName、Vlan
修改响应码为200，增加响应体
修改用户服务信息 修改响应码为200，增加响应体
修改用户信息 修改响应码为200，增加响应体
删除用户信息 修改响应码为200，增加响应体
查询服务器事件服务资源 接口新增
创建事件订阅资源 接口新增
查询事件订阅资源集合 接口新增
查询事件订阅资源信息 接口新增
修改事件订阅资源 接口新增
删除事件订阅资源 接口新增
新增字段DeviceMaxNum{ CPUNum ,
查询设备信息 FanNum,MemoryNum,
PowerSupplyNum }
修改响应码为200，增加响应体；新增闪
设置UID灯
烁功能
新增字段：RootBDF(仅R4900G3产品功
查询网络适配器单个资源信
能实现)，CardManufacturer，
息
Controllers，Link，NetworkPorts
查询网络端口集合资源信息 接口新增
查询网络端口单个资源信息 接口新增
增加字段 HostName, PCIeDevices,
查询指定系统资源信息 PCIeFunctions, MemorySummary,
ProcessorSummary
清空日志信息 修改响应码为200，增加响应体
查询指定管理资源信息 新增字段LanguageSet,Model,Links
修改物理盘所属逻辑盘健康状态与HDM
查询指定物理盘信息
保持一致
查询PCIE卡列表 修改PCIE设备查询路径
查询指定PCIE卡设备信息 接口新增
字段PartNumber，SerialNumber删除；
查询指定PCIE卡功能信息 该接口原有文档名称是“查询指定PCIE
卡信息”
增加字段Oem.Public.Temperature，
查询指定CPU信息
PPIN字段删除
查询指定内存条信息 增加字段BaseModuleType、

<!-- PDF 第 15 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
DeviceLocator、
Oem.Public.Authenticity，字段
SerialNumber删除
查询指定RAID卡信息 删除字段Link
修改字段BootEnable为布尔型，增加字段
查询指定逻辑盘信息
Oem.Public.OptimumIOSizeBytes
查询BIOS选项列表 修改字段SD为Settings，同时SD保留
查询待生效的BIOS选项信息 修改字段SD为Settings，同时SD保留
修改字段SD为Settings，修改响应码，增
设置指定的BIOS选项
加响应体，同时SD保留
新增密码复杂度检查，与BIOS界面保持
修改BIOS密码
一致
查询NTP信息 新增字段NtpAddressOrigin
设置NTP信息 修改响应码，并新增响应体
查询服务器当前升级服务资 删除Oem字段，此部分在TaskService接
源的信息 口中呈现
升级固件 修改响应码，且升级后增加响应体
发送SMTP测试警报 修改响应码为200，增加响应体
HDM重启 修改响应码为200，增加响应体
HDM主备切换 修改响应码为200，增加响应体
设置CPU占用率警告门限 返回码修改成200
设置SMTP信息 修改响应码为200，增加响应体
设置服务信息 修改响应码为200，增加响应体
字段CpuUsageRate(%)名称修改为
查询CPU列表
CpuUsageRatePercent
查询KVM资源信息 接口功能不可用
删除指定逻辑盘 响应码由204改为201
查询指定日志服务集合资源 DateTimeLocalOffset显示从"UTC"修改
信息 成"UTC+08:00"
DateTimeLocalOffset显示从"UTC"修改
查询指定日志服务资源信息
成"UTC+08:00"
增加字段
2019-11 查询指定逻辑盘信息
V2.5 HDM-1.30.10 Oem.Public.AccelerationMethod
-08
字段Actions删除,字段HttpHeaders值修
查询事件订阅资源信息
改为"null"
修改事件订阅资源 修改响应码为200，新增响应体
查询VNC信息 字段SSLEncryptionEnabled名称修改成

<!-- PDF 第 16 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
ComplexityCheck
字段SSLEncryptionEnabled名称修改成
设置VNC信息
ComplexityCheck
Status.Health 统一成OK、Warning、
全局
Critical
CommandShell.ConnectTypesSupporte
d、
查询指定管理资源信息 SerialConsole.ConnectTypesSupported
删除IPMI支持，且最大会话数修改成3，
以和页面保持一致
查询指定会话资源信息 字段UserId删除
字段AlarmSeverity值取值为：
查询SMTP信息
"Critical","Major+Critical","ALL"
字段AlarmSeverity值取值为：
设置SMTP信息
"Critical","Major+Critical","All"
新增字段
设置SMTP信息 RecipientAddresses{MemberId,Enabled
,UserName,Description}
字段AlarmSeverity值取值为：
查询SNMP信息
"Critical","Major+Critical","ALL"
字段AlarmSeverity值取值为：
设置SNMP信息
"Critical","Major+Critical","All"
字段名称Cd-Media Fd-Media Hd-Media
查询服务信息
修改成CD-Media FD-Media HD-Media
设置服务信息 字段VirtualMedia修改成CD-Media
字段ServerIdentitySource内容修改：
查询SYSLOG信息 "Host name","Product Serial
number","Asset tag"；
字段ServerIdentitySource内容修改：
设置SYSLOG信息 "Host name","Product Serial
number","Asset tag"；
字段DeviceLocator值内容修改，如从
查询指定内存条信息 "A1"修改成"CPU1A1"，以和Id显示保持
一致
查询待生效的BIOS选项信息 名称修改，原有名称“查询下次启动设备”
新增字段Mainboard.BoardName、
查询设备信息
Mainboard.SerialNumber
查询指定物理盘信息 新增字段Location{Info,InfoFormat}
新增字段Model、
查询指定RAID卡信息
StorageControllers.SpeedGbps、
StorageControllers.SupportedDevicePr
otocols
查询KVM信息 接口新增

<!-- PDF 第 17 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
设置KVM信息 接口新增
查询LLDP服务配置资源信息 接口新增
修改LLDP服务资源属性 接口新增
字段增加：FanSpeedLevelPercents；原
有的AdjustFanSpeedMode取值从1-20
设置风扇模式
修改成“Optimal”， “Increased”，
“Maximum”， “Custom”
查询指定CPU信息 增加字段Ppin(但功能暂未实现)
字段MemorySize名称修改为
MemorySizeMiB，且返回值类型为数值；
查询指定RAID卡信息 新增字段
StorageControllers.Oem.Public.SASAd
dress
新增字段CapableSpeedGbs；
查询指定物理盘信息
InfoFormat返回值为"DeviceName"
字段ProcessorArchitecture，返回值"x86"
查询指定CPU信息 修改成"x86_64"；字段Socket返回类型从
字符串修改成数值；Ppin功能实现
设置指定的BIOS选项 下次启动模式LEGACY修改成 Legacy
查询KVM资源信息 接口功能恢复
字段新增
查询SNMP信息
SnmpTrapNotification.TrapMode
字段新增
设置SNMP信息
SnmpTrapNotification.TrapMode
2019-11
V2.6 HDM-1.30.11 字段ServerIdentitySource内容修改：
-15
查询SYSLOG信息 "HostName","ProductSN","ProductAsse
tTag"；
字段ServerIdentitySource内容修改：
设置SYSLOG信息 "HostName","ProductSN","ProductAsse
tTag"；
字段Fans.MemberId类型从数值修改成
查询指定机箱散热资源信息
字符串
字段AssociatedNetworkAddresses从字
查询网络端口单个资源信息 符串修改成数组，PhysicalPortNumber
从数值修改成字符串
修改指定系统资源属性 新增字段BootSourceOverrideEnabled
字段删除
查询待生效的BIOS选项信息 "BootSourceOverrideMode","BootSourc
eOverrideTarget"
字段删除
设置指定的BIOS选项 "BootSourceOverrideMode","BootSourc
eOverrideTarget"

<!-- PDF 第 18 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
查询服务信息 删除获取Solssh服务信息
字段Healthstate 增加raid的健康状态显
查询指定系统资源信息
示
字段OptimumIOSizeBytes返回值类型从
查询指定的逻辑盘信息
字符串修改成数值
新增字段
查询指定机箱散热资源信息 Oem.Public{FanSpeedAdjustmentMode
,FanSpeedLevelPercents}
查询指定PCIE卡设备信息 SerialNumber功能实现
字段AlarmSeverity值取值为：
查询SNMP信息
"Critical","Minor+Major+Critical","All"
字段AlarmSeverity值取值为：
设置SNMP信息
"Critical","Minor+Major+Critical","All"
2019-11 HDM-1.30.11P
V2.6.1
-29 01
字段AlarmSeverity值取值为：
查询SMTP信息
"Critical","Minor+Major+Critical","All"
字段AlarmSeverity值取值为：
查询SMTP信息
"Critical","Minor+Major+Critical","All"
设置SMTP信息 字段MemberId类型从数值修改成字符串
查询网口列表 新增字段Oem.Public.PortMode
字段AlarmSeverity返回值中"ALL"修改
查询SNMP信息
成"All"
字段AlarmSeverity返回值中"ALL"修改
查询SMTP信息
成"All"
功能名称从“设置网口自适应开闭”修改
成“设置网口模式”；相应的删除字段
设置网口模式
ActiveStandbyMode；新增字段
Oem.Public.PortMode
删除指定会话 接口新增
V2.7
2019-11
HDM-1.30.12
字段AdjustFanSpeedMode名称修改成
-29 FanSpeedAdjustmentMode；同时增加返
设置风扇模式
回体，返回体同【查询指定机箱散热资源
信息】
字段DeviceMaxNum移到Oem.Public
查询设备信息
下，即为Oem.Public.DeviceMaxNum
字段BootSourceOverrideEnabled、
BootSourceOverrideEnabled@Redfish.
AllowableValues删除Disabled选项；字
查询指定系统资源信息
段BootSourceOverrideMode、
BootSourceOverrideMode@Redfish.All
owableValues，新增选项"None"
Boot.BootSourceOverrideEnabled删除
修改指定系统资源属性 Disabled选项；字段
Boot.BootSourceOverrideMode，新增选

<!-- PDF 第 19 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
项"None"
删除字段PowerControl.PowerLimitState
其功能由新增字段
查询电源信息 PowerControl.PowerLimit.PowerLimitE
nable替代，以和【设置电源信息】保持
一致
字段
PowerControl.PowerLimit.PowerEnable
设置电源信息 名称修改成
PowerControl.PowerLimit.PowerLimitE
nable
腾讯CID下AlarmSeverity取值为
查询SMTP信息
"Critical","Warning+Critical ","All"
腾讯CID下AlarmSeverity取值为
设置SMTP信息
"Critical","Warning+Critical ","All"
创建逻辑盘 增加返回体，返回码修改为200
删除指定逻辑盘 增加返回体，返回码修改为200
查询NTP信息 字段增加Oem.Public.TertiaryNtpServer
设置NTP信息 字段增加Oem.Public.TertiaryNtpServer
腾讯CID下AlarmSeverity取值为
查询SNMP信息
"Critical","Warning+Critical ","All"
腾讯CID下AlarmSeverity取值为
设置SNMP信息
"Critical","Warning+Critical ","All"
连接虚拟媒体 增加返回体，返回码修改为200
断开虚拟媒体 增加返回体，返回码修改为200
查询指定内存条信息 增加字段SerialNumber
查询指定CPU信息 字段增加Oem.Public.FrequencyMHz
字段Temperatures.MemberId类型从数
查询指定机箱散热资源信息
值修改成字符串
2019-12 新增字段
V2.8 HDM-1.30.13
-12 查询指定网口信息 Link.Oem.Public.ManagementNetwork
Port@Redfish.AllowableValues{ LinkSt
atus, PortNumber, Type}
新增字段LinkStatus,
查询网络端口单个资源信息
NegotiateSpeedGTs；仅HBA卡有效；
查询LLDP服务配置资源信息 字段删除EthRate
字段Voltages.ReadingVolts，增加返回值
查询电源信息
"Voltage fault trigger"(电压故障触发)
2019-12
V2.9 HDM-1.30.14 字段Healthstate 增加pcie、board的健康
-24 查询指定系统资源信息
状态显示
查询网络适配器单个资源信 字段RootBDF删除(除R4900G3);

<!-- PDF 第 20 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
息 字段Controllers内容格式{...}修改为
Controller[{...}];
字段Controllers.PCIeDevices内容格式
{...}修改为Controller[{...}];
新增字段Id;
字段删除
Oem.Publc.NegotiatedSpeedGTs
字段ProcessorArchitecture，返回值
查询指定CPU信息
"x86_64"修改成"x86"
字段
查询设备信息 Mainboard{BoardName,SerialNumber}
移到Oem.Public下
查询服务信息 IPMI.Port仅指非安全端口
ServerType.Port，为IPMI端口时指非安
设置服务信息
全端口
2020-01
V2.10 HDM-1.30.15 文本错误修改
-09
新增字段Oem.Public.SerialNumber，未
查询指定CPU信息
合B03主线，合入B05
新增字段Oem.Public.BiosVendor，未合
查询指定系统资源信息
B03主线，合入B05
新增字段Oem.Public.FirmwareVendor，
查询指定管理资源信息
未合B03主线，合入B05
查询指定内存条信息 新增字段Oem.Public.Model，未合主线
2020-01 HDM-1.30.15P
V2.10
-09 02 新增字段
PowerControl.Oem.Public{CurrentCPU
PowerWatts，
CurrentMemoryPowerWatts，
查询电源信息
CurrentFanPowerWatts}，
PowerSupplies.Oem.Public{InputAmper
age，ReadingAmperes}，未合B03主线，
合入B05
升级固件 新增字段BiosUpdateFlag
BIOS-2.00.37版本将bios选项，对于存在
丝印的槽位的Pcie卡将PciePxxxx修改成
G3服务器BIOS选项应答示例
PcieSlotxxxx，且刀箱设备
V2.11 2020-02 HDM-1.30.16 B5700/B5800/B7800/R5300 不作修改
-20
查询指定物理盘信息 名称修改，原有名称“查询物理盘信息”
查询指定机箱散热资源信息 刀片产品Fans字段置空
设置电源信息 刀箱产品不支持该接口
2020-03
V2.12 -05 HDM-1.30.17 NVMe盘新增字段CapableSpeedGbs，
查询指定物理盘信息
同时合入B03D011SP72

<!-- PDF 第 21 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
升级固件 新增字段BiosUpdateFlag
字段RootBDF新增对X10000产品适配；
查询指定的网络适配器资源
新增字段NetworkTechnology(仅适配部
信息
分网卡)
查询网络端口单个资源信息 字段LinkStatus新增部分网卡适配
2020-03
V2.13 HDM-1.30.18 文本错误修改
-19
字段MemoryLocation.Slot类型由字符串
查询指定内存条信息
修改成数值，仅HDM-1.30.18P5x版本
StorageControllers.Oem.Public.JBODSt
查询指定RAID卡信息 ate类型修改成布尔型，仅
HDM-1.30.18P5x版本
字段PredictedMediaLifeLeftPercent类型
由字符串修改修改成数值，不支持显示
查询指定物理盘信息
"null"保持不变；字段Location类型修改成
数组，仅HDM-1.30.18P5x版本
字段Controllers.Link名称修改成
查询网络适配器单个资源信
Controllers.Links，仅HDM-1.30.18P5x
息
版本
2020-04 HDM-1.30.18P
V2.14
-22 51 字段Fans.FanName名称修改成
查询指定机箱散热资源信息 Fans.Name；Fans.PartName功能实现，
仅HDM-1.30.18P5x版本
返回值新增字段RelatedProperties和
服务器电源操作
MessageArgs，仅HDM-1.30.18P5x版本
请求体中PowerControl类型由{…}修改
设置电源信息
成[{…}]，仅HDM-1.30.18P5x版本
返回体中字段Message.ExtendedInfo放
删除事件订阅资源
到errors下，仅HDM-1.30.18P5x版本
返回体中字段@odata.id修改成指定事件
创建事件订阅资源 订阅资源1的路径，仅HDM-1.30.18P5x
版本
字段AssetTag、HostName的支持长度修
查询指定系统资源信息 改为1~48，前期为2~32，仅
HDM-1.30.18P5x版本
字段AssetTag、HostName的支持长度修
修改指定系统资源属性 改为1~48，前期为2~32 ，仅
HDM-1.30.18P5x版本
2020-04 HDM-1.30.18P
V2.14
-22 52 NVMe盘新增Location字段，仅
查询指定物理盘信息
HDM-1.30.18P5x版本
字段Model的值修改成”HDM” ，仅
查询指定管理资源信息
HDM-1.30.18P5x版本
服务器电源操作
字段ResetType，新增参数值Nmi和
ForcePowerCycle，仅HDM-1.30.18P5x

<!-- PDF 第 22 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
版本
NVMe盘新增Location字段，仅
查询指定物理盘信息
HDM-1.30.18P5x版本
字段AssetTag、HostName的支持长度修
修改指定系统资源属性 改为1~48，前期长度为2~32，仅
HDM-1.30.18P5x版本
字段AssetTag、HostName的支持长度修
查询指定系统资源信息 改为1~48，前期长度为2~32，仅
HDM-1.30.18P5x版本
增加字段NameServers，仅
设置网口信息
HDM-1.30.18P5x版本
角色资源ID:User修改成
添加用户信息 Commonuser,None修改成Noaccess，仅
HDM-1.30.18P5x版本
角色资源ID:User修改成
修改用户信息 Commonuser,None修改成Noaccess，仅
HDM-1.30.18P5x版本
新增字段
查询设备信息 Oem.Public.DeviceMaxNum.{PCIeNum
,DiskNum}
新增字段Fans.Oem.Public.Position，仅
查询指定机箱散热资源信息
HDM-1.30.18P5x版本
字段TransmissionProtocol新增TLS取
查询SYSLOG信息 值，新增字段AuthenticateMode,,
Actions，仅HDM-1.30.18P5x版本
字段TransmissionProtocol新增TLS取
设置SYSLOG信息 值，新增字段AuthenticateMode,
Actions，仅HDM-1.30.18P5X版本
导入Syslog根证书 接口新增，仅HDM-1.30.18P5X版本
导入Syslog本地证书 接口新增，仅HDM-1.30.18P5X版本
导入私钥证书 接口新增，仅HDM-1.30.18P5X版本
字段ServerIdentitySource中删除
查询SYSLOG信息 ProductSN添加BoardSN，仅
HDM-1.30.18P5X版本
字段ServerIdentitySource中删除
设置SYSLOG信息 ProductSN添加BoardSN, ，仅
HDM-1.30.18P5X版本
请求头增加HttpHeaders，仅
2020-04 HDM-1.30.18P
V2.14 修改事件订阅资源 HDM-1.30.18P5X版本,合入
-22 55
HDM-2.0.07
字段Links.Chassis、
2020-04 HDM-1.30.18P
V2.14 查询指定PCIE卡设备信息 Links.PCIeFunctions类型由对象修改成
-22 56
数组,合入 HDM-2.0.07

<!-- PDF 第 23 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
查询指定的PCIE卡功能信息 字段Status由字符串修改成对象
新增字段
ProcessorSummary.{Status.Health,
Status.State,Status.HealthRollup,Model
，
查询指定系统资源信息
TotalCores,TotalThreads};MemorySum
mary.{Status.Health,
2020-04
V2.14 HDM-1.30.19 Status.State,Status.HealthRollup,Count
-22
}
查询指定内存条信息 新增字段MemoryLocation.Controller
PMC卡新增"RAID 1 ADM","RAID 10
创建逻辑盘
ADM"等级支持
2020-04 字段NegotiateSpeedGTs名称修改成
V2.14 HDM-1.30.21 查询网络端口单个资源信息
-22 NegotiateSpeedGbs
新增字段
2020-05
V3.01 HDM-2.0.03 查询指定RAID卡信息 StorageControllers.Oem.Public.{Mode,
-20
ConfigurationVersion}
修改事件订阅资源 请求头增加HttpHeaders
字段
PowerControl.PowerLimit.PowerLimitE
设置电源信息
nable删除，并增加字段LimitInWatts对使
能的处理
字段
查询电源信息 PowerControl.PowerLimit.PowerLimitE
nable删除
字段删除Oem.Public.KvmEnable、
2020-05 查询指定用户信息
V3.01 HDM-2.0.04 Oem.Public.VmediaEnable
-20
字段删除Oem.Public.KvmEnable、
添加用户信息
Oem.Public.VmediaEnable
字段删除Oem.Public.KvmEnable、
修改用户信息
Oem.Public.VmediaEnable
修改字段
查询指定角色信息 AssignedPrivileges ,OemPrivileges中取
值
修改指定角色信息 接口新增
2020-06
V3.02 HDM-2.0.06 增加所属权限模块描述
-06
2020-06 字段Healthstate 增加HostSystem的健康
V3.03 HDM-2.0.07 查询指定系统资源信息
-19 状态显示
字段NegotiateSpeedGTs名称修改成
查询网络端口单个资源信息
NegotiateSpeedGbs
2020-07
V3.04 HDM-2.06.00
-10 创建事件订阅资源 返回体字段Id类型从数值修改成字符串
故障告警上报接口 字段neType的取值从Server修改成

<!-- PDF 第 24 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
server
查询服务器指定任务资源的 新增支持SDS一键收集，MCA收集，KVM
信息 镜像挂载，配置导入导出任务
字段位置修改：将各模块字段放置到
修改指定角色信息
AssignedPrivileges或OemPrivileges
RoleId中取值Custom1-5修改成
查询指定用户信息
CustomRole1-5
RoleId中取值Custom1-5修改成
添加用户信息
CustomRole1-5
RoleId中取值Custom1-5修改成
修改用户信息
CustomRole1-5
部分PATCH操作添加If-Match检查; 删除
部分PATCH操作
返回体中的，@odata.etag字段
Systems下的“日志服务资源”命名修改
全部
成“事件日志服务资源”
2020-08 查询指定RAID卡信息 新增字段Oem.Public.AssociatedCard
V3.05 HDM-2.08.00
-06
查询设备信息 新增字段PCIeDevices
修改指定角色信息 权限模块由安全配置修改成用户配置
连接虚拟媒体 返回体修改，返回码由200修改成202
2020-08
V3.06 HDM-2.09.00
-17
查询网络端口单个资源信息 新增字段AutoNeg, FullDuplex
新增字段
查询指定RAID卡信息 StorageControllers.Oem.Public.Packag
eVersion
查询设备信息 新增字段 Oem.Public.Boards
字段AlarmSeverity的可选值由" Critical"
查询SNMP信息
修改成"Major+Critical"
2020-09
V3.06 HDM-2.10.00
-07 字段AlarmSeverity的可选值由" Critical"
设置SNMP信息
修改成"Major+Critical"
查询网络适配器单个资源信
新增字段Oem.Publc.DeviceLocator
息
新增字段CurrentLinkSpeedMbps，删除
查询网络端口单个资源信息
原有的非标准字段NegotiateSpeedGbs;
2020-09
V3.07 HDM-2.11.00 查询网络端口单个资源信息 新增字段PortMaxSpeed
-17
新增字段
查询网络端口单个资源信息
Oem.Public.LldpService.WorkMode
2020-10 新增字段Oem.Public.PCIeCardType,
V3.08 HDM-2.11.92
-20 查询指定PCIE卡设备信息 Oem.Public.SlotNumber，同步
HDM-2.25
故障告警上报接口 字段addinfo修改成Addinfo，同步

<!-- PDF 第 25 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
HDM-2.25
查询指定用户信息 新增字段Password(返回null)
查询SYSLOG信息 新增字段@odata.type
VolumeRaidLevel，取值由"RAID x"修改
查询指定物理盘信息
成"RAIDx"，即删除空格，同步HDM-2.25
VolumeRaidLevel，取值由"RAID x"修改
查询指定逻辑盘信息
成"RAIDx"，即删除空格，同步HDM-2.25
查询指定逻辑盘信息 新增字段Links.Drives@odata.count
新增字段
查询指定RAID卡信息 StorageControllers.Oem.Public.Capacit
anceStatus
新增字段Oem.Public.SlotNumber，同步
查询指定机箱散热资源信息
HDM-2.25
新增字段
PowerSupplies.Oem.Public.SlotNumber
查询电源信息
;PowerSupplyType删除No-input取值，
同步HDM-2.25
查询网络适配器单个资源信 新增字段Oem.Public.SlotNumber，同步
息 HDM-2.25
升级固件 TFTP支持IPv6
2020-10
V3.08 -20 HDM-2.11.93 新增字段PCIeInterface.LanesInUse，同
查询指定PCIE卡设备信息
步HDM-2.25
查询LLDP服务配置资源信息 新增字段WorkMode，同步HDM-2.25
2020-10
V3.08 -20 HDM-2.11.94 查询网络适配器单个资源信 字段RootBDF新增R4300G3、R6700G3
息 产品支持，同步HDM-2.25
查询事件订阅资源信息 字段HttpHeaders返回值修改为null
创建事件订阅资源 返回体新增字段HttpHeaders，值为null
新增字段PCIeInterface.MaxLanes，同步
2020-10 查询指定PCIE卡设备信息
V3.08 HDM-2.11.97 HDM-2.25
-20
新增字段
查询网络端口单个资源信息
Oem.Public.LldpService.LldpEnabled
设置网络端口单个资源信息 接口新增，设置LldpEnabled
新增字段
查询指定机箱散热资源信息 FanSummary.Redundancy{Name,Statu
s}
2020-10 查询NTP信息 新增字段Oem.Public.RefreshInterval
V3.08 HDM-2.13.00
-20
设置NTP信息 新增字段Oem.Public.RefreshInterval
获取KVM资源信息，操作由GET修改成
创建KVM资源信息
POST，同时请求体由空修改成{}

<!-- PDF 第 26 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
设置指定物理盘属性 接口新增
参考web优化，重新组织Healthstate的返
查询指定系统资源信息
回值
返回字段Description与Name显示内容修
查询BIOS选项列表
改
返回字段Description与Name显示内容修
查询待生效的BIOS选项信息
改
2020-11 字段FanSpeedAdjustmentMode取值修
V3.09 HDM-2.16.00 设置风扇模式
-10 改
字段FanSpeedAdjustmentMode取值修
查询指定机箱散热资源信息
改
字段Id类型修改成字符串，EntryCode取
查询事件日志资源信息
值修改成Asserted, Deasserted
查询无线管理资源信息 接口新增
修改无线管理属性 接口新增
2020-11 查询指定管理资源信息 新增字段Oem.Public.Wireless
V3.10 HDM-2.17.00
-23
查询网络适配器单个资源信
字段删除Oem.public.NIC_id
息
设置指定的BIOS选项 设置启动项时4个启动项需要同时下发
添加限制：非Administrator角色权限组中
设置SMTP信息 的用户只能配置自身的
2020-12 RecipientAddresses
V3.11 HDM-2.17.00
-01
添加限制：非Administrator角色权限组中
发送SMTP测试警报
的用户只能测试发送自身邮箱
查询服务信息 新增iHDT服务支持
设置服务信息 新增iHDT服务支持
导入BIOS、BMC和RAID控制
接口新增
器配置
2020-12
V3.12 HDM-2.19
-17 导出BIOS、BMC和RAID控制
接口新增
器配置
新增字段
查询网络端口单个资源信息
Oem.Public.LldpService.LldpEnabled
设置网络端口单个资源信息 接口新增，设置LldpEnabled
清空事件日志信息 模块权限修改成常规配置
字符串ReadOnlyCommunity、
2021-01 设置SNMP信息
V3.13 HDM-2.25 ReadWriteCommunity添加为空处理
-08
字段新增
查询用户服务信息
TwoFactorAuthenticationInformation

<!-- PDF 第 27 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
字段新增
修改用户服务信息
TwoFactorAuthenticationInformation
添加限制BootSourceOverrideMode、
修改指定系统资源属性 BootSourceOverrideTarget不能同时为
None
查询指定的可升级固件资源 新增对GPUFPGA固件(仅R5300G5
2021-01
V3.14 HDM-2.26 的信息 Redstone)升级支持
-21
删除未实现的URL字段
查询用户服务信息
Oem.Public.Configuration
查询指定PCIE卡设备信息 字段PCIeCardType新增值SWITCH
新增对GPUFPGA固件(仅R5300G5
升级固件
Redstone)升级支持
2021-02
V3.15 HDM-2.27
-04 查询指定PCIE卡设备信息 字段PCIeCardType新增值QAT
设置服务信息 支持Remote-Xdp设置
2021-02
V3.16 HDM-2.28 文本错误修改
-23
2021-03
V3.17 HDM-2.29 文本错误修改
-02
查询指定的可升级固件资源 新增对FANMCU固件(仅R5500G5
的信息 AMD/INTEL)升级支持
新增对FANMCU固件(仅R5500G5
升级固件
AMD/INTEL)升级支持
新增字段Oem.Public.FirmwareVersion
查询指定机箱散热资源信息
(仅R5500G5 AMD/INTEL)
获取串口日志服务器配置 接口新增
设置串口日志服务器配置 接口新增
获取SDR日志服务器配置 接口新增
设置SDR日志服务器配置 接口新增
2021-03
V3.18 HDM-2.33
-19 查询GPU信息 字段新增Oem.Public.PowerControl
设置GPU信息 接口新增
查询SNMP信息 SnmpTrap新增支持到8个服务器
设置SNMP信息 SnmpTrap新增支持到8个服务器
发送SNMP测试警报 SnmpTrap新增支持到8个服务器
查询SYSLOG信息 Syslog新增支持到8个服务器
设置SYSLOG信息 Syslog新增支持到8个服务器
修改指定逻辑盘属性 接口新增
查询角色名称 接口新增

<!-- PDF 第 28 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
修改角色名称 接口新增
控制卡模式新增
查询指定RAID卡信息
JBOD,SimpleVolume,AutoVolume
设置指定物理盘属性 所属权限模块修改成远程控制
针对GPU卡新增字段
查询指定PCIE卡设备信息 Oem.Public.{PowerWatts,PowerCapacit
yWatts,Oem.Public.MemorySizeMiB}
2021-04
V3.19 HDM-2.38
-09 字段CommunityName限制最大长度为
设置SNMP信息
18
字段新增
查询电源信息 PowerSupplies.Oem.Public.{LineInputC
urrent,PowerOutputWatts}
查询LLDP服务配置资源信息 新增字段@odata.type
查询指定管理资源信息 新增字段LldpService
查询网络适配器单个资源信
字段RootBDF新增R5300G3产品支持
息
2021-04
V3.20 HDM-2.42
-21 查询指定的可升级固件资源
新增对REPO固件升级支持
的信息
新增对REPO固件升级支持，包括新增字
升级固件 段Oem.Public.ImageMd5URI、
Oem.Public.ForceUpgrade
2021-05 修改服务器指定管理资源信
V3.21 HDM-2.51 接口新增
-13 息
查询事件日志资源信息 字段新增EventTimestamp
2021-05 查询网口列表 字段新增NcsiEnabled
V3.22 HDM-2.52
-27
TrapVersion选择v3时，不需要携带
设置SNMP信息
CommunityName参数
2021-06
V3.23 HDM-2.54
-07
2021-06
V3.24 HDM-2.55
-22
2021-07
V3.25 HDM-2.60
-19
字段ServerIdentitySource新增值
查询SYSLOG信息
ProductSN
2021-09
V3.26 HDM-2.75
-13
字段ServerIdentitySource新增值
设置SYSLOG信息
ProductSN
2021-10
V3.27 HDM-2.80
-18
2021-11
V3.28 HDM-2.85
-12

<!-- PDF 第 29 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
2021-12
V3.29 HDM-2.90
-13
新增字段
查询设备信息 Oem.Public.DeviceMaxNum.StorageCa
rdNum
新增字段
HotspareType,IndicatorLED,StatusIndic
查询指定物理盘信息 ator,Oem.Public.OwnerVolume.{Hours
OfPoweredUp,SASAddress,PatrolState
,RebuildState,RebuildProgress,Sparefo
rLogicalDrives}
新增字段
AllPowerStatus.Oem.Public.{HostPowe
查询电源信息 rStatus,JBODPowerStatus,JBOGPower
Status,OverallPowerStatus,SmartNICP
owerStatus}
新增字段
查询指定PCIE卡功能信息 Oem.Public.MaxProtocol,Oem.Public.M
axDatawidth,
Oem.Public.LinkWidthAbility
2022-1- 新增字段
V3.30 HDM-2.93 查询指定系统资源信息
25 Oem.Public.IndependentPowerSupply
新增字段
查询指定RAID卡信息 Oem.Public.{DDRECCCount,MaintainP
DFailHistory,MaxStripeSizeBytes,MinSt
ripeSizeByte,CopyBackStates}
新增字段RedundantType，
Oem.Public.{DefaultReadPolicy,Default
查询指定的逻辑盘信息 WritePolicy,DefaultCachePolicy,Current
CachePolicy,BGIEnable,SSDCachecad
eVolume,ConsistencyCheck,SSDCachi
ngEnable}
新增字段
查询GPU信息 GPUMaxNum,Healthstate.OverallHealt
h
查询指定网口信息 新增字段Oem.Public.Location
导出BIOS固件 接口新增
删除服务器指定任务资源 接口新增
2022-1-
V3.30 HDM-2.96
25
新增字段
查询指定网口信息 Oem.Public.{IPv4Enabled,IPv6Enabled
}
2022-02
V3.31 HDM-2.97 新增字段
-21
设置网口信息 Oem.Public.{IPv4Enabled,IPv6Enabled
}
修改指定系统资源属性 HostName的支持长度修改为1~63

<!-- PDF 第 30 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
2022-03
V3.32 HDM-2.98
-25
2022-04 image_name 名称(ERP.iso)长度最长由
HDM-2.99 连接虚拟媒体
-20 256修改成128
新增字段
2022-05
V3.33 HDM-3.10 查询电源信息 PowerControl.Oem.Public.CurrentDisk
-25
PowerWatts
2022-07
V3.34 HDM-3.13
-20
字段新增EventId、specificProblem、
2022-10
V3.35 HDM-3.16 故障告警上报接口 specificProblemID、
-22
EventAssertedSeverity
新增字段：
2022-10
V3.35 HDM-3.26 查询GPU信息 DriverVersion,ECCEnable,GCUVoltage
-22
,HBMVoltage
字段AlarmSeverity新增支持
查询SMTP信息
"Major+Critical"
2022-11
V3.36 HDM-3.30
-20
字段AlarmSeverity新增支持
设置SMTP信息
"Major+Critical"
新增字段
查询当前根服务资源 Oem.Public{Manufacturer,Model,Serial
Number,HostName}
2022-12
V3.37 HDM-3.31
-18
连接虚拟媒体HD 接口新增
断开虚拟媒体HD 接口新增
2023-2-
HDM-3.33 导出日志 接口新增
14
V3.38
2023-3-
HDM-3.34 查询指定系统资源信息 新增字段ChassisPartNumber
13
查询GPU信息 更正“燧原GPU”描述
查询指定物理盘信息 新增字段FailurePredicted
2023-4-
V3.39 HDM-3.35
17 新增字段
查询SYSLOG信息
SyslogService.SubmitTestEvent
发送SYSLOG测试事件 接口新增
支持或修订版本以具体命令为准
设置网口信息 补充关闭共享口的说明与示例
Oem.Public.FirmwareStatus中NVMe盘
查询指定物理盘信息
2023-5- HDM-3.36 新增支持"Predict_Fail"
V3.40
15 HDM-6.01
查询主机资源监控信息 接口新增
查询内存占用率资源信息 接口新增
查询磁盘占用率资源信息 接口新增

<!-- PDF 第 31 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
支持或修订版本以具体命令为准
创建逻辑盘 修正字段为Message
删除指定逻辑盘 修正字段为Message
发送SMTP测试警报 修正字段为Message
HDM重启 修正字段为Message
HDM主备切换 修正字段为Message
断开虚拟媒体CD 修正字段为Message
断开虚拟媒体HD 修正字段为Message
V3.41 2023-7- HDM-3.37 Life下，新增字段MajorAlarmLimit，用于
6 HDM-6.02 设置存储介质告警水线 设置擦写严重告警，原有AlarmLimit用作
擦写轻微告警
Life下，新增字段MajorAlarmLimit，用于
获取存储介质告警水线 查询擦写严重告警阈值，原有AlarmLimit
用作擦写轻微告警阈值
添加使用示例2，可将回复内容，导出到
查询BIOS选项列表
指定json文件中
支持配置热备盘，新增字段
HotspareType、
设置指定物理盘属性 Oem.Public.SpareforLogicalDrives、
Oem.Public.SpareforLogicalDrives
@odata.id
支持或修订版本以具体命令为准
2023-7- HDM-3.38 Syslog新增MessageFormat字段，不指
V3.42 设置SYSLOG信息
25 HDM-6.03 定该字段时，默认使用"Custom"
查询SYSLOG信息 Syslog新增MessageFormat字段
支持或修订版本以具体命令为准
查询指定物理盘信息 新增Oem.Public.NegotiatedSpeedGTs、
Oem.Public.CapableSpeedGTs用于呈
现NVMe的相关接口速率，原有
2023-9- HDM-3.39 NegotiatedSpeedGbs、
V3.43
6 HDM-6.04 CapableSpeedGbs仅支持非NVMe的接
口速率
查询指定物理盘信息 修正IndicatorLED字段的描述，增加使用
场景说明，仅支持带内点灯操作后的查询
使用
支持或修订版本以具体命令为准
2023-9- HDM-3.40 G5(Hygon)服务器BIOS选项 新增G5(Hygon)服务器 BIOS选项说明
V3.44
25 HDM-6.05 参数及说明
修改指定RAID卡信息 接口新增，支持硬盘PR与CC状态修改

<!-- PDF 第 32 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
查询指定RAID卡信息 新增字段
StorageControllers.Oem.Public.Temper
atureCelsius（早期版本已支持，手册中
补充相关说明）
查询指定RAID卡信息 新增支持硬盘PR与CC状态查询
新增字段：
StorageControllers.Oem.Public.PatrolR
eadConfig下的OperationMode、
PeriodOfHours、RunningStatus、
TotalCounts、CompletedCounts、
DelayToStart、SupportSSD；
StorageControllers.Oem.Public.
VolumeConsistencyCheckConfig下的
OperationMode、PeriodOfHours、
RunningStatus、TotalVolumeCounts、
CompletedVolumeCounts、
DelayToStart
查询GPU信息 新增字段 HBMTemperature
支持或修订版本以具体命令为准
修改指定RAID卡信息 增加设置项CopyBackState,
SmarterCopyBackState, JBODState,
Mode
查询指定RAID卡信息 新增字段：
StorageControllers.Oem.Public.Smarter
2023-11 HDM-3.41
V3.45 CopyBackState
-8 HDM-6.06
修改指定逻辑盘属性 新增AccessPolicy和DriveCache属性设
置
清除指定RAID卡下物理盘 接口新增
Foreign状态
清除指定RAID卡的所有配置 接口新增
2024-01 HDM-3.43 支持或修订版本以具体命令为准
V3.46
-08 HDM-6.08
创建逻辑盘 补充Size在填写0时，搭配SizeUnit的使
用限制说明
修正Schema版本为“ 2017.3”
2024-02 HDM-3.45 支持或修订版本以具体命令为准
V3.47
-07 HDM-6.10
查询内存占用率资源信息 修正数据描述为“数据产生时”的信息
查询磁盘占用率资源信息
2024-05 HDM-3.48 支持或修订版本以具体命令为准
V3.48
-07 HDM-6.13
查询网络适配器单个资源信 补充PartNumber字段说明
息

<!-- PDF 第 33 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
查询指定CPU信息 针对海光CPU刷新SerialNumber与PPIN
的示例
新增AccountService章节，并移动
AccountService接口至该章节
导入弱口令字典 接口新增
导出弱口令字典 接口新增
2024-07 HDM-3.49 支持或修订版本以具体命令为准
V3.49
-24 HDM-6.14
查询指定物理盘信息 补充Oem.Public.FirmwareStatus针对
Marvell卡下的M.2硬盘的说明
2024-08 HDM-3.5x 支持或修订版本以具体命令为准
V3.50
-10 HDM-6.15
查询指定内存条信息 内存的容量单位改成MiB
查询指定物理盘信息 新增NVME硬盘故障状态PMR_Failed
设置SNMP信息 新增SNMPv3使能项
查询SNMP信息 新增SnmpV3EngineID字段
添加用户信息 新增SNMPv3独立密码字段
修改用户信息 新增SNMPv3独立密码字段
查询指定用户信息 返回值新增SNMPv3独立密码字段
查询指定RAID卡信息 新增字段
StorageControllers.Oem.Public.Internal
PortCount、
StorageControllers.Oem.Public.Externa
lPortCount
2024-08 HDM-3.50 支持或修订版本以具体命令为准
V3.51
-10 HDM-6.15
查询指定RAID卡信息 新增字段：StorageControllers.
CardManufacturer、
StorageControllers.CardModel
查询指定的PCIE卡设备信息 新增CardManufacturer、CardModel字段
查询电源信息 新增mode和redundancyset字段
查询指定物理盘信息 新增字段MediaErrCount、
PredictiveFailureCount
修正勘误，HDM软件使用
查询角色名称 CustomRoleName1~CustomRoleName
5作为自定义角色1~自定义角色5
修正勘误，HDM软件使用
修改角色名称 CustomRoleName1~CustomRoleName
5作为自定义角色1~自定义角色5

<!-- PDF 第 34 页 -->
修订时
版本 HDM版本号 接口名称 接口更改内容
间
获取存储介质告警水线 补充应答示例中Life的EnableFlag字段
2024-10 HDM-3.50 支持或修订版本以具体命令为准
V3.52
-17 HDM-6.16
查询指定物理盘信息 增加云芯阵列卡的物理盘状态描述
创建逻辑盘 增加云芯阵列卡的创建逻辑盘说明
查询指定逻辑盘信息 增加云芯阵列卡逻辑盘状态说明
查询指定物理盘信息 HotspareType增加AutoReplace状态
设置指定物理盘属性 HotspareType支持配置漫游热备
查询指定系统资源信息 内存容量单位修改为GiB
Socket Configuration的BIOS 内存容量单位修改为GiB
选项参数及说明 频率描述修改为速率
Advanced的BIOS选项参数及 内存容量单位修改为GiB
说明 频率描述修改为速率
查询指定物理盘信息 频率描述修改为速率
查询指定逻辑盘信息 新增字段Oem.Public.BootDevice
新增修改逻辑盘属性，设置逻辑盘为启动
修改指定逻辑盘属性
盘
修改Oem.Public.HoursOfPoweredUp的
查询指定的物理盘信息
类型和字段说明
2024-12 HDM-3.50 支持或修订版本以具体命令为准
V3.53
-04 HDM-6.17
查询指定物理盘信息 HoursOfPoweredUp的值从小数改为整
数
查询指定物理盘信息 修正Oem.Public.TemperatureCelsius字
段类型
查询网口列表 新增Name字段
查询指定网口信息 修改
Link.Oem.Public.EthernetInterface、
MTUSize、VLAN.VLANEnable、
MaxIPv6StaticAddresses、SpeedMbps
字段类型
创建逻辑盘 补充逻辑盘名称描述
修改指定逻辑盘属性 修正命令格式中的错误
创建逻辑盘 字段AccelerationMethod 增加限制说明
2025-02 HDM-3.5x 支持或修订版本以具体命令为准
V3.5x
-12 HDM-6.1x

<!-- PDF 第 35 页 -->

<!-- PDF 第 36 页 -->
# 1 Redfish概述
Redfish®是一种遵循 DMTF 组织定义的标准规范和架构。该标准基于 RESTful 架构，支持
HTTP/HTTPs两种请求方式，每个 Redfish请求都以 UTF-8编码的 JSON格式提交并返回一个资
源结果。该标准具有降低开发复杂性，易于实施、易于使用而且提供了可扩展性优势，被称为“下
一代数据中心管理标准”。
HDM（Hardware Device Management）是H3C自主研发的服务器远程管理系统，支持对服务器
通过Redfish API接口进行管理。通过它可以实现简化服务器配置过程、查看服务器组件信息、监
控服务器运行状况以及远程控制服务器等功能。
本文档所有的描述针对的Redfish规范版本为“ 1.5.0”、 Schema版本为“ 2017.3”。
# 2 Redfish接口通用说明
## 2.1 命令格式说明
Redfish命令包含请求动作和URI两部分，Redfish客户端允许使用以下通用请求动作。
• GET，表示获取或查询。
• POST，表示创建。
• PATCH，表示更新或修改已有设置。
• DELETE，表示删除。
设备使用的URI形式通常为https://device_ip/redfish/v1/path，可分为三个部分。
• 第一部分为URI地址（https://device_ip），其中device_ip表示要访问服务器的HDM IP地址。
• 第二部分是服务和版本（/redfish/v1/），当前设备的Redfish是基于redfish v1版本开发的。
• 第三部分表示唯一资源路径（/path/）。
此外，部分请求还需要包含请求参数，由请求头和请求体构成，这部分将在Redfish接口中的命令
格式部分进行说明。
## 2.2 ODATA属性说明
Redfish的输出信息中，使用 OData属性提供有关资源的信息，例如 URL访问的 Id，类型，上下
文等。下面在表2-1对ODATA属性进行说明。

<!-- PDF 第 37 页 -->
表2-1 ODATA属性说明
属性 说明
@odata.context 描述上下文URL。
@odata.id 资源的唯一标识符。
@odata.type 表示绝对URL，用于指定资源的类型。
## 2.3 状态码说明
下面表2-2对状态码进行说明。
表2-2 状态码说明
状态码 说明
200 请求成功。
201 创建成功。
202 创建任务执行成功。
204 请求成功，无内容返回。
400 请求非法，客户端侧发生错误并返回错误消息。
401 无效的用户请求。
403 服务端拒绝请求。
404 访问请求资源不存在。
405 不支持的操作。
409 请求资源的状态之间存在冲突。
412 先决条件（如 OData-Version、 If-Match）检查失败
500 服务端内部错误。
501 所请求的功能当前尚未实现。
## 2.4 健康状态说明
表2-3 健康状态说明
参数 参数说明 取值
Status.State 字符串 "Enabled"：设备使能
2

<!-- PDF 第 38 页 -->
参数 参数说明 取值
"Disabled"：设备禁止，或不存在
"OK"：设备正常
"Warning"：设备出现轻微告警
Status.Health 字符串
"Critical"：设备出现严重、紧急告警
注：State为Enabled时该字段才有意义，Disabled时默认为OK
## 2.5 接口权限说明
各接口中的权限定义涉及到2种：
1. 【用户权限】：是针对HDM-1.30.xx版本用法，其权限包括：user，operator，Administrator。
2. 【所属权限模块】：是针对HDM-2.xx.xx版本用法，各个接口分属不同的功能模块，各模块权限
说明如下：
表2-4 权限模块说明
权限模块 权限模块说明
用户配置 包括：用户管理，高级密码配置，目录管理，配置导入导出，联合管理等
包括：网络配置(如：网口、NTP、SNMP、LLDP、DNS)，告警设置，录像截
常规配置
屏，资产标签配置等
包括：RAID，BIOS选项，启动项，UID，SOL，MCA策略，系统资源监控阈值
远程控制
配置等
远程媒体 包括：远程镜像挂载
安全配置 包括：KVM配置，VNC配置，SSL，防火墙，服务配置等
电源控制 包括：电源，风扇，节能控制，NMI，重新统计最大功率
维护诊断 包括：日志管理，固件管理，固件重启，重新统计实时监控信息等功能
配置自身 包括：用户配置自身密码
查询 包括： GET接口一般都具有查询权限
## 2.6 各资源主要功能说明
资源名称 资源主要功能说明
Chassis资源 用于主机物理盘、电源、风扇、UID、PCIe、网卡等设备管理
用于主机CPU、内存、RAID卡、逻辑盘、GPU等设备管理，
Systems资源
用于BIOS选项、KVM、事件日志等资源管理
用于BMC的网络(NTP、SNMP、SMTP、LLDP、SYSLOG等)，安全(证书、服
Managers 资源
务)，操作日志，虚拟媒体等资源管理
3

<!-- PDF 第 39 页 -->
资源名称 资源主要功能说明
AccountService 资源 用于BMC的用户管理
SessionService 资源 用于BMC的会话管理
UpdateService 资源 用于BMC的可升级固件资源管理
TaskService 资源 用于BMC的任务管理
EventService 资源 用于BMC的SEL事件上报管理
## 2.7 支持产品
本文档描述接口适用于H3C服务器型号，请参考手册《H3C服务器 HDM用户指南-2.XX&3.XX》，【适
用服务器】章节。
## 2.8 其它说明
"N/A"：表示该字段值无法获取，或无法确认结果。
"NULL"：表示该字段值不支持，获取为空。
# 3 使用方式
## 3.1 环境安装
方法一：推荐使用网管工具 Postman 进行 Redfish 接口管理。 工具下载链接：
https://www.getpostman.com/downloads。
方法二：使用 Firefox浏览器的 httprequester-2.2-fx.xpi插件 (该插件需要 Firefox浏览器版本低于
56.0b3(64位))。
# 4 Redfish接口
## 4.1 公共固定资源的操作
### 4.1.1 查询Redfish版本信息
【功能描述】
查询当前使用的Redfish协议的版本号。
【所属权限模块】
查询模块

<!-- PDF 第 40 页 -->
【命令】
GET https://device_ip/redfish
【请求头】
无
【请求消息体】
无
【参数说明】
表4-1 查询公共固定资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish
【请求头】
无
【请求消息体】
无
【应答示例】
{
"v1":"/redfish/v1/"
}
响应码：
200
【输出说明】
表4-2 查询Redfish版本信息返回值
字段 类型 字段说明
v1 字符串 Redfish版本信息
### 4.1.2 查询当前根服务资源
【功能描述】
查询当前根服务资源信息。
【所属权限模块】
查询模块
【命令】
GET https://device_ip/redfish/v1
【请求头】
5

<!-- PDF 第 41 页 -->
无
【请求消息体】
无
【参数说明】
表4-3 查询当前根服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1
【请求头】
无
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#ServiceRoot.ServiceRoot",
"@odata.id": "/redfish/v1/",
"@odata.type": "#ServiceRoot.v1_1_1.ServiceRoot",
"AccountService": {
"@odata.id": "/redfish/v1/AccountService"
},
"Chassis": {
"@odata.id": "/redfish/v1/Chassis"
},
"Description": "The service root for all Redfish requests on this host",
"EventService": {
"@odata.id": "/redfish/v1/EventService"
},
"Id": "RootService",
"JsonSchemas": {
"@odata.id": "/redfish/v1/JSONSchemas"
},
"Links": {
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
}
},
"Managers": {
"@odata.id": "/redfish/v1/Managers"
},
"Name": "Root Service",
"RedfishVersion": "1.5.0",
"Registries": {
6

<!-- PDF 第 42 页 -->
"@odata.id": "/redfish/v1/Registries"
},
"SessionService": {
"@odata.id": "/redfish/v1/SessionService"
},
"Systems": {
"@odata.id": "/redfish/v1/Systems"
},
"Tasks": {
"@odata.id": "/redfish/v1/TaskService"
},
"UUID": "834f5e9d-60da-03cb-e311-222bc483a4bd",
"UpdateService": {
"@odata.id": "/redfish/v1/UpdateService"
}
"Oem": {
"Public": {
"Manufacturer": "H3C",
"Model":"RS33M2C9S",
"SerialNumber": "",
"HostName":"HDM12315555777745557765"
}
}
}
响应码：
200
【输出说明】
表4-4 查询根服务资源信息返回值
字段 类型 字段说明
根服务资源模型的 OData 描述
@odata.context 字符串
信息
@odata.id 字符串 根服务资源节点的访问路径
@odata.type 字符串 根服务资源类型
Id 字符串 根服务资源的 ID
Name 字符串 根服务资源的名称
RedfishVersion 字符串 Redfish 的详细版本信息
UUID 字符串 设备的全局唯一标识符
AccountService 对象 用户服务资源
Chassis 对象 机箱信息资源
EventService 对象 事件服务资源
7

<!-- PDF 第 43 页 -->
字段 类型 字段说明
Links 关联服务资源对象
Sessions 对象 会话集合资源
Managers 对象 管理信息资源
Registries 对象 消息归档资源
SessionService 对象 会话服务资源
Systems 对象 系统资源
Tasks 对象 任务服务资源
UpdateService 对象 升级服务资源
JsonSchemas 对象 数组格式的模板资源
@odata.id 字符串 各扩展资源的访问路径
Oem.Public.Manufacturer 字符串 制造商
Oem.Public.Model 字符串 型号
Oem.Public.SerialNumber 字符串 序列号
Oem.Public.HostName 字符串 主机名
【修改记录】
(1) HDM-1.30.09新增字段JsonSchemas
(2) HDM-3.31新增字段Oem.Public{Manufacturer,Model,SerialNumber,HostName}
### 4.1.3 查询Metadata文档
【功能描述】
查询Redfish规范里的元数据文档。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/$metadata
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
8

<!-- PDF 第 44 页 -->
【参数说明】
查询Metadata文档参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/$metadata
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
<?xml version="1.0" encoding="UTF-8"?>
<!-- Copyright 2014-2015 Distributed Management Task Force, Inc. (DMTF). All rights
reserved.-->
<edmx:Edmx
xmlns:edmx="http://docs.oasis-open.org/odata/ns/edmx" Version="4.0">
<edmx:Reference Uri="http://redfish.dmtf.org/schemas/v1/ServiceRoot_v1.xml">
<edmx:Include Namespace="ServiceRoot"/>
<edmx:Include Namespace="ServiceRoot.v1_0_0"/>
<edmx:Include Namespace="ServiceRoot.v1_0_2"/>
<edmx:Include Namespace="ServiceRoot.v1_0_3"/>
<edmx:Include Namespace="ServiceRoot.v1_0_4"/>
<edmx:Include Namespace="ServiceRoot.v1_0_5"/>
<edmx:Include Namespace="ServiceRoot.v1_0_6"/>
<edmx:Include Namespace="ServiceRoot.v1_1_0"/>
<edmx:Include Namespace="ServiceRoot.v1_1_1"/>
</edmx:Reference>
……………………………………………………………………………………..
响应码：
200
【修改记录】
(1) HDM-1.30.09 新增接口
### 4.1.4 查询服务器当前所有资源的Schema文件
【功能描述】
查询服务器当前所有资源的Schema文件。
9

<!-- PDF 第 45 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/JSONSchemas
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-5 查询服务器当前所有资源的Schema文件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/JSONSchemas
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#JsonSchemaFileCollection.JsonSchemaFileCollection",
"@odata.id": "/redfish/v1/JSONSchemas",
"@odata.type": "#JsonSchemaFileCollection.JsonSchemaFileCollection",
"Description": "List of JSON Oem schemas and Extensions.",
"Members": [
{
"@odata.id": "/redfish/v1/JSONSchemas/ServiceRoot.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/UpdateService.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/AccountServiceConfigurations.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/BiosStaticFile.v1_0_0"
10

<!-- PDF 第 46 页 -->
},
{
"@odata.id": "/redfish/v1/JSONSchemas/BiosStaticFileCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ChangePassword.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Configurations.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ResetBios.v1_0_0"
}
],
"Members@odata.count": 8,
"Name": "Schema Repository"
}
响应码：
200
【输出说明】
表4-6 查询服务器当前所有资源的Schema文件返回值
字段 类型 字段说明
@odata.context 字符串 Schemas资源模型的OData描述信息
@odata.id 字符串 Schemas资源节点的访问路径
Name 字符串 Schemas资源的名称
@odata.type 字符串 Schemas资源的类型
Members@odata.count 数字 当前Schemas资源的数量
Members Schemas资源列表
@odata.id 字符串 单个Schemas资源节点的访问路径
【修改记录】
(1) HDM-1.30.09 新增接口
### 4.1.5 查询所有归档资源
【功能描述】
查询服务器当前所有的归档文件资源。
【所属权限模块】
查询模块
11

<!-- PDF 第 47 页 -->
【命令格式】
GET https://device_ip/redfish/v1/Registries
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-7 查询服务器当前所有的归档文件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Registries
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#MessageRegistryFileCollection.MessageRegist
ryFileCollection",
"@odata.id": "/redfish/v1/Registries",
"@odata.type": "#MessageRegistryFileCollection.MessageRegistryFileCollection",
"Description": "Registry Repository",
"Members": [
{
"@odata.id": "/redfish/v1/Registries/Oem.1.0.0"
},
{
"@odata.id": "/redfish/v1/Registries/BiosAttributeRegistry0ACLC.0.46.0"
},
{
"@odata.id": "/redfish/v1/Registries/Security.1.0.0"
},
{
"@odata.id": "/redfish/v1/Registries/SyncAgent.1.0.0"
},
{
"@odata.id": "/redfish/v1/Registries/EventLog.1.0.0"
12

<!-- PDF 第 48 页 -->
},
{
"@odata.id": "/redfish/v1/Registries/HttpStatus.1.0.0"
},
{
"@odata.id": "/redfish/v1/Registries/Base.1.0.0"
},
{
"@odata.id": "/redfish/v1/Registries/IPMI.1.0.0"
}
],
"Members@odata.count": 8,
"Name": "Registry Repository"
}
响应码：
200
【输出说明】
表4-8 查询服务器当前所有的归档文件返回值
字段 类型 字段说明
@odata.context 字符串 消息归档资源模型的OData描述信息
@odata.id 字符串 消息归档资源节点的访问路径
Name 字符串 消息归档资源的名称
@odata.type 字符串 消息归档资源类型
Description 字符串 消息归档资源的描述信息
Members@odata.count 数值 消息归档资源包含的扩展资源数
Members 消息归档资源下的扩展资源
@odata.id 字符串 扩展资源的访问路径
【修改记录】
(1) HDM-1.30.09 新增接口
### 4.1.6 查询单个归档资源
【功能描述】
查询服务器当前具体的消息归档文件资源。
【所属权限模块】
查询模块
13

<!-- PDF 第 49 页 -->
【命令格式】
GET https://device_ip/redfish/v1/Registries/registries_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-9 查询服务器当前具体的消息归档文件资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Registries/SyncAgent.1.0.0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#MessageRegistryFile.MessageRegistryFile",
"@odata.id": "/redfish/v1/Registries/SyncAgent.1.0.0",
"@odata.type": "#MessageRegistryFile.v1_1_0.MessageRegistryFile",
"Description": "Registry for SyncAgent.1.0.0",
"Id": "SyncAgent.1.0.0",
"Languages": [
"en"
],
"Location": [
{
"Language": "en",
"Uri": "/redfish/v1/Registries/SyncAgent.1.0.0.json"
}
],
"Name": "SyncAgent.1.0.0 Registry",
"Registry": "SyncAgent.1.0.0"
}
响应码：
200
14

<!-- PDF 第 50 页 -->
【输出说明】
表4-10 查询服务器当前具体的消息归档文件资源返回值
字段 类型 字段说明
@odata.context 字符串 消息归档资源模型的OData描述信息
@odata.id 字符串 消息归档资源节点的访问路径
Name 字符串 消息归档资源的名称
@odata.type 字符串 消息归档资源类型
Description 字符串 消息归档资源的描述信息
Languages 数组 可用模式的语言代码
Registry 字符串 归档文件名称，主要和次要版本的值
Location 数组
Language 字符串 模式所在文件的语言代码
Uri 字符串 链接到本地可用的模式URI
【修改记录】
(1) HDM-1.30.09 新增接口
### 4.1.7 查询OData服务文档
【功能描述】
查询OData服务文档。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/odata
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
15

<!-- PDF 第 51 页 -->
【参数说明】
表4-11 查询OData服务文档参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/odata
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/odata",
"value": [
{
"kind": "Singleton",
"name": "Service",
"url": "/redfish/v1/"
},
{
"kind": "Singleton",
"name": "Systems",
"url": "/redfish/v1/Systems"
},
{
"kind": "Singleton",
"name": "Chassis",
"url": "/redfish/v1/Chassis"
},
{
"kind": "Singleton",
"name": "Managers",
"url": "/redfish/v1/Managers"
},
{
"kind": "Singleton",
"name": "Tasks",
"url": "/redfish/v1/TaskService"
16

<!-- PDF 第 52 页 -->
},
{
"kind": "Singleton",
"name": "AccountService",
"url": "/redfish/v1/AccountService"
},
{
"kind": "Singleton",
"name": "SessionService",
"url": "/redfish/v1/SessionService"
},
{
"kind": "Singleton",
"name": "EventService",
"url": "/redfish/v1/EventService"
},
{
"kind": "Singleton",
"name": "JsonSchemas",
"url": "/redfish/v1/JsonSchemas"
},
{
"kind": "Singleton",
"name": "Registries",
"url": "/redfish/v1/Registries"
},
{
"kind": "Singleton",
"name": "UpdateService",
"url": "/redfish/v1/UpdateService"
},
{
"kind": "Singleton",
"name": "Sessions",
"url": "/redfish/v1/SessionService/Sessions"
}
]
}
响应码：
200
【输出说明】
表4-12 查询服务器当前具体的消息归档文件资源返回值
字段 类型 字段说明
@odata.context 字符串 OData服务文档资源模型的OData描述信息
Value OData服务文档资源列表
17

<!-- PDF 第 53 页 -->
字段 类型 字段说明
name 字符串 OData服务文档资源名称
kind 字符串 OData服务文档资源类型
url 字符串 OData服务文档资源访问路径
【修改记录】
(1) HDM-1.30.09 新增接口
## 4.2 Chassis 资源的操作
### 4.2.1 查询机箱集合资源信息
【功能描述】
查询系统内的机箱集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-13 查询机箱集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Chassis
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
18

<!-- PDF 第 54 页 -->
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#ChassisCollection.ChassisCollection",
"@odata.id": "/redfish/v1/Chassis",
"@odata.type": "#ChassisCollection.ChassisCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"Members@odata.count": 1,
"Name": "Chassis Collection"
}
响应码：
200
【输出说明】
表4-14 查询机箱集合资源信息返回值
字段 类型 字段说明
@odata.context 字符串 机箱集合资源模型的OData 描述信息
@odata.id 字符串 机箱集合资源的访问路径
@odata.type 字符串 机箱集合资源的类型
Members 机箱资源列表
@odata.id 字符串 单个机箱资源节点的访问路径
Members@odata.count 数值 机箱资源数量
Name 字符串 机箱集合资源的名称
### 4.2.2 查询设备信息
【功能描述】
查询设备的机箱资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
19

<!-- PDF 第 55 页 -->
无
【参数说明】
表4-15 查询主机信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Chassis/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Chassis.Chassis(SerialNumber,Id,IndicatorLED,Po
werState,ChassisType,PartNumber,Description,Thermal,Oem,PCIeDevices,Status,Links,Name,Dr
ives,Power,SKU,NetworkAdapters,LogServices,Manufacturer,AssetTag,Model,IndicatorLED@Redf
ish.AllowableValues)",
"@odata.id": "/redfish/v1/Chassis/1",
"@odata.type": "#Chassis.v1_7_0.Chassis",
"AssetTag": "ABC",
"ChassisType": "Rack Mount Chassis",
"Description": "Computer System Chassis",
"Oem": {
"Public": {
"DeviceMaxNum": {
"CPUNum": 2,
"FanNum": 6,
"MemoryNum": 24,
"PowerSupplyNum": 2,
"PCIeNum": 10,
"DiskNum": 20,
"StorageCardNum":4
}
"Mainboard": {
"BoardName": "RS33M2C9S",
"SerialNumber": "210231A1110000000001",
}
20

<!-- PDF 第 56 页 -->
"Boards": {
"@odata.id": "/redfish/v1/Chassis/1/Boards"
}
}
},
"PCIeDevices": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/10"
}
],
"Drives": {
"@odata.id": "/redfish/v1/Chassis/1/Drives"
},
"Id": "1",
"IndicatorLED": "Off",
"IndicatorLED@Redfish.AllowableValues": [
"Lit",
"Blinking",
"Off"
],
"Links": {
"ComputerSystems": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
],
"ManagedBy": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
},
"LogServices": {
"@odata.id": "/redfish/v1/Chassis/1/LogServices"
},
"Manufacturer": "H3C",
"Model": "RS33M2C9S",
"Name": "Computer System Chassis",
"NetworkAdapters": {
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters"
},
"PartNumber": "",
"Power": {
"@odata.id": "/redfish/v1/Chassis/1/Power"
},
"PowerState": "On",
"SKU": "",
"SerialNumber": "",
21

<!-- PDF 第 57 页 -->
"Status": {
"Health": "Warning",
"State": "Enabled"
},
"Thermal": {
"@odata.id": "/redfish/v1/Chassis/1/Thermal"
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功
表4-16 查询设备信息返回值
字段 类型 字段说明
@odata.context 字符串 指定机箱资源模型的OData 描述信息
@odata.id 字符串 指定机箱资源的访问路径
@odata.type 字符串 指定机箱资源的类型
Drives 对象 所有物理盘集合访问路径
指定机箱资源的 ID， 为机箱在机箱集合中的唯
Id 字符串
一标识
Name 字符串 指定机箱资源的名称
ChassisType 字符串 机箱类型
Description 字符串 接口描述
AssetTag 字符串 资产标签
UID灯状态：
"Lit"：常亮
IndicatorLED 字符串
"Blinking"：闪烁
"Off"：关闭
UID灯状态取值数组：
"Lit"：常亮
IndicatorLED@Redfish.AllowableValues 数组
"Blinking"：闪烁
"Off"：关闭
Links 关联服务资源
ComputerSystems 对象 系统信息资源
ManagedBy 对象 系统管理资源
LogServices 对象 日志服务集合资源节点的访问路径
22

<!-- PDF 第 58 页 -->
字段 类型 字段说明
Power 对象 电源信息资源
当前主机状态：
PowerState 字符串 On
Off
Thermal 对象 机箱散热信息
Manufacturer 字符串 制造商
Model 字符串 型号
PartNumber 字符串 产品部件号
SKU 字符串 SKU编码
SerialNumber 字符串 产品序列号
指定管理资源的状态， 包括：
Status 对象 Health：管理资源健康状态
State：管理资源使能状态
@odata.id 字符串 各扩展资源的访问路径
PCIeDevices 数组 PCIe设备的访问路径
Oem.Public.DeviceMaxNum.CPUNum 数值 单板部件CPU最大个数
Oem.Public.DeviceMaxNum.FanNum 数值 单板部件风扇最大个数
Oem.Public.DeviceMaxNum.MemoryNum 数值 单板部件内存最大个数
Oem.Public.DeviceMaxNum.PowerSupplyNum 数值 单板部件电源最大个数
Oem.Public.DeviceMaxNum.PCIeNum 数值 PCIe卡最大个数
Oem.Public.DeviceMaxNum.DiskNum 数值 硬盘最大个数
Oem.Public.DeviceMaxNum.StorageCardNum 数值 最大存储卡数量
主板产品名称 (R6900、R8900是中置背板的产
Oem.Public.Mainboard.BoardName 字符串
品名称)
主板序列号(R6900、R8900是中置背板的序列
Oem.Public.Mainboard.SerialNumber 字符串
号)
Oem.Public.Boards 对象 Boards资源的访问路径
【修改记录】
(1)HDM-1.30.07：新增对象字段Drives
(2)HDM-1.30.09：新增字段DeviceMaxNum{CPUNum,FanNum,MemoryNum,PowerSupplyNum}
(3)HDM-1.30.10：新增字段Mainboard.BoardName,Mainboard.SerialNumber
23

<!-- PDF 第 59 页 -->
(4)HDM-1.30.12：字段DeviceMaxNum移到Oem.Public下，即为Oem.Public.DeviceMaxNum
(5)HDM-1.30.14：字段Mainboard{BoardName,SerialNumber}移到Oem.Public下
(6)HDM-1.30.18P52：新增字段Oem.Public.DeviceMaxNum.{PCIeNum,DiskNum}
(7)HDM-2.08.00：新增字段 PCIeDevices
(8)HDM-2.10.00：新增字段 Oem.Public.Boards
(9)HDM-2.93：新增字段Oem.Public.DeviceMaxNum.StorageCardNum
### 4.2.3 设置UID灯
【功能描述】
设置UID灯的状态，可设置为常亮、关闭、闪烁。
【所属权限模块】
远程控制
【命令格式】
PATCH https://device_ip/redfish/v1/Chassis/chassis_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"IndicatorLED": ledstate
}
【参数说明】
表4-17 设置UID灯参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中获取
ifmatch_value 请求消息的匹配参数
（对应于“ETag”参数）
Lit：常亮；
IndicatorLED 字符串 Off：关闭；
Blinking：闪烁
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Chassis/1
24

<!-- PDF 第 60 页 -->
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"IndicatorLED":"Lit"
}
响应码：
200
【响应样例】
{
"@odata.context": "/redfish/v1/$metadata#Chassis.Chassis(SerialNumber,Id,IndicatorLED,Po
werState,ChassisType,PartNumber,Description,Thermal,Oem,PCIeDevices,Status,Links,Name,Dr
ives,Power,SKU,NetworkAdapters,LogServices,Manufacturer,AssetTag,Model,IndicatorLED@Redf
ish.AllowableValues)",
"@odata.id": "/redfish/v1/Chassis/1",
"@odata.type": "#Chassis.v1_7_0.Chassis",
"AssetTag": "ZB17-01-Unis Huashan 20110228",
"ChassisType": "Rack Mount Chassis",
"Description": "Computer System Chassis",
"Oem": {
"Public": {
"DeviceMaxNum": {
"CPUNum": 2,
"FanNum": 6,
"MemoryNum": 24,
"PowerSupplyNum": 2
}
"Mainboard": {
"BoardName": "RS33M2C9S",
"SerialNumber": "210231A1110000000001",
}
"Boards": {
"@odata.id": "/redfish/v1/Chassis/1/Boards"
}
}
},
"PCIeDevices": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/10"
}
],
"Drives": {
"@odata.id": "/redfish/v1/Chassis/1/Drives"
},
"Id": "1",
"IndicatorLED": "Blinking",
"IndicatorLED@Redfish.AllowableValues": [
"Lit",
25

<!-- PDF 第 61 页 -->
"Blinking",
"Off"
],
"Links": {
"ComputerSystems": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
],
"ManagedBy": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
},
"LogServices": {
"@odata.id": "/redfish/v1/Chassis/1/LogServices"
},
"Manufacturer": "H3C",
"Model": "RS33M2C9S",
"Name": "Computer System Chassis",
"NetworkAdapters": {
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters"
},
"PartNumber": "",
"Power": {
"@odata.id": "/redfish/v1/Chassis/1/Power"
},
"PowerState": "On",
"SKU": "",
"SerialNumber": "",
"Status": {
"Health": "Warning",
"State": "Enabled"
},
"Thermal": {
"@odata.id": "/redfish/v1/Chassis/1/Thermal"
}
}
【输出说明】
返回状态码200，表示操作成功。
返回体字段同【查询设备信息】。
【修改记录】
(1) HDM-1.30.09修改响应码为200，增加响应体；新增闪烁功能
26

<!-- PDF 第 62 页 -->
### 4.2.4 获取所有物理盘集合信息
【功能描述】
获取所有物理盘（NVMe和HDD）集合信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Drives
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-18 获取所有物理盘集合信息
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://172.16.20.162/redfish/v1/Chassis/1/Drives
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#DriveCollection.DriveCollection(*)",
"@odata.id": "/redfish/v1/Chassis/1/Drives",
"@odata.type": "#Drive.v1_4_0.Drive",
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront2"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskSlot3"
},
27

<!-- PDF 第 63 页 -->
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront1"
}
],
"Members@odata.count": 3,
"Name": "Drives Collection"
}
【输出说明】
返回状态码200，表示操作成功。
表4-19 查询主机信息返回值
字段 类型 字段说明
@odata.context 字符串 物理盘集合信息模型的OData 描述信息
@odata.id 字符串 物理盘集合信息资源的访问路径
@odata.type 字符串 物理盘集合信息资源的类型
物理盘资源的访问路径
Members 数组
DiskSlotx表明是NVMe盘，x表示PCIe槽位号
Members@odata.count 数值 物理盘个数
Name 字符串 物理盘资源信息名称
【修改记录】
(1) HDM-1.30.07 接口新增
### 4.2.5 查询指定物理盘信息
【功能描述】
查询指定的物理盘信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Drives/drive_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
28

<!-- PDF 第 64 页 -->
【参数说明】
表4-20 查询指定物理盘信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions
TOKEN 请求消息的认证令牌
创建会话时获得
chassis_id 机箱资源的ID 当前所有机型取值为1
drive_id 硬盘ID 由获取所有物理盘集合信息中查询
【使用实例1】
#获取参与逻辑盘组建的物理盘的信息。
GET http://192.168.18.18/redfish/v1/Chassis/1/Drives/DiskFront0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Drive.Drive(*)",
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront0",
"@odata.type": "#Drive.v1_4_0.Drive",
"CapacityBytes": 6003333529600,
"FailurePredicted": false,
"HotspareType": "None",
"Id": "DiskFront0",
"IndicatorLED": "Off",
"Location": [{
"Info": "DiskFront0",
"InfoFormat": "DeviceName"
}],
"Manufacturer": "HGST",
"MediaErrCount": 0,
"MediaType": "HDD",
"Model": "HUS726060AL5210",
"Name": "DiskFront0",
"NegotiatedSpeedGbs": 12,
"CapableSpeedGbs": 12,
"Oem": {
"Public": {
"CapableSpeedGTs":null,
"ConnectionID": 83,
"DriveNumberInBios": 0,
29

<!-- PDF 第 65 页 -->
"DriveNumberInOS": 0,
"FirmwareStatus": "Online",
"HoursOfPoweredUp":6504,
"NegotiatedSpeedGTs": null,
"OwnerVolume": {
"Name": "",
"RaidControllerID": 0,
"PatrolState": "DoneOrNotPatrolled",
"RebuildState": "DoneOrNotRebuilt",
"RebuildProgress": null,
"SpareforLogicalDrives": [],
"SASAddress": [
"5000039418218546",
""
],
"SASSmartInformation": null,
"SATASmartInformation": [
{
"AttributeName": "N/A",
"ID": 9,
"RawValue": "",
"Thresh": 0,
"Value": 100,
"Worst": 100
},
],
"Status": {
"Health": "OK",
"State": "Enabled"
},
"VolumeRaidLevel": "RAID0",
"element_num": 3
},
"Panel": "Front 0",
"TemperatureCelsius": 36
}
},
"PredictedMediaLifeLeftPercent": "null",
"PredictiveFailureCount": 0,
"Protocol": "SAS",
"Revision": "A907",
"SerialNumber": "K1H33AHD",
"Status": {
"Health": "OK",
"State": "Enabled"
}
"StatusIndicator":"OK",
}
30

<!-- PDF 第 66 页 -->
响应码：
200
【使用实例2】
#获取未参与逻辑盘组建的物理盘信息。
GET http://192.168.18.18/redfish/v1/Chassis/1/Drives/DiskFront2
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Drive.Drive(*)",
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront6",
"@odata.type": "#Drive.v1_4_0.Drive",
"CapacityBytes": 6003333529600,
"FailurePredicted": false,
"Id": "DiskFront6",
"Location": [{
"Info": "DiskFront6",
"InfoFormat": "DeviceName"
}],
"Manufacturer": "HGST",
"MediaErrCount": 0,
"MediaType": "HDD",
"Model": "HUS726060AL5210",
"Name": "DiskFront6",
"NegotiatedSpeedGbs": 12,
"CapableSpeedGbs": 12,
"Oem": {
"Public": {
"CapableSpeedGTs":null,
"ConnectionID": 87,
"DriveNumberInBios": 6,
"DriveNumberInOS": 6,
"FirmwareStatus": "Unconfigured_Good",
"HoursOfPoweredUp":6504,
"SASSmartInformation":{
"AccumulatedLoadUnloadCycles":52,
"AccumulatedStartStopCycles":36,
"CycleCountOverDeviceLifetime":50000,
"DiskTemperatureCelsius":36,
"DiskTripTemperatureCelsius":65,
"ElementsInGrownDefectList":0,
"LoadUnloadCountOverDeviceLifetime":600000,
"PercentageUsedEnduranceIndicator":0,
"WeekAndYearOfManufacture":"In week 44 Of Year 2022"
31

<!-- PDF 第 67 页 -->
},
"SATASmartInformation":null,
"NegotiatedSpeedGTs": null,
"Panel": "Front 6",
"TemperatureCelsius": 35
}
},
"PredictedMediaLifeLeftPercent": "null",
"PredictiveFailureCount": 0,
"Protocol": "SAS",
"Revision": "A907",
"SerialNumber": "K1H2PJPF",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
【使用实例3】
#获取NVMe盘的信息。
GET https://172.16.20.162/redfish/v1/Chassis/1/Drives/DiskN1Slot204
{
"@odata.context": "/redfish/v1/$metadata#Drive.Drive(*)",
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskSlot204",
"@odata.type": "#Drive.v1_4_0.Drive",
 不再支持该字段，请关注
"CapableSpeedGbs": null, NVMe CapableSpeedGTs
"CapacityBytes": 2199023255552,
"Id": "DiskSlot204",
"Location": [
{
"Info": "Box2-4",
"InfoFormat": "DeviceName"
}
],
"Manufacturer": "INTEL",
"MediaType": "SSD",
"Model": "SSDPE2KX020T7",
"Name": "P4500",
 不再支持该字段，请关注
"NegotiatedSpeedGbs": null, NVMe CapableSpeedGTs
"Oem": {
"Public": {
"CapableSpeedGTs":8,
"DriveNumberInBios": "Slot 204",
"DriveNumberInOS": "Slot 204",
"FirmwareStatus": "Normal",
"SASSmartInformation": null,
32

<!-- PDF 第 68 页 -->
"SATASmartInformation":null,
"NegotiatedSpeedGTs": 8,
"Panel": "Box2-4",
"TemperatureCelsius": 35,
}
},
"PredictedMediaLifeLeftPercent": "96",
"Protocol": "PCIe",
"Revision": "QDV101D1",
"SerialNumber": "PHLF725200RL2P0HGN",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
【输出说明】
表4-21 查询指定物理盘信息返回值
字段 类型 字段说明
@odata.context 字符串 指定物理盘资源模型的OData 描述信息
@odata.id 字符串 指定物理盘资源的访问路径
@odata.type 字符串 指定物理盘资源的类型
CapacityBytes 数值 物理盘容量
Id 字符串 物理盘ID；对于NVMe就是PCIe槽位号
Location.Info 字符串 指定驱动器丝印信息
指定驱动器丝印格式：
Location.InfoFormat 字符串
DeviceName
Manufacturer 字符串 厂家
数值、
MediaErrCount media error计数,不支持显示“null” (NVMe盘没有)
字符串
指定物理盘介质类型：
MediaType 字符串 HDD
SSD
Model 字符串 硬盘型号
Name 字符串 物理盘名称
NegotiatedSpeedGbs 数值 指定物理盘接口的协商速率(Gbs/Gbps)
33

<!-- PDF 第 69 页 -->
字段 类型 字段说明
说明：NVMe不支持
指定物理盘接口的最大速率（Gbps）
CapableSpeedGbs 数值
说明：NVMe不支持
指定物理盘（不包括NVME盘）是否检测到预故障，包括：
FailurePredicted 布尔  true
 false
指定物理盘遵循协议：
SAS
Protocol 字符串
SATA
PCIe
Oem.Public.NegotiatedSpeed 指定物理盘接口的协商速率 (GT/s)
数值
GTs 说明：仅NVMe支持
Oem.Public.CapableSpeedGT 指定物理盘接口的最大速率 (GT/s)
数值
s 说明：仅NVMe支持
Oem.Public.DriveNumberInBi
数值 Bios下编号。对于NVMe就是PCIe槽位号
os
Oem.Public.DriveNumberInO
数值 系统下编号。对于NVMe就是PCIe槽位号
S
指定物理盘状态：
LSI-9300卡
Ready：Ready
LSI其它卡
Ready：Ready
Unconfigured_Good：未配置
Unconfigured_Bad：配置异常
Hot_Spare：热备盘
Offline：离线
FAILED：故障
Oem.Public.FirmwareStatus 字符串
Rebuilding：重建
Optimal：Optimal
Online：已配置
JBOD：JBOD
Unknown：未知
Predict_Fail
Copyback
PMC卡
Offline：离线
PFA：预故障
34

<!-- PDF 第 70 页 -->
字段 类型 字段说明
Raw：RAW状态
Hotspare：热备盘
Ready：准备好
Optimal：Optimal
Unknown：未知
Rebuilding
RebuildWait
NVMe盘：
"Spare_below"
"Temp_Anomaly"
"Subsys_Degraded"
"Read_only"
"Cache_Failed"
"Normal"
"Predict_Fail"
"PMR_Failed"
外购的Marvell卡 -- RAID-MARVELL-SANTACRUZ-LP-2i – 其下的
物理盘状态
"Idle"：空闲状态，即未组逻辑盘
"Assigned"：被分配的状态，即已组逻辑盘
"BGA"
"Importable"
"Fail"：等同于driver fault
"PFA"：预故障
"Unknown"：未知状态
自研的Marvell卡 - RAID-MARVELL-M.2 – 其下的物理盘状态
"PFA"：预故障
"Configured"：已组逻辑盘
"Unconfigured"：未组逻辑盘
"Unknown"：未知
云芯卡
"Online"
"Offline"
"Fault"
"Ucfggood"
"Ucfgfault"
"Spare"
"Foreign"
"Diagnosing"
35

<!-- PDF 第 71 页 -->
字段 类型 字段说明
"Reconstructing"
"Copybacking"
"Cfgincompat"
"Unsupport"
"Unknown"
Oem.Public.Panel 字符串 槽位号
Oem.Public.ConnectionID 数值 物理盘连接ID，(NVMe盘没有)
Oem.Public.TemperatureCelsi
数值 硬盘温度，单位摄氏度
us
PredictedMediaLifeLeftPercen 数值、
剩余寿命，不支持显示"null"
t 字符串
数值、
PredictiveFailureCount prefail计数，不支持显示“null” (NVMe盘没有)
字符串
Revision 字符串 硬盘版本
SerialNumber 字符串 硬盘序列号
Status.Health 字符串 物理盘健康状态
Status.State 字符串 物理盘使能状态
Oem.Public.OwnerVolume.Na
字符串 所属逻辑盘名称
me
Oem.Public.OwnerVolume.Ra
字符串 所属逻辑盘RAID卡ID
idControllerID
Oem.Public.OwnerVolume.St
字符串 所属逻辑盘健康状态
atus.Health
Oem.Public.OwnerVolume.St
字符串 所属逻辑盘使能状态
atus.State
Oem.Public.OwnerVolume.Vo
字符串 所属逻辑盘RAID级别
lumeRaidLevel
Oem.Public.OwnerVolume.ele
字符串 所属逻辑盘下物理盘数量
ment_num
HotspareType 字符串 指定驱动器的热备状态，包括：None/Global/Dedicated/AutoReplace
指定驱动器的带内定位指示灯状态，包括：On/Off
IndicatorLED 字符串
（支持LSI RAID卡）
指定驱动器的状态，包
StatusIndicator 字符串 括:OK/FAIL/Rebuild/PredictiveFailureAnalysis/Hotspare/InAFailed
Array/InACriticalArray
Oem.Public.HoursOfPowered 数值/字 指定驱动器上电运行时间，上电运行时间暂未获取到或获取异常时显
Up 符串 示"N/A"，不支持显示为"null"
Oem.Public.SASAddress 数组 指定驱动器SAS地址
36

<!-- PDF 第 72 页 -->
字段 类型 字段说明
Oem.Public.PatrolState 字符串 指定驱动器巡检状态，包括：DoneOrNotPatrolled/Patrolling
Oem.Public.RebuildState 字符串 指定驱动器数据重建状态，包括：DoneOrNotRebuilt/Rebuilding
Oem.Public.RebuildProgress 字符串 指定驱动器数据重建进度
Oem.Public.SpareforLogicalD
字符串 指定局部热备盘所属逻辑盘列表 （目前获取不到写死null）
rives
Oem.Public.SASSmartInform
对象 SAS接口SMART信息
ation
Oem.Public.SASSmartInform
ation.
数值 驱动器累计Load-Unload次数
AccumulatedLoadUnloadCycl
es
Oem.Public.SASSmartInform
ation. 数值 驱动器累计启停次数
AccumulatedStartStopCycles
Oem.Public.SASSmartInform
ation.
数值 驱动器生命周期内可以启停的次数
CycleCountOverDeviceLifetim
e
Oem.Public.SASSmartInform
ation. 数值 驱动器当前温度
DiskTemperatureCelsius
Oem.Public.SASSmartInform
ation. 数值 驱动器温度上限值
DiskTripTemperatureCelsius
Oem.Public.SASSmartInform
ation. 数值 增长列表中的元素
ElementsInGrownDefectList
Oem.Public.SASSmartInform
ation.
数值 驱动器生命周期内可以Load-Unload的次数
LoadUnloadCountOverDevice
Lifetime
Oem.Public.SASSmartInform
ation.
数值 已使用的磨损百分比（仅SSD 支持）
PercentageUsedEnduranceIn
dicator
Oem.Public.SASSmartInform
ation. 字符串 生产日期
WeekAndYearOfManufacture
Oem.Public.SATASmartInfor
对象 SATA接口SMART信息
mation
Oem.Public.SATASmartInfor
字符串 SMART属性名称
mation.AttributeName
Oem.Public.SATASmartInfor
数值 SMART属性ID
mation.ID
Oem.Public.SATASmartInfor
数值 SMART属性阈值
mation.Thresh
37

<!-- PDF 第 73 页 -->
字段 类型 字段说明
Oem.Public.SATASmartInfor
数值 SMART属性当前值
mation.Value
Oem.Public.SATASmartInfor
数值 SMART属性最差值
mation.Worst
Oem.Public.SATASmartInfor
字符串 SMART属性原始值
mation.RawValue
【修改记录】
(1) ( 原 有 Systems 下查 询 指 定 物 理盘 信息 接 口) HDM-1.11.27 及 以 前 版 本 路径 为
https://device_ip/redfish/v1/Systems/system_id/Storage/RAIDStorage0/Volumes/hdd_id
(2) (原有 Systems 下查询指定物理盘信息接口)HDM-1.30.06：增加字段 Oem.Public.
FirmwareStatus；字段MediaType拆分成MediaType，Protocol，NegotiatedSpeedGbs
(3) HDM-1.30.07：接口新增，替代原有Systems下查询指定物理盘信息接口。支持查询NVMe盘
信息。
(4) HDM-1.30.09：修改物理盘所属逻辑盘健康状态与HDM保持一致。
(5) HDM-1.30.10：新增字段Location{Info,InfoFormat}
(6) HDM-1.30.11：新增字段CapableSpeedGbs；InfoFormat返回值为"DeviceName"
(7) 名称修改，原有名称“查询物理盘信息”
(8) HDM-1.30.11：NVMe盘新增字段CapableSpeedGbs，同时合入HDM-1.30.11P72
(9) (仅)HDM-1.30.18P5x,B05：字段PredictedMediaLifeLeftPercent类型由字符串修改修改成数值，
不支持显示"null"保持不变；字段Location类型修改成数组
(10) (仅)HDM-1.30.18P5x,B05：NVMe盘新增Location字段
(11) HDM-2.11.92,HDM-2.25：VolumeRaidLevel，取值由"RAID x"修改成"RAIDx"，即删除空格
(12) HDM-2.93 ： 新 增 字 段
HotspareType,IndicatorLED,StatusIndicator,Oem.Public.OwnerVolume.{HoursOfPoweredUp,SA
SAddress,PatrolState,RebuildState,RebuildProgress,SpareforLogicalDrives}
(13) HDM-3.35：新增字段FailurePredicted
(14) HDM-3.36：Oem.Public.FirmwareStatus中NVMe盘新增支持"Predict_Fail"
(15)HDM-3.39 、 HDM-6.04: 新 增 Oem.Public.NegotiatedSpeedGTs 、
Oem.Public.CapableSpeedGTs 用于呈现 NVMe 的相关接口速率，原有 NegotiatedSpeedGbs、
CapableSpeedGbs仅支持非NVMe的接口速率
(16) HDM-6.04：修正IndicatorLED字段的描述，增加使用场景说明，仅支持带内点灯操作后的查
询使用
(17) HDM-6.13：补充Oem.Public.FirmwareStatus针对Marvell卡下的M.2硬盘的说明
(18) HDM-6.14,HDM-3.49：新增NVME硬盘故障状态PMR_Failed
(19) HDM-6.08: 新增字段
Oem.Public.SASSmartInformation,SASSmartInformation.AccumulatedLoadUnloadCycles,SASS
martInformation.AccumulatedStartStopCycles,SASSmartInformation.CycleCountOverDeviceLifet
ime,SASSmartInformation.DiskTemperatureCelsius
38

<!-- PDF 第 74 页 -->
SASSmartInformation.DiskTripTemperatureCelsius,SASSmartInformation.ElementsInGrownDefectList,
SASSmartInformation.LoadUnloadCountOverDeviceLifetime,SASSmartInformation.WeekAndYearOfMa
nufacture,Oem.Public.SATASmartInformation
AttributeName,ID,Thresh,Value,Worst,RawValuess
(20) HDM-6.15:版本新增Oem.Public.SASSmartInformation. PercentageUsedEnduranceIndicator
(21) HDM-6.08: 新增字段MediaErrCount、PredictiveFailureCount
(22) HDM-6.11:Oem.Public.TemperatureCelsius字段，现新增支持获取NVME盘温度
(23) HDM-6.09: 添加云芯卡下物理盘状态
(24) HDM-6.10：HotspareType增加AutoReplace状态
(25) 修改Oem.Public.HoursOfPoweredUp的类型和字段说明
### 4.2.6 设置指定物理盘属性
【功能描述】
设置物理盘状态
【所属权限模块】
远程控制
【命令格式】
PATCH https://device_ip/redfish/v1/Chassis/chassis_id/Drives/drive_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
设置硬盘状态
//
{
"Oem":{
"Public":{
"FirmwareStatus":diskstate
}
}
}
设置全局热备盘或取消全局热备盘
//
{
"HotspareType": hotsparetype
}
设置局部热备盘或取消局部热备盘
//
{
"HotspareType": " hotsparetype ",
"Oem":{
"Public":{
39

<!-- PDF 第 75 页 -->
"SpareforLogicalDrives":[
{
"@odata.id": volumepath
}
]
}
}
}
【参数说明】
表4-22 设置指定物理盘属性参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中获
ifmatch_value 请求消息的匹配参数
取（对应于“ETag”参数）
driver_id 硬盘ID 由获取所有物理盘集合信息中查询
Unconfigured_Good：未配置
Unconfigured_Bad：配置异常
Oem.Public.FirmwareStatus 字符串 JBOD：JBOD
注：Unconfigured_Bad和 JBOD状态不支持相互切
换。
None：未配置热备
Global：全局热备
Dedicated：局部热备
HotspareType 驱动器的热备状态
AutoReplace：漫游热备
注：LSI卡支持全局和局部热备，PMC卡支持局部
热备和漫游热备
局部热备所属逻辑盘
Oem.Public.SpareforLogicalDrives 数组
列表
可通过查询指定物理盘创建热备盘时可选逻辑盘
列表获得
驱动设置为局部热备
Oem.Public.SpareforLogicalDrives
如：”
盘时，所关联的逻辑
@odata.id /redfish/v1/Systems/1/Storages/RAIDStorage0/
盘访问路径
Volumes/LogicalDrive0”
注：只支持目标逻辑盘下的热备盘设置
【使用实例】
PATCH http://192.168.30.120/redfish/v1/Chassis/1/Drives/DiskFront0
【请求头】
40

<!-- PDF 第 76 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
设置物理盘状态
{
"Oem":{
"Public":{
"FirmwareStatus":"Unconfigured_Bad"
}
}
}
【应答样例】
{
"@odata.context": "/redfish/v1/$metadata",
"odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront0",
"CapableSpeedGbs": 12,
"CapacityBytes": 300067880960,
"Id": "DiskFront0",
"Location": [
{
"Info": "DiskFront0",
"InfoFormat": "DeviceName"
}
],
"Manufacturer": "HGST",
"MediaType": "HDD",
"Model": "HUC156030CSS200",
"Name": "DiskFront0",
"NegotiatedSpeedGbs": 12,
"Oem": {
"Public": {
"ConnectionID": 25,
"DriveNumberInBios": 0,
"DriveNumberInOS": 0,
"FirmwareStatus": "Unconfigured_Bad",
"Panel": "Front 0",
"TemperatureCelsius": 38
}
},
"PredictedMediaLifeLeftPercent": "null",
"Protocol": "SAS",
"Revision": "AA01",
"SerialNumber": "0THK3XXP",
"Status": {
"Health": "OK",
"State": "Enabled"
}
41

<!-- PDF 第 77 页 -->
}
响应码：
200
【请求样例】 设置专用热备
#
PATCH http://192.168.18.18/redfish/v1/Chassis/1/Drives/DiskFront3
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
{
"HotspareType": "Dedicated",
"Oem":{
"Public":{
"SpareforLogicalDrives":[
{"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Valumes/
LogicalDrive0" },
{"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Valumes/
LogicalDrive1" }
]
}
}
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Drive.Drive(*)",
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront6",
"@odata.type": "#Drive.v1_4_0.Drive",
"CapableSpeedGbs": 6,
"CapacityBytes": 960193626112,
"HotspareType": "None",
"Id": "DiskFront6",
"IndicatorLED": "OFF",
"Location": [
{
"Info": "DiskFront6",
"InfoFormat": "DeviceName"
}
],
"Manufacturer": "Samsung",
"MediaType": "SSD",
"Model": "SAMSUNG MZ7LM960",
"Name": "DiskFront6",
"NegotiatedSpeedGbs": 6,
"Oem": {
"Public": {
"ConnectionID": 9,
"DiskSize": null,
"DiskSpeed": null,
42

<!-- PDF 第 78 页 -->
"DriveNumberInBios": 6,
"DriveNumberInOS": 6,
"FirmwareStatus": "Hot_Spare",
"HoursOfPoweredUp": null,
"Panel": "Front 6",
"PatrolState": "DoneOrNotPatrolled",
"RebuildProgress": null,
"RebuildState": "DoneOrNotRebuilt",
"SASAddress": [
"300062B204D3260C",
""
],
"SpareforLogicalDrives": [
],
"TemperatureCelsius": 40
}
},
"PredictedMediaLifeLeftPercent": null,
"Protocol": "SATA",
"Revision": "GXT5204Q",
"SerialNumber": "S2TZNX0J307156",
"Status": {
"Health": "OK",
"State": "Enabled"
},
"StatusIndicator": " OK "
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
返回体字段同【查询指定物理盘信息】。
【修改记录】
(1) HDM-2.13.00接口新增
(2) HDM-2.38所属权限模块修改成远程控制
(3) HDM-6.02 支持配置热备盘，新增字段 HotspareType、Oem.Public.SpareforLogicalDrives、
Oem.Public.SpareforLogicalDrives @odata.id
(4) HDM-6.10 HotspareType支持配置漫游热备
### 4.2.7 查询指定机箱散热资源信息
【功能描述】
查询指定服务器机箱的温度和风扇传感器信息。
43

<!-- PDF 第 79 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Thermal
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-23 查询指定机箱散热资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
请求消息的认证令 由/redfish/v1/SessionService/Sessions创建
TOKEN
牌 会话时获得
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Chassis/1/Thermal
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Thermal.Thermal(Oem,Fans,Id,FanSummary,Name
,Temperatures)",
"@odata.id": "/redfish/v1/Chassis/1/Thermal",
"@odata.type": "#Thermal.v1_4_0.Thermal",
"FanSummary": {
"Redundancy": [
{
：
"Name" "FAN_Redundancy",
"Status": {
"Health": "OK",
"State":"Enabled"
}
}
]
"Count": 6
44

<!-- PDF 第 80 页 -->
},
"Fans": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Fans/0",
"Name": "Fan1",
"MaxReadingRange": 16500,
"MemberId": "0",
"MinReadingRange": 0,
"Oem": {
"Public": {
"SpeedRatio": 52,
"Position": "Chassis",
"SlotNumber": 1,
}
},
"PartNumber": "N/A",
"Reading": 8600,
"ReadingUnits": "RPM",
"Status": {
"Health": "OK",
"State": "Enabled"
}
},
…………
],
"Id": "Thermal",
"Name": "Thermal",
"Oem": {
"Public": {
"FanSpeedAdjustmentMode": "Custom",
"FanSpeedLevelPercents": 1
}
},
"Temperatures": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Temperatures/0",
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"LowerThresholdNonCritical": null,
"MemberId": "0",
"Name": "01-Inlet Temp",
"PhysicalContext": "Room",
"ReadingCelsius": 31,
"SensorNumber": 1,
"Status": {
"Health": "OK",
"State": "Enabled"
45

<!-- PDF 第 81 页 -->
},
"UpperThresholdCritical": 52,
"UpperThresholdFatal": 54,
"UpperThresholdNonCritical": 50
},
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Temperatures/1",
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"LowerThresholdNonCritical": null,
"MemberId": "1",
"Name": "02-CPU 1",
"PhysicalContext": "Room",
"ReadingCelsius": 39,
"SensorNumber": 2,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"UpperThresholdCritical": null,
"UpperThresholdFatal": null,
"UpperThresholdNonCritical": 88
},
…………
]
}
响应码：
200
【输出说明】
表4-24 散热资源信息
字段 类型 字段说明
@odata.context 字符串 散热资源模型的 OData 描述信息
@odata.id 字符串 散热资源的访问路径
@odata.type 字符串 散热资源的类型
Id 字符串 散热资源 ID
Name 字符串 散热资源名称
调速模式：
"Silent"：静音模式：
Oem.Public.FanSpeedAdjustmentMode 字符串 "Balanced"：均衡模式：
"Powerful"：强劲模式：
"Custom"：自定义
46

<!-- PDF 第 82 页 -->
字段 类型 字段说明
风扇调速档位，档位越高，风扇的转速越高，
设置范围1~20。
Oem.Public.FanSpeedLevelPercents 数值
注意只有当FanSpeedAdjustmentMode 等于
Custom 时此字段才存在
Oem.Public.FirmwareVersion 字符串 风扇的当前版本号，仅
R5500G5 AMD/INTEL
FanSummary.Count 数值 最大风扇传感器的数量
FanSummary.Redundancy.Name 字符串 风扇冗余传感器名称
State：风扇冗余传感器使能状态（Disabled
FanSummary.Redundancy.Status 对象 表明未添加该传感器）
Health：风扇冗余状态
Fans 风扇控制信息，刀片产品此字段为空
@odata.id 字符串 风扇散热资源的访问路径
Fans.Name 字符串 风扇名称
MaxReadingRange 数值 风扇转速规格最大值
MinReadingRange 数值 风扇转速最小值
MemberId 字符串 风扇ID
Reading 数值 风扇当前转速
指定风扇管理资源的状态， 包括：
Status 对象 Health：风扇健康状态
State：风扇使能状态
Oem.Public.SpeedRatio 数值 转速比
Oem.Public.Position 字符串 指定风扇传感器的容器
Oem.Public.SlotNumber 数值 指定风扇传感器的槽位号
PartNumber 对象 部件号
指定风扇传感器读取到的风扇转速的单位，包
括：
ReadingUnits 对象
RPM
Percent
Temperatures 温度传感器列表
@odata.id 字符串 温度传感器散热资源的访问路径
MemberId 字符串 指定温度传感器的 ID。
温度传感器的低压严重告警阈值，无值显示
LowerThresholdCritical 数值,字符串
N/A
温度传感器的低压紧急告警阈值，无值显示
LowerThresholdFatal 数值,字符串
N/A
47

<!-- PDF 第 83 页 -->
字段 类型 字段说明
温度传感器的低压轻微告警阈值，无值显示
LowerThresholdNonCritical 数值,字符串
N/A
Name 字符串 指定温度传感器的名称
PhysicalContext 字符串 描述此温度测量适用的区域或设备
SensorNumber 数值 指定温度传感器的序号
ReadingCelsius 数值 指定温度传感器的当前读数, 没有就显示N/A
指定管理资源的状态， 包括：
Status 对象 Health：传感器健康状态
State：传感器使能状态
指定温度传感器的高温严重告警阈值，无值显
UpperThresholdCritical 数值,字符串
示N/A
指定温度传感器的高温紧急告警阈值，无值显
UpperThresholdFatal 数值,字符串
示N/A
指定温度传感器的高温轻微告警阈值，无值显
UpperThresholdNonCritical 数值,字符串
示N/A
【修改记录】
(1) HDM-1.30.09：删除根资源下 oem 字段及内部内容、删除所有 Threshold 字段；新增
Temperatures.MemberId、FanSummary、Fans{oem、PartNumber、ReadingUnits}字段
(2) HDM-1.30.11 ： 字 段 Fans.MemberId 类 型 从 数 值 修 改 成 字 符 串； 新 增 字 段
Oem.Public{FanSpeedAdjustmentMode,FanSpeedLevelPercents}
(3) HDM-1.30.13：字段Temperatures.MemberId类型从数值修改成字符串
(4) HDM-1.30.16：刀片产品Fans字段置空
(5) 仅HDM-1.30.18P5X,B05: 字段Fans.FanName名称修改成Fans.Name；Fans.PartName功能
实现
(6) 仅HDM-1.30.18P5X,B05: 新增字段Fans.Oem.Public.Position
(7) HDM-2.11.92, HDM-2.25:新增字段Oem.Public.SlotNumber
(8) HDM-2.13.00:新增字段FanSummary.Redundancy{Name,Status}
(9) HDM-2.16.00：字段FanSpeedAdjustmentMode取值修改
(10)HDM-2.33：新增字段Oem.Public.FirmwareVersion (仅R5500G5 AMD/INTEL)
### 4.2.8 设置风扇模式
【功能描述】
设置风扇模式。
【所属权限模块】
电源控制
48

<!-- PDF 第 84 页 -->
【命令格式】
PATCH https://device_ip/redfish/v1/Chassis/chassis_id/Thermal
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"Oem":{
"Public":{
"FanSpeedAdjustmentMode":speedmode,
"FanSpeedLevelPercents":speedlevel
}
}
}
【参数说明】
表4-25 设置风扇参数说明
参数 参数说明 取值
登录设备的IP
device_ip IPv4或IPv6
地址
请求消息的认 由/redfish/v1/SessionService/Sessions创建会话
TOKEN
证令牌 时获得
chassis_id 机箱资源的ID 当前所有机型取值为1
请求消息的匹 可通过对相应资源发起GET 操作，从响应头中获
ifmatch_value
配参数 取（对应于“ETag”参数）
调速模式：
"Silent"：静音模式：
Oem.Public.FanSpeedAdjustmentMode 字符串 "Balanced"：均衡模式：
"Powerful"：强劲模式：
"Custom"：自定义
风扇档位：1~20。
注意只有当FanSpeedAdjustmentMode 等于
Oem.Public.FanSpeedLevelPercents 数值
Custom 时此字段才存在；
档位越高，风扇转速越高
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Chassis/1/Thermal
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
49

<!-- PDF 第 85 页 -->
【请求消息体】
{
"Oem":{
"Public": {
"FanSpeedAdjustmentMode":"Custom",
"FanSpeedLevelPercents":18
}
}
}
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#Thermal.Thermal(Fans,Id,FanSummary,Name,Temperatures)",
"@odata.id": "/redfish/v1/Chassis/1/Thermal",
"@odata.type": "#Thermal.v1_4_0.Thermal",
"FanSummary": {
"Count": 6
},
"Fans": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Fans/0",
"Name": "Fan1",
"MaxReadingRange": 16500,
"MemberId": "0",
"MinReadingRange": 0,
"Oem": {
"Public": {
"SpeedRatio": 52,
"Position": "Chassis",
"SlotNumber": 0
}
},
"PartNumber": "N/A",
"Reading": 8600,
"ReadingUnits": "RPM",
"Status": {
"Health": "OK",
"State": "Enabled"
}
},
…………
],
"Id": "Thermal",
"Name": "Thermal",
"Oem": {
50

<!-- PDF 第 86 页 -->
"Public": {
"FanSpeedAdjustmentMode": "Custom",
"FanSpeedLevelPercents": 18
}
},
"Temperatures": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Temperatures/0",
"LowerThresholdCritical": "N/A",
"LowerThresholdFatal": "N/A",
"LowerThresholdNonCritical":"N/A",
"MemberId": "0",
"Name": "01-Inlet Temp",
"PhysicalContext": "Room",
"ReadingCelsius": 22,
"SensorNumber": 1,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"UpperThresholdCritical": 52,
"UpperThresholdFatal": 54,
"UpperThresholdNonCritical": 50
},
…………
]
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
返回参数说明，同【查询指定机箱散热资源信息】
【修改记录】
(1) HDM-1.30.10：字段增加：FanSpeedLevelPercents；原有的AdjustFanSpeedMode取值从1-20
修改成“Optimal”， “Increased”， “Maximum”， “Custom”
(2) HDM-1.30.12：字段AdjustFanSpeedMode名称修改成FanSpeedAdjustmentMode；同时增加
返回体，返回体同【查询指定机箱散热资源信息】。
(3) 仅HDM-1.30.18P5X,B05: 字段Fans.FanName名称修改成Fans.Name
(4) HDM-2.16.00：字段FanSpeedAdjustmentMode取值修改
51

<!-- PDF 第 87 页 -->
### 4.2.9 查询进风口历史温度资源信息
【功能描述】
查询进风口历史温度资源信息，刀箱产品不支持该接口。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Thermal/InletHistoryTemperature
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET http://172.16.13.176/redfish/v1/Chassis/1/Thermal/InletHistoryTemperature
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#Thermal.Thermal(Description,HistoricalInletTemp,Name,Id)",
"@odata.id": "/redfish/v1/Chassis/1/Thermal/InletHistoryTemperature",
"@odata.type": "#Thermal.v1_4_0.Thermal",
"Description": "Air Inlet Historical Temperature",
"HistoricalInletTemp": [
{
"avg": 22,
"max": 22,
"min": 22,
"time": "2019-10-16 12:18:56"
},
52

<!-- PDF 第 88 页 -->
.........
{
"avg": 24,
"max": 24,
"min": 24,
"time": "2019-10-24 00:42:13"
}
],
"Id": "InletHistoryTemperature",
"Name": "InletHistoryTemperature"
}
响应码：
200
【输出说明】
字段 类型 字段说明
进风口历史温度资源模型的OData 描述
@odata.context 字符串
信息
@odata.id 字符串 进风口历史温度资源的访问路径
@odata.type 字符串 进风口历史温度资源的类型
Description 字符串 接口描述
HistoricalInletTemp.avg 数值 温度平均值
HistoricalInletTemp.max 数值 最大温度值
HistoricalInletTemp.min 数值 最小温度值
HistoricalInletTemp.time 字符串 采样时间
【修改记录】
(1) HDM-1.30.09：接口新增
### 4.2.10 查询电源信息
【功能描述】
查询电源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Power
【请求头】
53

<!-- PDF 第 89 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-26 查询电源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#Power.Power(PowerControl,Voltages,Id,Name,PowerSupplies)",
"@odata.id": "/redfish/v1/Chassis/1/Power",
"@odata.type": "#Power.v1_5_0.Power",
"AllPowerStatus": {
"Oem": {
"Public": {
"HostPowerStatus": "On",
"JBODPowerStatus": null,
"JBOGPowerStatus": null,
"OverallPowerStatus": "On",
"SmartNICPowerStatus": null
}
}
},
"Id": "Power",
"Name": "Power",
"PowerControl": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerControl/1",
"MaxNum": 2,
"MemberId": "1",
"Name": "System Power Control 1",
"Oem": {
"Public": {
"CurrentCPUPowerWatts": 115,
"CurrentFanPowerWatts": 28,
"CurrentMemoryPowerWatts": 2,
"CurrentDiskPowerWatts": 2
}
},
"PowerConsumedWatts": 146,
"PowerLimit": {
54

<!-- PDF 第 90 页 -->
"CorrectionInMs": 30000,
"LimitException": "HardPowerOff",
"LimitInWatts": 766
},
"PowerMetrics": {
"MaxConsumedWatts": 10000,
"MinConsumedWatts": 150
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
],
"PowerSupplies": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1",
"FirmwareVersion": "1M.0009.0021.002",
"LineInputVoltage": 233,
"LineInputVoltageType": "ACMidLine",
"Manufacturer": "FSP-GROUP",
"MemberId": "1",
"Model": "PSR550-12A",
"Name": "PSU1",
"Oem": {
"Public": {
"ActiveStandby": "Active",
"InputAmperage": 0.636,
"LineInputCurrent": 0.636,
"PowerCurrentWatts": 131,
"PowerID": "1",
"PowerOutputWatts": 131,
"ReadingAmperes": null,
"SlotNumber": 1
}
},
"PowerCapacityWatts": 550,
"PowerSupplyType": "ACorDC",
"SerialNumber": "01234567",
"Status": {
"Health": "OK",
"State": "Enabled"
}
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/2",
"FirmwareVersion": "4M.0002.0006.005;1M.0009.0021.003",
"LineInputVoltage": 232,
55

<!-- PDF 第 91 页 -->
"LineInputVoltageType": "ACMidLine",
"Manufacturer": "FSP-GROUP",
"MemberId": "2",
"Model": "PSR550-12A",
"Name": "PSU2",
"Oem": {
"Public": {
"ActiveStandby": "Active",
"InputAmperage": 0.636,
"LineInputCurrent": 0.636,
"PowerCurrentWatts": 141,
"PowerID": "2",
"PowerOutputWatts": 141,
"ReadingAmperes": null,
"SlotNumber": 2
}
},
"PowerCapacityWatts": 550,
"PowerSupplyType": "ACorDC",
"SerialNumber": "210213A05NH179003656",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
],
"Voltages": [
{
"LowerThresholdCritical": 2.96,
"LowerThresholdFatal": "N/A",
"LowerThresholdNonCritical": "N/A",
"MaxReadingRange": 255,
"MinReadingRange": 0,
"Name": "SYS_3.3V",
"ReadingVolts": 3.2,
"SensorNumber": 48,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"UpperThresholdCritical": 3.6,
"UpperThresholdFatal": "N/A",
"UpperThresholdNonCritical": "N/A"
},
...
]
}
56

<!-- PDF 第 92 页 -->
【输出说明】
表4-27 查询电源信息返回值
字段 类型 字段说明
电源信息资源模型的 OData 描述
@odata.context 字符串
信息
@odata.id 字符串 电源信息资源的访问路径
@odata.type 字符串 电源信息资源的类型
PowerControl.MaxNum 数值 电源最大数目
PowerControl.PowerConsumedWatts 数值 电源当前功率
PowerControl.PowerCapacityWatts 数值 电源输出功率，额定功率
PowerControl.PowerMetrics.MaxConsumedWatts 数值 最大功耗
PowerControl.PowerMetrics.MinConsumedWatts 数值 最小功耗
PowerControl.PowerLimit.CorrectionInMs 数值 功耗纠正时间（毫秒）
功率封顶失效动作：
PowerControl.PowerLimit.LimitException 字符串 "NoAction"：无操作
"HardPowerOff "：关机
电源功率限制, null 的表明是 关闭
PowerControl.PowerLimit.LimitInWatts 数值,null
功率封顶
PowerControl.Status.Health 字符串 电源控制器健康状态
PowerControl.Status.State 字符串 电源控制器使能状态
PowerControl.Oem.Public.CurrentCPUPowerWatts 数值 当前CPU功率
PowerControl.Oem.Public.CurrentMemoryPowerWatts 数值 当前内存功率
PowerControl.Oem.Public.CurrentFanPowerWatts 数值 当前风扇功率
PowerControl.Oem.Public.CurrentDiskPowerWatts 数值 当前硬盘功率
PowerSupplies.FirmwareVersion 字符串 固件版本
PowerSupplies.LineInputVoltage 数值 输入电压
输入电压类型：
PowerSupplies.LineInputVoltageType 字符串
ACMidLine
PowerSupplies.Manufacturer 字符串 电源模块生产商
PowerSupplies.Model 字符串 电源型号
PowerSupplies.Name 字符串 电源名称
57

<!-- PDF 第 93 页 -->
字段 类型 字段说明
PowerSupplies.PowerCapacityWatts 数值 电源功耗
PowerSupplies.Oem.Public.PowerID 字符串 电源模块D号
主备情况：
PowerSupplies.Oem.Public.ActiveStandby 字符串 "Standby"
"Active"
PowerSupplies.Oem.Public.PowerCurrentWatts 字符串 当前电源模块输入功率
PowerSupplies.Oem.Public.InputAmperage， 数值 指定电源模块的输入电流
PowerSupplies.Oem.Public.ReadingAmperes 数值 指定电流传感器的当前读数
PowerSupplies.Oem.Public.SlotNumber 数值 指定电源模块的槽位号
PowerSupplies.Oem.Public.LineInputCurrent 数值 指定电源模块的输入电流
PowerSupplies.Oem.Public.PowerOutputWatts 数值 指定电源模块输出功率
电源类型：
"Unknown"
PowerSupplies.PowerSupplyType 字符串 "AC"
"DC"
"ACorDC"
PowerSupplies.PartNumber 字符串 电源部件号，部分电源未实现
PowerSupplies.SerialNumber 字符串 电源序列号
PowerSupplies.Status.Health 字符串 电源模块健康状态
PowerSupplies.Status.State 字符串 电源模块使能状态
指定电源模块的ID，为其
PowerSupplies.MemberId 字符串 在电源模块列表中的唯一
标识
Voltages.LowerThresholdCritical 数值、字符串 严重下限阈值，没有显示N/A
Voltages.LowerThresholdFatal 数值、字符串 致命下限阈值，没有显示N/A
Voltages.LowerThresholdNonCritical 数值、字符串 警告下限阈值，没有显示N/A
Voltages.MaxReadingRange 数值 最大读取范围
Voltages.MinReadingRange 数值 最小读取范围
Voltages.Name 字符串 传感器名称
线性传感器显示：
Voltages.ReadingVolts 数值、字符串 电压数值
没有电压显示N/A
58

<!-- PDF 第 94 页 -->
字段 类型 字段说明
离散型传感器显示：
"Voltage fault trigger"电压故障触
发
"Voltage fault release"电压故障解
除
Voltages.SensorNumber 数值 传感器编号
Voltages.Status.Health 字符串 电压传感器健康状态
Voltages.Status.State 字符串 电压传感器使能状态
Voltages.UpperThresholdCritical 数值、字符串 严重上限阈值，没有显示N/A
Voltages.UpperThresholdFatal 数值、字符串 致命上限阈值，没有显示N/A
Voltages.UpperThresholdNonCritical 数值、字符串 警告上限阈值，没有显示N/A
Host（主板）的电源状态，取值范
AllPowerStatus.Oem.Public.HostPowerStatus 字符串
围： Off/On
JBOD的主电源状态，目前直接写
AllPowerStatus.Oem.Public.JBODPowerStatus 字符串
null
JBOG的主电源状态，目前直接写
AllPowerStatus.Oem.Public.JBOGPowerStatus 字符串
null
总电源状态，目前是随主机状态一
AllPowerStatus.Oem.Public.OverallPowerStatus 字符串
致：Off/On
智能网卡的主电源状态，没接智能
AllPowerStatus.Oem.Public.SmartNICPowerStatus 字符串 网卡时为null，取值范围：
Off/On/null 。
【修改记录】
(1) HDM-1.30.06 新增字段PowerSupplies.Oem.Public.PowerCurrentWatts
(2) HDM-1.30.07 新增字段Oem.Public及内部字段
(3) HDM-1.30.09 新增字段PowerSupplies.MemberId；Voltages.ReadingVolts
、Voltages下所有Threshold字段没有就显示N/A； 删除字段Oem.Public及内部字段
(4) HDM-1.30.12 ， 删 除 字 段 PowerControl.PowerLimitState 其 功 能 由 新 增 字 段
PowerControl.PowerLimit.PowerLimitEnable替代，以和【设置电源信息】保持一致
(5) HDM-1.30.14，字段Voltages.ReadingVolts，增加返回值"Voltage fault trigger"(电压故障触发)
(6) HDM-1.30.15P02 ， 新 增 字 段 PowerControl.Oem.Public{CurrentCPUPowerWatts ，
CurrentMemoryPowerWatts ， CurrentFanPowerWatts} ，
PowerSupplies.Oem.Public{InputAmperage，ReadingAmperes}，仅HDM-1.30.15P02
(7) HDM-2.0.04，字段PowerControl.PowerLimit.PowerLimitEnable删除
59

<!-- PDF 第 95 页 -->
(8) HDM-2.11.92, HDM-2.25: 新 增 字 段 PowerSupplies.Oem.Public.SlotNumber;
PowerSupplyType删除No-input取值
(9) HDM-2.38,字段新增PowerSupplies.Oem.Public.{LineInputCurrent,PowerOutputWatts}
(10) HDM-2.93: 新 增 字 段
AllPowerStatus.Oem.Public.{HostPowerStatus,JBODPowerStatus,JBOGPowerStatus,OverallPo
werStatus,SmartNICPowerStatus}
(10) HDM-3.10: 新 增 字 段
AllPowerStatus.Oem.Public.{HostPowerStatus,JBODPowerStatus,JBOGPowerStatus,OverallPo
werStatus,SmartNICPowerStatus}
### 4.2.11 设置电源信息
【功能描述】
设置电源信息。刀箱产品不支持该接口。
【所属权限模块】
电源控制
【命令格式】
PATCH https://device_ip/redfish/v1/Chassis/chassis_id/Power
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体 】
1
电源主备切换请求消息体：
//
{
"PowerControl":[{
"Oem":{
"Public":{
"PowerID":id,
"ActiveStandby":mode
}
}
}]
}
【请求消息体 】
2
开启关闭，并设置功率封顶参数
//
{
"PowerControl":[
{
"PowerLimit":{
"LimitInWatts":limit_value,
"LimitException":limit_exception
}
}
60

<!-- PDF 第 96 页 -->
]
}
【参数说明】
表4-28 设置电源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessi
ons创建会话时获得
chassis_id 机箱资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操
ifmatch_value 请求消息的匹配参数 作，从响应头中获取（对应于
“ETag”参数）
PowerControl.Oem.Public.PowerID 数值 电源ID
PowerControl.Oem.Public.ActiveStandby 字符串 主备设置：“Active”、“ Standby”
功率限定：范围150~10000W；
PowerControl.PowerLimit.LimitInWatts 数值,null
150~10000W会直接开启功率封
顶；null 的表明是 关闭功率封
顶
功率封顶失效动作：
PowerControl.PowerLimit.LimitException 字符串 "NoAction"：无操作
"HardPowerOff "：关机
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Chassis/1/Power
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体样例 】
1
电源主备切换请求消息体：
//
{
"PowerControl":[{
"Oem":{
"Public":{
"PowerID":1,
"ActiveStandby":"Standby"
}
}
}]
61

<!-- PDF 第 97 页 -->
}
【请求消息体样例 】
2
开启并设置功率封顶参数
//
{
"PowerControl":[{
"PowerLimit":{
"LimitInWatts":766,
"LimitException":"NoAction"
}
}]
}
【返回示例】
{
"@odata.context":
"/redfish/v1/$metadata#Power.Power(PowerControl,Voltages,Id,Name,PowerSupplies)",
"@odata.id": "/redfish/v1/Chassis/1/Power",
"@odata.type": "#Power.v1_5_0.Power",
"Id": "Power",
"Name": "Power",
"PowerControl": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerControl/1",
"MaxNum": 2,
"MemberId": "1",
"Name": "System Power Control 1",
"PowerConsumedWatts": 146,
"PowerLimit": {
"CorrectionInMs": 30000,
"LimitException": "HardPowerOff",
"LimitInWatts": 766
},
"PowerMetrics": {
"MaxConsumedWatts": 10000,
"MinConsumedWatts": 150
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
],
"PowerSupplies": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1",
"FirmwareVersion": "1M.0009.0024.002",
"LineInputVoltage": 238,
"LineInputVoltageType": "ACMidLine",
"Manufacturer": "FSP-GROUP",
62

<!-- PDF 第 98 页 -->
"MemberId": "1",
"Model": "PSR800-12A",
"Name": "PSU1",
"Oem": {
"Public": {
"ActiveStandby": "Active",
"InputAmperage": 0.519,
"PowerCurrentWatts": 105,
"PowerID": "1",
"ReadingAmperes": 7.04,
"SlotNumber":1
}
}
"PowerCapacityWatts": 800,
"PowerSupplyType": "AC",
"SerialNumber": "01234",
"Status": {
"Health": "OK",
"State": "Enabled"
}
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/2",
"FirmwareVersion": "4M.0002.0006.005;1M.0009.0024.003",
"LineInputVoltage": 234,
"LineInputVoltageType": "ACMidLine",
"Manufacturer": "FSP-GROUP",
"MemberId": "2",
"Model": "PSR800-12A",
"Name": "PSU2",
"Oem": {
"Public": {
"ActiveStandby": "Active",
"PowerCurrentWatts": 144,
"PowerID": "2"
}
},
"PowerCapacityWatts": 800,
"PowerSupplyType": "AC",
"SerialNumber": "210213A05PH17A000320",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
],
"Voltages": [
{
63

<!-- PDF 第 99 页 -->
"LowerThresholdCritical": 2.96,
"LowerThresholdFatal": "N/A",
"LowerThresholdNonCritical": "N/A",
"MaxReadingRange": 255,
"MinReadingRange": 0,
"Name": "SYS_3.3V",
"ReadingVolts": 3.2,
"SensorNumber": 48,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"UpperThresholdCritical": 3.6,
"UpperThresholdFatal": "N/A",
"UpperThresholdNonCritical": "N/A"
},
...
]
}
【输出说明】
返回状态码200，表示操作成功。
返回参数说明同【查询电源信息】
【修改记录】
(1) HDM-1.30.08：LimitInWatts最大值从1800修改到10000
(2) HDM-1.30.12 ： 字 段 PowerControl.PowerLimit.PowerEnable 名 称修 改 成
PowerControl.PowerLimit.PowerLimitEnable
(3) HDM-1.30.12：刀箱产品不支持该接口，返回错误
(4) 仅HDM-1.30.18P5X,B05: 请求体中PowerControl类型由{…}修改成[{…}]
(5) HDM-2.0.04，字段PowerControl.PowerLimit.PowerLimitEnable删除，并增加字段LimitInWatts
对使能的处理
### 4.2.12 查询历史功率资源信息
【功能描述】
查询历史功率资源信息，刀箱产品不支持该接口。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Power/PowerHistoryData
【请求头】
X-Auth-Token:TOKEN
64

<!-- PDF 第 100 页 -->
Content-Type: application/json
【请求消息体】
无
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET http://172.16.13.176/redfish/v1/Chassis/1/Power/PowerHistoryData
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Power.Power(Description,Name,HistoricalPow
er,Id)",
"@odata.id": "/redfish/v1/Chassis/1/Power/PowerHistoryData",
"@odata.type": "#Power.v1_5_0.Power",
"Description": "Historical Power",
"HistoricalCPU": [
{
"avg": 247,
"max": 292,
"min": 6,
"time": "2019-10-16 22:59:01"
},
.........
{
"avg": 246,
"max": 256,
"min": 240,
"time": "2019-10-24 00:42:12"
}
],
"Id": "PowerHistoryData",
"Name": "PowerHistoryData"}
响应码：
200
65

<!-- PDF 第 101 页 -->
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定系统资源模型的OData 描述信息
@odata.id 字符串 指定系统资源的访问路径
@odata.type 字符串 指定系统资源的类型
Description 字符串 接口描述
HistoricalCPU.avg 数值 功率平均值
HistoricalCPU.max 数值 最大功率值
HistoricalCPU.min 数值 最小功率值
HistoricalCPU.time 字符串 采样时间
【修改记录】
(1) HDM-1.30.09：接口新增
### 4.2.13 查询扩展卡列表
【功能描述】
查询服务器扩展板卡列表信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Boards
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-29 查询扩展卡列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得
chassis_id 机箱资源的ID 当前所有机型取值为1
66

<!-- PDF 第 102 页 -->
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#BoardsCollection.BoardsCollection(Members,Name,Members@odata.coun
t)",
"@odata.id": "/redfish/v1/Chassis/1/Boards",
"@odata.type": "#BoardsCollection.BoardsCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard6"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard2"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/BackPanel1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/BackPanel4"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard8"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/M.2"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard5"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard4"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/BaseBoard"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/MB-BMC"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard7"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mLOM"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/MB-BIOS"
},
{
67

<!-- PDF 第 103 页 -->
"@odata.id": "/redfish/v1/Chassis/1/Boards/Expander"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/HBA_Raid"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/Riser1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/BackPanel2"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/Riser2"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/BackPanel3"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/PcieCard3"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/Riser3"
}
],
"Members@odata.count": 22,
"Name": "Boards Collection"
}
【输出说明】
表4-30 查询扩展卡列表信息返回值
字段 类型 字段说明
@odata.context 字符串 扩展卡列表资源模型的 OData 描述信息
@odata.id 字符串 扩展卡列表资源的访问路径
@odata.type 字符串 扩展卡列表资源的类型
Members 数组 扩展卡查询路径
Name 字符串 扩展卡资源名称
Members@odata.count 数值 扩展卡个数
68

<!-- PDF 第 104 页 -->
### 4.2.14 查询指定扩展卡信息
【功能描述】
查询扩展卡信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/Boards/board_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-31 查询扩展卡信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
board_id 扩展卡ID 根据扩展卡列表查询信息中查看
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#BoardsInstance.BoardsInstance",
"@odata.id": "/redfish/v1/Chassis/1/Boards/BaseBoard",
"@odata.type": "#Boards.v1_0_0.Boards",
"BoardId": "2147553296",
"DeviceId": "0",
"Id": "BaseBoard",
"ManufactureDate": "2018-10-27",
"Manufacturer": "H3C",
"Name": "BaseBoard",
"PartNumber": "0302A3SE",
"ProductName": "BS03M4C1SFH",
"SerialNumber": "02A3SEH189000022",
"Status": {
"Health": "OK",
"State": "Enabled"
},
"Version": "1"
}
69

<!-- PDF 第 105 页 -->
【输出说明】
表4-32 查询扩展卡信息返回值
字段 类型 字段说明
指定扩展卡资源模型的 OData
@odata.context 字符串
描述信息
@odata.id 字符串 指定扩展卡资源的访问路径
@odata.type 字符串 指定扩展卡资源的类型
BoardId 字符串 指定扩展板卡单板ID
DeviceId 字符串 设备号
Id 字符串 ID号
ManufactureDate 日期 制造日期
Manufacturer 字符串 制造商
PartNumber 字符串 部件号
ProductName 字符串 产品名称
SerialNumber 字符串 序列号
Status.Health 字符串 指定扩展卡的健康状态
Status.Enable 字符串 指定扩展卡的使能状态
Version 字符串 版本号
Name 字符串 指定扩展卡资源名称
### 4.2.15 查询PCIE卡列表
【功能描述】
查询PCIE卡列表信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/PCIeDevices
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
70

<!-- PDF 第 106 页 -->
【参数说明】
表4-33 查询PCIE卡列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#PCIeDevicesCollection.PCIeDevicesCollection(*)",
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices",
"@odata.type": "#PCIeDeviceCollection.PCIeDeviceCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/9"
},
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/3"
},
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/2"
}
],
"Members@odata.count": 3,
"Name": "PCIeDevices Collection"
}
【输出说明】
表4-34 查询PCIE卡列表信息返回值
字段 类型 字段说明
@odata.context 字符串 PCIE列表资源模型的 OData 描述信息
@odata.id 字符串 PCIE列表资源的访问路径
@odata.type 字符串 PCIE列表资源的类型
Members 数组 PCIE设备查询路径
Members@odata.count 数值 PCIE设备个数
Name 字符串 PCIE设备资源名称
71

<!-- PDF 第 107 页 -->
【修改记录】
（1）HDM-1.30.09：修改PCIE设备查询路径
### 4.2.16 查询指定PCIE卡设备信息
【功能描述】
查询指定的PCIE卡设备信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/PCIeDevices/pciedevices_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-35 查询PCIE卡信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得
pciedevices _id PCIE卡ID 由PCIE卡集合中查询
【应答示例1】
{
"@odata.context": "/redfish/v1/$metadata#PCIeDevice.PCIeDevice",
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/3",
"@odata.type": "#PCIeDevice.v1_2_0.PCIeDevice",
"Description": "RAID-LSI-9361-8i(1G)-A1-X",
"FirmwareVersion": "NULL",
"Id": "PCIeCard3",
"Links": {
"Chassis":
[
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"PCIeFunctions":
[
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/3/Functions/1"
72

<!-- PDF 第 108 页 -->
}
]
},
"PCIeInterface":{
"LanesInUse":8,
"MaxLanes":8
}
"Manufacturer": "LSI Logic",
"Model": "RAID-LSI-9361-8i(1G)-A1-X",
"CardManufacturer": "Broadcom",
"CardModel": "RAID-LSI-9361-8i(1G)-A1-X",
"Name": "PCIeCard3",
"Oem": {
"Public": {
"PCIeCardType": "RAID",
"DeviceLocator": "PCIe Card3",
"Position": 3,
"SlotNumber": 3
}
},
"SerialNumber": "02A2X0H185001019",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
【应答示例2：GPU卡】
{
"@odata.context": "/redfish/v1/$metadata#PCIeDevice.PCIeDevice",
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/5",
"@odata.type": "#PCIeDevice.v1_2_0.PCIeDevice",
"Description": "Tesla V100-PCIE-16G",
"FirmwareVersion": "88.00.1A.00.03",
"Id": "PCIeCard5",
"Links": {
"Chassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"PCIeFunctions": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/5/Functions/1"
}
]
},
73

<!-- PDF 第 109 页 -->
"Manufacturer": "NVIDIA",
"Model": "Tesla V100-PCIE-16G",
"CardManufacturer": "NVIDIA",
"CardModel": "Tesla V100-PCIE-16G",
"Name": "Tesla V100-PCIE-16G",
"Oem": {
"Public": {
"DeviceLocator": "PCIe Card5",
"MemorySizeMiB": 16384,
"PCIeCardType": "GPU",
"Position": 5,
"PowerCapacityWatts": 70,
"PowerWatts": 70,
"SlotNumber": 5
}
},
"PCIeInterface": {
"LanesInUse": 16,
"MaxLanes": null
},
"SerialNumber": "0323617020478",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
【输出说明】
表4-36 查询指定PCIE卡设备信息返回值
字段 类型 字段说明
指定PCIE卡资源模型的 OData 描述信
@odata.context 字符串
息
@odata.id 字符串 指定PCIE卡资源的访问路径
@odata.type 字符串 指定PCIE卡资源的类型
Description 字符串 指定PCIe设备的描述
指定PCIe设备的固件版本，未支持显
FirmwareVersion 字符串
示”NULL”
Id 字符串 指定PCIe设备资源ID
Links PCIe设备关联的资源
@odata.id 字符串 各属性的访问路径
Chassis 数组 指定机箱资源的链接
74

<!-- PDF 第 110 页 -->
字段 类型 字段说明
PCIeFunctions 数组 指定PCIe功能的访问路径
PCIeInterface.LanesInUse 数值 指定PCIe设备当前协商的PCIe lane数
PCIeInterface.MaxLanes 数值 指定PCIe设备支持的最大PCIe lane数
Manufacturer 字符串 指定PCIe设备的生产厂商
Model 字符串 指定PCIe设备的型号
PCIe设备制造商（与存储控制器、网卡
CardManufacturer 字符串
等的CardManufacturer保持一致）
PCIe设备型号（与存储控制器的
CardModel 字符串 CardModel、网卡的Oem.Public.Name
保持一致）
Name 字符串 指定PCIe设备资源名称
指定PCIe设备的类型，如：
• GPU
• FPGA
• NIC
• RAID
Oem.Public.PCIeCardType 字符串 • SAS
• FC
• IB
• OEM
• QAT
• SWITCH
Oem.Public.DeviceLocator 字符串 指定PCIe设备的丝印
Oem.Public.FunctionType 字符串 指定PCIe设备的类型【当前未实现】
指定PCIe设备相关的MCU固件版本【当
Oem.Public.McuFirmwareVersion 字符串
前未实现】
Oem.Public.Position 数值 指定PCIe设备的容器
Oem.Public.SlotNumber 数值 指定PCIe设备的槽位号
指定GPU设备当前功耗
Oem.Public.PowerWatts 数值
注：部分Nvidia GPU需要安装驱动并执
行“nvidia-smi -pm 1”命令才能获取当前
功耗
Oem.Public.PowerCapacityWatts 数值 指定GPU设备额定功率
Oem.Public.MemorySizeMiB 数值 指定GPU设备显存
SerialNumber 字符串 指定PCIe设备的序列号
75

<!-- PDF 第 111 页 -->
字段 类型 字段说明
指定PCIe设备的状态， 包括：
Status 对象 Health：指定PCIe设备资源健康状态
State：指定PCIe设备资源使能状态
【修改记录】
(1) HDM-1.30.09：接口新增
(2) HDM-1.30.11：SerialNumber功能实现
(3) HDM-1.30.18P56, HDM-2.0.07：字段Links.Chassis、Links.PCIeFunctions类型由对象修改成
数组
(4) HDM-2.11.92, HDM-2.25：新增字段Oem.Public.PCIeCardType, Oem.Public.SlotNumber
(5) HDM-2.11.93, HDM-2.25：新增字段PCIeInterface.LanesInUse
(6) HDM-2.11.97, HDM-2.25：新增字段PCIeInterface.MaxLanes
(7) HDM-2.26 字段PCIeCardType新增值SWITCH
(8) HDM-2.27 字段PCIeCardType新增值QAT
(9) HDM-2.38 针 对 GPU 卡 新 增 字 段
Oem.Public.{PowerWatts,PowerCapacityWatts,Oem.Public.MemorySizeMiB}
(10) HDM-6.08：新增CardManufacturer、CardModel字段
### 4.2.17 查询指定PCIE卡功能信息
【功能描述】
查询指定的PCIE卡功能信息。
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Chassis/chassis_id/PCIeDevices/pciedevices_id/Functions/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-37 查询PCIE卡信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得
76

<!-- PDF 第 112 页 -->
参数 参数说明 取值
pciedevices _id PCIE卡ID 由PCIE卡集合中查询
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#PCIeDevicesFunctionsInstance.PCIeDevicesFunctionsInstance",
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/3/Functions/1",
"@odata.type": "#PCIeFunction.v1_2_0.PCIeFunction",
"DeviceId": "0x005D",
"Id": "1",
"Manufacturer": "LSI Logic",
"Name": "Function1",
"Oem": {
"Public": {
"BusNumber": "0x5e",
"Datawidth": "x8",
"DeviceClass": "MassStorageController",
"DeviceNumber": "0x00",
"FunctionNumber": "0",
"LinkWidthAbility": "x16",
"MaxProtocol": "Gen 3",
"MaxSpeed": "8.0GT/s",
"Negotiatedspeed": "8.0GT/s",
"Protocol": "Gen 3",
"Slot": "3"
}
},
"ProductName": "RAID-LSI-9361-8i(1G)-A1-X",
"Status": {
"Health": "OK",
"State": "Enabled"
},
"SubsystemId": "0x9361",
"SubsystemVendorId": "0x1000",
"VendorId": "0x1000"
}
【输出说明】
表4-38 查询PCIE卡功能信息返回值
字段 类型 字段说明
指定PCIE卡资源模型的 OData 描述信
@odata.context 字符串
息
77

<!-- PDF 第 113 页 -->
字段 类型 字段说明
@odata.id 字符串 指定PCIE卡资源的访问路径
@odata.type 字符串 指定PCIE卡资源的类型
DeviceId 字符串 指定PCIe设备的设备ID
VendorId 字符串 指定PCIe设备的厂商ID
Id 字符串 指定PCIe功能资源ID
SubsystemId 字符串 子系统ID
SubsystemVendorId 字符串 子系统供应商ID
Manufacturer 字符串 指定 PCIe 设备的生产厂商
PartNumber 字符串 部件号
ProductName 字符串 产品名称
SerialNumber 字符串 序列号
指定PCIe设备功能的状态， 包括：
Status 对象 Health：指定设备资源健康状态
State：指定设备资源使能状态
Oem.Public.Datawidth 字符串 协商带宽
Oem.Public.MaxSpeed 字符串 最大速率
Oem.Public.Negotiatedspeed 字符串 协商速率
Oem.Public.Protocol 字符串 协商协议
Oem.Public.Slot 字符串 PCIe槽位号
Oem.Public.BusNumber 字符串 指定PCIe设备总线号
Oem.Public.DeviceClass 字符串 指定PCIe设备分类
Oem.Public.DeviceNumber 字符串 指定PCIe设备设备号
Oem.Public.FunctionNumber 字符串 指定PCIe设备功能号
Oem.Public.LinkWidthAbility 字符串 指定PCIe设备最大链路带宽
Oem.Public.MaxProtocol 字符串 最高协议
Oem.Public.MaxDatawidth 字符串 最大带宽
Name 字符串 指定PCIe功能资源名称
78

<!-- PDF 第 114 页 -->
【修改记录】
(1) HDM-1.30.08增加字段PartNumber，SerialNumber
(2) HDM-1.30.09 新 增 字 段 Oem.Public{BusNumber, DeviceClass ， DeviceNumber ，
FunctionNumber}
(3) HDM-1.30.09 字段 PartNumber，SerialNumber 删除；该接口原文档名称是“查询指定 PCIE
卡信息”
(4) HDM-1.30.18P56,HDM-2.0.07：字段Status由字符串修改成对象
(5) HDM-2.93: 新 增 字 段 Oem.Public.MaxProtocol,Oem.Public.MaxDatawidth,
Oem.Public.LinkWidthAbility
### 4.2.18 查询网络适配器集合资源信息
【功能描述】
查询设备的网络适配器集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/NetworkAdapters
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-39 查询网络适配器集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Chassis/1/NetworkAdapters
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
79

<!-- PDF 第 115 页 -->
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#NetworkAdapterCollection.NetworkAdapterCollection",
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters",
"@odata.type": "#NetworkAdapterCollection.NetworkAdapterCollection",
"Description": "Collection of ethernet interfaces for this system",
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM"
}
],
"Members@odata.count": 1,
"Name": "NetworkAdapter Collection"
}
响应码：
200
【输出说明】
表4-40 查询网络适配器集合资源信息返回值
字段 类型 字段说明
@odata.context 字符串 网络适配器集合资源模型的OData 描述信息
@odata.id 字符串 网络适配器集合资源的访问路径
@odata.type 字符串 网络适配器集合资源的类型
Description 字符串 网络适配器集合资源信息的描述
Members 网络适配器资源列表
@odata.id 字符串 单个网络适配器资源节点的访问路径
Members@odata.count 数值 网络适配器资源数量
### 4.2.19 查询网络适配器单个资源信息
【功能描述】
查询指定的网络适配器资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/NetworkAdapters/networkadapter_id
【请求头】
X-Auth-Token:TOKEN
80

<!-- PDF 第 116 页 -->
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-41 查询网络适配器集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
networkadapter_id 网络适配器ID 由“查询网络适配器集合资源信息”中获取
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例 】
1
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6",
"@odata.type": "#NetworkAdapter.v1_1_0.NetworkAdapter",
"Controllers": [
{
"ControllerCapabilities": {
"NetworkPortCount": 2
},
"FirmwarePackageVersion": "1.1197.0",
"Links": {
"NetworkPorts": [
{
"@odata.id":
"/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6/NetworkPorts/1"
},
{
"@odata.id":
"/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6/NetworkPorts/2"
}
],
81

<!-- PDF 第 117 页 -->
"NetworkPorts@odata.count": 2,
"PCIeDevices": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/6"
}
],
"PCIeDevices@odata.count": 1
}
}
],
"Id": "PCIeSlot6",
"Manufacturer": "Intel",
"Model": "CNA-10GE-2P-560F-B2-1",
"Name": "PCIeSlot6",
"NetworkPorts": {
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6/NetworkPorts"
},
"Oem": {
"Public": {
"CapableSpeedGbs": "10",
"CardManufacturer": "Intel",
"CardModel": "2*10GE",
"FirmwareVersion": "1.1197.0",
"NetworkTechnology": [
"Ethernet"
],
"DeviceLocator": "MEZZ2",
"PartNumber": "0302A3HQ",
"Position": "PCIeSlot6",
"RootBDF": "0000:5D:02.0",
"SerialNumber": "02A2N31234567890",
"TemperatureCelsius": 53,
"SlotNumber":6
}
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
【应答实例 】
2
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM",
"@odata.type": "#NetworkAdapter.v1_1_0.NetworkAdapter",
"Controllers": [
82

<!-- PDF 第 118 页 -->
{
"ControllerCapabilities": {
"NetworkPortCount": 4
},
"FirmwarePackageVersion": "1.1767.0",
"Links": {
"NetworkPorts": [
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM/NetworkPorts/1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM/NetworkPorts/2"
},
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM/NetworkPorts/3"
},
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM/NetworkPorts/4"
}
],
"NetworkPorts@odata.count": 4,
"PCIeDevices": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/3"
}
],
"PCIeDevices@odata.count": 1
}
}
],
"Id": "mLOM",
"Manufacturer": "Intel",
"Model": "NIC-GE-4P-360T-L3",
"Name": "mLOM",
"NetworkPorts": {
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mLOM/NetworkPorts"
},
"Oem": {
"Public": {
"CapableSpeedGbs": "0",
"CardManufacturer": "Intel",
"CardModel": "4*0GE",
"FirmwareVersion": "1.1767.0",
"PartNumber": "0302A3HQ",
"Position": "mLOM",
"SerialNumber": "02A3GKH17B000267",
"TemperatureCelsius": "null",
"SlotNumber":9,
83

<!-- PDF 第 119 页 -->
}
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
【输出说明】
表4-42 查询单个网络适配器资源信息返回值
字段 类型 字段说明
@odata.context 字符串 指定网络适配器资源模型的OData 描述信息
@odata.id 字符串 指定网络适配器资源的访问路径
@odata.type 字符串 指定网络适配器资源的类型
Manufacturer 字符串 指定网络适配器的芯片制造商
Model 字符串 指定网络适配器的型号
Name 字符串 网络适配器资源名称
Id 字符串 网络适配器资源Id
Oem.Public 指定网络适配器自定义信息
CapableSpeedGbs 字符串 规格速率
FirmwareVersion 字符串 指定网络适配器的固件版本
指定网络适配器的网络协议(仅适配部分网卡)：
Ethernet
FC
NetworkTechnology 数组 iSCSI
FCoE
OPA
IB
DeviceLocator 字符串 指定网络适配器的丝印信息
PartNumber 字符串 指定网络适配器的部件号
指定网络适配器的容器
Position 字符串
有"mLOM"，"sLOM"，"Embedded"…等
SerialNumber 字符串 序列号
指定管理资源的状态， 包括：
Status 对象
Health：指定网络适配器资源健康状态
84

<!-- PDF 第 120 页 -->
字段 类型 字段说明
State：指定网络适配器资源使能状态
TemperatureCelsius 字符串 温度
SlotNumber 数值 指定网络适配器的槽位号
指定网络适配器的root port BDF
• G3适配产品：R4900G3、X10000、
RootBDF 字符串
R4300G3、R6700G3、R5300G3产品
• G5全部适配
CardManufacturer 字符串 指定网络适配器的厂商
CardModel 字符串 指定网络适配器的接口类型
Controllers 描述适配器控制器的信息
FirmwarePackageVersion 字符串 固件包版本
Links 指定网络适配器的相关单个对象
NetworkPorts 指定网络适配器的相关网络端口对象集合
【修改记录】
(1) HDM-1.30.09：新增字段：RootBDF(仅R4900G3产品功能实现)，CardManufacturer，Controllers，
Link，NetworkPorts
(2) HDM-1.30.14：字段 RootBDF 删除(除 R4900G3)；字段 Controllers 内容格式{...}修改为
Controller[{...}]；字段 Controllers.PCIeDevices 内容格式{...}修改为 Controller[{...}]；新增字段 Id；
字段删除Oem.Publc.NegotiatedSpeedGTs
(3) HDM-1.30.17：字段RootBDF适配X10000产品；新增字段NetworkTechnology(仅适配部分网
卡)
(4) 仅HDM-1.30.18P5X,B05：字段Controllers.Link名称修改成Controllers.Links
(5) HDM-2.08.00：Manufacturer的内容由制造商，修改成芯片厂商
(6) HDM-2.10.00：新增字段Oem.Publc.DeviceLocator
(7) HDM-2.11.92，HDM-2.25：新增字段Oem.Public.SlotNumber
(8) HDM-2.11.94，HDM-2.25：字段RootBDF新增R4300G3、R6700G3产品支持
(9) HDM-2.17.00：字段删除Oem.public.NIC_id，该字段前期固定返回1
(10) HDM-2.42：字段RootBDF新增R5300G3产品支持
(11) HDM-6.12：补充PartNumber字段说明
### 4.2.20 查询网络端口集合资源信息
【功能描述】
查询网络端口集合资源信息。
85

<!-- PDF 第 121 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Chassis/chassis_id/NetworkAdapters/
networkadapters_id/NetworkPorts
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-43 查询网络端口集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET http://172.16.13.176/redfish/v1/Chassis/1/NetworkAdapters/Embedded/NetworkPorts
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/Embedded/NetworkPorts",
"@odata.type": "#NetworkPortCollection.NetworkPortCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/Embedded/NetworkPorts/1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/Embedded/NetworkPorts/2"
}
],
"Members@odata.count": 2,
"Name": "Network Port Collection"
}
86

<!-- PDF 第 122 页 -->
响应码：
200
【输出说明】
表4-44 网络端口集合资源信息
字段 类型 字段说明
网络端口集合资源模型的
@odata.context 字符串
OData描述信息
@odata.id 字符串 网络端口集合资源的访问路径
@odata.type 字符串 网络端口集合资源的类型
Name 字符串 网络端口集合资源的名称
Members 网络适配器资源列表
@odata.id 字符串 网络端口资源列表
Members@odata.count 数值 网络端口资源数量
【修改记录】
(1) HDM-1.30.09 新增接口
### 4.2.21 查询网络端口单个资源信息
【功能描述】
查询指定服务器机箱的网络端口单个资源信息。
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Chassis/chassis_id/NetworkAdapters/networkadapteras_id/NetworkP
orts/networkport_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-45 查询网络端口单个资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
87

<!-- PDF 第 123 页 -->
参数 参数说明 取值
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
networkport_id 网络端口单个资源ID 由 “查询网络端口集合资源信息”中获取
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Chassis/1/NetworkAdapters/Embedded/NetworkPorts/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#NetworkPort.NetworkPort",
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6/NetworkPorts/4",
"@odata.type": "#NetworkPort.v1_1_0.NetworkPort",
"AssociatedNetworkAddresses": [
"60:0B:03:6F:E3:DE"
],
"Id": "4",
"Name": "4",
"Oem": {
"Public": {
"BDF": "0000:86:00.3",
"PortType": "ElectricalPort",
"AutoNeg": true,
"FullDuplex": true,
"PortMaxSpeed": "10000Mb/s",
"LldpService":{
"LldpEnabled": true,
"WorkMode": "Tx"
}
}
},
"PhysicalPortNumber": "4",
"LinkStatus": "N/A",
"CurrentLinkSpeedMbps": 10000
}
响应码：
200
88

<!-- PDF 第 124 页 -->
【输出说明】
表4-46 查询单个网络端口单个资源信息返回值
字段 类型 字段说明
@odata.context 字符串 网络端口资源模型的OData描述信息
@odata.id 字符串 网络端口资源的访问路径
@odata.type 字符串 网络端口资源的类型
AssociatedNetworkAddresses 数组 网口MAC地址
Id 字符串 网络端口资源ID
Name 字符串 网络端口资源名称
PhysicalPortNumber 字符串 指定网络端口的物理丝印号
端口状态。(仅适配部分网卡)
Up
LinkStatus 字符串
Down
N/A：表示不支持、获取失败(如BIOS重启中，BIOS
关机、NCSI禁用)
CurrentLinkSpeedMbps 数值 端口协商速率，单位Mbs
Oem.Public 自定义属性
指定网络端口的网口类型，包括：
OpticalPort：光口
PortType 字符串
ElectricalPort：电口
N/A：网口类型未知
BDF 字符串 指定网络端口的BDF
指定端口是否自动协商
AutoNeg 布尔 true
false
指定端口是否全双工
FullDuplex 布尔 true
false
PortMaxSpeed 字符串 网络端口规格速率，单位Mb/s 如 10000Mb/s
" "
指定网口的LLDP使能，包括：
true：使能
LldpService.LldpEnabled 布尔
false：禁止
null：不支持LldpService
LLDP工作模式
LldpService.WorkMode 字符串
Tx：发送模式
89

<!-- PDF 第 125 页 -->
【修改记录】
(1) HDM-1.30.09 新增接口
(2) HDM-1.30.11 字段 AssociatedNetworkAddresses 从字符串修改成数组，PhysicalPortNumber
从数值修改成字符串
(3) HDM-1.30.13：新增字段LinkStatus, NegotiateSpeedGTs；仅HBA卡有效
(4) HDM-1.30.17字段LinkStatus新增部分网卡适配
(5) HDM-1.30.21，HDM-2.06.00字段NegotiateSpeedGTs名称修改成NegotiateSpeedGbs
(6) HDM-2.09.00：新增字段AutoNeg，FullDuplex
(7) HDM-2.10.00：新增字段CurrentLinkSpeedMbps，删除原有的非标准字段NegotiateSpeedGbs
(8) HDM-2.11.00：新增字段PortMaxSpeed
(9) HDM-2.11.92：新增字段Oem.Public.LldpService.WorkMode
(10) HDM-2.11.97，HDM-2.19：新增字段Oem.Public.LldpService.LldpEnabled
### 4.2.22 设置网络端口单个资源信息
【功能描述】
设置服务器机箱的网络端口单个资源信息。
【所属权限模块】
常规配置
【命令格式】
PATCH
https://device_ip/redfish/v1/Chassis/chassis_id/NetworkAdapters/networkadapteras_id/NetworkP
orts/networkport_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"Oem": {
"Public": {
"LldpService":{
"LldpEnabled": true,
}
}
}
}
90

<!-- PDF 第 126 页 -->
【参数说明】
表4-47 设置网络端口单个资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
chassis_id 机箱资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
指定网口的LLDP使能，包括：
Oem.Public.LldpService.LldpEnabled 布尔 true：使能
false：禁止
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Chassis/1/NetworkAdapters/Embedded/NetworkPorts/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"Oem": {
"Public": {
"LldpService":{
"LldpEnabled": true,
}
}
}
}
响应码：
200
【输出说明】
{
"@odata.context": "/redfish/v1/$metadata#NetworkPort.NetworkPort",
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/PCIeSlot6/NetworkPorts/4",
"@odata.type": "#NetworkPort.v1_1_0.NetworkPort",
"AssociatedNetworkAddresses": [
"60:0B:03:6F:E3:DE"
],
"Id": "4",
"Name": "4",
91

<!-- PDF 第 127 页 -->
"Oem": {
"Public": {
"BDF": "0000:86:00.3",
"PortType": "ElectricalPort",
"AutoNeg": true,
"FullDuplex": true,
"PortMaxSpeed": "10000Mb/s"
"LldpService":{
"LldpEnabled": true,
"WorkMode": "Tx"
}
}
},
"PhysicalPortNumber": "4",
"LinkStatus": "N/A",
"CurrentLinkSpeedMbps": 10000
}
【修改记录】
(1) HDM-2.11.97，HDM-2.19：接口新增
### 4.2.23 获取存储介质告警水线
【功能描述】
获取存储介质告警阈值水线。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip//redfish/v1/Chassis/chassis_id/Drives/AlarmThreshold
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-48 查询存储介质告警水线参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
chassis_id 机箱资源的ID 当前所有机型取值为1
92

<!-- PDF 第 128 页 -->
【使用实例】
【请求样例】
Drives/AlarmThreshold
GET https://192.168.18.18/redfish/v1/Chassis/1/
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#AlarmThreshold.AlarmThreshold",
"@odata.id": "/redfish/v1/Chassis/1/Drives/AlarmThreshold",
"@odata.type": "#AlarmThresholdService.v1_0_0.AlarmThresholdService",
"BadTrack": {
"AlarmLimit": 32767,
"EnableFlag": false
},
"Life": {
"AlarmLimit": 90,
"EnableFlag": true,
"MajorAlarmLimit": 95
},
"MediaError": {
"MediaErrorCnt": 32767,
"MediaErrorEnableFlag": false
},
"PredFail": {
"PredFailCnt": 255,
"PredFailEnableFlag": false
},
"RevBlock": {
"AlarmLimit": 10,
"EnableFlag": true
},
"UNC": {
"AlarmLimit": 255,
"EnableFlag": false
}
}
【返回值】
表4-49 查询存储介质告警水线返回值
字段 类型 字段说明
@odata.context 字符串 存储介质告警资源模型的OData 描述信息
93

<!-- PDF 第 129 页 -->
字段 类型 字段说明
@odata.id 字符串 存储介质告警资源的访问路径
@odata.type 字符串 存储介质告警资源的类型
BadTrack 硬盘坏道。该字段仅对HDD盘有效。
AlarmLimit 数值 坏道阈值 0~65535
true:开启
EnableFlag 布尔型
false:关闭
硬盘擦写寿命百分比。该字段仅对SSD、NVMe盘有效。
Life
默认使能。AlarmLimit默认为90，MajorAlarmLimit默认为100。
AlarmLimit 数值 擦写轻微告警寿命阈值 0~100
MajorAlarmLimit 数值 擦写严重告警寿命阈值 0~100
true:开启
EnableFlag 布尔型
false:关闭
MediaError Media error。该字段仅对HDD、SSD盘有效。
AlarmLimit 数值 Media error 阈值 0~65535
true:开启
EnableFlag 布尔型
false:关闭
PredFail Pred fail。该字段仅对HDD、SSD盘有效。
AlarmLimit 数值 Pred fail 阈值 0~255；
true:开启
EnableFlag 布尔型
false:关闭
RevBlock 硬盘预留块。该字段仅对SSD盘有效。
AlarmLimit 数值 预留块 阈值 0~100
true:开启
EnableFlag 布尔型
false:关闭
UNC UNC。该字段仅对HDD、SSD盘有效。
AlarmLimit 数值 UNC阈值 0~255
true:开启
EnableFlag 布尔型
false:关闭
【修改记录】
(1) HDM-1.30.09接口新增
94

<!-- PDF 第 130 页 -->
(2) HDM-3.46、HDM-6.02：Life下，新增字段MajorAlarmLimit，用于查询擦写严重告警阈值，原
有AlarmLimit用作擦写轻微告警阈值。Life默认使能。
(3) HDM-6.16：补充应答示例中Life的EnableFlag字段
### 4.2.24 设置存储介质告警水线
【功能描述】
设置存储介质告警水线。
【所属权限模块】
维护诊断
【命令格式】
PATCH https://device_ip/ /redfish/v1/Chassis/1/Drives/AlarmThreshold
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"BadTrack": {
"AlarmLimit": Limit,
"EnableFlag": Flag
},
"Life": {
"AlarmLimit": Limit,
"MajorAlarmLimit": Limit,
"EnableFlag": Flag
},
"MediaError": {
"MediaErrorCnt": Limit,
"MediaErrorEnableFlag": Flag
},
"PredFail": {
"PredFailCnt": Limit,
"PredFailEnableFlag": Flag
},
"RevBlock": {
"AlarmLimit": Limit,
"EnableFlag": Flag
},
"UNC": {
"AlarmLimit": Limit,
"EnableFlag": Flag
}
}
95

<!-- PDF 第 131 页 -->
【参数说明】
表4-50 设置存储介质告警水线参数说明
字段 类型 字段说明
登录设备的IP
device_ip IPv4或IPv6
地址
请求消息的认 由/redfish/v1/SessionService/Sessions创建会话时
TOKEN
证令牌 获得。
请求消息的匹 可通过对相应资源发起GET 操作，从响应头中获取
ifmatch_value
配参数 （对应于“ETag”参数）
BadTrack 硬盘坏道。该字段仅对HDD盘有效。
AlarmLimit 数值 坏道阈值 0~65535
true:开启
EnableFlag 布尔型
false:关闭
硬盘擦写寿命。该字段仅对SSD、NVMe盘有效。
Life
默认使能。AlarmLimit默认为90，MajorAlarmLimit默认为100。
AlarmLimit 数值 擦写轻微告警寿命阈值 0~100
擦写严重告警寿命阈值 0~100，不下发该参数时，默
MajorAlarmLimit 数值
认使用100
true:开启
EnableFlag 布尔型
false:关闭
MediaError Media error。该字段仅对HDD、SSD盘有效。
AlarmLimit 数值 Media error 阈值 0~65535
true:开启
EnableFlag 布尔型
false:关闭
PredFail Pred fail。该字段仅对HDD、SSD盘有效。
AlarmLimit 数值 Pred fail 阈值 0~255
true:开启
EnableFlag 布尔型
false:关闭
RevBlock 硬盘预留块。该字段仅对SSD盘有效。
AlarmLimit 数值 预留块 阈值 0~100
true:开启
EnableFlag 布尔型
false:关闭
UNC UNC。该字段仅对HDD、SSD盘有效。
AlarmLimit 数值 UNC阈值 0~255
96

<!-- PDF 第 132 页 -->
字段 类型 字段说明
true:开启
EnableFlag 布尔型
false:关闭
【使用实例】
【请求样例】
PATCH https://192.168.20.207/redfish/v1/Chassis/1/Drives/AlarmThreshold
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"BadTrack": {
"AlarmLimit": 32767,
"EnableFlag": true
},
"Life": {
"AlarmLimit": 20,
"MajorAlarmLimit": 30,
"EnableFlag": true
},
"MediaError": {
"MediaErrorCnt": 32767,
"MediaErrorEnableFlag": true
},
"PredFail": {
"PredFailCnt": 213,
"PredFailEnableFlag": true
},
"RevBlock": {
"AlarmLimit": 10,
"EnableFlag": true
},
"UNC": {
"AlarmLimit": 177,
"EnableFlag": true
}
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#AlarmThreshold.AlarmThreshold",
"@odata.id": "/redfish/v1/Chassis/1/Drives/AlarmThreshold",
"@odata.type": "#AlarmThresholdService.v1_0_0.AlarmThresholdService",
"BadTrack": {
97

<!-- PDF 第 133 页 -->
"AlarmLimit": 32767,
"EnableFlag": true
},
"Life": {
"AlarmLimit": 20,
"MajorAlarmLimit": 30,
"EnableFlag": true
},
"MediaError": {
"MediaErrorCnt": 32767,
"MediaErrorEnableFlag": true
},
"PredFail": {
"PredFailCnt": 213,
"PredFailEnableFlag": true
},
"RevBlock": {
"AlarmLimit": 10,
"EnableFlag": true
},
"UNC": {
"AlarmLimit": 177,
"EnableFlag": true
}
}
响应码：
200
返回体字段说明同【获取存储介质告警水线】
【输出说明】
返回状态码200，表示操作成功。
【修改记录】
(1) HDM-1.30.09接口新增
(2) HDM-3.46、HDM-6.02：Life下，新增字段MajorAlarmLimit，用于设置擦写严重告警阈值，原
有AlarmLimit用作擦写轻微告警阈值，默认使能擦写寿命告警。Life默认使能。
## 4.3 Systems 资源的操作
### 4.3.1 查询系统集合资源信息
【功能描述】
查询服务器当前系统集合资源信息。
【所属权限模块】
查询模块
98

<!-- PDF 第 134 页 -->
【命令格式】
GET https://device_ip/redfish/v1/Systems
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-51 查询服务器当前系统集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#ComputerSystemCollection.ComputerSystemCollection",
"@odata.id": "/redfish/v1/Systems",
"@odata.type": "#ComputerSystemCollection.ComputerSystemCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
],
"Members@odata.count": 1,
"Name": "Systems Collection"
}
响应码：
200
99

<!-- PDF 第 135 页 -->
【输出说明】
表4-52 查询主机系统集合资源信息返回值
字段 类型 字段说明
@odata.context 字符串 系统集合资源模型的OData 描述信息
@odata.id 字符串 系统集合资源的访问路径
@odata.type 字符串 系统集合资源的类型
Members 系统资源列表
@odata.id 字符串 单个系统资源节点的访问路径
Members@odata.count 数值 系统资源数量
Name 字符串 系统集合资源名称"Systems Collection"
### 4.3.2 查询指定系统资源信息
【功能描述】
查询服务器指定系统资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-53 查询指定系统资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
100

<!-- PDF 第 136 页 -->
GET https://192.168.18.18/redfish/v1/Systems/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#ComputerSystem.ComputerSystem(*)",
"@odata.id": "/redfish/v1/Systems/1",
"@odata.type": "#ComputerSystem.v1_5_0.ComputerSystem",
"Actions": {
"#ComputerSystem.Reset": {
"ResetType@Redfish.AllowableValues": [
"On",
"ForceOff",
"ForceRestart",
"GracefulShutdown"
"Nmi",
"ForcePowerCycle"
],
"target": "/redfish/v1/Systems/1/Actions/ComputerSystem.Reset"
}
},
"AssetTag": "ZB17-01-Unis Huashan 20110228",
"Bios": {
"@odata.id": "/redfish/v1/Systems/1/Bios"
},
"BiosVersion": "2.00.30 V100R001B02D030",
"Boot": {
"BootSourceOverrideEnabled": "Once",
"BootSourceOverrideEnabled@Redfish.AllowableValues": [
"Once",
"Continuous"
],
"BootSourceOverrideMode": "None",
"BootSourceOverrideMode@Redfish.AllowableValues": [
"None",
"Legacy",
"UEFI"
],
"BootSourceOverrideTarget": "None",
"BootSourceOverrideTarget@Redfish.AllowableValues": [
"None",
"Pxe",
"Hdd",
"Cd",
"BiosSetup"
101

<!-- PDF 第 137 页 -->
]
},
"ChassisPartNumber": "0235AQ7",
"Description": "System 1",
"Healthstate": {
"OverallHealth": "Critical",
"board": "OK",
"fans": "OK",
"memory": "OK",
"pcie": "OK",
"power": "OK",
"processor": "OK",
"storage": "Critical",
"temperature": "OK"
},
"HostName": "HDM12315555777745557765",
"Id": "1",
"IndicatorLED": "Off",
"Links": {
"Chassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"ManagedBy": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
},
"LogServices": {
"@odata.id": "/redfish/v1/Systems/1/LogServices"
},
"MaintenanceSerialNumber": "210231A1110000000001",
"Manufacturer": "H3C",
"Memory": {
"@odata.id": "/redfish/v1/Systems/1/Memory"
},
"MemorySummary": {
"Count":5,
"Status":{
"Health":"OK",
"HealthRollup":"OK",
"State":"Enabled"
},
"TotalSystemMemoryGiB": 4
},
"Model": "RS33M2C9S",
102

<!-- PDF 第 138 页 -->
"Name": "Computer System",
"NetworkInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces"
},
"Oem": {
"Public": {
"BiosVendor": "AMI",
"IndependentPowerSupply": false,
"PowerOnStrategy": "RestorePreviousState"
}
},
"PCIeDevices": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/0"
}
],
"PCIeFunctions": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/0/Functions/1"
}
],
"PartNumber": "",
"PowerState": "On",
"ProcessorSummary": {
"Count": 2,
"Model": "Intel(R)?Genuine?processor",
"Status":{
"Health":"OK",
"HealthRollup":"OK",
"State":"Enabled"
},
"TotalCores": 32,
"TotalThreads": 64
},
"Processors": {
"@odata.id": "/redfish/v1/Systems/1/Processors"
},
"SecureBoot": {
"@odata.id": "/redfish/v1/Systems/1/SecureBoot"
},
"SerialNumber": "12315555777745557765",
"Status": {
"Health": "Warning",
"State": "Enabled"
},
"Storage": {
"@odata.id": "/redfish/v1/Systems/1/Storages"
},
103

<!-- PDF 第 139 页 -->
"SystemType": "Physical",
"UUID": "00000000-0000-03e2-b211-d21d7029e12c",
"Uptime_hours": "0",
"kvm": {
"@odata.id": "/redfish/v1/Systems/1/kvm"
}
}
响应码：
200
【输出说明】
表4-54 查询系统指定资源信息返回值
字段 类型 字段说明
@odata.context 字符串 指定系统资源模型的OData 描述信息
@odata.id 字符串 指定系统资源的访问路径
@odata.type 字符串 指定系统资源的类型
Actions Actions指定系统资源可执行的操作
ComputerSystem.Reset 对象 主机重启操作
允许的主机重启操作类型，包括：
"On"：上电
"ForceOff"：强制关机
ResetType@Redfish.AllowableValues 数组 "ForceRestart"：强制重启
"GracefulShutdown"：正常关机
"Nmi"：触发不可屏蔽中断
"ForcePowerCycle"：强制下电再上电
target 字符串 ComputerSystem.Reset系统操作路径
AssetTag 字符串 指定系统资源的资产标签
Bios 对象 Bios资源操作路径
BiosVersion 字符串 BIOS版本信息
Boot 指定系统资源的启动参数
系统启动参数的使能状态， 包括：
BootSourceOverrideEnabled 字符串 Once： 仅生效一次， 即下次重启时生效
Continuous： 永久有效
系统启动参数的使能状态操作， 包括：
BootSourceOverrideEnabled@Redfish.AllowableValues 数组 Once： 仅生效一次， 即下次重启时生效
Continuous： 永久有效
BootSourceOverrideMode 字符串 系统启动模式，包括：
104

<!-- PDF 第 140 页 -->
字段 类型 字段说明
“None”，“Legacy”，“UEFI”
支持的启动模式，包括：
BootSourceOverrideMode@Redfish.AllowableValues 数组
“None”，“Legacy”，“UEFI”
系统启动设备，包括：
BootSourceOverrideTarget 字符串 "None"， "Hdd"， "Pxe"，
"BiosSetup"， "Cd"
Redfish 定义的启动设备，包括：
BootSourceOverrideTarget@Redfish.AllowableValues 数组 "None"， "Hdd"， "Pxe"，
"BiosSetup"， "Cd"
ChassisPartNumber 字符串 服务器套餐名
Healthstate 对象 系统健康状态
Healthstate.OverallHealth 字符串 整体健康状态
存储健康状态，包括存储卡、硬盘、NVMe
Healthstate.storage 字符串
的健康状态
Healthstate.fans 字符串 风扇健康状态
Healthstate.memory 字符串 内存健康状态
Healthstate.pcie 字符串 PCIe卡健康状态
Healthstate.power 字符串 电压健康状态
Healthstate.processor 字符串 处理器健康状态
Healthstate.temperature 字符串 温度传感器健康状态
Healthstate.board 字符串 系统板卡健康状态
Id 字符串 指定系统资源的 ID
UID灯状态：
Lit：常亮；
IndicatorLED 字符串
Off：关闭；
Blinking：闪烁
Links 关联服务资源
Chassis 对象数组 机箱资源节点的访问路径
ManagedBy 对象数组 管理资源资源节点的访问路径
LogServices 对象 日志服务集合资源节点的访问路径
MaintenanceSerialNumber 字符串 生产序列号
105

<!-- PDF 第 141 页 -->
字段 类型 字段说明
Manufacturer 字符串 生产厂商
Memory 对象 内存资源节点的访问路径
Model 字符串 产品型号
Name 字符串 系统资源信息名称
NetworkInterfaces 对象 网络接口资源节点的访问路径
通电开机策略：
Oem.Public.PowerOnStrategy 字符串
TurnOn： 保持上电
RestorePreviousState： 与之前保持一致
StayOff： 保持下电
Oem.Public.BiosVendor 字符串 指定系统资源的BIOS软件厂商
标准PCIe Slot是否支持独立供电，目前
Oem.Public.IndependentPowerSupply 布尔型
就R5300 G3/5支持
PartNumber 字符串 产品部件号
上电状态：
PowerState 字符串 On
Off
Processors 对象 处理器资源节点访问路径
SerialNumber 字符串 产品序列号
SecureBoot资源节点的访问路径【当前
SecureBoot 对象
未实现】
指定系统资源的状态， 包括：
Status 对象 Health：系统资源健康状态
State：系统资源使能状态
Storages 对象 存储资源节点的访问路径
系统类型：
SystemType 字符串 "Physical"
"Virtual"
UUID 字符串 设备的全局唯一标识符
Uptime_hours 字符串 主机上电时间
kvm 对象 KVM资源节点的访问路径
HostName 字符串 指定系统资源的主机名
PCIeDevices 对象 PCIe设备资源节点的访问路径
PCIeFunctions 对象 PCIe功能资源节点的访问路径
106

<!-- PDF 第 142 页 -->
字段 类型 字段说明
MemorySummary.TotalSystemMemoryGiB 数值 统总内存容量，单位GiB
MemorySummary.Status.Health 字符串 系统当前内存的健康状态
MemorySummary.Status.State 字符串 系统当前内存的使能状态
MemorySummary.Status.HealthRollup 字符串 系统当前内存的健康状态
MemorySummary.Count 字符串 系统当前所接内存个数
ProcessorSummary.Count 数值 系统当前所接CPU个数
ProcessorSummary.Status.Health 字符串 系统当前CPU的健康状态
ProcessorSummary.Status.State 字符串 系统当前CPU的使能状态
ProcessorSummary.Status.HealthRollup 字符串 系统当前CPU的健康状态
ProcessorSummary.Model 字符串 系统第一个CPU的型号
ProcessorSummary.TotalCores 数值 系统所有CPU的总核数
ProcessorSummary.TotalThreads 数值 系统所有CPU的总线程数
【修改记录】
(1) HDM-1.11.30启动设备修改："None"， "Hdd"， "Pxe"，"BiosSetup"， "Cd"
(2) HDM-1.30.06 新增字段Oem.Public.PowerOnStrategy
(3) HDM-1.30.07 新增字段SerialNumber
(4) HDM-1.30.09 增 加 字 段 HostName, PCIeDevices, PCIeFunctions, MemorySummary,
ProcessorSummary
(5) HDM-1.30.11 字段Healthstate 增加raid的健康状态显示
(6) HDM-1.30.12 字 段字 段 BootSourceOverrideEnabled 、
BootSourceOverrideEnabled@Redfish.AllowableValues 删 除 Disabled 选 项； 字 段
BootSourceOverrideMode、BootSourceOverrideMode@Redfish.AllowableValues，新增选项
"None"
(7) HDM-1.30.14字段Healthstate 增加pcie、board的健康状态显示
(8) HDM-1.30.15P02新增字段Oem.Public.BiosVendor，未合B03主线，合入B05
(9) HDM-1.30.18SP91 新 增 字 段 ProcessorSummary.{Status.Health,
Status.State,Status.HealthRollup,Model ，
TotalCores,TotalThreads};MemorySummary.{Status.Health,
Status.State,Status.HealthRollup,Count}
(10) (仅)HDM-1.30.18P5x,B05：字段AssetTag、HostName的支持长度修改为1~48
(11) HDM-2.0.07 字段Healthstate 增加HostSystem的健康状态显示
107

<!-- PDF 第 143 页 -->
(12) HDM-2.13.00:参考web优化，重新组织Healthstate的返回值，删除current、disk、volatge、
raid、HostSystem，新增storage
(13) HDM-2.93：新增字段Oem.Public.IndependentPowerSupply
(14) HDM-3.34：新增字段ChassisPartNumber
### 4.3.3 修改指定系统资源属性
【功能描述】
修改指定系统资源属性。
使用说明：
(1) BootSourceOverrideEnabled, BootSourceOverrideMode, BootSourceOverrideTarget三个参数
需要一起下发。
(2) 当设置永久启动时，BootSourceOverrideMode, BootSourceOverrideTarget不能同时为None。
【所属权限模块】
远程控制
【命令格式】
PATCH https://device_ip/redfish/v1/Systems/system_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"AssetTag": "test_123",
"HostName": "123",
"Boot": {
"BootSourceOverrideMode": mode,
"BootSourceOverrideTarget": target
"BootSourceOverrideEnabled": enable
}
}
【参数说明】
表4-55 修改指定系统资源属性选项参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
ifmatch_value 请求消息的匹配参数
可通过对相应资源发起GET 操作，
从响应头中获取（对应于“ETag”
108

<!-- PDF 第 144 页 -->
参数 参数说明 取值
参数）
字符串，长度：1~48
AssetTag 资产标签
null，设置为空
HostName 主机名 字符串，长度：1~63
Boot.BootSourceOverrideMode 下次启动模式 支持： "None"、"UEFI"、"Legacy"
支持：
"None"
"Pxe"
Boot.BootSourceOverrideTarget 下次启动设备 "Hdd"
"Cd"
"BiosSetup"(BootSourceOverrideE
nabled字段为Once时有效)
支持："Once"、 "Continuous"
Boot.BootSourceOverrideEnabled 启动设置有效期 (G3刀箱产品不支持Continuous设
置，G5都支持)
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Systems/system_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"AssetTag": "test_123",
"HostName": "HDM12315555777745557765",
"Boot": {
"BootSourceOverrideMode": "UEFI",
"BootSourceOverrideTarget": "Pxe",
"BootSourceOverrideEnabled": "Once"
}
}
【返回样例】
{
"@odata.context": "/redfish/v1/$metadata#ComputerSystem.ComputerSystem(*)",
"@odata.id": "/redfish/v1/Systems/1",
"@odata.type": "#ComputerSystem.v1_5_0.ComputerSystem",
"Actions": {
"#ComputerSystem.Reset": {
109

<!-- PDF 第 145 页 -->
"ResetType@Redfish.AllowableValues": [
"On",
"ForceOff",
"ForceRestart",
"GracefulShutdown"
"Nmi",
"ForcePowerCycle"
],
"target": "/redfish/v1/Systems/1/Actions/ComputerSystem.Reset"
}
},
"AssetTag": "ZB17-01-Unis Huashan 20110228",
"Bios": {
"@odata.id": "/redfish/v1/Systems/1/Bios"
},
"BiosVersion": "2.00.30 V100R001B02D030",
"Boot": {
"BootSourceOverrideEnabled": "Once",
"BootSourceOverrideEnabled@Redfish.AllowableValues": [
"Once",
"Continuous"
],
"BootSourceOverrideMode": "Legacy",
"BootSourceOverrideMode@Redfish.AllowableValues": [
"None",
"Legacy",
"UEFI"
],
"BootSourceOverrideTarget": "None",
"BootSourceOverrideTarget@Redfish.AllowableValues": [
"None",
"Pxe",
"Hdd",
"Cd",
"BiosSetup"
],
},
"Description": "System 1",
"Healthstate": {
"OverallHealth": "Critical",
"board": "OK",
"fans": "OK",
"memory": "OK",
"pcie": "OK",
"power": "OK",
"processor": "OK",
"storage": "Critical",
"temperature": "OK"
110

<!-- PDF 第 146 页 -->
},
"HostName": "HDM12315555777745557765",
"Id": "1",
"IndicatorLED": "Off",
"Links": {
"Chassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"ManagedBy": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
},
"LogServices": {
"@odata.id": "/redfish/v1/Systems/1/LogServices"
},
"Maintenance serial number": "210231A1110000000001",
"Manufacturer": "H3C",
"Memory": {
"@odata.id": "/redfish/v1/Systems/1/Memory"
},
"MemorySummary": {
"TotalSystemMemoryGiB": 4
},
"Model": "RS33M2C9S",
"Name": "Computer System",
"NetworkInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces"
},
"Oem": {
"Public": {
"PowerOnStrategy": "RestorePreviousState"
}
},
"PCIeDevices": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/0"
}
],
"PCIeFunctions": [
{
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/0/Functions/1"
}
],
"PartNumber": "",
111

<!-- PDF 第 147 页 -->
"PowerState": "On",
"ProcessorSummary": {
"Count": 2
},
"Processors": {
"@odata.id": "/redfish/v1/Systems/1/Processors"
},
"SecureBoot": {
"@odata.id": "/redfish/v1/Systems/1/SecureBoot"
},
"SerialNumber": "12315555777745557765",
"Status": {
"Health": "Warning",
"State": "Enabled"
},
"Storage": {
"@odata.id": "/redfish/v1/Systems/1/Storages"
},
"SystemType": "Physical",
"UUID": "00000000-0000-03e2-b211-d21d7029e12c",
"Uptime_hours": "0",
"kvm": {
"@odata.id": "/redfish/v1/Systems/1/kvm"
}
}
响应码：
200
【输出说明】
输出字段说明同【查询指定系统资源信息】
【修改记录】
(1) HDM-1.30.09接口新增
(2) HDM-1.30.11新增字段BootSourceOverrideEnabled
(3) HDM-1.30.12 字段字段 Boot.BootSourceOverrideEnabled 删除 Disabled 选项；字段
Boot.BootSourceOverrideMode，新增选项"None"
(4) (仅)HDM-1.30.18P5x,B05：字段AssetTag、HostName的支持长度修改为1~48
(5) HDM-2.26：添加限制BootSourceOverrideMode、BootSourceOverrideTarget不能同时为None，
以和web保持一致
(6) HDM-2.97：HostName的支持长度修改为1~63
### 4.3.4 服务器电源操作
【功能描述】
服务器电源进行操作，包括上电、强制下电、正常关机、强制重启等
112

<!-- PDF 第 148 页 -->
【所属权限模块】
电源控制
【命令格式】
POST https://device_ip/redfish/v1/Systems/system_id/Actions/ComputerSystem.Reset
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ResetType": state
}
【参数说明】
表4-56 服务器电源操作参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时获
TOKEN 请求消息的认证令牌
得
system_id 系统资源的ID 当前所有机型取值为1
• On：上电
• ForceOff：强制下电
• GracefulShutdown：正常关机
ResetType 操作类型
• ForceRestart：强制重启
• Nmi：触发不可屏蔽中断
• ForcePowerCycle：强制下电再上电
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Systems/1/Actions/ComputerSystem.Reset
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ResetType": "GracefulShutdown"
}
【应答示例】
响应码：
200
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. SeeExtendedInfo for more information.",
113

<!-- PDF 第 149 页 -->
"@Message.ExtendedInfo": [
{
"@odata.type":"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId":"Base.1.0.Success",
"RelatedProperties": [],
"Message": "SuccessfullyCompleted Request",
"MessageArgs": [],
"Severity": "OK",
"Resolution":"None"
}
]
}
}
【输出说明】
返回状态码200，表示操作成功。
【修改历史】
(1) 仅HDM-1.30.18P5X,B05：返回值新增字段RelatedProperties和MessageArgs
(2) 仅HDM-1.30.18P5X,B05：字段ResetType，新增参数值Nmi和ForcePowerCycle
### 4.3.5 查询CPU列表
【功能描述】
查询CPU列表信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Processors
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-57 查询CPU列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
system_id 系统资源的ID 当前所有机型取值为1
114

<!-- PDF 第 150 页 -->
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#ProcessorCollection.ProcessorCollection",
"@odata.id": "/redfish/v1/Systems/1/Processors",
"@odata.type": "#ProcessorCollection.ProcessorCollection",
"Description": "Collection of processors for this system",
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/Processors/1"
},
{
"@odata.id": "/redfish/v1/Systems/1/Processors/2"
}
],
"Members@odata.count": 2,
"Name": "Processors Collection",
"Oem": {
"Public": {
"CpuUsageRatePercent": 60
}
}
}
返回码
200
【输出说明】
返回状态码200，表示操作成功。
表4-58 查询CPU列表信息返回值
字段 类型 字段说明
@odata.context 字符串 CPU列表资源模型的OData 描述信息
@odata.id 字符串 CPU列表资源的访问路径
@odata.type 字符串 CPU列表资源的类型
Description 字符串 CPU列表资源的描述信息
Members 数组 CPU查询路径
Members@odata.count 数值 CPU个数
Name 字符串 CPU资源信息名称
CPU使用率，范围：0~100（需安装FIST SMS
Oem.Public.CpuUsageRatePercent 数值 才能正确显示使用率）
获取失败返回为null
115

<!-- PDF 第 151 页 -->
【修改记录】
(1) HDM-1.30.07：新增字段Oem.Public.CpuUsageRate(%)
(2) HDM-1.30.09：字段CpuUsageRate(%)名称修改为CpuUsageRatePercent
### 4.3.6 设置CPU占用率警告门限
【功能描述】
设置CPU占用率警告门限。
注：该接口不支持If-Match检查
【所属权限模块】
远程控制
【命令格式】
PATCH https://device_ip/redfish/v1/ Systems/system_id/Processors
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
"Public":{
"UsageAlarmThreshold":value
}
}
}
【参数说明】
表4-59 设置CPU占用率警告门限选项参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
Oem.Public.
数字 CPU使用率告警门限，0~100
UsageAlarmThreshold
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Systems/1/Processors
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
116

<!-- PDF 第 152 页 -->
【请求消息体】
{
"Oem":{
"Public":{
"UsageAlarmThreshold":75
}
}
}
【响应示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Systems/1/Processors",
"Oem": {
"Public": {
"UsageAlarmThreshold": 75
}
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
【修改记录】
(1) HDM-1.30.07 接口新增
(2) HDM-1.30.09 返回码修改成200
### 4.3.7 查询指定CPU信息
【功能描述】
查询指定的CPU信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Processors/cpu_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【参数说明】
表4-60 查询CPU信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
117

<!-- PDF 第 153 页 -->
参数 参数说明 取值
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
system_id 系统资源的ID 当前所有机型取值为1
cpu _id CPU ID 由CPU集合中查询
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Processor.Processor(*)",
"@odata.id": "/redfish/v1/Systems/1/Processors/1",
"@odata.type": "#Processor.v1_3_0.Processor",
"Id": "1",
"InstructionSet": "x86-64",
"Manufacturer": "Intel(R) Corporation",
"MaxSpeedMHz": 3350,
"Model": "Intel(R) Genuine processor",
"Name": "CPU1",
"Oem": {
"Public": {
"L1CacheKiB": 1024,
"L2CacheKiB": 16384,
"L3CacheKiB": 22528,
示例
"SerialNumber": "15-14-15-AD-95-11-69-A4", //Intel
海光示例
"SerialNumber": "66CE9206611F", //
"Temperature": 61,
"FrequencyMHz": 2000
}
},
示例
"Ppin": "15-14-15-AD-95-11-69-A4", //Intel
海光示例
"Ppin": "N/A", //
"ProcessorArchitecture": "x86",
"ProcessorId": {
"IdentificationRegisters": "00-00-00-00-00-00-00-00"
},
"ProcessorType": "CPU",
"Socket": 1,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"TotalCores": 16,
"TotalThreads": 32
}
118

<!-- PDF 第 154 页 -->
【输出说明】
表4-61 查询CPU信息返回值
字段 类型 字段说明
@odata.context 字符串 指定CPU资源模型的OData 描述信息
@odata.id 字符串 指定CPU资源的访问路径
@odata.type 字符串 指定CPU资源的类型
Id 字符串 ID号
InstructionSet 字符串 指令集
Manufacturer 字符串 CPU厂商名称
MaxSpeedMHz 数值 CPU最大频率，(intel:睿频)
Model 字符串 CPU型号
Name 字符串 CPU名称
指定 CPU 资源的类型
ProcessorType 字符串
CPU;GPU;FPGA;DSP;Accelerator;OEM
Socket 数值 指定 CPU 资源的插槽号
Status.Health 字符串 指定CPU资源的健康状态
Status.State 字符串 指定CPU资源的使能状态
TotalCores 数值 总核数
TotalThreads 数值 总线程数
Oem.Public.L1CacheKiB 数值 L1缓存大小
Oem.Public.L2CacheKiB 数值 L2缓存大小
Oem.Public.L3CacheKiB 数值 L3缓存大小
Oem.Public.SerialNumber 字符串 CPU序列号
Oem.Public.Temperature 数值 CPU温度
Oem.Public.FrequencyMHz 数值 CPU基频
Ppin 字符串 Protected Processor Inventory Number
ProcessorArchitecture 字符串 CPU架构
ProcessorId 对象 指定CPU资源的Processor ID信息
119

<!-- PDF 第 155 页 -->
【修改记录】
(1) HDM-1.30.08：增加字段PPIN
(2) HDM-1.30.09：增加字段Oem.Public.Temperature，PPIN字段删除
(3) HDM-1.30.10：增加字段Ppin(但功能暂未实现)
(4) HDM-1.30.11：字段ProcessorArchitecture，返回值"x86"修改成"x86_64"；字段Socket返回类
型从字符串修改成数值；Ppin功能实现
(5) HDM-1.30.13：增加字段Oem.Public.FrequencyMHz;
(6) HDM-1.30.14：字段ProcessorArchitecture，返回值"x86_64"修改成"x86"
(7) HDM-1.30.15P02：新增字段Oem.Public.SerialNumber
(8) HDM-6.13：针对海光CPU刷新SerialNumber与PPIN的示例
### 4.3.8 查询内存列表
【功能描述】
查询内存列表信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Memory
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-62 查询内存列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Memory
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
120

<!-- PDF 第 156 页 -->
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#MemoryCollection.MemoryCollection",
"@odata.id": "/redfish/v1/Systems/1/Memory",
"@odata.type": "#MemoryCollection.MemoryCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/Memory/DIMM110"
},
{
"@odata.id": "/redfish/v1/Systems/1/Memory/DIMM210"
}
],
"Members@odata.count": 2,
"Name": "Memory Collection",
"Oem": {
"Public": {
"PowerWatts": "null"
}
}
}
响应码：
200
【输出说明】
表4-63 查询内存列表信息返回值
字段 类型 字段说明
@odata.context 字符串 内存集合资源模型的OData 描述信息
@odata.id 字符串 内存集合资源的访问路径
@odata.type 字符串 内存集合资源的类型
Members 数组 内存资源列表
Members@odata.count 数值 内存资源数量
Name 字符串 内存集合资源的名称
Oem.Public.PowerWatts 字符串 内存功耗，不支持显示null
### 4.3.9 查询指定内存条信息
【功能描述】
查询指定内存信息。
121

<!-- PDF 第 157 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Memory/memory_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-64 查询内存信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得
system_id 系统资源的ID 当前所有机型取值为1
memory_id 内存ID 由内存集合中查询
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Memory/DIMM110
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Memory.Memory(*)",
"@odata.id": "/redfish/v1/Systems/1/Memory/DIMM110",
"@odata.type": "#Memory.v1_5_0.Memory",
"BaseModuleType": "RDIMM",
"CapacityMiB": 8192,
"DataWidthBits": 0,
"DeviceLocator": "CPU1CH1A1",
"ErrorCorrection": "SingleBitECC",
"Id": "DIMM110",
"IsRankSpareEnabled": false,
"IsSpareDeviceEnabled": false,
"Manufacturer": "Hynix Semiconductor",
"MemoryDeviceType": "DDR4",
122

<!-- PDF 第 158 页 -->
"MemoryLocation": {
"Channel": 1,
"Controller": 0,
"Slot": 0,
"Socket": 1
},
"Name": "DIMM110",
"Oem": {
"Public": {
"Authenticity": "Vendor certified",
"Model": "HMA81GR7AFR8N-VK",
"Technology": "RDIMM",
"VDDQVolt": "1.2 V"
}
},
"OperatingSpeedMhz": 2666,
"PartNumber": "HMA81GR7AFR8N-VK",
"PowerManagementPolicy": {
"PolicyEnabled": false
},
"RankCount": 1,
"SecurityCapabilities": {
"PassphraseCapable": false
},
"SerialNumber": "325C8E63",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
【输出说明】
表4-65 查询内存信息返回值
字段 类型 字段说明
@odata.context 字符串 指定内存资源模型的OData 描述信息
@odata.id 字符串 指定内存资源的访问路径
@odata.type 字符串 指定内存资源的类型
BaseModuleType 字符串 指定内存资源基本模块类型
DeviceLocator 字符串 指定内存丝印
CapacityMiB 数值 指定内存的容量，单位为MiB
123

<!-- PDF 第 159 页 -->
字段 类型 字段说明
DataWidthBits 数值 指定内存资源的数据带宽
ErrorCorrection 字符串 错误纠正，多字节纠正MultiBitECC
Id 字符串 ID号
IsRankSpareEnabled 布尔型 备用Rank使能(未实现，固定false)
IsSpareDeviceEnabled 布尔型 备用设备使能
内存类型，有：
MemoryDeviceType 字符串
DDR3，DDR4，SDRAM…
MemoryLocation.Channel 数值 指定内存资源的通道号
MemoryLocation.Slot 数值 指定内存资源的槽位号(DIMM号)
MemoryLocation.Controller 数值 指定内存资源的控制器编号
MemoryLocation.Socket 数值 指定内存资源所属CPU槽位号
内存认证：
Oem.Public.Authenticity 字符串 Vendor certified：厂家已经过认证
Normal：厂家未经过认证
Oem.Public.Model 字符串 指定内存资源的型号
内存技术：
RDIMM
UDIMM
Oem.Public.Technology 字符串
SODIMM
LRDIMM
NVDIMM
Oem.Public.VDDQVolt 字符串 内存电压值
Name 字符串 名称
OperatingSpeedMhz 数值 指定内存资源的最大速率
PartNumber 字符串 部件号
PowerManagementPolicy.PolicyEnabled 布尔型 电源管理策略使能
RankCount 数值 Rank个数
SecurityCapabilities.PassphraseCapable 布尔型 支持安全加密功能
SerialNumber 字符串 指定内存序列号
Status.Health 字符串 指定内存资源的健康状态
Status.State 字符串 指定内存资源的使能状态
124

<!-- PDF 第 160 页 -->
字段 类型 字段说明
Manufacturer 字符串 厂商名称
【修改记录】
(1) HDM-1.11.29版本使用Manufacturer替代VendorID
(2) HDM-1.30.08增加字段SerialNumber
(3) HDM-1.30.09 增加字段 BaseModuleType、DeviceLocator、Oem.Public.Authenticity，字段
SerialNumber删除
(4) HDM-1.30.10字段DeviceLocator值内容修改，格式如从”A1”修改成”CPU1A1”
(5) HDM-1.30.13字段增加SerialNumber
(6) HDM-1.30.15P02新增字段Oem.Public.Model，合入B05
(7) 仅HDM-1.30.18P5X,B05：字段MemoryLocation.Slot类型由字符串修改成数值
(8) HDM-1.30.19 新增字段MemoryLocation.Controller
(9) HDM-3.35 新增字段DataWidthBits
(10) HDM-6.14.01 内存的容量单位改成MiB
### 4.3.10 查询RAID卡列表
【功能描述】
查询RAID卡列表。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Storages
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-66 查询RAID卡列表参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 Ipv4或Ipv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
125

<!-- PDF 第 161 页 -->
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Storages
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#StorageCollection.StorageCollection",
"@odata.id": "/redfish/v1/Systems/1/Storages",
"@odata.type": "#StorageCollection.StorageCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0"
}
],
"Members@odata.count": 1,
"Name": "Storage Collection"
}
响应码：
200
【输出说明】
表4-67 查询RAID卡列表信息参数说明
字段 类型 字段说明
RAID卡列表资源模型的Odata
@odata.context 字符串
描述信息
@odata.id 字符串 RAID卡列表资源的访问路径
@odata.type 字符串 RAID卡列表资源的类型
Members 数组 RAID卡信息查询路径列表
Members@odata.count 数值 当前存储资源数量
Name 字符串 RAID卡列表资源的名称
【修改记录】
(1) HDM-1.11.27及以前版本路径为https://device_ip/redfish/v1/Systems/system_id/Storage
126

<!-- PDF 第 162 页 -->
### 4.3.11 查询指定RAID卡信息
【功能描述】
查询指定的RAID卡信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Storages/raid_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-68 查询RAID卡信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
raid_id RAID卡ID 由RAID卡集合中查询
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Storage.Storage(*)",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0",
"@odata.type": "#Storage.v1_4_0.Storage",
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront10"
}
],
127

<!-- PDF 第 163 页 -->
"Drives@odata.count": 1,
"Id": "RAIDStorage0",
"Name": "RAIDStorage0",
"StorageControllers": [
{
"@odata.id":
"/redfish/v1/Systems/1/Storages/RAIDStorage0#/StorageControllers/0",
"AssetTag": "RAID-LSI-9361-8i(2G)-1-X",
"CardManufacturer": "Broadcom",
"CardModel": "RAID-LSI-9361-8i(2G)-1-X",
"FirmwareVersion": "4.680.00-8442",
"Manufacturer": "LSI",
"MemberId": "0",
"Model": "RAID-LSI-9361-8i(2G)-1-X",
"Name": "RAID-LSI-9361-8i(2G)-1-X",
"Oem": {
"Public": {
"BBUstate": "Miss",
"ConfigurationVersion": "3.1705.00-0018",
"DDRECCCount": 0,
"ExternalPortCount": null,
"InternalPortCount": 8,
"JBODState": true,
"MaintainPDFailHistory": true,
"MaxStripeSizeBytes": 1048576,
"MinStripeSizeBytes": 65536,
"MemorySizeMiB": 2048,
"Mode": "RAID",
"PackageVersion": "50.1.0-0501",
"PatrolReadConfig": {
"CompletedCounts": 0,
"DelayToStart": "1/12/2021 ; 22:46:29",
"OperationMode": "Auto",
"PeriodOfHours": 3,
"RunningStatus": "Stopped",
"SupportSSD": "Enabled",
"TotalCounts": 64
},
"SASAddress": "null",
"CapacitanceStatus": {
"State": "Enabled",
"Health": "OK"
},
"SupportedRAIDLevels": [
"RAID0",
"RAID1",
"RAID5",
"RAID6",
128

<!-- PDF 第 164 页 -->
"RAID10",
"RAID50",
"RAID60"
]
"TemperatureCelsius": 44,
"VolumeConsistencyCheckConfig": {
"CompletedVolumeCounts": 1,
"DelayToStart": "1/13/2021 ; 0:42:40",
"OperationMode": "Sequential",
"PeriodOfHours": 5,
"RunningStatus": "Stopped",
"TotalVolumeCounts": 1
}
"SmarterCopyBackState": false,
}
},
"SerialNumber": "SK92066892",
"SpeedGbps": 12,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"SupportedDeviceProtocols": [
"SAS"
]
}
],
"StorageControllers@odata.count": 1,
"Oem": {
"Public": {
"AssociatedCard": {
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/3
}
}
}
"Volumes": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes"
}
}
响应码：
200
【输出说明】
表4-69 查询RAID卡信息返回值
字段 类型 字段说明
指定RAID卡资源模型的OData 描述信
@odata.context 字符串
息
129

<!-- PDF 第 165 页 -->
字段 类型 字段说明
@odata.id 字符串 指定RAID卡资源的访问路径
@odata.type 字符串 指定RAID卡资源的类型
Drives 数组 物理盘资源访问集合
Drives@odata.count 数值 物理盘资源数量
Id 字符串 指定存储资源的 ID
Name 字符串 指定存储资源的名称
StorageControllers.Model 字符串 指定RAID卡型号
StorageControllers.AssetTag 字符串 资产标签
StorageControllers.FirmwareVersion 字符串 固件版本
StorageControllers.Manufacturer 字符串 厂商
指定存储控制器的型号，如：
StorageControllers. CardManufacturer 字符串
9460-16i
指定存储控制器的生产厂商，如：
Broadcom
StorageControllers.CardModel 字符串
Microchip
3SNIC
StorageControllers.Name 字符串 RAID卡名称
StorageControllers.Oem.Public.MemorySizeMiB 数值 缓存大小，单位MiB
StorageControllers.Oem.Public.BBUstate 字符串 超级电容状态，不支持显示null
StorageControllers.Oem.Public.JBODState 布尔型 JBOD状态
StorageControllers.Oem.Public.SupportedRAIDL
数组 所支持raid级别
evels
StorageControllers.Oem.Public.PackageVersion 字符串 LSI卡的PackageVersion
控制卡模式：
Non-RAID
RAID
StorageControllers.Oem.Public.Mode 字符串 HBA
Mixed
JBOD
SimpleVolume
AutoVolume
StorageControllers.Oem.Public.ConfigurationVers
字符串 控制卡配置版本
ion
StorageControllers.Oem.Public.SASAddress 字符串 指定存储控制器地址，没有显示null
130

<!-- PDF 第 166 页 -->
字段 类型 字段说明
指定存储控制器电容(BBU)状态，包
括：
• Health：存储控制器健康状态
StorageControllers.Oem.Public.CapacitanceStatu
对象
s • State：存储控制器使能状态：
"Enabled"：设备使能
"Disabled"：不在位
StorageControllers.Oem.Public.AssociatedCard 对象 关联卡路径信息
StorageControllers.Oem.Public.TemperatureCelsi
数值 控制卡温度
us
StorageControllers.SerialNumber 字符串 序列号，没有显示null
StorageControllers.SpeedGbps 数值 接口速率
StorageControllers.Status.Health 字符串 控制器健康状态
StorageControllers.Status.State 字符串 控制器使能状态
StorageControllers.SupportedDeviceProtocols 数组 控制器支持协议
StorageControllers@odata.count 数值 存储控制器管理的驱动器个数
Volumes 字符串 逻辑盘查询路径
指定存储驱动器故障记录功能的使能
StorageControllers.Oem.Public.MaintainPDFailHi
布尔型 状态, 有些卡不支持该功能,需要处理
story
成null
StorageControllers.Oem.Public.CopyBackState 布尔型 指定存储控制器回拷功能使能状态
StorageControllers.Oem.Public.MaxStripeSizeByt
数值 控制器支持最大条带值
es
StorageControllers.Oem.Public.MinStripeSizeByt
数值 控制器支持最小条带值
es
StorageControllers.Oem.Public.DDRECCCount 数值 指定存储控制器内存可纠错错误计数
操作模式
Auto :自动
StorageControllers.Oem.Public.PatrolReadConfig
字符串 Manual：手动
.OperationMode
Disabled: 关闭
不支持时，显示null
StorageControllers.Oem.Public.PatrolReadConfig
PR运行周期
数值
.PeriodOfHours 不支持时，显示null
PR运行状态
StorageControllers.Oem.Public.PatrolReadConfig
Stopped：未开始
字符串
.RunningStatus Ready：即将开始
Active：正在进行
131

<!-- PDF 第 167 页 -->
字段 类型 字段说明
Paused：暂停
Aborted：终止
不支持时，显示null
StorageControllers.Oem.Public.PatrolReadConfig
能够同时进行PR的硬盘总数
数值
.TotalCounts 不支持时，显示null
StorageControllers.Oem.Public.PatrolReadConfig
本次已完成PR的硬盘总数
数值
.CompletedCounts 不支持时，显示null
StorageControllers.Oem.Public.PatrolReadConfig
下次启动的时间
字符串
.DelayToStart 不支持时，显示null
PR是否支持SSD
Enable：支持SSD
StorageControllers.Oem.Public.PatrolReadConfig
字符串 Disable：不支持SSD
.SupportSSD
OnlyMixed：不支持SSD
不支持时，显示null
操作模式
Disable：关闭cc
StorageControllers.Oem.Public.VolumeConsisten Sequential：逻辑盘顺序执行cc
字符串
cyCheckConfig.OperationMode
Concurrent：卡下所有逻辑盘同时执行
cc
不支持时，显示null
StorageControllers.Oem.Public.VolumeConsisten
一致性校验周期
数值
cyCheckConfig.PeriodOfHours 不支持时，显示null
cc运行状态
Stopped：未开始
StorageControllers.Oem.Public.VolumeConsisten
Ready：即将开始
字符串
cyCheckConfig.RunningStatus Active：正在进行
Aborted：终止
不支持时，显示null
StorageControllers.Oem.Public.VolumeConsisten
能够同时进行cc的逻辑盘总数
数值
cyCheckConfig.TotalVolumeCounts 不支持时，显示null
StorageControllers.Oem.Public.VolumeConsisten
已完成cc的逻辑盘总数
数值
cyCheckConfig.CompletedVolumeCounts 不支持时，显示null
下次启动的时间（操作模式为Disable
StorageControllers.Oem.Public.VolumeConsisten 字符串 时不显示）
cyCheckConfig.DelayToStart
不支持时，显示null
StorageControllers.Oem.Public.SmarterCopyBac
布尔型 SMART错误回拷状态
kState
内部端口数量
StorageControllers.Oem.Public.InternalPortCount 数值
不支持时，显示null
132

<!-- PDF 第 168 页 -->
字段 类型 字段说明
StorageControllers.Oem.Public.ExternalPortCoun
外部端口数量
数值
t 不支持时，显示null
【修改记录】
(1) HDM-1.11.27 及 以 前 版 本 路 径 为
https://device_ip/redfish/v1/Systems/system_id/Storage/raid_id
(2) HDM-1.30.09删除字段Link
(3)HDM-1.30.10 ： 新 增 字 段 Model,
StorageControllers.SpeedGbps,StorageControllers.SupportedDeviceProtocols
(4)HDM-1.30.11 字段MemorySize名称修改为MemorySizeMiB，且返回值类型为数值；新增字段
StorageControllers.Oem.Public.SASAddress
(5) 仅HDM-1.30.18P5X版本,B05：StorageControllers.Oem.Public.JBODState类型修改成布尔型
(7) HDM-2.0.03版本：新增字段StorageControllers.Oem.Public.{Mode,ConfigurationVersion}
(8) HDM-2.0.10：新增字段Oem.Public.AssociatedCard
(9) HDM-2.10.00：新增字段StorageControllers.Oem.Public.PackageVersion
(10) HDM-2.11.92：新增字段StorageControllers.Oem.Public.CapacitanceStatus
(11) HDM-2.33：控制卡模式新增JBOD,SimpleVolume,AutoVolume
(12) HDM-2.93: 新 增 字 段
Oem.Public.{DDRECCCount,MaintainPDFailHistory,MaxStripeSizeBytes,MinStripeSizeBytes,
CopyBackState}
(13) HDM-2.93: 新增字段StorageControllers.Oem.Public.TemperatureCelsius
(14) HDM-6.05：新增字段：StorageControllers.Oem.Public.PatrolReadConfig下的OperationMode、
PeriodOfHours、RunningStatus、TotalCounts、CompletedCounts、DelayToStart、SupportSSD；
StorageControllers.Oem.Public. VolumeConsistencyCheckConfig 下 的 OperationMode 、
PeriodOfHours、RunningStatus、TotalVolumeCounts、CompletedVolumeCounts、DelayToStart
(15) HDM-6.06：新增字段：StorageControllers.Oem.Public.SmarterCopyBackState
(16) HDM-6.08 ： 新 增 字 段 ： StorageControllers.Oem.Public.InternalPortCount 、
StorageControllers.Oem.Public.ExternalPortCount
(17) HDM-6.08：新增字段：StorageControllers. CardManufacturer、StorageControllers.CardModel
### 4.3.12 修改指定RAID卡信息
修改指定RAID卡属性
【功能描述】
修改指定RAID卡属性。仅实现LSI 9460-8i，9560-8i卡的相关功能，其他卡不涉及。
说明：因为阵列卡修改策略需要一定时间，所以返回体是未修改前的策略信息。
133

<!-- PDF 第 169 页 -->
【命令格式】
PATCH https://device_ip/redfish/v1/Systems/system_id/Storages/raid_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
：
"StorageControllers" [{
"Oem":{
"Public": {
"VolumeConsistencyCheckConfig": {
"OperationMode": OperationMode,
"PeriodOfHours": PeriodOfHours,
"DelayToStart": DelayToStart
},
"PatrolReadConfig": {
"SupportSSD": SupportSSD,
"OperationMode": OperationMode,
"PeriodOfHours": PeriodOfHours,
"DelayToStart": DelayToStart
},
"CopyBackState":cb_state,
"SmarterCopyBackState":smartcb_state,
"JBODState": jbod_state,
"Mode":"mode",
}
}
}]
}
【所属权限模块】
远程控制
【参数说明】
表4-70 修改指定RAID卡属性参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
raid_id RAID卡ID 由RAID卡集合中查询
VolumeConsistencyCheckConfig.
字符串 操作模式
OperationMode
134

<!-- PDF 第 170 页 -->
Disable：关闭cc
Sequential：逻辑盘顺序执行cc
Concurrent：卡下所有逻辑盘同时执
行cc。
VolumeConsistencyCheckConfig. 一致性校验周期。（单位：小时；可
数值
PeriodOfHours 设置范围1~8640）
VolumeConsistencyCheckConfig. 本次CC推迟多长时间启动（单位：分
数值
DelayToStart 钟；可设置范围0~43200）
PR是否支持SSD
PatrolReadConfig.SupportSSD 字符串 Enable：支持SSD
Disable：不支持SSD
操作模式
Disable：关闭PR。
PatrolReadConfig.OperationMode 字符串
Enable：开启PR。
关闭PR时，不需要附加其他参数
PR运行周期。（单位：小时。整数；
PatrolReadConfig.PeriodOfHours 数值
可设置范围：1~8640）
本次PR推迟多长时间启动（单位：分
PatrolReadConfig.DelayToStart 数值
钟。整数；可设置范围：0~43200）
CopyBackState 布尔型 回拷使能状态
(仅LSI卡MR支持)
true
false
SmarterCopyBackState 布尔型 SMART错误回拷使能状态
(仅LSI卡MR支持)
true
false
JBODState 布尔型 JBOD使能状态
(仅LSI卡MR支持)
true
false
Mode 字符串 存储控制器的模式
RAID
HBA
Mixed
JBOD
【使用实例】
【请求样例】
PATCH https://172.14.33.150/redfish/v1/Systems/1/Storages/RAIDStorage2
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
135

<!-- PDF 第 171 页 -->
If-Match: ifmatch_value
【请求消息体】
{
"StorageControllers":[
{
"Oem":{
"Public":{
"VolumeConsistencyCheckConfig": {
"OperationMode":"Sequential",
"PeriodOfHours":5,
"DelayToStart":0
},
"PatrolReadConfig": {
"SupportSSD":"Enable",
"OperationMode":"Enable",
"PeriodOfHours":3,
"DelayToStart":4
},
"CopyBackState":false,
"SmarterCopyBackState":false,
"JBODState": false,
"Mode":"RAID"
}
}
}
]
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Storage.Storage(*)",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage2",
"@odata.type": "#Storage.v1_4_0.Storage",
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskRear30"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskRear31"
}
],
"Drives@odata.count": 2,
"Id": "RAIDStorage2",
"Name": "RAIDStorage2",
"StorageControllers": [
{
"@odata.id":
"/redfish/v1/Systems/1/Storages/RAIDStorage2#/StorageControllers/2",
"AssetTag": "RAID-LSI-9460-8i(2G)",
136

<!-- PDF 第 172 页 -->
"FirmwareVersion": "5.160.00-3415",
"Manufacturer": "Broadcom",
"MemberId": "2",
"Model": "RAID-LSI-9460-8i(2G)",
"Name": "RAID-LSI-9460-8i(2G)",
"Oem": {
"Public": {
"AssociatedCard": {
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices/2"
},
"BBUstate": "Miss",
"CapacitanceStatus": {
"Health": null,
"State": "Disabled"
},
"ConfigurationVersion": "5.1600.00-0006",
"CopyBackState": true,
"DDRECCCount": 0,
"JBODState": true,
"MaintainPDFailHistory": true,
"MaxStripeSizeBytes": 1048576,
"MemorySizeMiB": 2048,
"MinStripeSizeBytes": 65536,
"Mode": "RAID",
"PackageVersion": "51.16.0-3804",
"PatrolReadConfig": {
"CompletedCounts": 0,
"DelayToStart": "1/12/2021 ; 22:46:29",
"OperationMode": "Auto",
"PeriodOfHours": 3,
"RunningStatus": "Stopped",
"SupportSSD": "Enabled",
"TotalCounts": 64
},
"SASAddress": "500062B20791F080",
"SupportedRAIDLevels": [
"RAID0",
"RAID1",
"RAID5",
"RAID6",
"RAID10",
"RAID50",
"RAID60"
],
"TemperatureCelsius": 61,
"VolumeConsistencyCheckConfig": {
"CompletedVolumeCounts": 1,
"DelayToStart": "1/13/2021 ; 0:42:40",
137

<!-- PDF 第 173 页 -->
"OperationMode": "Sequential",
"PeriodOfHours": 5,
"RunningStatus": "Stopped",
"TotalVolumeCounts": 1
}
}
},
"SerialNumber": "SPB2200215",
"SpeedGbps": 12,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"SupportedDeviceProtocols": [
"SAS"
]
}
],
"StorageControllers@odata.count": 1,
"Volumes": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage2/Volumes"
}
}
【输出说明】
返回状态码200，表示操作成功。返回体同【查询指定RAID卡信息】
说明：因为阵列卡修改策略需要一定时间，所以返回体是未修改前的策略信息。
【修改记录】
(1) HDM-6.05，接口新增
(2) HDM-6.06：增加设置项CopyBackState, SmarterCopyBackState, JBODState, Mode
### 4.3.13 查询逻辑盘列表
【功能描述】
查询逻辑盘列表信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Storages/RAIDStorage_id/Volumes
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
138

<!-- PDF 第 174 页 -->
无
【参数说明】
表4-71 查询逻辑盘列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
RAIDStorage_id RAID卡的ID 数值
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#VolumeCollection.VolumeCollection",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes",
"@odata.type": "#VolumeCollection.VolumeCollection",
"Members": [
{
"@odata.id":
"/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0"
}
],
"Members@odata.count": 1,
"Name": "Volume Collection"
}
响应码：
200
【输出说明】
表4-72 查询逻辑盘列表信息返回值
字段 类型 字段说明
@odata.context 字符串 逻辑盘集合资源模型的OData 描述信息
@odata.id 字符串 逻辑盘集合资源的访问路径
139

<!-- PDF 第 175 页 -->
字段 类型 字段说明
@odata.type 字符串 逻辑盘集合资源的类型
Members 数组 逻辑盘查询路径
Members@odata.count 数值 逻辑盘个数
Name 字符串 逻辑盘集合资源的名称
【修改记录】
(1) HDM-1.11.27 及 以 前 版 本 路 径 为
https://device_ip/redfish/v1/Systems/system_id/Storage/RAIDStorage0/Volumes
### 4.3.14 创建逻辑盘
【功能描述】
创建逻辑盘。
【所属权限模块】
远程控制
【命令格式】
POST https://device_ip/redfish/v1/Systems/system_id/Storages/storage_id/Volumes
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
"Name":name,
"InitState": initstate,
"StripSize":stripsize,
"Level": raid_level,
"SpanNum": spanname,
"NumDrives": num_drives,
"ReadPolicy": read_policy,
"WritePolicy": write_policy,
"IOPolicy": io_policy,
"DriveCache": drive_cache_policy,
"AccessPolicy": access_policy,
"Size": size,
"SizeUnit": unit,
"AccelerationMethod": acceleration,
"PhysicalDiskList":
[{
"group_id":group_id,
140

<!-- PDF 第 176 页 -->
"id":connnection_id
},
...
]
}
}
【支持卡说明】
LSI卡：9361，9440，9460，L460，P5408，H5408
PMC卡：H460，P460，且需支持MCTP
SSSRaid卡：3S520，3S530，3S580，3S585，3S590
【参数说明】
表4-73 创建逻辑盘信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
system_id 系统资源的ID 当前所有机型取值为1
字符串（HDM允许显示最大长度为15，即该字
Name 逻辑盘名称
段长度超过15，超出部分不显示）
初始化类型：
No：不进行初始化
Fast：快速初始化
Full：完全初始化
InitState 初始化类型 云芯卡初始化类型：
Front：前台初始化
Fast：快速初始化
Background：后台初始化
说明：PMC卡当前不支持；
说明：
1、 LSI 9440只支持"64KB"
2、 LSI 9361和LSI 9460支持"64KB"、
"128KB"、"256KB"、"512KB"、"1MB"
StripSize 条带大小
3、 PMC卡支持"16KB"、"32KB"、"64KB"、
"128KB"、"256KB"、"512KB"、"1MB"
4、 云芯卡支持"32KB"、"64KB"、"128KB"、
"256KB"、"512KB"、"1MB"
说明：PMC卡不支持RAID 00；
支持"RAID 0", "RAID 1", "RAID 5", "RAID 6",
Level RAID级别
"RAID 00", "RAID 10", "RAID 50", "RAID 60",
"RAID 1 ADM"(仅支持3个盘),"RAID 10 ADM"
141

<!-- PDF 第 177 页 -->
参数 参数说明 取值
该字段为数值
说明：
PMC卡：
• 当级别为0/1/5/6/10 , "RAID 1
ADM","RAID 10 ADM"时，PMC卡下组
个数为0
• 当级别为50/60时 ，组个数需大于1
SpanNum 组个数
LSI卡：
• 当级别是0/1/5/6，组个数为1
• 当级别为00/10/50/60时，组个数需大于
1
SSSRaid卡：
• 当级别是0/1/5/6/10，组个数为1
• 当级别为50/60时，组个数需大于1
该字段为数值
LSI卡说明：
1、当级别为0时，每个组成员盘数需大于0，
且不能超过当前物理盘个数
2、当级别为1时，每个组成员盘数需大于0的
偶数
3、当级别为5时，每个组成员数需大于2
4、当级别为6时，每个组成员数需大于2
5、当级别为00时，每个组成员盘数需大于0，
且与组个数的乘积在当前物理盘个数范围内
6、当级别为10时，每个组成员盘数需大于0的
偶数，且与组个数的乘积在当前物理盘个数范
NumDrives 每个组成员盘数
围内
7、当级别为50时，每个组成员盘数需大于2，
且与组个数的乘积在当前物理盘个数范围内
8、当级别为60时，每个组成员盘数需大于2，
且与组个数的乘积在当前物理盘个数范围内
PMC卡说明：
PMC：实际成员盘数
SSSRaid卡说明：
1、当Raid级别为50时，成员盘数应为3的倍数,
硬盘数应大于3个
2、当Raid级别为60时，成员盘数应为4的倍数,
硬盘数应大于4个
LSI卡：支持"Write Through", "Write Back",
"Always Write Back"
WritePolicy 写策略 SSSRaid卡：Write Through", "Write Back", "
Write Back Enforce"
说明：PMC卡不支持该字段；
142

<!-- PDF 第 178 页 -->
参数 参数说明 取值
LSI卡：支持"No Read Ahead", "Read Ahead"
ReadPolicy 读策略 SSSRaid卡："No Ahead", "Ahead"
说明：PMC卡不支持该字段；
支持"Direct", "Cached"
IOPolicy Cache策略
说明：PMC卡不支持该字段；
LSI卡：支持"Unchanged", "Enable", "Disable"
DriveCache 物理盘缓存策略 SSSRaid卡："Default", "On", "Off"
说明：PMC卡不支持该字段；
支持"Read/Write", "Read only", "Blocked"
AccessPolicy 访问策略
说明：PMC卡不支持该字段；
说明
1、该字段为数值
2、当填写内容为0，以实际默认最大容量创建
Size 容量数值 逻辑盘（SizeUnit为”MB”时不可用，请搭配
"GB", "TB"或其他单位使用）
3、数值应使用整数，如果使用小数，数值会
被强转为整数
说明
SizeUnit 容量单位 1、 支持"MB", "GB", "TB"
2、 ≥100MB
说明：
该字段类型为字符串；
该字段仅适用于PMC 且固件支持 MCTP的
卡，可选类型为：
AccelerationMethod 加速策略
"Controller Cache"（缺省设置，H460不支持
设置）
"None"
"IO Bypass" (仅适用于SSD)
PhysicalDiskList 创建逻辑盘的物理盘列表
说明
1、 PMC卡不支持该字段；
group_id 创建时物理盘所在的组ID 2、 该字段为数值
3、 LSI卡当级别为00/10/50/60时，多组创建
时，每组的硬盘个数需相等
物理盘ConnectionID，可通过查询指定物理盘
id 物理盘索引ID
信息获取
【使用实例】
【请求样例—— 卡】
LSI
POST https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
143

<!-- PDF 第 179 页 -->
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
"Name":"LogicalDisk0",
"InitState": "No",
"StripSize":"64KB",
"Level":"RAID 0",
"SpanNum": 1,
"NumDrives": 1,
"ReadPolicy": "Read Ahead",
"WritePolicy": "Write Through",
"IOPolicy": "Direct",
"DriveCache": "Disable",
"AccessPolicy": "Blocked",
"Size": 199,
"SizeUnit": "GB",
"PhysicalDiskList":
[{
"group_id":0,
"id":11
}]
}
}
【返回示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "Create volume succesfully. See ExtendedInfo for more information."
}
}
响应码：
200
【请求样例—— 卡】
PMC
POST https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
144

<!-- PDF 第 180 页 -->
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
"Name":"LogicalDisk1",
"StripSize":"32KB",
"Level":"RAID 0",
"SpanNum": 0,
"NumDrives": 1,
"Size": 199,
"SizeUnit": "GB",
：
"AccelerationMethod" "None",
"PhysicalDiskList":
[{
"id":5
}]
}
}
【返回示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "Create volume succesfully. See ExtendedInfo for more information."
}
}
响应码：
200
【请求样例——创建 】
Raid 10 ADM
POST https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
145

<!-- PDF 第 181 页 -->
"Name":"LogicalDisk1",
"StripSize":"32KB",
"Level":"RAID 10 ADM",
"SpanNum": 0,
"NumDrives": 1,
"Size": 199,
"SizeUnit": "GB",
"AccelerationMethod":"None",
"PhysicalDiskList":
[{
"id":0
},
{
"id":1
},
{
"id":2
},
{
"id":3
},
{
"id":4
},
{
"id":5
}]
}
}
【返回示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "Create volume succesfully. See ExtendedInfo for more information."
}
}
响应码：
200
146

<!-- PDF 第 182 页 -->
【输出说明】
返回状态码200，表示操作成功完成。
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
@Message.ExtendedInfo.Message 字符串 ExtendedInfo中详细信息
MessageId 字符串 消息ID
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
【修改记录】
(1) HDM-1.11.28版本新增。
(2) HDM-1.11.32：字段DiskCachePolicy 修改成DriveCache
(3) HDM-1.12.05：新增对PMC卡支持，增加字段AccelerationMethod
(4) HDM-1.30.07：AccelerationMethod字段新增值“IO Bypass”
(5) HDM-1.30.12：增加返回体，返回码修改为200
(6) HDM-1.30.19：PMC卡新增"RAID 1 ADM","RAID 10 ADM"等级支持
(7) HDM-2.38：字段 ReadPolicy、WritePolicy 的取值的值为大写开头，如"Write through"修改成
"Write Through"
(8) HDM-6.02：修正字段为Message
(9) HDM-6.08：补充Size在填写0时，搭配SizeUnit的使用限制说明
(10) HDM-6.09：添加云芯卡在创建逻辑盘中关于初始化类型，条带大小，组个数，每个组成员盘
数，写策略，读策略，物理盘缓存策略字段说明
(11) HDM-3.54、HDM-6.17：字段AccelerationMethod 增加限制说明
### 4.3.15 删除指定逻辑盘
【功能描述】
删除指定逻辑盘。
【所属权限模块】
远程控制
【命令格式】
DELETE
https://device_ip/redfish/v1/Systems/system_id/Storages/storage_id/Volumes/volume_id
147

<!-- PDF 第 183 页 -->
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-74 删除用户信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得
system_id 系统资源的ID 当前所有机型取值为1
storage_id RAID卡所在ID 如：RAIDStorage0
volume_id 逻辑盘编号 如：LogicalDrive0
【使用实例】
【请求样例】
DELETE
https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【返回示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "Delete volume succesfully. See ExtendedInfo for more information."
}
}
148

<!-- PDF 第 184 页 -->
【输出说明】
返回状态码200，表示操作成功完成。
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
@Message.ExtendedInfo.Message 字符串 ExtendedInfo中详细信息
MessageId 字符串 消息ID
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
【修改记录】
(1) HDM-1.11.28版本新增
(2) HDM-1.30.09响应码由204改为201
(3) HDM-1.30.12 增加返回体，返回码修改为200
(4) HDM-6.02：修正字段为Message
### 4.3.16 查询指定逻辑盘信息
【功能描述】
查询指定的逻辑盘信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Storages/storage_id/Volumes/logical_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-75 查询指定逻辑盘信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
149

<!-- PDF 第 185 页 -->
参数 参数说明 取值
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
storage_id 存储资源的 ID 由RAID卡列表中查询
logical_id 逻辑盘 ID 由逻辑盘集合中查询
【使用实例】
【请求样例】
GET
https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例 】 卡返回体
1 PBSI PMC
{
"@odata.context": "/redfish/v1/$metadata#Volume.Volume(*)",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0",
"@odata.type": "#Volume.v1_0_3.Volume",
"CapacityBytes": 3837295591424,
"Encrypted": false,
"Id": "LogicalDrive0",
"Links": {
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront3"
}
]
Drives@odata.count:2
},
"Name": "",
"Oem": {
"Public": {
"RaidControllerID": 0,
"VolumeRaidLevel": "RAID0"
}
},
"Status": {
150

<!-- PDF 第 186 页 -->
"Health": "OK",
"State": "Enabled"
}
}
【应答示例 】 卡返回体
2 MCTP PMC
{
"@odata.context": "/redfish/v1/$metadata#Volume.Volume(*)",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0",
"@odata.type": "#Volume.v1_0_3.Volume",
"CapacityBytes": 3840594149376,
"Encrypted": false,
"Id": "LogicalDrive0",
"Links": {
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront3"
}
]
},
"Name": "Logical Drive 1",
"Oem": {
"Public": {
"AccelerationMethod": "IO Bypass",
"BootDevice": "None",
"BootEnable": false,
"OptimumIOSizeBytes": 262144,
"RaidControllerID": 0,
"VolumeRaidLevel": "RAID0"
}
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
【应答示例 】 卡返回体
2 LSI
{
"@odata.context": "/redfish/v1/$metadata#Volume.Volume(*)",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0",
"@odata.type": "#Volume.v1_0_3.Volume",
"CapacityBytes": 10737418240,
"Encrypted": false,
151

<!-- PDF 第 187 页 -->
"Id": "LogicalDrive0",
"Links": {
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront3"
}
]
},
"Name": "l1",
"Oem": {
"Public": {
"AccessPolicy": "Read/Write",
"BootEnable": false,
"DriveCache": "Unchanged",
"IOPolicy": "Direct",
"NumDrivePerSpan": 2,
"OptimumIOSizeBytes": 65536,
"RaidControllerID": 0,
"ReadPolicy": "No Read Ahead",
"SpanNumber": 1,
"VolumeRaidLevel": "RAID0",
"WritePolicy": "Write Through"
"DefaultReadPolicy": "ReadAhead",
"DefaultWritePolicy": "WriteBackWithBBU",
"DefaultCachePolicy": "DirectIO",
"CurrentCachePolicy": "DirectIO",
"BGIEnable": true,
"SSDCachecadeVolume": false,
"ConsistencyCheck": false,
"SSDCachingEnable": null,
}
},
"RedundantType": "NonRedundant",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
152

<!-- PDF 第 188 页 -->
【输出说明】
表4-76 查询逻辑盘信息返回值
字段 类型 字段说明
@odata.context 字符串 指定逻辑盘资源模型的OData 描述信息
@odata.id 字符串 指定逻辑盘资源的访问路径
@odata.type 字符串 指定逻辑盘资源的类型
CapacityBytes 数值 逻辑盘容量，单位Bytes
Encrypted 布尔型 是否加密
Id 字符串 逻辑盘ID
Links.Drives 字符串 逻辑盘下成员盘资源路径
Links.Drives@odata.count 数值 逻辑盘下物理盘个数
Name 字符串 逻辑盘名称
Oem.Public 指定逻辑盘自定义信息
访问策略
AccessPolicy 字符串 支持"Read/Write", "Read only", "Blocked"
说明：PMC卡不支持该字段；
BootDevice 字符串 启动盘类型
支持"None","Primary", "Secondary",
" Primary and Secondary "
说明：LSI卡不支持该字段
BootEnable 布尔型 是否是启动盘
物理盘缓存策略
LSI：支持"Unchanged", "Enable", "Disable"
DriveCache 字符串
SSSRaid："Default", "On", "Off"
说明：PMC卡不支持该字段；
Cache策略
IOPolicy 字符串 支持"Direct", "Cached"
说明：PMC卡不支持该字段；
组中成员盘个数
NumDrivePerSpan 数值
说明：PMC卡不支持该字段
RaidControllerID 数值 逻辑盘所属控制器的 ID
读策略
ReadPolicy 字符串 LSI：支持"No Read Ahead", "Read Ahead"
SSSRaid："No Ahead", "Ahead"
153

<!-- PDF 第 189 页 -->
字段 类型 字段说明
说明：PMC卡不支持该字段；
SpanNumber 数值 逻辑盘包含的组个数
RAID 级别：
说明：PMC卡不支持RAID00；
VolumeRaidLevel 字符串
支持"RAID0", "RAID1", "RAID5", "RAID6",
"RAID00", "RAID10", "RAID50", "RAID60"
写策略
LSI卡：支持"Write Through", "Write Back",
"Always Write Back"
WritePolicy 字符串
SSSRaid："Write Through", "Write Back", "Write
Back Enforce"
说明：PMC卡不支持该字段；
逻辑盘默认的读策略
DefaultReadPolicy 字符串 NoReadAhead
ReadAhead
逻辑盘默认的写策略
WriteThrough
DefaultWritePolicy 字符串
WriteBack
Always Writeack
逻辑盘默认的Cache策略
DefaultCachePolicy 字符串 CachedIO
DirectIO
CurrentCachePolicy 字符串 逻辑盘当前Cache策略
BGIEnable 布尔 后台初始化使能状态
是否为CacheCade逻辑盘
SSDCachecadeVolume 布尔
（目前获取不到，写死null）
ConsistencyCheck 布尔 一致性检查功能的启用状态
是否可使用CacheCade逻辑盘
SSDCachingEnable 布尔
（目前获取不到，写死null）
条带大小
说明：
LSI 9440只支持"64KB"
LSI 9361和LSI 9460支持"64KB"、"128KB"、
OptimumIOSizeBytes 数值 "256KB"、"512KB"、"1MB"
PMC卡支持"16KB"、"32KB"、"64KB"、"128KB"、
"256KB"、"512KB"、"1MB"
16384, -- 16KB
32768, -- 32KB
65536, -- 64KB
154

<!-- PDF 第 190 页 -->
字段 类型 字段说明
131072, -- 128KB
262144, -- 256KB
524288, -- 512KB
1048576, -- 1MB
加速策略，该字段仅PMC卡有效，可选类型为：
"Controller Cache",
AccelerationMethod 字符串
"None"
"IO Bypass"(仅适用于SSD)
Status.Health 字符串 逻辑盘健康状态
Status.State 字符串 逻辑盘使能状态
逻辑盘的冗余类型 ,冗余类型与raid级别对应
RawDevice
NonRedundant(raid0, raid00)
RedundantType 字符串 Mirrored(raid1)
StripedWithParity(raid5, raid6)
SpannedMirrors(raid10)
SpannedStripesWithParity(raid50, raid60)
【修改记录】
(1) HDM-1.11.27 及 以 前 版 本 路 径 为
https://device_ip/redfish/v1/Systems/system_id/Storage/RAIDStorage0/Volumes/logical_id
(2) HDM-1.11.29：增加字段BootDrive
(3) HDM-1.11.31：字段BootDrive修改成BootEnable，DiskCachePolicy 修改成DriveCache
(4) HDM-1.30.06 ：增加字段NumDrivePerSpan, SpanNumber
(5) HDM-1.30.09 ：修改字段BootEnable为布尔型，增加字段Oem.Public.OptimumIOSizeBytes
(6) HDM-1.30.10：增加字段Oem.Public.AccelerationMethod
(7) HDM-1.30.11：字段OptimumIOSizeBytes返回值类型从字符串修改成数值
(8) HDM-2.11.92,HDM-2.25：VolumeRaidLevel，取值由"RAID x"修改成"RAIDx"，即删除空格; 新
增字段Links.Drives@odata.count
(9) HDM-2.93 ： 新 增 字 段 RedundantType ，
Oem.Public.{DefaultReadPolicy,DefaultWritePolicy,DefaultCachePolicy,CurrentCachePolicy,BGI
Enable,SSDCachecadeVolume,ConsistencyCheck,SSDCachingEnable}
(10) HDM-6.09：添加云芯卡关于逻辑盘中物理盘缓存策略，读策略，写策略字段的说明
(11) HDM-6.16：增加字段BootDevice
155

<!-- PDF 第 191 页 -->
### 4.3.17 修改指定逻辑盘属性
【功能描述】
修改指定逻辑盘的属性。PMC卡仅支持启动盘设置。
说明：因为阵列卡修改策略需要一定时间，所以返回体是未修改前的策略信息。
【命令格式】
PATCH https://device_ip/redfish/v1/Systems/system_id/Storages/storage_id/Volumes/logical_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
"Public": {
"WritePolicy": read_policy,
"ReadPolicy": write_policy ,
"AccessPolicy":access_policy,
"DriveCache":drive_cache
}
}
}
【所属权限模块】
远程控制
【参数说明】
表4-77 修改逻辑盘信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
storage_id 存储资源的 ID 由RAID卡列表中查询
logical_id 逻辑盘 ID 由逻辑盘集合中查询
支持"Write Through", "Write Back",
WritePolicy 写策略 "Always Write Back"
说明：PMC卡不支持该字段；
支持"No Read Ahead", "Read
ReadPolicy 读策略 Ahead"
说明：PMC卡不支持该字段；
AccessPolicy 访问策略 访问策略
156

<!-- PDF 第 192 页 -->
参数 参数说明 取值
支持"Read/Write", "ReadOnly",
"Blocked"
说明：PMC卡不支持该字段；
物理盘缓存策略
支持"Unchanged", "Enable",
DriveCache 物理盘缓存策略
"Disable"
说明：PMC卡不支持该字段；
启动盘模式
支持"Primary", "Secondary",
" Primary and Secondary "
BootDevice 启动盘设置模式 说明：LSI卡不支持该字段
PMC卡设置BootEnable为true时，需
要同时设置BootDevice才能设置启动
盘生效
逻辑盘设置启动盘
BootEnable 逻辑盘设置启动盘
支持false或true
【使用实例】
【请求样例】
PATCH
https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】LSI卡请求体
{
"Oem":{
"Public": {
"WritePolicy": "Write Through",
"ReadPolicy": "Read Ahead",
"AccessPolicy":"ReadOnly",
"DriveCache":"Unchanged"
}
}
}
【应答示例】 卡返回体
LSI
{
"@odata.context": "/redfish/v1/$metadata#Volume.Volume(*)",
"@odata.etag": "W/\"1598299739\"",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0",
"@odata.type": "#Volume.v1_0_3.Volume",
"CapacityBytes": 8000046628864,
"Encrypted": false,
"Id": "LogicalDrive0",
157

<!-- PDF 第 193 页 -->
"Links": {
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront7"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront8"
}
]
},
"Name": "111",
"Oem": {
"Public": {
"AccessPolicy": "Read/Write",
"BootEnable": true,
"DriveCache": "Unchanged",
"IOPolicy": "Direct",
"NumDrivePerSpan": 2,
"OptimumIOSizeBytes": 262144,
"RaidControllerID": 0,
"ReadPolicy": "No Read Ahead",
"SpanNumber": 1,
"VolumeRaidLevel": "RAID 1",
"WritePolicy": "Write Back"
}
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
【请求消息体】 卡请求体
PMC MCTP
{
"Oem":{
"Public": {
"BootDevice":"Primary"
"BootEnable":true
}
}
}
【应答示例】 返回体：
PMC MCTP
{
"@odata.context": "/redfish/v1/$metadata#Volume.Volume(*)",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive2",
"@odata.type": "#Volume.v1_0_3.Volume",
"CapacityBytes": 960138838016,
"Encrypted": false,
"Id": "LogicalDrive2",
158

<!-- PDF 第 194 页 -->
"Links": {
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront22"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/DiskFront23"
}
],
"Drives@odata.count": 2
},
"Name": "PMC3",
"Oem": {
"Public": {
"AccelerationMethod": "Controller Cache",
"BGIEnable": null,
"BootDevice": " Primary ",
"BootEnable": true,
"ConsistencyCheck": null,
"NumDrivePerSpan": null,
"OptimumIOSizeBytes": 262144,
"RaidControllerID": 0,
"SSDCachecadeVolume": null,
"SSDCachingEnable": null,
"VolumeRaidLevel": "RAID0"
}
},
"RedundantType": "NonRedundant",
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
【输出说明】
返回状态码200，表示操作成功。返回体同【查询指定逻辑盘信息】
说明：因为阵列卡修改策略需要一定时间，所以返回体是未修改前的策略信息。
【修改记录】
(1)HDM-2.33：接口新增
(2)HDM-2.38：字段ReadPolicy、WritePolicy的取值的值为大写开头，如"Write through"修改成"Write
Through"
(3)HDM-6.06：新增AccessPolicy和DriveCache属性设置
(4)HDM-6.16：新增PMC MCTP卡逻辑盘属性设置，新增BootEnable和BootDevice字段属性设
置
159

<!-- PDF 第 195 页 -->
### 4.3.18 查询BIOS选项列表
【功能描述】
查询BIOS选项信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Bios
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-78 查询BIOS选项列表说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例1】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Bios
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@Redfish.Copyright": "Copyright 2017 Distributed Management Task Force, Inc. (DMTF). All
rights reserved.",
"@Redfish.Settings": {
"@odata.type": "Settings.v1_0_4.Settings",
"SettingsObject": {
"@odata.id": "/redfish/v1/Systems/1/Bios/Settings"
}
},
"@odata.context": "/redfish/v1/$metadata#Bios.Bios",
"@odata.id": "/redfish/v1/Systems/1/Bios",
160

<!-- PDF 第 196 页 -->
"@odata.type": "#Bios.v1_0_3.Bios",
"Actions": {
"#Bios.ChangePassword": {
"target": "/redfish/v1/Systems/1/Bios/Actions/Bios.ChangePassword"
},
"#Bios.ResetBios": {
"ResetType@Redfish.AllowableValues": [
"Reset"
],
"target": "/redfish/v1/Systems/1/Bios/Actions/Bios.ResetBios"
}
},
"AttributeRegistry": "BiosAttributeRegistry0ACLC.0.42.0",
"Attributes": {
…
},
"Description": "BIOS Configuration Current Settings",
"Id": "Bios",
"Name": "BIOS Configuration Current Settings"
}
响应码：
200
【使用实例2】
可使用curl工具，将本接口返回的json格式内容，导出到指定文件。
如示例中，可导出到bios.json文件。
[root@localhost test]# curl -k -X GET -H
"X-Auth-Token:oKaC4f9YeGAiydbTLsqtPuhmngO7rYaW4NxHg6unV5c=" "https://192.168.34.218/red
fish/v1/Systems/1/Bios" -o bios.json
【输出说明】
表4-79 查询BIOS选项列表返回值
字段 类型 字段说明
SettingsObject 配置BIOS属性
@odata.id 字符串 配置BIOS属性的访问路径
BIOS 资源模型的 OData描述信
@odata.context 字符串
息
@odata.id 字符串 BIOS 资源的访问路径
@odata.type 字符串 BIOS 资源的类型
AttributeRegistry 字符串 BIOS 属性注册资源 ID
Actions Redfish 允许的指定 BIOS 资源可执行操作
161

<!-- PDF 第 197 页 -->
字段 类型 字段说明
Bios.ResetBios 对象 恢复 BIOS 项默认配置
恢复BIOS项默认值可选择值
ResetType@Redfish.AllowableValues 数组
"Reset"
target 字符串 恢复BIOS属性默认值的路径
Bios.ChangePassword 对象 修改BIOS密码
target 字符串 修改BIOS 密码的路径
支持修改的BIOS选项及对应的参
Attributes 对象 数可查看第五章BIOS选项参数及
说明
Description 字符串 BIOS选项列表资源描述信息
Id 字符串 BIOS选项列表资源Id
Name 字符串 BIOS选项列表资源名称
【修改记录】
(1) HDM-1.30.09 修改字段SD为Settings，同时SD保留
(2) HDM-2.16.00 返回字段Description与Name显示内容修改
(3) 添加使用示例2，可将回复内容，导出到指定json文件中
### 4.3.19 查询待生效的BIOS选项信息
【功能描述】
查询待生效的BIOS选项信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Bios/Settings
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-80 查询待生效的BIOS选项信息说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
162

<!-- PDF 第 198 页 -->
参数 参数说明 取值
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Bios/Settings
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Bios.Bios",
"@odata.id": "/redfish/v1/Systems/1/Bios/Settings",
"@odata.type": "#Bios.v1_0_1.Bios",
"AttributeRegistry": "BiosAttributeRegistry0ACLC.0.33.0",
"Attributes": {
"BootOrder1": "Hard Disk",
"BootOrder2": "Network",
"BootOrder3": "CD/DVD",
"BootOrder4": "Other Device"
},
"Description": "BIOS Configuration Pending Settings",
"Id": "Settings",
"Name": "BIOS Configuration Pending Settings"
}
响应码：
200
【输出说明】
表4-81 查询待生效的BIOS选项信息返回值
字段 类型 字段说明
@odata.context 字符串 BIOS 资源模型的 OData描述信息
@odata.id 字符串 BIOS 资源的访问路径
@odata.type 字符串 BIOS 资源的类型
AttributeRegistry 字符串 BIOS 属性注册资源 ID
Attributes 对象 待生效的BIOS选项信息
163

<!-- PDF 第 199 页 -->
字段 类型 字段说明
Description 字符串 待生效的BIOS选项列表资源描述信息
Id 字符串 待生效的BIOS选项列表资源Id
Name 字符串 待生效的BIOS选项列表资源名称
【修改记录】
(1) HDM-1.30.09 修改字段SD为Settings，同时SD保留
(2) HDM-1.30.10 名称修改，原有名称“查询下次启动设备”
(3) HDM-1.30.11字段删除"BootSourceOverrideMode","BootSourceOverrideTarget"
(4) HDM-2.16.00 返回字段Description与Name显示内容修改
### 4.3.20 设置指定的BIOS选项
【功能描述】
修改指定的BIOS选项。
【所属权限模块】
远程控制
【命令格式】
PATCH https://device_ip/redfish/v1/Systems/system_id/Bios/Settings
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"Attributes": {
"BootOrder1": BootOrder1,
"BootOrder2": BootOrder2,
"BootOrder3": BootOrder3,
"BootOrder4": BootOrder4
}
}
【参数说明】
表4-82 设置指定BIOS选项参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
164

<!-- PDF 第 200 页 -->
参数 参数说明 取值
system_id 系统资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，
ifmatch_value 请求消息的匹配参数 从响应头中获取（对应于“ETag”
参数）
支持修改的BIOS选项及对应的参数
可查看第五章BIOS选项参数及说明
Attributes 指定要设置的BIOS选项 说明：关于永久启动项：
• 4个启动项需要同时下发
• 下发不同启动项的值要唯一
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Systems/1/Bios/Settings
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"Attributes": {
"BootOrder1": "Hard Disk",
"BootOrder2": "Network",
"BootOrder3": "CD/DVD",
"BootOrder4": "Other Device"
}
}
【返回示例】
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/Bios/Settings/$entity",
"@odata.id": "/redfish/v1/Systems/1/Bios/Settings",
"@odata.type": "#Bios.v1_0_0.Bios",
"AttributeRegistry": "BiosAttributeRegistry.1.0.1",
"Attributes": {
"BootOrder1": "Hard Disk",
"BootOrder2": "Network",
"BootOrder3": "CD/DVD",
"BootOrder4": "Other Device"
},
"Description": "BIOS Configuration Pending Settings",
"Id": "Settings",
"Name": "BIOS Configuration Pending Settings"
}
响应码：
200
165

<!-- PDF 第 201 页 -->
【输出说明】
返回状态码200，表示操作成功。
返回字段说明同“查询待生效的BIOS选项信息”。
【修改记录】
(1) HDM-1.30.09 修改字段SD为Settings，修改响应码，增加响应体，同时SD保留
(2) HDM-1.30.11字段删除"BootSourceOverrideMode","BootSourceOverrideTarget";
(3) G5产品，BIOS选项中BootOption#1~4修改成 BootOrder1~4
(4) HDM-2.17.00：设置启动项时4个启动项需要同时下发
### 4.3.21 修改BIOS密码
【功能描述】
修改BIOS密码。
注：该接口不支持If-Match检查。修改密码后，BIOS需重启1~2次生效，请勿在重启过程中进行
服务器操作，以避免出现密码不生效等情况。
【所属权限模块】
远程控制
【命令格式】
PATCH https://device_ip/redfish/v1/Systems/system_id/Bios/Actions/Bios.ChangePassword
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"UserName":name,
"Password":password
}
【参数说明】
表4-83 设置BIOS密码参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
UserName 指定要设置用户名称 支持“Admin”、“User”
BIOS密码设置需符合以下要求：
Password 字符串  密码长度为8～20个字符，仅
支持字母、数字、空格和特殊
166

<!-- PDF 第 202 页 -->
参数 参数说明 取值
字 符
`~!@#$%^&*()_+-=[]\{}|;':",./<
>?，区分大小写；
 至少包含大写字母、小写字母
和数字中的两种字符；
 至少包含一个空格或特殊字
符。
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Systems/1/Bios/Actions/Bios.ChangePassword
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"UserName":"User",
"Password":"Password@_"
}
【返回示例】
空
响应码：
204
【输出说明】
返回状态码204，表示操作成功。
【修改记录】
(1) HDM-1.30.09 新增密码复杂度检查，与BIOS界面保持一致
### 4.3.22 恢复BIOS属性默认值
【功能描述】
恢复BIOS属性默认值
【所属权限模块】
远程控制
【命令格式】
POST https://device_ip/redfish/v1/Systems/system_id/Bios/Actions/Bios.ResetBios
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ResetType": "Reset"
167

<!-- PDF 第 203 页 -->
}
【参数说明】
表4-84 恢复BIOS属性默认值参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
ResetType 恢复默认值名称 “Reset”
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Systems/1/Bios/Actions/Bios.ResetBios
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ResetType": "Reset"
}
【返回示例】
空
响应码：
204
【输出说明】
返回状态码204，表示操作成功。
### 4.3.23 创建KVM资源信息
【功能描述】
创建KVM资源信息。
【所属权限模块】
远程控制
【命令格式】
POST https://device_ip/redfish/v1/Systems/system_id/kvm
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
168

<!-- PDF 第 204 页 -->
{
}
【参数说明】
表4-85 创建KVM资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例1】
【请求样例】
POST https://192.168.18.18/redfish/v1/Systems/1/kvm
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadataSystems/1",
"@odata.id": "/redfish/v1/Systems/1/kvm",
"@odata.type": "#ComputerSystemCollection.ComputerSystemCollection",
"H5_KVM_Authority": {
"@odata.id": "/redfish/v1/Systems/1/kvm/doo64Mgdr3bd6Ph5"
}
}
【输出说明】
表4-86 查询H5 KVM资源信息返回值
字段 类型 字段说明
@odata.context 字符串 KVM资源模型的OData 描述信息
@odata.id 字符串 KVM资源的访问路径
@odata.type 字符串 KVM资源的类型
KVM免加密资源访问路径
使用说明：
H5_KVM_Authority 对象
http://+路径中表明是H5 KVM非加密，
https://+路径表明是H5 KVM加密
169

<!-- PDF 第 205 页 -->
【使用实例2】
【示例目的】
使用 获取的 资源信息进行免密登录
redfish kvm
【使用方法】
使用【应答示例 】中获取的 资源访问路径，在浏览中登录
1 H5 KVM
https://192.168.18.18/redfish/v1/Systems/1/kvm/doo64Mgdr3bd6Ph5
即可获取对访问服务器进行 的远程控制。
H5 KVM
【修改记录】
(1) HDM-1.30.09接口功能不可用
(2) HDM-1.30.11接口功能恢复
(3) HDM-2.13.00操作由GET修改成POST，同时请求体由空修改成{}
### 4.3.24 查询事件日志服务集合资源信息
【功能描述】
查询服务器当前事件日志服务集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/LogServices
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-87 查询事件日志服务集合资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/LogServices
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
170

<!-- PDF 第 206 页 -->
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogServiceCollection.LogServiceCollection",
"@odata.id": "/redfish/v1/Systems/1/LogServices",
"@odata.type": "#LogServiceCollection.LogServiceCollection",
"Description": "Collection of log services for this system",
"Members": [
"/redfish/v1/Systems/1/LogServices/Log1"
],
"Members@odata.count": 1,
"Name": "Log Services Collection"
}
响应码：
200
【输出说明】
表4-88 查询事件日志服务集合资源信息返回值
字段 类型 字段说明
事件日志服务集合资源模型的 OData描述信
@odata.context 字符串
息
@odata.id 字符串 事件日志服务集合资源的访问路径
@odata.type 字符串 事件日志服务集合资源的类型
Name 字符串 事件日志服务集合资源的名称
Members@odata.count 数字 当前事件日志服务资源数量
Members 事件日志服务资源列表
【修改记录】
(1) HDM-1.30.06 接口新增
### 4.3.25 查询指定事件日志服务集合资源信息
【功能描述】
查询服务器当前事件日志服务资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/LogServices/LogService_id
【请求头】
171

<!-- PDF 第 207 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-89 查询指定事件日志服务资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/LogServices/Log1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogService.LogService(DateTimeLocalOffset,Id,
Name,ServiceEnabled,MaxNumberOfRecords,DateTime,OverWritePolicy,OverWritePolicy@Redfish.Al
lowableValues,Entries)",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1",
"@odata.type": "#LogService.v1_1_0.LogService",
"Actions": {
"#LogService.ClearLog": {
"ClearType@Redfish.AllowableValues": [
" "
],
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/LogService.ClearLog"
}
},
"DateTime": "2019-11-04T08:20:22+08:00",
"DateTimeLocalOffset": "UTC+08:00",
"Entries": {
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries"
},
"Id": "Log1",
"MaxNumberOfRecords": 3639,
"Name": "System Service Log",
172

<!-- PDF 第 208 页 -->
"OverWritePolicy": "WrapsWhenFull",
"OverWritePolicy@Redfish.AllowableValues": [
"Unknown",
"WrapsWhenFull",
"NeverOverWrites"
],
"ServiceEnabled": true,
}
响应码：
200
【输出说明】
表4-90 查询指定事件日志服务集合资源信息返回值
字段 类型 字段说明
指定事件日志服务资源模型的 OData描述
@odata.context 字符串
信息
@odata.id 字符串 指定事件日志服务资源的访问路径
@odata.type 字符串 指定事件日志服务资源的类型
Id 字符串 指定事件日志服务资源的ID
Name 字符串 指定事件日志服务资源的名称
指定事件日志服务资源的最大可记录事件
MaxNumberOfRecord 数字
日志条数
指定事件日志服务资源的覆盖策略：
Unknown
OverWritePolicy 字符串
WrapsWhenFull
NeverOverWrites
OverWritePolicy@Redfish.AllowableValue 数组 覆盖策略允许值列表
DateTime 字符串 指定事件日志服务资源的系统时间
DateTimeLocalOffset 字符串 指定事件日志服务资源的时区
指定事件日志服务资源的启用状态
ServiceEnabled 字符串 true
false
Actions #LogService.ClearLog 对象 清空事件日志操作
target 字符串 Action操作路径
Entries 对象 事件日志集合资源的访问路径
【修改记录】
(1) HDM-1.30.06接口新增
173

<!-- PDF 第 209 页 -->
(2) HDM-1.30.10字段DateTimeLocalOffset显示从"UTC"修改成"UTC+08:00"的格式
### 4.3.26 查询事件日志集合资源信息
【功能描述】
查询服务器当前事件日志集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/LogServices/LogService_id/Entries
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-91 查询事件日志集合资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例1】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/LogServices/Log1/Entries
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogEntryCollection.LogEntryCollection",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries",
"@odata.type": "#LogEntryCollection.LogEntryCollection",
"Description": "Collection of entries for this log service",
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1716"
},
174

<!-- PDF 第 210 页 -->
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1715"
},
…
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/3"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/2"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1"
}
],
"Members@odata.count": 1716,
"Members@odata.nextLink": "/redfish/v1/Systems/1/LogServices/Log1/Entries?$skip=50",
"Name": "Log Service Entries Collection"
}
响应码：
200
【使用实例2】
查询第10~20条事件日志，并展开显示日志内容
【请求样例】
GET
https://192.168.18.18/redfish/v1/Systems/1/LogServices/Log1/Entries?$skip=10&$top=10&$ex
pand=*
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogEntryCollection.LogEntryCollection",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries",
"@odata.type": "#LogEntryCollection.LogEntryCollection",
"Description": "Collection of entries for this log service",
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1875",
"Created": "2021-06-05T06:30:20+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1875",
"Level": "Info",
"Message": "Drive Presence",
175

<!-- PDF 第 211 页 -->
"MessageArgs": [
"1"
],
"Name": "Log Entry 1875",
"SensorName": "Disk_F3_Status",
"SensorType": "Drive Slot (Bay)",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1874",
"Created": "2021-06-05T06:30:20+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1874",
"Level": "Info",
"Message": "Drive Presence",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1874",
"SensorName": "Disk_F2_Status",
"SensorType": "Drive Slot (Bay)",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1873",
"Created": "2021-06-05T06:30:20+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1873",
"Level": "Info",
"Message": "Drive Presence",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1873",
"SensorName": "Disk_F1_Status",
"SensorType": "Drive Slot (Bay)",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1872",
"Created": "2021-06-05T06:30:20+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
176

<!-- PDF 第 212 页 -->
"Id": "1872",
"Level": "Info",
"Message": "Drive Presence",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1872",
"SensorName": "Disk_F0_Status",
"SensorType": "Drive Slot (Bay)",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1871",
"Created": "2021-06-05T06:30:18+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1871",
"Level": "Info",
"Message": "Processor Presence detected",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1871",
"SensorName": "CPU4_Status",
"SensorType": "Processor",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1870",
"Created": "2021-06-05T06:30:18+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1870",
"Level": "Info",
"Message": "Processor Presence detected",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1870",
"SensorName": "CPU3_Status",
"SensorType": "Processor",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1869",
"Created": "2021-06-05T06:30:18+08:00",
177

<!-- PDF 第 213 页 -->
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1869",
"Level": "Info",
"Message": "Processor Presence detected",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1869",
"SensorName": "CPU2_Status",
"SensorType": "Processor",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1868",
"Created": "2021-06-05T06:30:18+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1868",
"Level": "Info",
"Message": "Processor Presence detected",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1868",
"SensorName": "CPU1_Status",
"SensorType": "Processor",
"Severity": "OK"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1867",
"Created": "2021-06-05T06:30:09+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1867",
"Level": "Info",
"Message": "S0 / G0 \"working\"",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1867",
"SensorName": "ACPI_State",
"SensorType": "System ACPI Power State",
"Severity": "OK"
},
178

<!-- PDF 第 214 页 -->
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1866",
"Created": "2021-06-05T06:30:06+08:00",
"Description": "System Event Log",
"EntryCode": "Asserted",
"EntryType": "Event",
"Id": "1866",
"Level": "Info",
"Message": "Transition to Running",
"MessageArgs": [
"1"
],
"Name": "Log Entry 1866",
"SensorName": "FAN4_D_R_Status",
"SensorType": "Fan",
"Severity": "OK"
}
],
"Members@odata.count": 1885,
"Name": "Log Service Entries Collection"
}
【输出说明】
表4-92 查询事件日志集合资源返回值
字段 类型 字段说明
@odata.context 字符串 事件日志集合资源模型的 OData描述信息
@odata.id 字符串 事件日志集合资源的访问路径
@odata.type 字符串 事件日志集合资源的类型
Name 字符串 事件日志集合资源的名称
Members@odata.count 数字 当前事件日志资源数量
Members@odata.nextLink 字符串 用于分页展示的路径(默认是全部展示)
Members 事件日志资源列表
【修改记录】
(1) HDM-1.30.06 接口新增
### 4.3.27 查询事件日志资源信息
【功能描述】
查询服务器当前事件日志资源信息。
179

<!-- PDF 第 215 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https:
//device_ip/redfish/v1/Systems/system_id/LogServices/LogService_id/Entries/Entry_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-93 查询事件日志资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/LogServices/Log1/Entries/29
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogEntry.LogEntry(EntryCode,Level,Id,SensorTy
pe,Name,MessageArgs,Message,EntryType,Description,Severity,SensorName,Created)",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/29",
"@odata.type": "#LogEntry.v1_3_0.LogEntry",
"Created": "2019-11-04T07:39:56+08:00",
"Description": "System Event Log",
"Severity": "OK",
"EntryCode": "Asserted",
"EntryType": "Event",
"EventTimestamp": "2019-11-04T07:39:56+08:00",
"Id": "29",
"Level": "Info",
"Message": "Drive presence",
180

<!-- PDF 第 216 页 -->
"MessageArgs": [
"1"
],
"Name": "Log Entry 29",
"SensorName": "HDD_F05_Status",
"SensorType": "Drive Slot (Bay)"
}
响应码：
200
【输出说明】
表4-94 查询事件日志资源返回值
字段 类型 字段说明
@odata.context 字符串 事件日志资源模型的 OData描述信息
@odata.id 字符串 事件日志资源的访问路径
@odata.type 字符串 事件日志资源的类型
Name 字符串 事件日志资源的名称
Description 字符串 事件日志资源描述信息
严重性，Redfish支持的严重级别包括：
Severity 字符串
OK、 Warning、Critical
自定义安全级别：
Info
Level 字符串 Minor
Major
Critical
Created 字符串 事件日志创建时间
事件日志类型：
Event
EntryType 字符串
SEL
Oem
EventTimestamp 字符串 事件产生时间
Message 字符串 事件日志描述信息
Id 字符串 事件ID
Asserted：触发
EntryCode 字符串
Deasserted ：解除
MessageArgs 数组 消息参数
SensorName 字符串 传感器名称
181

<!-- PDF 第 217 页 -->
字段 类型 字段说明
SensorType 字符串 传感器类型
【修改记录】
(1) HDM-1.30.06接口新增
(2) HDM-2.16.00字段Id类型修改成字符串，EntryCode取值修改成Asserted, Deasserted
(3) HDM-2.52字段新增EventTimestamp
### 4.3.28 清空事件日志信息
【功能描述】
清空事件日志信息。
【所属权限模块】
常规配置
【命令格式】
POST https://device_ip/redfish/v1/Systems/system_id/LogServices/LogService_id/Actions/
LogService.ClearLog
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
}
【参数说明】
表4-95 清空事件日志参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Systems/1/LogServices/Log1/Actions/LogService.ClearLog
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
182

<!-- PDF 第 218 页 -->
【请求消息体】
{
}
【应答示例】
{
"eroor": {
"@Message.ExtendedInfo": [
{
"@Message.ExtendedInfo": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageArgs": "[]",
"MessageId": "Base.1.0.Success",
"RelatedProperties": "[]",
"Resolution": "None",
"Severity": "OK"
}
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
【修改记录】
(1) HDM-1.30.06 接口新增
(2) HDM-1.30.09 修改响应码为200，增加响应体
(3) HDM-2.25 模块权限修改成常规配置
### 4.3.29 查询GPU信息
【功能描述】
查询GPU信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/GPU
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
183

<!-- PDF 第 219 页 -->
无
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET http://172.16.13.176/redfish/v1/Systems/1/GPU
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Systems/1/GPU",
"Description": "Get GPU info for this system",
"GPUMaxNum":8,
"Healthstate": {
"OverallHealth": "Critical"
},
"GPU": [
{
"FirmwareVersion": "88.00.1A.00.03",
"ID": "0x1",
"Manufacture": "NVIDIA",
"Model": "Tesla V100-PCIE-16GB",
"Name": "Tesla V100-PCIE-16GB",
"PartNumber": "1DB4-893-A1",
"PowerConsumedWatts": 0,
"SerialNumber": "0323617020478",
"SlotNum": 2,
燧原 特有字段，非燧原 不回显
"HBMTemperature": 45, // GPU GPU
燧原 特有字段，非燧原 不回显
"DriverVersion": V1.2, // GPU GPU
燧原 特有字段，非燧原 不回显
"ECCEnable": Enable, // GPU GPU
燧原 特有字段，非燧原 不回显
"GCUVoltage": 1.203, // GPU GPU
燧原 特有字段，非燧原 不回显
"HBMVoltage": 1.0, // GPU GPU
"Status": {
"Health": "OK",
"State": "Enable"
184

<!-- PDF 第 220 页 -->
},
"TemperatureCelsius": 50
}
],
"Members@odata.count": 1,
"Oem":{
"Public":{
"PowerControl": [
{
"PowerLimit": {
"CorrectionInMs": 30000,
"LimitException": "HardPowerOff",
"LimitInWatts": 2000,
"PowerLimitEnable": true,
},
"PowerMetrics": {
"MaxConsumedWatts": 4000,
"MinConsumedWatts": 1000
}
}
]
}
}
响应码：
200
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定系统资源模型的OData 描述信息
@odata.id 字符串 指定系统资源的访问路径
Description 字符串 接口功能描述
GPU.FirmwareVersion 字符串 固件版本
GPU.ID 字符串 GPU编号
GPU.Manufacture 字符串 厂商名称
GPU.Model 字符串 产品型号
GPU.Name 字符串 产品名称
GPU.PartNumber 字符串 部件号
GPU.PowerConsumedWatts 数值 功率；当功率为0时需要在OS下安装驱动
GPU.SerialNumber 字符串 序列号
GPU.SlotNum 数值 槽位号
185

<!-- PDF 第 221 页 -->
字段 类型 字段说明
DriverVersion 字符串 驱动版本号（仅燧原GPU支持）
ECCEnable 布尔型 ECC使能状态（仅燧原GPU支持）
GCUVoltage 数值 GCU电压（仅燧原GPU支持），单位：V
HBMVoltage 数值 HBM电压（仅燧原GPU支持），单位：V
HBM芯片温感值（仅燧原GPU支持），
HBMTemperature 数值
单位：摄氏度
GPU.Status.Health 字符串 健康状态
GPU.Status.State 字符串 在位状态
GPU.TemperatureCelsius 数值 温度，单位：摄氏度
Members@odata.count 数值 GPU数量
PowerControl.PowerLimit.CorrectionInMs 数值 功率封顶调整的时间，时间ms
功率封顶失效动作：
PowerControl.PowerLimit.LimitException 字符串 "NoAction"：无操作
"HardPowerOff "：关机
PowerControl.PowerLimit.LimitInWatts 数值 功率封顶值
PowerControl.PowerLimit.PowerLimitEnable 布尔型 功率封顶使能
PowerControl.PowerMetrics.MaxConsumedWatts 数值 功率封顶的最大值
PowerControl.PowerMetrics.MinConsumedWatts 数值 功率封顶的最小值
最大GPU数量(5300 Gpu板支持的数量,
GPUMaxNum 数值
其余slotnum数量)
OverallHealth 字符串 GPU总体健康状态
【修改记录】
(1) HDM-1.30.09接口新增
(2) HDM-2.33字段新增Oem.Public.PowerControl
(3) HDM-2.93：新增字段GPUMaxNum,Healthstate.OverallHealth
(4) HDM-3.26：新增字段DriverVersion,ECCEnable,GCUVoltage,HBMVoltage
(5) HDM-3.35：更正“燧原GPU”描述
(6) HDM-3.39.01 新增字段 HBMTemperature
186

<!-- PDF 第 222 页 -->
### 4.3.30 设置GPU信息
【功能描述】
设置GPU功率封顶。
支持机型：R5500 G5。
【所属权限模块】
电源控制
【命令格式】
PATCH https://device_ip/redfish/v1/Systems/system_id/GPU
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Oem":{
"Public":{
"PowerControl":[
{
"PowerLimit":{
"LimitInWatts":2000,
"LimitException":"NoAction"
}
}
]
}
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
system_id 系统资源的ID 当前所有机型取值为1
功率封顶失效动作：
PowerControl.PowerLi
字符串 "NoAction"：无操作
mit.LimitException
"HardPowerOff "：关机
PowerControl.PowerLi
数值 功率封顶值, 范围1000~4000W；
mit.LimitInWatts
187

<!-- PDF 第 223 页 -->
参数 参数说明 取值
设置1000~4000W会直接开启功率封顶；null 的表
明是 关闭功率封顶，且封顶值和失效动作维持上一
次状态
【使用实例】
【请求样例】
PATCH http://172.16.13.176/redfish/v1/Systems/1/GPU
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
开启并设置 功率封顶参数
// GPU
{
"Oem":{
"Public":{
"PowerControl":[
{
"PowerLimit":{
"LimitInWatts":2000,
"LimitException":"NoAction"
}
}
]
}
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Systems/1/GPU",
"Description": "Get GPU info for this system",
"GPU": [
{
"FirmwareVersion": "88.00.1A.00.03",
"ID": "0x1",
"Manufacture": "NVIDIA",
"Model": "Tesla V100-PCIE-16GB",
"Name": "Tesla V100-PCIE-16GB",
"PartNumber": "1DB4-893-A1",
"PowerConsumedWatts": 0,
"SerialNumber": "0323617020478",
"SlotNum": 2,
"Status": {
188

<!-- PDF 第 224 页 -->
"Health": "OK",
"State": "Enable"
},
"TemperatureCelsius": 50
}
],
"Members@odata.count": 1,
"Oem":{
"Public":{
"PowerControl": [
{
"PowerLimit": {
"CorrectionInMs": 30000,
"LimitException": "HardPowerOff",
"LimitInWatts": 2000,
"PowerLimitEnable": true,
},
"PowerMetrics": {
"MaxConsumedWatts": 4000,
"MinConsumedWatts": 1000
}
}
]
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
返回参数说明同【查询GPU信息】
【修改记录】
(1) HDM-2.33 字段新增Oem.Public.PowerControl
### 4.3.31 查询主机资源监控信息
【功能描述】
查询主机资源监控信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Systems/system_id/Oem/Public/PerformanceMonitoring
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
189

<!-- PDF 第 225 页 -->
【请求消息体】
无
【参数说明】
表4-96 查询主机资源监控信息参数说明
1 参数 1 参数说明 1 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#PerformanceMonitoring.PerformanceMonitoring",
"@odata.id": "/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring",
"@odata.type": "#PerformanceMonitoring.v1_0_0.PerformanceMonitoring",
"DriveHistoryUsageRate": {
"@odata.id":
"/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring/DriveHistoryUsageRate"
},
"MemoryHistoryUsageRate": {
"@odata.id":
"/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring/MemoryHistoryUsageRate"
},
}
响应码：
200
【输出说明】
表4-97 查询主机资源监控信息返回值
1 字段 1 类型 1 字段说明
@odata.context 字符串 主机资源监控资源模型的OData 描述信息
@odata.id 字符串 主机资源监控资源的访问路径
190

<!-- PDF 第 226 页 -->
1 字段 1 类型 1 字段说明
@odata.type 字符串 主机资源监控资源的类型
MemoryHistoryUsageRate 对象 内存占用率资源访问路径
DriveHistoryUsageRate 对象 磁盘占用率资源访问路径
【修改记录】
(1) HDM-6.01 接口新增
### 4.3.32 查询内存占用率资源信息
【功能描述】
查询内存占用率资源信息。
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Systems/system_id/Oem/Public/PerformanceMonitoring/Memory
HistoryUsageRate
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
无
【参数说明】
表4-98 查询内存占用率资源信息参数说明
2 参数 2 参数说明 2 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET
https://192.168.18.18/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring/MemoryHistoryU
sageRate
【请求头】
191

<!-- PDF 第 227 页 -->
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#MemoryHistoryUsageRate.MemoryHistoryUsageRate",
"@odata.id":
"/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring/MemoryHistoryUsageRate",
"@odata.type": "#MemoryHistoryUsageRate.v1_0_0.MemoryHistoryUsageRate",
"HistoricalUsageRate": [
{
"Time": "2023-05-24T05:55:05+08:00",
"UsageRatePercents": 0
}
]
}
响应码：
200
【输出说明】
表4-99 查询内存占用率资源信息返回值
1 字段 1 类型 1 字段说明
内存历史占用率资源模型的OData 描述
@odata.context 字符串
信息
@odata.id 字符串 内存历史占用率资源的访问路径
@odata.type 字符串 内存历史占用率资源的类型
HistoricalUsageRate 数组 历史数据
HistoricalUsageRate.UsageRatePercents 数值 数据产生时的使用率
HistoricalUsageRate.Time 字符串 数据产生时的时间
【修改记录】
(1) HDM-6.01 接口新增
(2) HDM-6.09 修正数据描述为“数据产生时”的信息
### 4.3.33 查询磁盘占用率资源信息
【功能描述】
查询磁盘占用率资源信息。
192

<!-- PDF 第 228 页 -->
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Systems/system_id/Oem/Public/PerformanceMonitoring/Drive
HistoryUsageRate
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
无
【参数说明】
表4-100 查询磁盘占用率资源信息参数说明
3 参数 3 参数说明 3 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
system_id 系统资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET
https://192.168.18.18/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring/DriveHistoryUs
ageRate
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#DriveHistoryUsageRate.DriveHistoryUsageRate",
"@odata.id":
"/redfish/v1/Systems/1/Oem/Public/PerformanceMonitoring/DriveHistoryUsageRate",
"@odata.type": "#DriveHistoryUsageRate.v1_0_0.DriveHistoryUsageRate",
"HistoricalUsageRate": [
{
"Time": "2021-01-26T04:49:30-03:00",
"TotalCapacityMB": 47897200,
"UsageRatePercents": 4.04,
"UsedCapacityGB": 1934608
193

<!-- PDF 第 229 页 -->
}
]
}
响应码：
200
【输出说明】
表4-101 查询磁盘占用率资源信息返回值
1 字段 1 类型 1 字段说明
磁盘历史占用率资源模型的OData 描述
@odata.context 字符串
信息
@odata.id 字符串 磁盘历史占用率资源的访问路径
@odata.type 字符串 磁盘历史占用率资源的类型
HistoricalUsageRate 数组 历史数据
HistoricalUsageRate.UsageRatePercents 数值 数据产生时的使用率
HistoricalUsageRate.TotalCapacityMB 数值 数据产生时的分区总容量
（数据产生时的分区已使用容量）暂不关
HistoricalUsageRate.UsedCapacityGB 数值
注该字段
HistoricalUsageRate.Time 字符串 数据产生时的时间
【修改记录】
(1) HDM-6.01 接口新增
(2) HDM-6.09 修正数据描述为“数据产生时”的信息
### 4.3.34 清除指定RAID卡下物理盘Foreign状态
【功能描述】
清除指定RAID卡下物理盘Foreign状态
【所属权限模块】
远程控制
【命令格式】
POST
device_ip system_id raid_id
https:// /redfish/v1/Systems/ /Storages/ /Actions/Oem/Public/Stora
ge.ClearForeignConfiguration
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
194

<!-- PDF 第 230 页 -->
{
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
system_id 系统资源的ID 当前所有机型取值为1
raid_id RAID卡ID 由RAID卡集合中查询
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Actions/Oem/Public/Stor
age.ClearForeignConfiguration
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
{
}
【应答示例】
{
"@Message.ExtendedInfo": [
{
"@odata.type": "#Message.v1_1_1.Message",
"Message": "Successfully Completed Request",
"MessageArgs": [],
"MessageId": "Base.1.8.1.Success",
"Severity": "OK",
"Resolution": "None"
}
],
"Oem": {
"Public": {
"CompletionCode": 0,
"Description": "Success"
}
}
}
响应码：200
195

<!-- PDF 第 231 页 -->
【输出说明】
字段 类型 字段说明
@Message.ExtendedInfo 错误消息扩展信息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性，Redfish支持的严重级别，包括： OK、
Severity 字符串
Warning、Critical
Resolution 字符串 解决建议
【修改记录】
(1) HDM-6.06：接口新增
### 4.3.35 清除指定RAID卡的所有配置
【功能描述】
清除指定RAID的默认配置
【所属权限模块】
远程控制
【命令格式】
POST
https://device_ip/redfish/v1/Systems/system_id/Storages/raid_id/Actions/Oem/Public/Storag
e.ClearConfiguration
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
{
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
196

<!-- PDF 第 232 页 -->
system_id 系统资源的ID 当前所有机型取值为1
raid_id RAID卡ID 由RAID卡集合中查询
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Systems/1/Storages/RAIDStorage0/Actions/Oem/Public/Stor
age.ClearConfiguration
【请求头】
X-Auth-Token:TOKEN
Content-Type:application/json
【请求消息体】
{
}
【应答示例】
{
"@Message.ExtendedInfo": [
{
"@odata.type": "#Message.v1_1_1.Message",
"Message": "Successfully Completed Request",
"MessageArgs": [],
"MessageId": "Base.1.8.1.Success",
"Severity": "OK",
"Resolution": "None"
}
],
"Oem": {
"Public": {
"CompletionCode": 0,
"Description": "Success"
}
}
}
响应码：200
【输出说明】
字段 类型 字段说明
@Message.ExtendedInfo 错误消息扩展信息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
Message 字符串 详细信息
MessageArgs 数组 信息参数
197

<!-- PDF 第 233 页 -->
严重性，Redfish支持的严重级别，包括： OK、
Severity 字符串
Warning、Critical
Resolution 字符串 解决建议
【修改记录】
(1) HDM-6.06：接口新增
## 4.4 Managers 资源的操作
### 4.4.1 查询管理集合资源
【功能描述】
查询服务器当前管理集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-102 查询管理资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#ManagerCollection.ManagerCollection",
198

<!-- PDF 第 234 页 -->
"@odata.id": "/redfish/v1/Managers",
"@odata.type": "#ManagerCollection.ManagerCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
],
"Members@odata.count": 1,
"Name": "Manager Collection"
}
响应码：
200
【输出说明】
表4-103 查询管理资源信息返回值
字段 类型 字段说明
管理集合资源模型的OData 描述信
@odata.context 字符串
息
@odata.id 字符串 管理集合资源的访问路径
@odata.type 字符串 管理集合资源的类型
Members 管理资源列表
@odata.id 字符串 管理资源节点的访问路径
Members@odata.count 数值 当前管理资源数量
Name 字符串 管理集合资源的名称
### 4.4.2 查询指定管理资源信息
【功能描述】
查询服务器指定管理资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
199

<!-- PDF 第 235 页 -->
【参数说明】
表4-104 查询指定管理资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Manager.Manager(*)",
"@odata.id": "/redfish/v1/Managers/1",
"@odata.type": "#Manager.v1_4_0.Manager",
"Actions": {
"#Manager.Reset": {
"ResetType@Redfish.AllowableValues": [
"ForceRestart"
],
"target": "/redfish/v1/Managers/1/Actions/Manager.Reset"
},
"#Manager.RollBack": {
"RollBackType@Redfish.AllowableValues": [
" "
],
"target": "/redfish/v1/Managers/1/Actions/Manager.RollBack"
}
},
"CommandShell": {
"ConnectTypesSupported": [
"SSH"
],
"MaxConcurrentSessions": 3,
"ServiceEnabled": true
},
"DateTime": "2020-12-03T19:46:32-08:00",
"DateTimeLocalOffset": "UTC-08:00",
200

<!-- PDF 第 236 页 -->
"Description": "BMC",
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces"
},
"FirmwareVersion": "2.17 HDM V100R001B05D020_DEBUG",
"GraphicalConsole": {
"ConnectTypesSupported": [
"KVMIP"
],
"MaxConcurrentSessions": 4,
"ServiceEnabled": true
},
"Id": "1",
"KvmService": {
"@odata.id": "/redfish/v1/Managers/1/KvmService"
},
"Links": {
"ManagerForChassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"ManagerForServers": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
]
},
"LogServices": {
"@odata.id": "/redfish/v1/Managers/1/LogServices"
},
"ManagerType": "BMC",
"Model": "HDM",
"Name": "Manager",
"NetworkProtocol": {
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol"
},
"NtpService": {
"@odata.id": "/redfish/v1/Managers/1/NtpService"
},
"Oem": {
"Public": {
"FirmwareVendor": "AMI",
"LanguageSet": "EN, CN"
}
},
"SerialConsole": {
"ConnectTypesSupported": [
201

<!-- PDF 第 237 页 -->
"SSH"
],
"MaxConcurrentSessions": 3,
"ServiceEnabled": true
},
"SerialInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/SerialInterfaces"
},
"ServiceEntryPointUUID": "acc120aa-307b-03d7-e611-b6cf70fd67de",
"SmtpService": {
"@odata.id": "/redfish/v1/Managers/1/SmtpService"
},
"LldpService": {
"@odata.id": "/redfish/v1/Managers/1/LldpService"
},
"SnmpService": {
"@odata.id": "/redfish/v1/Managers/1/SnmpService"
},
"Status": {
"Health": "OK",
"State": "Enabled"
},
"SyslogService": {
"@odata.id": "/redfish/v1/Managers/1/SyslogService"
},
"UUID": "acc120aa-307b-03d7-e611-b6cf70fd67de",
"VirtualMedia": {
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia"
},
"VncService": {
"@odata.id": "/redfish/v1/Managers/1/VncService"
}
}
响应码：
200
【输出说明】
表4-105 查询指定管理资源信息返回值
字段 类型 字段说明
指定管理集合资源模型的OData 描
@odata.context 字符串
述信息
@odata.id 字符串 指定管理集合资源的访问路径
@odata.type 字符串 指定管理集合资源的类型
Actions Actions指定管理资源可执行的操作
202

<!-- PDF 第 238 页 -->
字段 类型 字段说明
Manager.Reset 对象 HDM重启
Manager.RollBack 对象 HDM主备切换
Manager.FactoryReset 对象【未实现】 HDM恢复出厂设置【未实现】
CommandShell 命令控制台属性
支持连接类型：
ConnectTypesSupported 数组
"SSH"
MaxConcurrentSessions 数值 最大连接数
ServiceEnabled 布尔型 使能状态
DateTime 字符串 指定管理资源的系统时间
DateTimeLocalOffset 字符串 指定管理资源的时区
Description 字符串 指定管理资源的描述信息，BMC
EthernetInterfaces 对象 网口信息的访问路径
FirmwareVersion 字符串 HDM固件版本信息
GraphicalConsole 图形控制台属性
支持连接类型：
ConnectTypesSupported 数组
"KVMIP"
MaxConcurrentSessions 数值 最大连接数
ServiceEnabled 布尔型 使能状态
Id 字符串 指定管理集合资源的ID
KvmService 字符串 KVM信息资源的访问路径
Links 对象 指定管理资源的关联对象
LogServices 对象 日志服务集合资源节点的访问路径
指定管理资源的类型：
ManagerType 字符串
"BMC"
Model 字符串 指定管理资源的型号：HDM
Name 字符串 指定管理集合资源的名称
NetworkProtocol 对象 服务信息访问路径
NtpService 对象 NTP信息访问路径
Oem.Public.FirmwareVendor 字符串 指定系统管理资源的FW的厂商
203

<!-- PDF 第 239 页 -->
字段 类型 字段说明
Oem.Public.LanguageSet 字符串 可支持语言
无线管理资源的访问路径，仅G5部
Oem.Public.Wireless 对象
分产品支持
SerialConsole 串口控制台属性
支持连接类型：
ConnectTypesSupported 数组
"SSH"
MaxConcurrentSessions 数值 最大连接数
ServiceEnabled 布尔型 使能状态
SerialInterfaces 对象 串口信息访问路径
ServiceEntryPointUUID 字符串 服务入口点标识符
SmtpService 对象 SMTP信息访问路径
SnmpService 对象 SNMP信息访问路径
LldpService 对象 LLDP服务资源信息访问路径
指定管理资源的状态， 包括：
Status 对象 Health：管理资源健康状态
State：管理资源使能状态
SyslogService 对象 Syslog信息访问路径
UUID 字符串 指定管理资源的全局唯一标识符
VirtualMedia 对象 VirtualMedia信息访问路径
VncService 对象 VNC信息访问路径
【修改记录】
(1) HDM-1.30.09：新增字段LanguageSet,Model,Links
(2) HDM-1.30.10 CommandShell.ConnectTypesSupported 、
SerialConsole.ConnectTypesSupported删除IPMI支持，且最大会话数修改成3，以和页面保持一
致
(3) HDM-1.30.1P01新增字段Oem.Public.FirmwareVendor，未合B03主线，合入B05
(4) 仅HDM-1.30.18P5X,B05：字段Model的值修改成"HDM"
(5) HDM-2.17.00：新增字段Oem.Public.Wireless
(6) HDM-2.42：新增字段LldpService
204

<!-- PDF 第 240 页 -->
### 4.4.3 修改服务器指定管理资源信息
【功能描述】
修改服务器指定管理资源(时区)信息。
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"DateTimeLocalOffset": "UTC-04:30"
}
【参数说明】
表4-106 修改服务器指定管理资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响
ifmatch_value 请求消息的匹配参数
应头中获取（对应于“ETag”参数）
DateTimeLocalOffset 字符串 时区信息
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"DateTimeLocalOffset": "UTC-04:30"
}
响应码：
200
205

<!-- PDF 第 241 页 -->
【输出说明】
返回状态码200，表示操作成功，且返回响应体：
{
"@odata.context": "/redfish/v1/$metadata#Manager.Manager(*)",
"@odata.id": "/redfish/v1/Managers/1",
"@odata.type": "#Manager.v1_4_0.Manager",
"Actions": {
"#Manager.Reset": {
"ResetType@Redfish.AllowableValues": [
"ForceRestart"
],
"target": "/redfish/v1/Managers/1/Actions/Manager.Reset"
},
"#Manager.RollBack": {
"RollBackType@Redfish.AllowableValues": [
" "
],
"target": "/redfish/v1/Managers/1/Actions/Manager.RollBack"
}
},
"CommandShell": {
"ConnectTypesSupported": [
"SSH"
],
"MaxConcurrentSessions": 3,
"ServiceEnabled": true
},
"DateTime": "2017-05-17T12:08:01-04:30",
"DateTimeLocalOffset": "UTC-04:30",
"Description": "BMC",
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces"
},
"FirmwareVersion": "2.42 HDM V100R001B05D052_DEBUG",
"GraphicalConsole": {
"ConnectTypesSupported": [
"KVMIP"
],
"MaxConcurrentSessions": 4,
"ServiceEnabled": true
},
"Id": "1",
"KvmService": {
"@odata.id": "/redfish/v1/Managers/1/KvmService"
},
"Links": {
"ManagerForChassis": [
206

<!-- PDF 第 242 页 -->
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"ManagerForServers": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
]
},
"LldpService": {
"@odata.id": "/redfish/v1/Managers/1/LldpService"
},
"LogServices": {
"@odata.id": "/redfish/v1/Managers/1/LogServices"
},
"ManagerType": "BMC",
"Model": "HDM",
"Name": "Manager",
"NetworkProtocol": {
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol"
},
"NtpService": {
"@odata.id": "/redfish/v1/Managers/1/NtpService"
},
"Oem": {
"Public": {
"#Manager.ExportConfiguration": {
"target":
"/redfish/v1/Managers/1/Actions/Oem/Public/Manager.ExportConfiguration"
},
"#Manager.ImportConfiguration": {
"target":
"/redfish/v1/Managers/1/Actions/Oem/Public/Manager.ImportConfiguration"
},
"FirmwareVendor": "AMI",
"LanguageSet": "EN, CN",
"Wireless": {
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Wireless"
}
}
},
"SerialConsole": {
"ConnectTypesSupported": [
"SSH"
],
"MaxConcurrentSessions": 3,
"ServiceEnabled": true
207

<!-- PDF 第 243 页 -->
},
"SerialInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/SerialInterfaces"
},
"ServiceEntryPointUUID": "6b567877-c434-04a1-e611-37d02a72d9d0",
"SmtpService": {
"@odata.id": "/redfish/v1/Managers/1/SmtpService"
},
"SnmpService": {
"@odata.id": "/redfish/v1/Managers/1/SnmpService"
},
"Status": {
"Health": "OK",
"State": "Enabled"
},
"SyslogService": {
"@odata.id": "/redfish/v1/Managers/1/SyslogService"
},
"UUID": "6b567877-c434-04a1-e611-37d02a72d9d0",
"VirtualMedia": {
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia"
},
"VncService": {
"@odata.id": "/redfish/v1/Managers/1/VncService"
}
}
【修改记录】
(1) HDM-2.51 接口新增
### 4.4.4 查询NTP信息
【功能描述】
查询NTP信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/NtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
208

<!-- PDF 第 244 页 -->
【参数说明】
表4-107 查询NTP信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/NtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#NtpService.NtpService",
"@odata.id": "/redfish/v1/Managers/1/NtpService",
"@odata.type": "#NtpService.v1_0_0.NtpService",
"AlternateNtpServer": "2.cn.pool.ntp.org",
"Description": "NtpService Gettings",
"NtpAddressOrigin": "Static",
"Oem": {
"Public": {
"TimeZone": "UTC+8",
"TertiaryNtpServer": "3.cn.pool.ntp.org",
"RefreshInterval":652
}
},
"PreferredNtpServer": "1.cn.pool.ntp.org",
"ServiceEnabled": true
}
响应码：
200
【输出说明】
表4-108 查询NTP信息返回值
字段 类型 字段说明
NTP信息资源模型的OData 描述信
@odata.context 字符串
息
209

<!-- PDF 第 245 页 -->
字段 类型 字段说明
@odata.id 字符串 NTP信息资源的访问路径
@odata.type 字符串 NTP信息资源的类型
AlternateNtpServer 字符串 次选NTP服务地址
PreferredNtpServer 字符串 首选NTP服务地址
Description 字符串 NTP服务描述
NTP服务器地址模式，当前只支持
NtpAddressOrigin 字符串
Static
ServiceEnabled 布尔型 NTP服务器是否使能
Oem.Public.TimeZone 字符串 时区
Oem.Public.TertiaryNtpServer 字符串 三级NTP服务地址
NTP刷新周期，单位秒,最小600秒，
Oem.Public.RefreshInterval 数值
最大2592000秒
【修改记录】
(1) HDM-1.30.09 新增字段NtpAddressOrigin
(2) HDM-1.30.12 新增字段Oem.Public.TertiaryNtpServer
(3) HDM-2.13.00新增字段Oem.Public.RefreshInterval
### 4.4.5 设置NTP信息
【功能描述】
设置NTP信息。
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/NtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"AlternateNtpServer": AlternateNtpServer,
"PreferredNtpServer": PreferredNtpServer,
"ServiceEnabled": true,
"Oem":{
"Public":{
210

<!-- PDF 第 246 页 -->
"TimeZone":"UTC+3",
"TertiaryNtpServer": TertiaryNtpServer,
"RefreshInterval":652
}
}
}
【参数说明】
表4-109 设置NTP信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从
ifmatch_value 请求消息的匹配参数
响应头中获取（对应于“ETag”参数）
PreferredNtpServer 字符串 首选NTP服务地址
AlternateNtpServer 字符串 次选NTP服务地址
ServiceEnabled 布尔型 NTP服务器是否使能
Oem.Public.TimeZone 字符串 时区
Oem.Public.TertiaryNtpServer 字符串 三级NTP服务地址
NTP刷新周期，单位秒，最小600秒，
Oem.Public.RefreshInterval 数值
最大2592000秒
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/NtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"AlternateNtpServer": "192.168.1.1",
"PreferredNtpServer": "192.168.1.2",
"ServiceEnabled": true,
"Oem":{
"Public":{
"TimeZone":"UTC+3",
211

<!-- PDF 第 247 页 -->
"TertiaryNtpServer": "192.168.1.3",
"RefreshInterval":652
}
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功，且返回响应体：
{
"@odata.context": "/redfish/v1/$metadata#NtpService.NtpService",
"@odata.id": "/redfish/v1/Managers/1/NtpService",
"@odata.type": "#NtpService.v1_0_0.NtpService",
"AlternateNtpServer": "192.168.1.1",
"Description": "NtpService Gettings",
"NtpAddressOrigin": "Static",
"Oem": {
"Public": {
"TimeZone": "UTC+3",
"TertiaryNtpServer": "192.168.1.3",
"RefreshInterval":652
}
}
"PreferredNtpServer": "192.168.1.2",
"ServiceEnabled": false
}
【修改记录】
(1) HDM-1.30.09修改响应码，并新增响应体
(2) HDM-1.30.12新增字段Oem.Public.TertiaryNtpServer
(3) HDM-2.13.00新增字段Oem.Public.RefreshInterval
### 4.4.6 查询SNMP信息
【功能描述】
查询SNMP信息。
【所属权限模块】
查询模块
212

<!-- PDF 第 248 页 -->
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/SnmpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-110 查询SNMP信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/SnmpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SnmpService.SnmpService(SnmpV3PrivProtocol,
Id,ReadOnlyCommunity,Name,SnmpV3Enabled,SnmpTrapNotification,LongPasswordEnabled,ReadWri
teCommunity,SnmpV2CEnabled,SnmpV3AuthProtocol,SnmpV1Enabled,Actions,Description)",
"@odata.id": "/redfish/v1/Managers/1/SnmpService",
"@odata.type": "#SnmpService.v1_0_0.SnmpService",
"Actions": {
"#SnmpService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.SubmitTest
Event"
}
},
"Description": "SnmpService Gettings",
"Id": "SnmpService",
"LongPasswordEnabled": false,
"Name": "SNMP",
"ReadOnlyCommunity": "******",
"ReadWriteCommunity": "",
"SnmpV3EngineID": "0x80001f880300180a0a0168d72c",
213

<!-- PDF 第 249 页 -->
"SnmpTrapNotification": {
"AlarmSeverity": "Minor+Major+Critical",
"CommunityName": "public",
"ServiceEnabled": true,
"TrapMode": "NodeMode",
"TrapServer": [
{
"Enabled": true,
"MemberId": "1",
"TrapServerAddress": "10.99.160.48",
"TrapServerPort": 65535
},
{
"Enabled": true,
"MemberId": "2",
"TrapServerAddress": "10.99.160.216",
"TrapServerPort": 162
},
{
"Enabled": true,
"MemberId": "3",
"TrapServerAddress": "",
"TrapServerPort": 162
},
{
"Enabled": true,
"MemberId": "4",
"TrapServerAddress": "",
"TrapServerPort": 162
},
{
"Enabled": true,
"MemberId": "5",
"TrapServerAddress": "",
"TrapServerPort": 162
},
{
"Enabled": true,
"MemberId": "6",
"TrapServerAddress": "",
"TrapServerPort": 162
},
{
"Enabled": true,
"MemberId": "7",
"TrapServerAddress": "",
"TrapServerPort": 162
},
214

<!-- PDF 第 250 页 -->
{
"Enabled": true,
"MemberId": "8",
"TrapServerAddress": "",
"TrapServerPort": 162
}
],
"TrapServerIdentity": "HDM638889",
"TrapV3User": "",
"TrapVersion": "v2c"
},
"SnmpV1Enabled": false,
"SnmpV2CEnabled": true,
"SnmpV3AuthProtocol": "",
"SnmpV3Enabled": true,
"SnmpV3PrivProtocol": ""
}
响应码：
200
【输出说明】
表4-111 查询SNMP信息返回值
字段 类型 字段说明
SNMP信息资源模型的OData 描述
@odata.context 字符串
信息
@odata.id 字符串 SNMP信息资源的访问路径
@odata.type 字符串 SNMP信息资源的类型
Actions Actions指定管理资源可执行的操作
SnmpService.SubmitTestEvent 对象 SNMP测试报警操作
Description 字符串 SNMP资源描述
Id 字符串 SNMP资源的ID
LongPasswordEnabled 布尔型 超长口令使能状态
Name 字符串 SNMP资源的名称
ReadOnlyCommunity 字符串 只读团体名
ReadWriteCommunity 字符串 读写团体名
SnmpTrapNotification.CommunityName 字符串 Trap团体名
SnmpTrapNotification.ServiceEnabled 字符串 Trap服务使能状态
Trap模式：
SnmpTrapNotification.TrapMode 字符串
NodeMode：模块OID模式
215

<!-- PDF 第 251 页 -->
字段 类型 字段说明
EventMode：事件OID模式
可修改的告警等级，包括：
"Major+Critical"
"Minor+Major+Critical"
"All"
SnmpTrapNotification.AlarmSeverity 字符串
为腾讯CID时，等级包括：
"Critical"
"Warning+Critical"
"All"
SnmpTrapNotification.TrapServer Trap服务器参数数组集合
TrapServer.Enabled 布尔型 Trap服务器使能
TrapServer.MemberId 字符串 Trap服务器ID：1~8
TrapServer.TrapServerAddress 字符串 Trap服务器地址
TrapServer.TrapServerPort 数值 Trap服务器端口号
SnmpTrapNotification.TrapServerIdentity 字符串 主机标识
SnmpTrapNotification.TrapV3User 字符串 V3用户
SnmpTrapNotification.TrapVersion 字符串 Trap版本
SnmpV1Enabled 布尔型 Snmp V1使能
SnmpV2CEnabled 布尔型 Snmp V2C使能
SnmpV3鉴权算法：
SnmpV3AuthProtocol 字符串 sha
md5
SnmpV3Enabled 布尔型 Snmp V3使能
SnmpV3加密算法：
SnmpV3PrivProtocol 字符串 des
aes
SnmpV3EngineID 字符串 SNMP引擎ID，自动生成
【修改记录】
(1) HDM-1.12.05：接口删除
(2) HDM-1.30.06：接口新增，相对B02版本主要修改：新增字段AlarmSeverity，支持4个TrapServer
(3) HDM-1.30.09：字段TrapServer.TrapServerPort类型从字符串修改成数值
(4) HDM-1.30.10：字段AlarmSeverity值取值为："Critical","Major+Critical","ALL"
(5) HDM-1.30.11：字段新增SnmpTrapNotification.TrapMode
(6) HDM-1.30.11P01：字段AlarmSeverity值取值为："Critical","Minor+Major+Critical","All"
216

<!-- PDF 第 252 页 -->
(7) HDM-1.30.12：字段AlarmSeverity返回值中"ALL"修改成"All"；腾讯CID下AlarmSeverity取值
为"Critical","Warning+Critical ","All"
(8) HDM-2.10.00：字段AlarmSeverity的可选值由" Critical"修改成"Major+Critical"
(9) HDM-2.33：SnmpTrap新增支持到8个服务器
(10) HDM-6.13：返回体中新增SnmpV3EngineID字段
### 4.4.7 设置SNMP信息
【功能描述】
设置SNMP信息。
说明：设置SNMP V3用户前需使能对应用户的SNMP扩展权限。
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/SnmpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"SnmpV1Enabled":false,
"SnmpV2CEnabled":true,
"SnmpV3Enabled":true,
"LongPasswordEnabled":false,
"ReadOnlyCommunity":readonlycommunity,
"ReadWriteCommunity":readwritecommunity,
"CommunityName":communityname,
"ServiceEnabled":true,
"TrapVersion":"v3",
"TrapV3User":username,
"AlarmSeverity": alarmseverity,
"TrapMode": trapmode,
"TrapServer":
[
{
"MemberId":"1",
"Enabled":true,
"TrapServerPort":TrapServer1_portnumber,
"TrapServerAddress": TrapServer1_address
}
]
}
217

<!-- PDF 第 253 页 -->
【参数说明】
表4-112 设置SNMP信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响
ifmatch_value 请求消息的匹配参数
应头中获取（对应于“ETag”参数）
SnmpV1Enabled 布尔型 SNMP协议版本1使能状态
SnmpV2CEnabled 布尔型 SNMP协议版本2使能状态
LongPasswordEnabled 布尔型 超长口令使能状态
只读团体名
ReadOnlyCommunity 字符串
字符串为空表明是删除
读写团体名
ReadWriteCommunity 字符串
字符串为空表明是删除
CommunityName 字符串 Trap团体名，最大长度31
ServiceEnabled 字符串 Trap服务使能
Trap版本：v1、v2c、v3
TrapVersion 字符串 注：选择v3时，不需要携带
CommunityName参数
TrapV3User 字符串 Trap V3用户
告警等级：
可修改的告警等级，包括：
"Major+Critical"
"Minor+Major+Critical"
AlarmSeverity 字符串 "All"
为腾讯CID时，等级包括：
"Critical"
"Warning+Critical"
"All"
Trap模式：
TrapMode 字符串 NodeMode：模块OID模式
EventMode：事件OID模式
Trap服务器参数数组集合
TrapServer
注：设置V3的TrapServer时，需要设置TrapV3User选项
TrapServer.MemberId 字符串 Trap服务器ID：1~8
218

<!-- PDF 第 254 页 -->
参数 参数说明 取值
TrapServer.Enabled 布尔型 Trap服务器使能
TrapServer.TrapServerPort 数值 Trap服务器端口号
TrapServer.TrapServerAddress 字符串 Trap服务器地址，支持IPv4 IPv6
SnmpV3Enabled 布尔型 SNMP协议版本3使能状态
（关闭时，只关闭SNMP功能，不影响
trap）
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/SnmpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"SnmpV1Enabled":false,
"SnmpV2CEnabled":true,
"SnmpV3Enabled":true,
"LongPasswordEnabled":false,
"ReadOnlyCommunity":"rocommstr",
"ReadWriteCommunity":"rwcommstr",
"CommunityName":"public",
"ServiceEnabled":true,
"TrapVersion":"v1",
"TrapV3User":"admin",
"AlarmSeverity": "Major+Critical",
"TrapMode":"EventMode",
"TrapServer":
[
{
"MemberId":"1",
"Enabled":true,
"TrapServerPort":TrapServer1_portnumber,
"TrapServerAddress": TrapServer1_address
}
]
}
【响应样例】
{
"@odata.context":
"/redfish/v1/$metadata#SnmpService.SnmpService(SnmpV3PrivProtocol,Id,ReadOnlyCommunity,N
219

<!-- PDF 第 255 页 -->
ame,SnmpV3Enabled,LongPasswordEnabled,ReadWriteCommunity,SnmpV2CEnabled,SnmpV3AuthProtoc
ol,SnmpV1Enabled,SnmpTrapNotification,Description)",
"@odata.id": "/redfish/v1/Managers/1/SnmpService",
"@odata.type": "#SnmpService.v1_0_0.SnmpService",
"Actions": {
"#SnmpService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.SubmitTestEvent"
}
},
"Description": "SnmpService Gettings",
"Id": "SnmpService",
"LongPasswordEnabled": false,
"Name": "SNMP",
"ReadOnlyCommunity": "rocommstr",
"ReadWriteCommunity": "rwcommstr",
"SnmpTrapNotification": {
"AlarmSeverity": "Major+Critical",
"CommunityName": "public",
"ServiceEnabled": true,
"TrapMode":"EventMode",
"TrapServer": [
{
"Enabled": false,
"MemberId": "1",
"TrapServerAddress": "192.168.11.11",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "2",
"TrapServerAddress": "192.168.11.22",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "3",
"TrapServerAddress": "192.168.11.33",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "4",
"TrapServerAddress": "192.168.11.44",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "5",
220

<!-- PDF 第 256 页 -->
"TrapServerAddress": "192.168.11.55",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "6",
"TrapServerAddress": "192.168.11.66",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "7",
"TrapServerAddress": "192.168.11.77",
"TrapServerPort": 163
},
{
"Enabled": false,
"MemberId": "8",
"TrapServerAddress": "192.168.11.88",
"TrapServerPort": 163
}
],
"TrapServerIdentity": "HDM12345678912345678900",
"TrapV3User": "",
"TrapVersion": "v1"
},
"SnmpV1Enabled": false,
"SnmpV2CEnabled": true,
"SnmpV3AuthProtocol": "",
"SnmpV3Enabled": false,
"SnmpV3PrivProtocol": ""
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功
【修改记录】
(1) HDM-1.12.05:接口删除
(2) HDM-1.30.06:接口新增，相对B02版本主要修改：新增字段AlarmSeverity，将TrapServerPort
放到各个TrapServer配置下，支持4个TrapServer。
(3) HDM-1.30.09:字段TrapServer.TrapServerAddress，新增IPv6支持；增加响应体
(4) HDM-1.30.10:字段AlarmSeverity值取值为："Critical","Major+Critical","All"
(5) HDM-1.30.11:字段新增SnmpTrapNotification.TrapMode
(6) HDM-1.30.11P01:字段AlarmSeverity值取值为："Critical","Minor+Major+Critical","All"
221

<!-- PDF 第 257 页 -->
(7) HDM-1.30.12:腾讯CID下AlarmSeverity取值为"Critical","Warning+Critical ","All"
(8) HDM-2.10.00:字段AlarmSeverity的可选值由" Critical"修改成"Major+Critical"
(9) HDM-2.25:字符串ReadOnlyCommunity、ReadWriteCommunity添加为空处理
(10) HDM-2.33: SnmpTrap新增支持到8个服务器
(11) HDM-2.52: TrapVersion选择v3时，不需要携带CommunityName参数
(12) HDM-6.13：新增字段SnmpV3Enabled，取值true或者false
### 4.4.8 发送SNMP测试警报
【功能描述】
发送SNMP测试警报。
【所属权限模块】
常规配置
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/SnmpService/Actions/SnmpService.Subm
itTestEvent
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"MemberId": "id"
}
【参数说明】
表4-113 发送SNMP测试警报参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
manager_id 管理资源的ID 当前所有机型取值为1
MemberId 字符串 成员 ：
Trap ID 1~8
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.SubmitTestEv
ent
【请求头】
222

<!-- PDF 第 258 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"MemberId":"1" --
}
【响应样例】
响应码：
200
{
"error": {
"@Message.ExtendedInfo": [
{
"@Message.ExtendedInfo": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageArgs": "[]",
"MessageId": "Base.1.0.Success",
"RelatedProperties": "[]",
"Resolution": "None",
"Severity": "OK"
}
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
}
}
【输出说明】
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信息
@Message.ExtendedInfo 字符串 错误消息扩展信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性Redfish支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
223

<!-- PDF 第 259 页 -->
字段 类型 字段说明
Resolution 字符串 解决建议
【修改记录】
(1) HDM-1.12.05 接口删除
(2) HDM-1.30.06 接口新增，接口新增，相对B02版本修改：新增字段MemberId
(3) HDM-1.30.09增加响应体
(4) HDM-2.33: SnmpTrap新增支持到8个服务器
### 4.4.9 查询SMTP信息
【功能描述】
查询SMTP信息。非admin用户只能查看自身的RecipientAddresses信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/SmtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-114 查询SMTP信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/SmtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
224

<!-- PDF 第 260 页 -->
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SmtpService.SmtpService(AnonymousLoginEnabl
ed,ServerPort,Name,ServiceEnabled,Id,RecipientAddresses,TLSEnabled,SenderAddress,Descrip
tion,AlarmSeverity,Actions,ServerAddress)",
"@odata.id": "/redfish/v1/Managers/1/SmtpService",
"@odata.type": "#SmtpService.v1_0_0.SmtpService",
"Actions": {
"#SmtpService.SubmitTestEvent": {
"target":
"/redfish/v1/Managers/1/SmtpService/Actions/SmtpService.SubmitTestEvent"
}
},
"AlarmSeverity": "Critical",
"AnonymousLoginEnabled": true,
"Description": "Smtpservice Gettings",
"Id": "Smtp",
"Name": "Smtp",
"RecipientAddresses": [
{
"EmailAddress": "",
"Enabled": false,
"MemberId": "1"
},
{
"EmailAddress": "",
"Enabled": false,
"MemberId": "9"
},
…
],
"SenderAddress": "",
"ServerAddress": "",
"ServerPort": 25,
"ServiceEnabled": true,
"TLSEnabled": false
}
【输出说明】
表4-115 查询SMTP返回值
字段 类型 字段说明
SMTP信息资源模型的OData
@odata.context 字符串
描述信息
@odata.id 字符串 SMTP信息资源的访问路径
225

<!-- PDF 第 261 页 -->
字段 类型 字段说明
@odata.type 字符串 SMTP信息资源的类型
Actions Actions指定管理资源可执行的操作
SmtpService.SubmitTestEvent 对象 SMTP测试报警操作
可修改的告警等级，包括：
"Critical"
"Major+Critical"
"Minor+Major+Critical"
AlarmSeverity 字符串 "All"
为腾讯CID时，等级包括：
"Critical"
"Warning+Critical"
"All"
AnonymousLoginEnabled 布尔型 匿名登录使能
SenderAddress 字符串 发送者地址
ServerAddress 字符串 服务地址
ServerPort 数值 服务端口
ServiceEnabled 布尔型 服务使能
TLSEnabled 布尔型 TLS使能
RecipientAddresses.EmailAddress 字符串 接收者邮件地址
RecipientAddresses.Enabled 布尔型 接收者邮件使能
RecipientAddresses.MemberId 字符串 接收告警邮件地址的ID
【修改记录】
(1) HDM-1.30.08:新增字段AlarmSeverity
(2) HDM-1.30.09:字段AlarmSeverity值取值为："Critical","Warning+Critical","ALL"
(3) HDM-1.30.10:字段AlarmSeverity值取值为："Critical","Major+Critical","ALL"
(4) HDM-1.30.11P01:字段AlarmSeverity值取值为："Critical","Minor+Major+Critical","All"
(5) HDM-1.30.12:字段AlarmSeverity返回值中"ALL"修改成"All"；腾讯CID下AlarmSeverity取值
为"Critical","Warning+Critical ","All"
(6) HDM-3.30:字段AlarmSeverity新增支持"Major+Critical"
### 4.4.10 设置SMTP信息
【功能描述】
设置SMTP信息。
226

<!-- PDF 第 262 页 -->
【所属权限模块】
常规配置
说明：非Administrator角色权限组中的用户只能配置自身的RecipientAddresses。
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/SmtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"ServiceEnabled":true,
"ServerAddress":serveraddress,
"ServerPort":portnumber,
"TLSEnabled":false,
"AnonymousLoginEnabled":false,
"SenderUserName":username,
"SenderPassword":password,
"SenderAddress":senderaddress,
"AlarmSeverity": AlarmSeverity_value,
"RecipientAddresses":[
{
"MemberId":"15",
"Enabled":false,
"UserName":"admin",
"Description":"1"
}
]
}
【设置说明】
请求体当中的字段必须要全部一起设置，否则会引起配置错误。
【参数说明】
表4-116 设置SMTP返回值
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
ifmatch_value 请求消息的匹配参数
可通过对相应资源发起GET 操作，
从响应头中获取（对应于“ETag”
227

<!-- PDF 第 263 页 -->
参数 参数说明 取值
参数）
ServiceEnabled 布尔型 SMTP使能
ServerAddress 字符串 服务地址
ServerPort 数值 服务端口
TLSEnabled 布尔型 TLS使能
AnonymousLoginEnabled 布尔型 匿名登录使能
SenderUserName 字符串 发送者用户名
SenderPassword 字符串 发送者密码
SenderAddress 字符串 发送者地址
可修改的告警等级，包括：
"Critical"
"Major+Critical"
"Minor+Major+Critical"
AlarmSeverity 字符串 "All"
为腾讯CID时，等级包括：
"Critical"
"Warning+Critical"
"All"
RecipientAddresses PEF/告警邮件/设置接收告警的邮件地址
RecipientAddresses.MemberId 字符串 成员ID (1~15)
RecipientAddresses.Enabled 布尔型 添加删除改成员ID的告警邮件配置
RecipientAddresses.UserName 字符串 用户名
RecipientAddresses.Description 字符串 主题
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/SmtpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"ServiceEnabled":true,
"ServerAddress":"192.168.1.3",
228

<!-- PDF 第 264 页 -->
"ServerPort":26,
"TLSEnabled":false,
"AnonymousLoginEnabled":false,
"SenderUserName":"Public",
"SenderPassword":"public@123",
"SenderAddress":"YS.han@h3c.com",
"AlarmSeverity": "Critical",
"RecipientAddresses":[
{
"MemberId":"15",
"Enabled":false,
"UserName":"admin",
"Description":"1"
},
{
"MemberId":"1",
"Enabled":false,
"UserName":"admin",
"Description":"2"
},
…
]
}
【响应样例】
{
"@odata.context": "/redfish/v1/$metadata#SmtpService.SmtpService(AnonymousLoginEnabl
ed,ServerPort,Name,ServiceEnabled,Id,RecipientAddresses,TLSEnabled,SenderAddress,Descrip
tion,AlarmSeverity,Actions,ServerAddress)",
"@odata.id": "/redfish/v1/Managers/1/SmtpService",
"@odata.type": "#SmtpService.v1_0_0.SmtpService",
"Actions": {
"#SmtpService.SubmitTestEvent": {
"target":
"/redfish/v1/Managers/1/SmtpService/Actions/SmtpService.SubmitTestEvent"
}
},
"AlarmSeverity": "Critical",
"AnonymousLoginEnabled": false,
"Description": "Smtpservice Gettings",
"Id": "Smtp",
"Name": "Smtp",
"RecipientAddresses": [
{
229

<!-- PDF 第 265 页 -->
"EmailAddress": "",
"Enabled": false,
"MemberId": "1"
},
{
"EmailAddress": "",
"Enabled": false,
"MemberId": "2"
},
…
],
"SenderAddress": "YS.han@h3c.com",
"SenderPassword": "null",
"SenderUserName": "Public",
"ServerAddress": "192.168.1.3",
"ServerPort": 26,
"ServiceEnabled": true,
"TLSEnabled": false
}
【输出说明】
返回状态码200，表示操作成功。
返回字段说明同“查询SMTP信息”。
【修改记录】
(1) HDM-1.30.08：新增字段AlarmSeverity
(2) HDM-1.30.09：字段AlarmSeverity值取值为："Critical","Warning+Critical","All"
(3) HDM-1.30.10：字段AlarmSeverity值取值为："Critical","Major+Critical","All":
(4) HDM-1.30.10：新增字段RecipientAddresses{MemberId,Enabled,UserName,Description}
(5) HDM-1.30.11P01：字段AlarmSeverity值取值为："Critical","Minor+Major+Critical","All"
(6) HDM-1.30.12：字段 MemberId类型从数值修改成字符串；腾讯 CID下 AlarmSeverity取值为
"Critical","Warning+Critical ","All"
(7) HDM-2.17.00：添加限制：非 Administrator 角色权限组中的用户只能配置自身的
RecipientAddresses
(8) HDM-3.30：字段AlarmSeverity新增支持"Major+Critical"
230

<!-- PDF 第 266 页 -->
### 4.4.11 发送SMTP测试警报
【功能描述】
发送SMTP测试警报。
【所属权限模块】
常规配置
说明：非Administrator角色权限组中的用户只能测试发送自身邮箱。
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/SmtpService/Actions/SmtpService.Submi
tTestEvent
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"MemberId": "id"
}
【参数说明】
表4-117 发送SMTP测试警报信息说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
MemberId 字符串 接收告警邮件地址的ID
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/SmtpService/Actions/SmtpService.SubmitTestEv
ent
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"MemberId": "1"
}
【应答示例】
{
"error": {
231

<!-- PDF 第 267 页 -->
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
}
}
响应码
200
【输出说明】
返回状态码200，表示操作成功。
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
@Message.ExtendedInfo.Message 字符串 ExtendedInfo中详细信息
MessageId 字符串 消息ID
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
【修改记录】
(1) HDM-1.30.09：修改响应码为200，增加响应体
(2) HDM-2.17.00添加限制：非Administrator角色权限组中的用户只能测试发送自身邮箱
(3) HDM-6.02：修正字段为Message
### 4.4.12 查询SYSLOG信息
【功能描述】
查询SYSLOG信息。
【所属权限模块】
查询模块
232

<!-- PDF 第 268 页 -->
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/SyslogService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-118 查询SYSLOG信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/SyslogService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SyslogService.SyslogService(*)",
"@odata.id": "/redfish/v1/Managers/1/SyslogService",
"@odata.type": "#HwSyslogService.v1_0_0.HwSyslogService",
"Actions": {
"#SyslogService.ImportClientCertificate": {
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportClientCer
tificateActionInfo",
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.Import
ClientCertificate"
},
"#SyslogService.ImportPrivateKeyCertificate": {
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportPrivateKe
yCertificateActionInfo",
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.Import
PrivateKeyCertificate"
},
"#SyslogService.ImportRootCertificate": {
233

<!-- PDF 第 269 页 -->
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportRootCerti
ficateActionInfo",
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.Import
RootCertificate"
}
"#SyslogService.SubmitTestEvent": {
"target":"/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.Submit
TestEvent",
"@Redfish.ActionInfo":"/redfish/v1/Managers/1/SyslogService/SubmitTestEvent
ActionInfo"
}
},
"AlarmSeverity": "Normal",
"AuthenticateMode": "TwoWay",
"Id": "SyslogService",
"Name": "Syslog Service",
"ServerIdentitySource": "HostName",
"MessageFormat":"Custom",
"ServiceEnabled": true,
"SyslogServers": [
{
"Address": "10.99.205.123",
"Enabled": true,
"LogType": [
"OperationLog"
],
"MemberId": "1",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"LogType": [],
"MemberId": "2",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"LogType": [],
"MemberId": "3",
"Port": 514
},
{
"Address": "10.0.0.1",
"Enabled": true,
"LogType": [
"OperationLog",
234

<!-- PDF 第 270 页 -->
"EventLog",
"SecurityLog"
],
"MemberId": "4",
"Port": 514
},
{
"Address": "192.168.10.51",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "5",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"MemberId": "6",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"MemberId": "7",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"MemberId": "8",
"Port": 514
}
],
"TransmissionProtocol": "UDP"
}
响应码：
200
【输出说明】
表4-119 查询SYSLOG信息返回值
字段 类型 字段说明
@odata.context 字符串 SYSLOG信息资源模型的OData 描述信息
@odata.id 字符串 SYSLOG信息资源的访问路径
235

<!-- PDF 第 271 页 -->
字段 类型 字段说明
@odata.type 字符串 SYSLOG信息资源的类型
ServiceEnabled 布尔型 SYSLOG服务是否使能
日志等级：
AlarmSeverity 字符串
Normal
SYSLOG服务传输协议：
"UDP"、
TransmissionProtocol 字符串
"TCP"、
"TLS"
SYSLOG报文格式：
"Custom"、
MessageFormat 字符串
"RFC3164"、
"RFC5424"
认证模式
AuthenticateMode 字符串 OneWay
TwoWay
SYSLOG主机标识：
主机名"HostName"
ServerIdentitySource 字符串 主板序列号"BoardSN"
产品资产标签"ProductAssetTag"
产品序列号”ProductSN”
SyslogServers.Address 字符串 SyslogServers服务地址
SyslogServers.Enabled 布尔型 SyslogServers服务是否使能
SyslogServers.MemberId 字符串 SyslogServers服务序列号：1~8
SyslogServers.Port 数值 SyslogServers服务端口
SyslogServers服务日志类型：
操作日志"OperationLog",
SyslogServers.LogType 数组
事件日志 "EventLog",
安全日志"SecurityLog"
Actions Syslog 资源的 action 相关操作
SyslogService.ImportRootCertificate 对象 导入 syslog 根证书
target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
SyslogService.ImportClientCertificate 对象 导入 syslog 本地证书
SyslogService.SubmitTestEvent 对象 发送测试事件
236

<!-- PDF 第 272 页 -->
【修改记录】
(1) HDM-1.30.08：版本接口不可用
(2) HDM-1.30.09：适应新Syslog需求，版本接口功能恢复，但变动较大，需重新适配
(3) HDM-1.30.10 ： 字 段 ServerIdentitySource 内 容 修 改： "Host name","Product Serial
number","Asset tag"
(4) HDM-1.30.11 ： 字 段 ServerIdentitySource 内 容 修 改：
"HostName","ProductSN","ProductAssetTag"
(5) (仅)HDM-1.30.18P5X,B05：字段ServerIdentitySource中删除ProductSN添加BoardSN；
(6) (仅)HDM-1.30.18P5X,B05：字段 TransmissionProtocol 新增 TLS 取值，新增字段
AuthenticateMode, Actions
(7) HDM-2.11.92：新增字段@odata.type
(8) HDM-2.33：Syslog新增支持到8个服务器
(9) HDM-2.75：字段ServerIdentitySource新增值ProductSN
(10) HDM-3.35：新增字段SyslogService.SubmitTestEvent
(11) HDM-6.03：Syslog新增MessageFormat字段
### 4.4.13 设置SYSLOG信息
【功能描述】
设置SYSLOG信息。
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/SyslogService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"ServerIdentitySource": "HostName",
"ServiceEnabled": true,
"SyslogServers": [
{
"Address": "192.168.10.11",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "1",
237

<!-- PDF 第 273 页 -->
"Port": 514
}
],
"TransmissionProtocol": "UDP",
"MessageFormat": "Custom"
}
响应码：
200
【参数说明】
表4-120 设置SYSLOG信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
ServiceEnabled 布尔型 SYSLOG服务是否使能
TransmissionProtocol 字符串 SYSLOG服务传输协议："UDP"、"TCP"、"TLS"
SYSLOG报文格式："Custom"、"RFC3164"、
MessageFormat 字符串 "RFC5424"
不指定该字段时，默认使用"Custom"
认证模式
AuthenticateMode 字符串 OneWay
TwoWay
SYSLOG主机标识：
主机名"HostName"
ServerIdentitySource 字符串 产品序列号"BoardSN"
产品资产标签"ProductAssetTag"
产品序列号”ProductSN”
SyslogServers.Address 字符串 SyslogServers服务地址
SyslogServers.Enabled 布尔型 SyslogServers服务是否使能
SyslogServers.MemberId 字符串 SyslogServers服务序列号：1~8
SyslogServers.Port 数字 SyslogServers服务端口
SyslogServers服务日志类型：
操作日志"OperationLog",
SyslogServers.LogType 数组
事件日志 "EventLog",
安全日志"SecurityLog"
238

<!-- PDF 第 274 页 -->
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/SyslogService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"ServerIdentitySource": "HostName",
"ServiceEnabled": true,
"SyslogServers": [
{
"Address": "192.168.10.11",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "1",
"Port": 514
}
],
"TransmissionProtocol": "UDP",
"MessageFormat": "Custom"
}
响应码：
200
【响应样例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/SyslogService",
"@odata.type": "#SyslogService.v1_0_0.SyslogService",
"Id": "SyslogService",
"Name": "Syslog Service",
"Actions": {
"#SyslogService.ImportClientCertificate": {
"@Redfish.ActionInfo":
"/redfish/v1/Managers/1/SyslogService/ImportClientCertificateActionInfo",
"target":
"/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportClientCertificate"
},
"#SyslogService.ImportPrivateKeyCertificate": {
"@Redfish.ActionInfo":
"/redfish/v1/Managers/1/SyslogService/ImportPrivateKeyCertificateActionInfo",
239

<!-- PDF 第 275 页 -->
"target":
"/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportPrivateKeyCertificat
e"
},
"#SyslogService.ImportRootCertificate": {
"@Redfish.ActionInfo":
"/redfish/v1/Managers/1/SyslogService/ImportRootCertificateActionInfo",
"target":
"/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportRootCertificate"
}
},
"ServerIdentitySource": "HostName",
"ServiceEnabled": true,
"SyslogServers": [
{
"Address": "192.168.10.11",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "1",
"Port": 514
},
{
"Address": "192.168.10.22",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "2",
"Port": 514
},
{
"Address": "192.168.10.33",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "3",
"Port": 514
},
{
"Address": "192.168.10.44",
"Enabled": true,
"LogType": [
240

<!-- PDF 第 276 页 -->
"EventLog",
"SecurityLog"
],
"MemberId": "4",
"Port": 514
},
{
"Address": "192.168.10.51",
"Enabled": true,
"LogType": [
"EventLog",
"SecurityLog"
],
"MemberId": "5",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"MemberId": "6",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"MemberId": "7",
"Port": 514
},
{
"Address": "127.0.0.1",
"Enabled": false,
"MemberId": "8",
"Port": 514
}
],
"TransmissionProtocol": "UDP",
"MessageFormat": "Custom"
}
【修改记录】
(1) HDM-1.30.08：版本接口不可用
(2) HDM-1.30.09：适应新Syslog需求，版本接口功能恢复，但变动较大，需重新适配
(3) HDM-1.30.10：字段 ServerIdentitySource 内容修改："Host name","Product Serial
number","Asset tag"
(4) HDM-1.30.11 ： 字 段 ServerIdentitySource 内 容 修 改：
"HostName","ProductSN","ProductAssetTag"
241

<!-- PDF 第 277 页 -->
(5) (仅)HDM-1.30.18P5X,B05：字段ServerIdentitySource中删除ProductSN添加BoardSN；
(6) (仅)HDM-1.30.18P5X,B05：字段 TransmissionProtocol 新增 TLS 取值，新增字段
AuthenticateMode, Actions
(7) HDM-2.33: Syslog新增支持到8个服务器
(8) HDM-2.75：字段ServerIdentitySource新增值ProductSN
(9) HDM-6.03:Syslog新增MessageFormat字段，不指定该字段时，默认使用"Custom"
### 4.4.14 SYSLOG发送测试事件
【功能描述】
发送测试事件
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/SyslogService/Actions/SyslogService.SubmitT
estEvent
【请求头】
X-Auth-Token: auth_value
Content-Type: header_type
【请求消息体】
{
"MemberId":value
}
【参数说明】
表4-121 SYSLOG发送测试事件参数说明
参数 参数说明 取值
device_ip 登录设备 IPv4或IPv6地址
的IP地址
manager_id 管理资源 针对机架服务器，取值为1
ID 针对高密服务器，取值为BladeN（N表示节点槽位号），例如“Blade0”
针对刀片服务器，取值可以为BladeN（N表示计算节点槽位号）或SwiN
（N表示交换模块槽位号），例如“Swi0”
auth_value 请求消息 可通过/redfish/v1/SessionService/Sessions创建会话时获得
的鉴权参
数
header_type 请求消息 支持的消息格式包括：
的格式
application/json
application/json;charset=utf-8
value 序号 字符，可用范围0~3
242

<!-- PDF 第 278 页 -->
【使用指南】
无
【使用实例】
请求样例：
POST
https://10.10.10.10/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.SubmitTest
Event
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"MemberId":"0"
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.Success",
"RelatedProperties": [],
"Message": "Successfully Completed Request",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：
200
【输出说明】
表4-122 Syslog发送测试事件信息
字段 类型 说明
code 字符串 指示消息注册表中特定消息ID的字符
串
message 字符串 与消息注册表中的消息对应的易读的
错误消息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
243

<!-- PDF 第 279 页 -->
字段 类型 说明
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包括：OK、
Warning、Critical
Resolution 字符串 解决建议
【修改记录】
(1) HDM-3.35：接口新增
### 4.4.15 导入Syslog根证书
【功能描述】
导入Syslog根证书。
【所属权限模块】
安全配置
【命令格式】
POST https://device_ip/redfish/v1/Managers/manager_id/SyslogService/Actions/
SyslogService.ImportRootCertificate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":type,
"Content":value
}
【参数说明】
表4-123 查询SYSLOG信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
type 导入syslog证书的方式 text，表明value值是证书内容
244

<!-- PDF 第 280 页 -->
参数 参数说明 取值
URI，表明value值是URI（本地或者
远程）
1：可以是证书的内容
2：可以是证书远程路径（支持的文
value 内容
件传输的协议有sftp）
3： value的含义由type表示
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Managers/1/SyslogService/Actions/
SyslogService.ImportRootCertificate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type": "URI",
"Content":"sftp://y17057:y17057@192.168.170.57/cacert.pem"
}
【应答示例】
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.CertImportOKNone",
"RelatedProperties": "[]",
"Message": "The certificate has been imported successfully.",
"MessageArgs": "[]",
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：
200
245

<!-- PDF 第 281 页 -->
【输出说明】
表4-124 导入根证书信息返回值
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性
Severity 字符串 Redfish支持的严重级别包
括： OK、 Warning、Critical
Resolution 字符串 解决建议
【修改历史】
(1) (仅)HDM-1.30.18P5X,B05：接口新增
### 4.4.16 导入本地证书
【功能描述】
导入Syslog本地证书。
【所属权限模块】
安全配置
【命令格式】
POST https://device_ip/redfish/v1/Managers/manager_id/SyslogService/Actions/
SyslogService.ImportClientCertificate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":type,
"Content":value
}
246

<!-- PDF 第 282 页 -->
【参数说明】
表4-125 导入本地证书参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
text，表明value值是证书内容
type 导入syslog证书的方式 URI，表明value值是URI（本地或者
远程）
1：可以是证书的内容
2：可以是证书远程路径（支持的文
value 内容
件传输的协议有sftp）
3： value的含义由type表示
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Managers/1/SyslogService/Actions/
SyslogService.ImportClientCertificate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type": "URI",
"Content":"sftp://y17057:y17057@192.168.170.57/cert.pem"
}
【应答示例】
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.CertImportOKNone",
"RelatedProperties": "[]",
"Message": "The certificate has been imported successfully.",
"MessageArgs": "[]",
"Severity": "OK",
"Resolution": "None"
}
247

<!-- PDF 第 283 页 -->
]
}
}
响应码：
200
【输出说明】
表4-126 导入本地证书信息返回值
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性
Severity 字符串 Redfish支持的严重级别包
括： OK、 Warning、Critical
Resolution 字符串 解决建议
【修改历史】
(1) (仅)HDM-1.30.18P5X,B05：接口新增
### 4.4.17 导入私钥证书
【功能描述】
导入私钥证书。
【所属权限模块】
安全配置
【命令格式】
POST https://device_ip/redfish/v1/Managers/manager_id/SyslogService/Actions/
SyslogService.ImportPrivateKeyCertificate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
248

<!-- PDF 第 284 页 -->
"Type":type,
"Content":value
}
【参数说明】
表4-127 导入私钥证书信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
text，表明value值是证书内容
type 导入syslog证书的方式 URI，表明value值是URI（本地或者
远程）
1：可以是证书的内容
2：可以是证书远程路径（支持的文
value 内容
件传输的协议有sftp）
3： value的含义由type表示
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Managers/1/SyslogService/Actions/
SyslogService.ImportPrivateKeyCertificate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type": "URI",
"Content":"sftp://y17057:y17057@192.168.170.57/key.pem"
}
【应答示例】
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.CertImportOKNone",
"RelatedProperties": "[]",
"Message": "The certificate has been imported successfully.",
"MessageArgs": "[]",
249

<!-- PDF 第 285 页 -->
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：
200
【输出说明】
表4-128 导入私钥证书信息返回值
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性
Severity 字符串 Redfish支持的严重级别包
括： OK、 Warning、Critical
Resolution 字符串 解决建议
【修改历史】
(1) (仅)HDM-1.30.18P5X,B05：接口新增
### 4.4.18 查询服务信息
【功能描述】
查询HTTPS、IPMI、KVM、SNMP、SSH、虚拟媒体、Remote-Xdp|iHDT、VNC等服务的端口信
息及使能情况等。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/NetworkProtocol
【请求头】
X-Auth-Token:TOKEN
250

<!-- PDF 第 286 页 -->
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-129 查询服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/NetworkProtocol
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#ManagerNetworkProtocol.ManagerNetworkProtocol",
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol",
"@odata.type": "#ManagerNetworkProtocol.v1_2_0.ManagerNetworkProtocol",
"CD-Media": {
"Port": 5120,
"ProtocolEnabled": true
},
"Description": "Network Protocol Details",
"FQDN": "HDM638889.h3c.com",
"FD-Media": {
"Port": 5122,
"ProtocolEnabled": true
},
"HTTP": {
"Port": 80,
"ProtocolEnabled": true
},
"HTTPS": {
"Port": 443,
"ProtocolEnabled": true
},
251

<!-- PDF 第 287 页 -->
"HD-Media": {
"Port": 5123,
"ProtocolEnabled": true
},
"HostName": "HDM638889",
"IPMI": {
"Port": 623,
"ProtocolEnabled": true
},
"Id": "NetworkProtocol",
"KVMIP": {
"Port": 7578,
"ProtocolEnabled": true
},
"Name": "Manager Network Protocol",
"Remote-Xdp": {
"Port": 6868,
"ProtocolEnabled": false
},
"SNMP": {
"Port": 161,
"ProtocolEnabled": true
},
"SSH": {
"Port": 22,
"ProtocolEnabled": true
},
"Status": {
"Health": "OK",
"State": "Enabled"
},
"Telnet": {
"Port": 23,
"ProtocolEnabled": false
},
"VNC": {
"Port": 5900,
"ProtocolEnabled": false
}
}
响应码：
200
252

<!-- PDF 第 288 页 -->
【输出说明】
表4-130 查询服务返回值
字段 类型 字段说明
@odata.context 字符串 服务信息资源模型的OData 描述信息
@odata.id 字符串 服务信息资源的访问路径
@odata.type 字符串 服务信息资源的类型
Description 字符串 服务信息资源的描述
HTTPS.Port 数值 HTTPS服务端口（Web服务的安全端口）
HTTPS.ProtocolEnabled 布尔型 HTTPS服务使能
HTTP.Port 数值 HTTP服务端口（Web服务的非安全端口）
HTTP.ProtocolEnabled 布尔型 HTTP服务使能
IPMI.Port 数值 IPMI非安全端口
IPMI.ProtocolEnabled 布尔型 IPMI服务使能
KVMIP.Port 数值 KVM非安全端口
KVMIP.ProtocolEnabled 布尔型 KVM服务使能
Xdp或iHDT非安全端口
Remote-Xdp.Port或
数值 Intel机型显示Remote-Xdp
iHDT.Port
G5-AMD机型显示iHDT
Xdp或iHDT服务使能
Remote-Xdp.ProtocolEnabled或
布尔型 Intel机型显示Remote-Xdp
iHDT. ProtocolEnabled
G5-AMD机型显示iHDT
SNMP.Port 数值 SNMP非安全端口
SNMP.ProtocolEnabled 布尔型 SNMP服务使能
SSH.Port 数值 SSH安全端口
SSH.ProtocolEnabled 布尔型 SSH服务使能
FD-Media.Port 数值 FD媒体非安全端口
FD-Media.ProtocolEnabled 布尔型 FD媒体使能
CD-Media.Port 数值 CD媒体非安全端口
CD-Media.ProtocolEnabled 布尔型 CD媒体使能
HD-Media.Port 数值 HD媒体非安全端口
HD-Media.ProtocolEnabled 布尔型 HD媒体使能
253

<!-- PDF 第 289 页 -->
字段 类型 字段说明
Telnet Port 数值 Telnet非安全端口
Telnet.ProtocolEnabled 布尔型 Telnet服务使能
VNC.Port 数值 VNC非安全端口
VNC.ProtocolEnabled 布尔型 VNC服务使能
HostName 字符串 主机名
FQDN 字符串 HDM的全称域名
Id 字符串 服务信息的ID名称
Name 字符串 服务集合资源名称
Status.Health 字符串 健康状态
Status.State 字符串 使能状态
【修改记录】
(1) HDM-1.30.09 版本：新增字段 HTTP、Remote、Solssh、Fd-Media、Cd-Media、Hd-Media、
Telnet、VNC、FQDN
(2) HDM-1.30.10 版本：字段名称 Cd-Media Fd-Media Hd-Media 修改成 CD-Media FD-Media
HD-Media
(3) HDM-1.30.11版本：删除获取Solssh服务信息
(4) HDM-1.30.14版本：IPMI.Port仅指非安全端口
(5) HDM-2.19版本：新增iHDT服务支持
### 4.4.19 设置服务信息
【功能描述】
设置IPMI、KVM、SNMP、SSH、虚拟媒体、Remote-Xdp|iHDT、VNC等服务的端口信息及使能
状态。
【所属权限模块】
安全配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/NetworkProtocol
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
254

<!-- PDF 第 290 页 -->
"ServerType": {
"Port": portid,
"ProtocolEnabled": state
}
}
【参数说明】
表4-131 设置服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头
ifmatch_value 请求消息的匹配参数
中获取（对应于“ETag”参数）
可修改的服务类型，包括： IPMI、KVMIP、
ServerType 待设置的服务类型 SNMP、SSH、CD-Media、VNC、
Remote-Xdp|iHDT
服务端口号(端口号说明参考 【查询服务信
ServerType.Port 数值
息】，为IPMI端口时指非安全端口)
ServerType.ProtocolEnabled 布尔型 服务的使能状态：true或者false
【使用指南】
每次只修改一个服务的参数。
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/NetworkProtocol
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"SSH": {
"Port": 123,
"ProtocolEnabled": true
}
}
【响应样例】
{
255

<!-- PDF 第 291 页 -->
"@odata.context":
"/redfish/v1/$metadata#ManagerNetworkProtocol.ManagerNetworkProtocol",
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol",
"@odata.type": "#ManagerNetworkProtocol.v1_2_0.ManagerNetworkProtocol",
"CD-Media": {
"Port": 777,
"ProtocolEnabled": true
},
"Description": "Network Protocol Details",
"FD-Media": {
"Port": 5122,
"ProtocolEnabled": true
},
"FQDN": "HDM22222A45B0B004.h3c.com",
"HD-Media": {
"Port": 5123,
"ProtocolEnabled": true
},
"HTTP": {
"Port": 80,
"ProtocolEnabled": true
},
"HTTPS": {
"Port": 443,
"ProtocolEnabled": true
},
"HostName": "HDM22222A45B0B004",
"IPMI": {
"Port": 664,
"ProtocolEnabled": true
},
"Id": "NetworkProtocol",
"KVMIP": {
"Port": 7578,
"ProtocolEnabled": true
},
"Name": "Manager Network Protocol",
"Remote-Xdp": {
"Port": 6868,
"ProtocolEnabled": false
},
"SNMP": {
"Port": 161,
"ProtocolEnabled": true
},
"SSH": {
"Port": 123,
"ProtocolEnabled": true
256

<!-- PDF 第 292 页 -->
},
"Solssh": {
"Port": 52123,
"ProtocolEnabled": false
},
"Status": {
"Health": "OK",
"State": "Enabled"
},
"Telnet": {
"Port": 23,
"ProtocolEnabled": false
},
"VNC": {
"Port": 5900,
"ProtocolEnabled": true
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
【修改记录】
(1) HDM-1.30.10版本：字段VirtualMedia修改成CD-Media
(2) HDM-1.30.14版本：ServerType.Port，为IPMI端口时指非安全端口
(3) HDM-2.19版本：新增iHDT服务支持
(4) HDM-2.27版本：支持Remote-Xdp设置
### 4.4.20 HDM重启
【功能描述】
HDM重启。
【所属权限模块】
维护诊断
【命令格式】
POST https://device_ip/redfish/v1/Managers/manager_id/Actions/Manager.Reset
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ResetType":type
}
257

<!-- PDF 第 293 页 -->
【参数说明】
表4-132 HDM重启参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions
TOKEN 请求消息的认证令牌
创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
ResetType 字符串 ForceRestart重启HDM
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Managers/1/Actions/Manager.Reset
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ResetType":"ForceRestart"
}
【应答示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
258

<!-- PDF 第 294 页 -->
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
@Message.ExtendedInfo.Message 字符串 ExtendedInfo中详细信息
MessageId 字符串 消息ID
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
【修改记录】
(1) HDM-1.30.09：修改响应码为200，增加响应体
(2) HDM-6.02：修正字段为Message
### 4.4.21 HDM主备切换
【功能描述】
HDM固件主备切换。
【所属权限模块】
维护诊断
【命令格式】
POST https://device_ip/redfish/v1/Managers/manager_id/Actions/Manager.RollBack
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
}
【参数说明】
表4-133 HDM主备切换参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
259

<!-- PDF 第 295 页 -->
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/Managers/1/Actions/Manager.RollBack
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
}
【应答示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageId": "Base.1.0.Success",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
@Message.ExtendedInfo.Message 字符串 ExtendedInfo中详细信息
MessageId 字符串 消息ID
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
260

<!-- PDF 第 296 页 -->
【修改记录】
(1) 1.30.09：响应码为200，增加响应体
(2) HDM-6.02：修正字段为Message
### 4.4.22 查询网口列表
【功能描述】
查询网口列表。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-134 查询网口列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#EthernetInterfaceCollection.EthernetInterfaceCollection",
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces",
"@odata.type": "#EthernetInterfaceCollection.EthernetInterfaceCollection",
"Description": "Collection of Ethernet Interfaces for this Manager",
"Members": [
261

<!-- PDF 第 297 页 -->
{
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/eth0"
},
{
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/eth1"
}
],
"Members@odata.count": 2,
"Name": "Ethernet Network Interface Collection",
"Oem": {
"Public": {
"PortMode": "Bonding",
：
"NcsiEnabled" false
}
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
表4-135 查询网口列表信息返回值
字段 类型 字段说明
@odata.context 字符串 网口列表资源的OData描述信息
@odata.id 字符串 网口集合资源的访问路径
@odata.type 字符串 网口集合资源类型
Description 字符串 网络列表资源信息的描述
Members 数组 网口列表信息查询路径
Members@odata.count 数值 网口设备个数
Name 字符串 网口集合资源名称
网口模式：
Normal： 正常模式
Oem.Public.PortMode 字符串
Bonding：bonding模式
Activestandby: 网口自适应模式
NCSI使能
Oem.Public.NcsiEnabled 布尔 true
false
【修改记录】
(1) HDM-1.30.09调整网口集合显示
262

<!-- PDF 第 298 页 -->
(2) HDM-1.30.12新增字段Oem.Public.PortMode
(3) HDM-2.52 新增字段Oem.Public.NcsiEnabled
(4) HDM-6.17 新增Name字段
### 4.4.23 设置网口模式
【功能描述】
设置BMC网口模式
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"Oem":{
"Public":{
"PortMode":value
}
}
}
【参数说明】
表4-136 设置网口模式参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
网口模式：
Normal：正常模式
Oem.Public.PortMode 字符串
Bonding：bonding模式
Activestandby：网口自适应模式
【使用实例】
【请求样例】
263

<!-- PDF 第 299 页 -->
PATCH https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"Oem":{
"Public":{
"PortMode": "Bonding"
}
}
}
【返回示例】
{
"@odata.context":
"/redfish/v1/$metadata#EthernetInterfaceCollection.EthernetInterfaceCollection",
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces",
"@odata.type": "#EthernetInterfaceCollection.EthernetInterfaceCollection",
"Description": "Collection of Ethernet Interfaces for this Manager",
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/eth0"
},
{
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/eth1"
}
],
"Members@odata.count": 2,
"Name": "Ethernet Network Interface Collection",
"Oem": {
"Public": {
"PortMode": "Bonding"
}
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
【修改记录】
(1) HDM-1.30.07接口新增
(2 HDM-1.30.12 功能名称从“设置网口自适应开闭”修改成“设置网口模式”；相应的删除字段
ActiveStandbyMode；新增字段Oem.Public.PortMode
264

<!-- PDF 第 300 页 -->
### 4.4.24 查询指定网口信息
【功能描述】
查询指定网口信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces/networkinterface_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-137 查询网络信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
networkinterface_id 指定网口的ID名称 由网口列表中查询
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces/eth1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#EthernetInterface.EthernetInterface",
"@odata.id": "/redfish/v1/Managers/manager_id/EthernetInterfaces/eth0",
"@odata.type": "#EthernetInterface.v1_4_0.EthernetInterface",
"AutoNeg": true,
"Description": "Ethernet Interface eth0",
"FQDN": "HDM638889.h3c.com",
"FullDuplex": true,
"HostName": "HDM638889",
"IPv4Addresses": [
265

<!-- PDF 第 301 页 -->
{
"Address": "0.0.0.0",
"AddressOrigin": "DHCP",
"Gateway": "0.0.0.0",
"SubnetMask": "0.0.0.0"
}
],
"IPv6Addresses": [
{
"Address": "fe80::327b:acff:fec1:20ab",
"AddressOrigin": "LinkLocal",
"PrefixLength": 64
}
],
"IPv6DefaultGateway": "::",
"IPv6StaticAddresses": [],
"Id": "eth0",
"InterfaceEnabled": true,
"Links": {
"Oem": {
"Public": {
"EthernetInterface": {
"@odata.id": "/redfish/v1/Systems/1/EthernetInterfaces"
}
}
}
},
"MACAddress": "30:7B:AC:C1:20:AB",
"MTUSize": 1500,
"MaxIPv6StaticAddresses": 16,
"Name": "eth0",
"NameServers": [
"10.99.205.2"
],
"Oem": {
"Public": {
"IPv4Enabled":true,
"IPv6Enabled":true,
"AdaptiveFlag": false,
"ManagementNetworkPort@Redfish.AllowableValues": [
{
"LinkStatus": "Connected",
"Location": "PCIeSlot1"
"Type": "Dedicated"
},
{
"LinkStatus": "Connected",
"Location": "PCIeSlot1"
266

<!-- PDF 第 302 页 -->
"PortNumber": 0,
"Type": "Shared"
},
{
"LinkStatus": "Disconnected",
"Location": "PCIeSlot1"
"PortNumber": 1,
"Type": "Shared"
},
{
"LinkStatus": "Disconnected",
"Location": "PCIeSlot1"
"PortNumber": 2,
"Type": "Shared"
},
{
"LinkStatus": "Disconnected",
"Location": "PCIeSlot1"
"PortNumber": 3,
"Type": "Shared"
}
]
}
},
"PermanentMACAddress": "30:7B:AC:C1:20:AB",
"SpeedMbps": 1000,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"VLAN": {
"VLANEnable": false,
"VLANId": 0
}
}
响应码：
200
【输出说明】
表4-138 查询网口信息返回值
字段 类型 字段说明
指定网口资源模型的
@odata.context 字符串
OData描述信息
@odata.id 字符串 指定网口资源的访问路径
@odata.type 字符串 指定网口资源类型
267

<!-- PDF 第 303 页 -->
字段 类型 字段说明
Description 字符串 指定网口资源信息的描述
AutoNeg 布尔型 自动协商是否开启
FQDN 字符串 HDM的全称域名
FullDuplex 布尔型 全双工是否开启
HostName 字符串 主机名
IPv4Addresses.Address 字符串 IPv4地址
IPv4Addresses.AddressOrigin 字符串 IPv4协议类型
IPv4Addresses.Gateway 字符串 IPv4网关
IPv4Addresses.SubnetMask 字符串 IPv4子网掩码
IPv6Addresses.Address 字符串 IPv6地址
IPv6Addresses.AddressOrigin 字符串 IPv6协议类型
IPv6Addresses.PrefixLength 数值 IPv6前缀长度
IPv6DefaultGateway 字符串 IPv6默认网关
IPv6StaticAddresses 数组 IPv6静态地址
Id 字符串 网口ID
Link.Oem.Public.EthernetInterface 对象 网口资源路径
Oem.Public.ManagementNetworkPort@R
数组
edfish.AllowableValues
端口连接状态：
LinkStatus 字符串 Connected
Disconnected
PortNumber 数值 共享端口的端口号
端口类型：
Type 字符串 Dedicated专用口
Shared 共享口
InterfaceEnabled 布尔型 网口是否使能
MACAddress 字符串 MAC地址
MTUSize 数值 MTU最大值
MaxIPv6StaticAddresses 数值 IPv6静态地址最大长度
Name 字符串 网口名称
268

<!-- PDF 第 304 页 -->
字段 类型 字段说明
DNS服务器IP地址信息列
NameServers 数组
表
Oem.Public.IPv4Enabled 布尔 IPv4使能
Oem.Public.IPv6Enabled 布尔 IPv6使能
端口自适应模式
Oem.Public.AdaptiveFlag 布尔型 true：打开
false：关闭
PermanentMACAddress 字符串 固定MAC地址
SpeedMbps 数值 传输速率，单位Mbps
VLAN.VLANEnable 布尔 VLAN是否使能
VLAN.VLANId 数值 VLAN ID
Status.Health 字符串 健康状态
Status.State 字符串 健康状态使能
网卡位置：主板显示
Location 字符串 “mainboard”其余显示
PCIeSlot+slot
【修改记录】
(1) HDM-1.30.06 新增字段Oem.Public.AdaptiveFlag
(2) HDM-1.30.09 新增字段Link.Oem.Public.EthernetInterface和IPv6StaticAddresses
(3) HDM-1.30.13 新 增 字 段
Link.Oem.Public.ManagementNetworkPort@Redfish.AllowableValues{LinkStatus, PortNumber,
Type}
(4) HDM-2.92：新增字段Oem.Public.Location
(5) HDM-2.97：新增字段Oem.Public.{IPv4Enabled,IPv6Enabled}
(6) HDM-6.17：修改 Link.Oem.Public.EthernetInterface、MTUSize、VLAN.VLANEnable、
MaxIPv6StaticAddresses、SpeedMbps字段类型
### 4.4.25 设置网口信息
【功能描述】
设置指定的网口信息。
【所属权限模块】
常规配置
269

<!-- PDF 第 305 页 -->
【命令格式】
PATCH
https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces/networkinterface_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"IPv4Addresses":[{
"Address":"10.10.10.10",
"SubnetMask":"255.255.255.0",
"Gateway":"10.10.10.1",
"AddressOrigin":"Static"
}],
"IPv6Addresses":[{
"Address":"2015::1",
"PrefixLength":64,
"AddressOrigin":"Static"
}],
"IPv6StticAddresses":[{
"Address":"2015::1",
"PrefixLength":64
}],
"IPv6DefaultGateway":"2015::9",
"HostName":"HDM2019",
"VLAN":{
"VLANEnable":true,
"VLANId":60
},
"NameServers": [
"10.10.10.254",
"10.10.10.253"
],
"Oem":{
"Public":{
"IPv4Enabled":true,
"IPv6Enabled":true
}
}
}
270

<!-- PDF 第 306 页 -->
【参数说明】
表4-139 设置网络信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
networkinterface_id 网络名称 由网口列表中查询
IPv4Addresses.Address 字符串 IPv4地址
IPv4Addresses.Gateway 字符串 IPv4网关
IPv4Addresses.SubnetMask 字符串 IPv4子网掩码
IPv4地址获取模式：
IPv4Addresses.AddressOrigin 字符串
“Static”或“DHCP”
IPv6Addresses.Address 字符串 IPv6地址
IPv6Addresses.PrefixLength 数值 ipv6地址前缀长度
IPv6Addresses.AddressOrigin 字符串 IPv6地址获取模式“Static”或“DHCPv6”
IPv6StaticAddresses 数组 IPv6静态地址
IPv6DefaultGateway 字符串 IPv6默认网关
HostName 字符串 主机名
Vlan 数值 VLAN ID
BMC管理网口地址为动态模式时，所需的DNS
服务器信息。格式为：
[
NameServers 数组
"主DNS服务器IPv4或IPv6地址",
"备DNS服务器IPv4或IPv6地址"
]
Oem.Public.IPv4Enabled 布尔 IPv4使能
Oem.Public.IPv6Enabled 布尔 IPv6使能
【使用说明】
• 当设置IP地址获取模式为“DHCP” 、“DHCPv6”时，不可同时设置其他参数。
271

<!-- PDF 第 307 页 -->
• Oem.Public.{IPv4Enabled,IPv6Enabled}两个字段，对共享口全部设置为false时，可用于关
闭共享口。注意：专用口暂不支持该方式禁用。
【使用实例1】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/EthernetInterfaces/eth0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"IPv4Addresses":[{
"Address":"10.10.10.10",
"SubnetMask":"255.255.255.0",
"Gateway":"10.10.10.1",
"AddressOrigin":"Static"
}],
"IPv6Addresses":[{
"Address":"2015::1",
"PrefixLength":64,
"AddressOrigin":"Static"
}],
"IPv6StaticAddresses":[{
"Address":"2015::1",
"PrefixLength":64
}],
"IPv6DefaultGateway":"2015::9",
"HostName":"HDM638889",
"VLAN":{
"VLANEnable":true,
"VLANId":60
}
"NameServers": [
"10.10.10.254",
"10.10.10.253"
],
"Oem":{
"Public":{
"IPv4Enabled":true,
"IPv6Enabled":true
}
}
}
响应码：
200
272

<!-- PDF 第 308 页 -->
【输出说明1】
返回状态码200，返回值如下：
{
"@odata.context": "/redfish/v1/$metadata#EthernetInterface.EthernetInterface",
"@odata.id": "/redfish/v1/Managers/manager_id/EthernetInterfaces/eth0",
"@odata.type": "#EthernetInterface.v1_4_0.EthernetInterface",
"AutoNeg": true,
"Description": "Ethernet Interface eth0",
"FQDN": "HDM638889.h3c.com",
"FullDuplex": true,
"HostName": "HDM638889",
"IPv4Addresses":[
{
"Address":"10.10.10.10",
"SubnetMask":"255.255.255.0",
"Gateway":"10.10.10.1",
"AddressOrigin":"Static"
}
],
"IPv6Addresses":[
{
"Address": "fe80::c636:6bff:fe3f:aa22",
"AddressOrigin": "LinkLocal",
"PrefixLength": 64
},
{
"Address":"2015::1",
"PrefixLength":64,
"AddressOrigin":"Static"
}
],
"IPv6DefaultGateway":"2015::9",
"IPv6StaticAddresses":[
{
"Address":"2015::1",
"AddressOrigin": "Static",
"PrefixLength":64
273

<!-- PDF 第 309 页 -->
}
],
"Id": "eth0",
"InterfaceEnabled": true,
"Links": {
"Oem": {
"Public": {
"EthernetInterface": {
"@odata.id": "/redfish/v1/Systems/1/EthernetInterfaces"
}
}
}
},
"MACAddress": "30:7B:AC:C1:20:AB",
"MTUSize": 1500,
"MaxIPv6StaticAddresses": 16,
"Name": "eth0",
"NameServers": [
"10.10.10.254",
"10.10.10.253"
],
"Oem": {
"Public": {
"IPv4Enabled":true,
"IPv6Enabled":true,
"AdaptiveFlag": false,
"ManagementNetworkPort@Redfish.AllowableValues": [
{
"LinkStatus": "Connected",
"Type": "Dedicated"
},
{
"LinkStatus": "Connected",
"PortNumber": 0,
"Type": "Shared"
},
{
274

<!-- PDF 第 310 页 -->
"LinkStatus": "Disconnected",
"PortNumber": 1,
"Type": "Shared"
},
{
"LinkStatus": "Disconnected",
"PortNumber": 2,
"Type": "Shared"
},
{
"LinkStatus": "Disconnected",
"PortNumber": 3,
"Type": "Shared"
}
]
}
},
"PermanentMACAddress": "30:7B:AC:C1:20:AB",
"SpeedMbps": 1000,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"VLAN":{
"VLANEnable":true,
"VLANId":60
}
}
【使用实例2-关闭共享口】
【请求样例】
PATCH https://192.168.34.157/redfish/v1/Managers/1/EthernetInterfaces/eth0
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"Oem":{
275

<!-- PDF 第 311 页 -->
"Public":{
"IPv4Enabled":false,
"IPv6Enabled":false
}
}
}
响应码：
200
【输出说明2】
返回状态码200，返回值如下：
{
"@odata.context":
"/redfish/v1/$metadata#EthernetInterface.EthernetInterface(FQDN,Id,NameServers,AutoNeg,S
peedMbps,HostName,FullDuplex,Description,Status,MACAddress,Name,Oem,MaxIPv6StaticAddress
es,Links,MTUSize,PermanentMACAddress,InterfaceEnabled)",
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/eth0",
"@odata.type": "#EthernetInterface.v1_4_0.EthernetInterface",
"FQDN": "HDM.",
"HostName": "HDM",
"Id": "eth0",
"MACAddress": "3C:22:03:01:10:49",
"MTUSize": 1500,
"MaxIPv6StaticAddresses": 16,
"Name": "Manager Ethernet Interface",
"NameServers": [
"::"
],
"PermanentMACAddress": "3C:22:03:01:10:49",
"SpeedMbps": 10,
"VLAN": []
}
【修改记录】
(1) HDM-1.11.31添加字段AddressOrigin
(2) HDM-1.30.09添加字段IPv6StaticAddresses、IPv6DefaultGateway、HostName、Vlan
(3) 修改响应码为200，增加响应体
(4) (仅)HDM-1.30.18P5X,B05：增加字段NameServers
(5) HDM-2.97：新增字段Oem.Public.{IPv4Enabled,IPv6Enabled}
(6) HDM-3.36：补充说明与示例【使用实例2-关闭共享口】，Oem.Public.{IPv4Enabled,IPv6Enabled}，
对共享口全部设置false时，可关闭共享口
### 4.4.26 查询虚拟媒体集合资源
【功能描述】
查询虚拟媒体集合资源。
276

<!-- PDF 第 312 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
无
【参数说明】
表4-140 查询虚拟媒体集合资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#VirtualMediaCollection.VirtualMediaCollection",
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia",
"@odata.type": "#VirtualMediaCollection.VirtualMediaCollection",
"Description": "Collection of Virtual Media redirected to host via this Manager",
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia/HD"
},
{
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia/CD"
}
],
"Members@odata.count": 2,
"Name": "Virtual Media Collection"
}
响应码：
200
277

<!-- PDF 第 313 页 -->
【输出说明】
表4-141 查询虚拟媒体集合资源返回参数说明
字段 类型 字段说明
虚拟媒体集合资源模型的OData 描述信
@odata.context 字符串
息
@odata.id 字符串 虚拟媒体集合资源的访问路径
@odata.type 字符串 虚拟媒体集合资源的类型
Description 字符串 虚拟媒体集合资源的描述
Name 字符串 虚拟媒体集合资源的名称
Members@odata.count 数值 当前可以连接的虚拟媒体资源数量
Members 虚拟媒体资源列表
@odata.id 字符串 单个虚拟媒体节点的访问路径
### 4.4.27 查询虚拟媒体CD资源
【功能描述】
查询虚拟媒体CD资源。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia/CD
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
无
【参数说明】
表4-142 查询虚拟媒体CD资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
278

<!-- PDF 第 314 页 -->
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/CD
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#VirtualMedia.VirtualMedia(Name,Id)"
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia/CD",
"@odata.type": "#VirtualMedia.v1_0_3.VirtualMedia",
"Connected": [
{
"ImageName": "bnx2x-1.714.18-dd-xs6.5-3.10.0+2-x86_64.iso",
"MediaIndex": "0",
"MediaTypes": "CD/DVD"
},
{
"ImageName": "netxtreme2-7.14.46-dd-sles11sp3-3.0.76_0.11-x86_64.iso",
"MediaIndex": "1",
"MediaTypes": "CD/DVD"
}
],
"Id": "CD",
"Name": "VirtualMedia",
"NotConnected": [
{
"ID": "1",
"ImageName": "netxtreme2-7.14.46-dd-sles12sp2-4.4.21_69-x86_64.iso",
"MediaTypes": "CD/DVD"
},
{
"ID": "3",
"ImageName": "REPO-1.11.02.iso",
"MediaTypes": "CD/DVD"
},
{
"ID": "2",
"ImageName": "ONEStor-Ubuntu_14.04.3.18.iso",
"MediaTypes": "CD/DVD"
}
]
}
响应码：
200
279

<!-- PDF 第 315 页 -->
【输出说明】
表4-143 查询虚拟媒体CD资源返回参数说明
字段 类型 字段说明
虚拟媒体CD资源模型的OData描
@odata.context 字符串
述信息
@odata.id 字符串 虚拟媒体CD资源的访问路径
@odata.type 字符串 虚拟媒体CD资源的类型
Id 字符串 虚拟媒体资源的ID
Name 字符串 虚拟媒体资源的名称
媒体镜像类型：
MediaTypes 字符串
"CD/DVD"
ImageName 字符串 镜像名称
MediaIndex 字符串 媒体实例
Connected 字符串 已连接的镜像
NotConnected 字符串 未连接的镜像
### 4.4.28 查询虚拟媒体HD资源
【功能描述】
查询虚拟媒体HD资源。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia/HD
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
无
【参数说明】
表4-144 查询虚拟媒体HD资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
TOKEN 请求消息的认证令牌 由/redfish/v1/SessionService/Sessions创
280

<!-- PDF 第 316 页 -->
参数 参数说明 取值
建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/HD
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#VirtualMedia.VirtualMedia(Name,Id)",
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia/HD",
"@odata.type": "#VirtualMedia.v1_2_0.VirtualMedia",
"Id": "HD",
"Name": "VirtualMedia",
"Connected": [
{
"MediaIndex": "0",
"ImageName": "testa.img",
"MediaTypes": "Hard disk"
},
{
"MediaIndex ": "1",
"ImageName": "testb.img",
"MediaTypes": "Hard disk"
}
],
"NotConnected": [
{
"ID": "1",
"ImageName": "test1.img",
"MediaTypes": "Hard disk"
},
{
"ID": "2",
"ImageName": "test2.img",
"MediaTypes": "Hard disk"
}
]
}
说明：与 一致
CD
响应码：
200
281

<!-- PDF 第 317 页 -->
【输出说明】
表4-145 查询虚拟媒体HD资源返回参数说明
字段 类型 字段说明
虚拟媒体HD资源模型的OData 描
@odata.context 字符串
述信息
@odata.id 字符串 虚拟媒体HD资源的访问路径
@odata.type 字符串 虚拟媒体HD资源的类型
Id 字符串 虚拟媒体资源的ID
Name 字符串 虚拟媒体资源的名称
MediaIndex 字符串 虚拟媒体索引
媒体镜像类型：
MediaTypes 字符串
"Hard disk"
ImageName 字符串 镜像名称
### 4.4.29 连接虚拟媒体CD
【功能描述】
连接虚拟媒体。
【所属权限模块】
远程媒体
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia/CD/Oem/Public/Actions/Vi
rtualMedia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
NFS:
{
"VmmControlType":"Connect",
"Image":"nfs://IP/Share/ERP.iso"
}
CIFS:
{
"VmmControlType":"Connect",
"Image":"cifs://user:password@IP/img/ERP.iso"
}
282

<!-- PDF 第 318 页 -->
表4-146 连接虚拟媒体参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
VmmControlType 虚拟媒体操作类型 Connect： 连接虚拟媒体
uri连接：支持协议： NFS、CIFS
Image 虚拟媒体镜像 uri image_name名称(如：ERP.iso)长度最长
128.
【使用实例1】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/CD/Oem/Public/Actions/VirtualMe
dia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"VmmControlType":"Connect",
"Image":"nfs://192.168.190.51/Share/image.so"
}
【返回示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"@odata.type": "#TaskCollection.TaskCollection",
"Id": "1",
"Messages": [],
"Name": "Media Mounting Task",
"StartTime": "2020-08-11T21:28:30+09:00",
"TaskState": "Mounting"
}
返回码
202
【使用实例2】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/CD/Oem/Public/Actions/VirtualMe
dia.VmmControl
【请求头】
X-Auth-Token:TOKEN
283

<!-- PDF 第 319 页 -->
Content-Type: application/json
【请求消息体】
{
"VmmControlType":"Connect",
"Image":"cifs://user123:pass123@192.168.190.51/img/image.so"
}
【返回示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"@odata.type": "#TaskCollection.TaskCollection",
"Id": "1",
"Messages": [],
"Name": "Media Mounting Task",
"StartTime": "2020-08-11T21:28:30+09:00",
"TaskState": "Mounting"
}
返回码
202
【输出说明】
返回状态码202，表示操作成功。
字段 类型 字段说明
@odata.context 字符串 连接虚拟媒体资源TaskService的OData 描述信息
@odata.type 字符串 连接虚拟媒体资源TaskService的类型
@odata.id 字符串 连接虚拟媒体资源TaskService的访问路径
Id 字符串 连接虚拟媒体资源TaskService的ID
Messages 字符串 连接虚拟媒体资源TaskService的详细信息
Name 字符串 连接虚拟媒体资源TaskService的名称
StartTime 字符串 连接虚拟媒体资源TaskService的开始时间
TaskState 字符串 连接虚拟媒体资源TaskService的任务状态
【修改记录】
(1) HDM-1.30.06：协议新增CIFS支持
(2) HDM-1.30.12：增加返回体，返回码修改为200
(3) HDM-2.09.00：返回体修改，返回码由200修改成202
(4) HDM-2.99：image_name名称长度最长由256修改成128
284

<!-- PDF 第 320 页 -->
### 4.4.30 连接虚拟媒体HD
【功能描述】
连接虚拟媒体。
【所属权限模块】
远程媒体
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia/HD/Oem/Public/Actions/Vi
rtualMedia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
NFS:
{
"VmmControlType":"Connect",
"Image":"nfs://IP/Share/ERP.iso"
}
CIFS:
{
"VmmControlType":"Connect",
"Image":"cifs://user:password@IP/img/ERP.iso"
}
表4-147 连接虚拟媒体参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
VmmControlType 虚拟媒体操作类型 Connect： 连接虚拟媒体
uri连接：支持协议： NFS、CIFS
Image 虚拟媒体镜像 uri image_name名称(如：ERP.iso)长度最长
128.
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/HD/Oem/Public/Actions/VirtualMe
dia.VmmControl
【请求头】
X-Auth-Token:TOKEN
285

<!-- PDF 第 321 页 -->
Content-Type: application/json
【请求消息体】
{
"VmmControlType":"Connect",
"Image":"nfs://192.168.190.51/Share/image.so"
}
【返回示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"@odata.type": "#TaskCollection.TaskCollection",
"Id": "1",
"Messages": [],
"Name": "Media Mounting Task",
"StartTime": "2020-08-11T21:28:30+09:00",
"TaskState": "Mounting"
}
返回码
202
【输出说明】
返回状态码202，表示操作成功。
字段 类型 字段说明
@odata.context 字符串 连接虚拟媒体资源TaskService的OData 描述信息
@odata.type 字符串 连接虚拟媒体资源TaskService的类型
@odata.id 字符串 连接虚拟媒体资源TaskService的访问路径
Id 字符串 连接虚拟媒体资源TaskService的ID
Messages 字符串 连接虚拟媒体资源TaskService的详细信息
Name 字符串 连接虚拟媒体资源TaskService的名称
StartTime 字符串 连接虚拟媒体资源TaskService的开始时间
TaskState 字符串 连接虚拟媒体资源TaskService的任务状态
【修改记录】
(1) HDM-3.31：接口新增
### 4.4.31 断开虚拟媒体CD
【功能描述】
断开虚拟媒体。
286

<!-- PDF 第 322 页 -->
【所属权限模块】
远程媒体
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia/CD/Oem/Public/Actions/Vi
rtualMedia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
{
"VmmControlType": value
}
【参数说明】
表4-148 断开虚拟媒体参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
value 断开连接 Disconnect： 断开虚拟媒体
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/CD/Oem/Public/Actions/VirtualMe
dia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"VmmControlType":"Disconnect"
}
【返回示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageArgs": "[]",
287

<!-- PDF 第 323 页 -->
"MessageId": "Base.1.0.Success",
"RelatedProperties": "[]",
"Resolution": "None",
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": " VirtualMedia has been disconnected succesfully. See ExtendedInfo for
more information."
}
}
返回码
200
【输出说明】
返回状态码200，表示操作成功。
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
Message 字符串 ExtendedInfo中详细信息
MessageArgs 数组 信息参数
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
【修改记录】
(1) HDM-1.30.12：增加返回体，返回码修改为200
(2) HDM-6.02：修正字段为Message
### 4.4.32 断开虚拟媒体HD
【功能描述】
断开虚拟媒体。
【所属权限模块】
远程媒体
288

<!-- PDF 第 324 页 -->
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/VirtualMedia/HD/Oem/Public/Actions/Vi
rtualMedia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
{
"VmmControlType": value
}
【参数说明】
表4-149 断开虚拟媒体参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
value 断开连接 Disconnect： 断开虚拟媒体
【使用实例】
【请求样例】
POST
https://192.168.18.18/redfish/v1/Managers/1/VirtualMedia/HD/Oem/Public/Actions/VirtualMe
dia.VmmControl
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"VmmControlType":"Disconnect"
}
【返回示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageArgs": "[]",
"MessageId": "Base.1.0.Success",
"RelatedProperties": "[]",
"Resolution": "None",
289

<!-- PDF 第 325 页 -->
"Severity": "OK"
}
],
"code": "Base.1.0.GeneralError",
"message": " VirtualMedia has been disconnected succesfully. See ExtendedInfo for
more information."
}
}
返回码
200
【输出说明】
返回状态码200，表示操作成功。
字段 类型 字段说明
@odata.type 字符串 消息资源的 OData 描述信息
Message 字符串 ExtendedInfo中详细信息
MessageArgs 数组 信息参数
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Resolution 字符串 解决建议
严重性：Redfish 支持的严重级别包括： OK、
Severity 字符串
Warning、Critical
code 字符串 指示消息注册表中特定消息 ID 的字符串
message 字符串 详细信息
【修改记录】
(1) HDM-3.31：接口新增
(2) HDM-6.02：修正字段为Message
### 4.4.33 查询日志服务集合资源信息
【功能描述】
查询服务器当前日志服务集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/LogServices
【请求头】
290

<!-- PDF 第 326 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【请求体】
无
【参数说明】
表4-150 查询日志服务集合资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【输出说明】
{
"@odata.context": "/redfish/v1/$metadata#LogServiceCollection.LogServiceCollection",
"@odata.id": "/redfish/v1/Managers/1/LogServices",
"@odata.type": "#LogServiceCollection.LogServiceCollection",
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/FirmwareUpdateLog"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/ConfigurationLog"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/HardwareUpdateLog"
}
],
"Members@odata.count": 4,
"Name": "LogService Collection"
}
响应码：
200
表4-151 查询日志服务集合资源返回参数说明
字段 类型 字段说明
@odata.context 字符串 日志服务集合资源模型OData 描述信息
@odata.id 字符串 日志服务集合资源模型的访问路径
291

<!-- PDF 第 327 页 -->
字段 类型 字段说明
@odata.type 字符串 日志服务集合资源模型的类型
Name 字符串 日志服务集合资源模型的名称
Members@odata.count 数值 当前日志服务资源数量
Members 日志服务资源列表
@odata.id 字符串 单个日志服务资源节点的访问路径
【修改记录】
(1) HDM-1.30.06 接口新增
### 4.4.34 查询指定日志服务资源信息
【功能描述】
查询服务器当前日志服务资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/LogServices/LogService_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-152 查询指定日志服务资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/LogServices/AuditLog
【请求头】
X-Auth-Token:TOKEN
292

<!-- PDF 第 328 页 -->
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogService.LogService(MaxNumberOfRecords,Date
Time,Entries,Id,DateTimeLocalOffset,Description,Name,ServiceEnabled)",
"@odata.type": "#LogService.v1_1_0.LogService",
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog",
"DateTime": "2019-11-04T09:15:47+08:00",
"DateTimeLocalOffset": "UTC+08:00",
"Description": "AuditLog for this manager",
"Entries": {
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries"
},
"Id": "AuditLog",
"MaxNumberOfRecords": 1000,
"Name": "AuditLog",
"ServiceEnabled": true,
}
响应码：
200
【输出说明】
表4-153 指定日志服务资源信息返回值
字段 类型 字段说明
@odata.context 字符串 指定日志服务资源模型的OData描述信息
@odata.id 字符串 指定日志服务资源的访问路径
@odata.type 字符串 指定日志服务资源的类型
Id 字符串 指定日志服务资源的ID
Name 字符串 指定日志服务资源的名称
Description 字符串 指定日志服务资源的描述信息
MaxNumberOfRecord 数字 指定日志服务资源的最大可记录日志条数
DateTime 字符串 指定日志服务资源的系统时间
DateTimeLocalOffset 字符串 指定日志服务资源的时区
指定日志服务资源的启用状态：
ServiceEnabled 字符串 true
false
Entries 对象 日志集合资源的访问路径
293

<!-- PDF 第 329 页 -->
【修改记录】
(1) HDM-1.30.06 接口新增
(2) HDM-1.30.10 字段DateTimeLocalOffset显示从"UTC"修改成"UTC+08:00"的格式
### 4.4.35 查询日志集合资源信息
【功能描述】
查询服务器当前日志集合资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https: //device_ip/redfish/v1/ Managers/manager_id/LogServices/Log_id/Entries
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-154 查询日志集合资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/LogServices/AuditLog/Entries
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#LogEntryCollection.LogEntryCollection",
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries",
"@odata.type": "#LogEntryCollection.LogEntryCollection",
"Description": "Collection of entries for this log service",
"Members": [
294

<!-- PDF 第 330 页 -->
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/38"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/37"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/36"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/35"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/34"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/33"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/32"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/31"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/30"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/29"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/28"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/27"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/26"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/25"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/24"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/23"
},
295

<!-- PDF 第 331 页 -->
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/22"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/21"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/20"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/19"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/18"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/17"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/16"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/15"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/14"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/13"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/12"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/11"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/10"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/9"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/8"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/7"
},
296

<!-- PDF 第 332 页 -->
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/6"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/5"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/4"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/3"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/2"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/1"
}
],
"Members@odata.count": 38,
"Members@odata.nextLink":
"/redfish/v1/Managers/1/LogServices/AuditLog/Entries?$skip=50",
"Name": "Log Service Entries Collection"
}
响应码：
200
【输出说明】
表4-155 查询日志集合资源返回值
字段 类型 字段说明
@odata.context 字符串 日志集合资源模型的 OData描述信息
@odata.id 字符串 日志服务集合资源的访问路径
@odata.type 字符串 日志集合资源的类型
Name 字符串 日志集合资源的名称
Members@odata.count 数字 当前日志资源数量
Members 日志资源列表
@odata.id 字符串 单个日志资源节点的访问路径
Members@odata.nextLink 字符串 下一分页的URL路径
【修改记录】
(1) HDM-1.30.06 接口新增
297

<!-- PDF 第 333 页 -->
### 4.4.36 查询日志资源信息
【功能描述】
查询服务器当前日志资源信息。
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Managers/manager_id/LogServices/LogService_id/Entries/Entr
ies_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-156 查询日志资源说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/LogServices/AuditLog/Entries/145
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#LogEntry.LogEntry(Oem,Id,Name,Message,Created)",
"@odata.id": "/redfish/v1/Managers/1/LogServices/AuditLog/Entries/145",
"@odata.type": "#LogEntry.v1_1_1.LogEntry",
"Created": "2019-11-04 08:37:55.941",
"EntryType": "Oem",
"Id": 145,
"Message": "HTTPS login from IP:192.168.10.26 user:admin",
298

<!-- PDF 第 334 页 -->
"Name": "AuditLog",
"Oem": {
"Public": {
"Address": "192.168.10.26",
"Hostname": "HDM210200A00TH177000003",
"Interface": "LAN",
"User": "admin"
}
}
}
响应码：
200
【输出说明】
表4-157 查询日志资源返回值
字段 类型 字段说明
@odata.context 字符串 日志资源模型的 OData描述信息
@odata.id 字符串 日志资源的访问路径
@odata.type 字符串 日志资源的类型
Name 字符串 日志资源的名称
Created 字符串 日志创建时间
日志类型：
Event
EntryType 字符串
SEL
Oem
Message 字符串 日志描述信息
Id 数字 事件ID
Oem.Public.Address 字符串 主机地址
Oem.Public.Hostname 字符串 主机名
接口类型：
"N/A"：Unknow session type
"LAN"
"SERIAL"
"SERIAL_TERMINAL"
Oem.Public.Interface 字符串 "KCS"
"BT"
"IPMB"
"WEB"
"USB"
"USB_SPECIAL"
299

<!-- PDF 第 335 页 -->
字段 类型 字段说明
"SSIF"
"KVM"
"CLI"
"SNMP"
Oem.Public.User 字符串 用户名
【修改记录】
(1) HDM-1.30.06 接口新增
### 4.4.37 查询VNC信息
【功能描述】
查询VNC信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/VncService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-158 查询VNC信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/VncService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
300

<!-- PDF 第 336 页 -->
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#VncService.VncService(ComplexityCheck,NumberOfActivatedSessions,S
essionTimeoutMinutes,MaximumNumberOfSessions)",
"@odata.id": "/redfish/v1/Managers/1/VncService",
"@odata.type": "#VncService.v1_0_0.VncService",
"ComplexityCheck": false,
"MaximumNumberOfSessions": 2,
"NumberOfActivatedSessions": 0,
"SessionTimeoutMinutes": 10
}
响应码：
200
【输出说明】
表4-159 查询VNC信息返回值
字段 类型 字段说明
VNC信息资源模型的OData 描述信
@odata.context 字符串
息
@odata.id 字符串 VNC信息资源的访问路径
@odata.type 字符串 VNC信息资源的类型
MaximumNumberOfSessions 数值 VNC最大会话数
NumberOfActivatedSessions 数值 VNC当前会话数
ComplexityCheck 布尔型 VNC密码复杂度检查
SessionTimeoutMinutes 数值 会话超时时间
【修改记录】
(1) HDM-1.30.09 接口新增
(2) HDM-1.30.10 字段SSLEncryptionEnabled名称修改成ComplexityCheck
### 4.4.38 设置VNC信息
【功能描述】
设置VNC信息。
【所属权限模块】
安全控制
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/VncService
【请求头】
301

<!-- PDF 第 337 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"SessionTimeoutMinutes": SessionTimeoutMinutes_value,
"ComplexityCheck": ComplexityCheck_value,
"Password":" Password_value"
}
【参数说明】
表4-160 设置VNC信息参数说明
参数 参数说明 取值
登录设备的
device_ip IPv4或IPv6
IP地址
请求消息的
TOKEN 由/redfish/v1/SessionService/Sessions创建会话时获得
认证令牌
管理资源的
manager_id 当前所有机型取值为1
ID
请求消息的 可通过对相应资源发起GET 操作，从响应头中获取（对应于
ifmatch_value
匹配参数 “ETag”参数）
SessionTimeoutMinutes_value 数值 会话超时时间（分钟），5~30
使能VNC密码复杂度检查
关闭该功能时，密码要求如下：
• 密码长度为1～8个字符；
• 仅支持字母、数字、空格和特殊字符
ComplexityCheck_value 布尔型
`~!@#$%^&*()_+-=[]\{}|;':",./<>?，区分大小写。
• 开启该功能时，密码要求如下：
• 密码长度为8个字符，仅支持字母、数字、空格和特殊
字符`~!@#$%^&*()_+-=[]\{}|;':",./<>?，区分大小写；
• 至少包含大写字母、小写字母和数字中的两种字符；
• 至少包含一个空格或特殊字符；
Password_value 字符串 密码
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/VncService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
302

<!-- PDF 第 338 页 -->
{
"SessionTimeoutMinutes":10,
"ComplexityCheck": false,
"Password":"root"
}
响应码：
200
【输出说明】
{
"@odata.context":
"/redfish/v1/$metadata#VncService.VncService(ComplexityCheck,NumberOfActivatedSessions,S
essionTimeoutMinutes,MaximumNumberOfSessions)",
"@odata.id": "/redfish/v1/Managers/1/VncService",
"@odata.type": "#VncService.v1_0_0.VncService",
"ComplexityCheck": false,
"MaximumNumberOfSessions": 2,
"NumberOfActivatedSessions": 0,
"SessionTimeoutMinutes": 10
}
返回状态码200，表示操作成功。
表4-161 设置VNC信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 VNC信息资源模型的OData 描述信息
@odata.id 字符串 VNC信息资源的访问路径
@odata.type 字符串 VNC信息资源的类型
MaximumNumberOfSessions 数值 VNC最大会话数
NumberOfActivatedSessions 数值 VNC当前会话数
ComplexityCheck 布尔型 VNC密码复杂度检查
SessionTimeoutMinutes 数值 会话超时时间
【修改记录】
(1) HDM-1.30.09 接口新增
(2) HDM-1.30.10 字段SSLEncryptionEnabled名称修改成ComplexityCheck
### 4.4.39 查询KVM信息
【功能描述】
查询KVM信息。
303

<!-- PDF 第 339 页 -->
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/KvmService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-162 查询KVM信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会
TOKEN 请求消息的认证令牌
话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/Managers/1/KvmService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#KvmService.KvmService(PersistentUSBConnectionEnabled,NumberOfActi
vatedSessions,SessionTimeoutMinutes,MaximumNumberOfSessions)",
"@odata.id": "/redfish/v1/Managers/1/KvmService",
"@odata.type": "#KvmService.v1_0_0.KvmService",
"MaximumNumberOfSessions": 4,
"NumberOfActivatedSessions": 0,
"PersistentUSBConnectionEnabled": true,
"SessionTimeoutMinutes": 13
}
响应码：
200
304

<!-- PDF 第 340 页 -->
【输出说明】
表4-163 查询KVM信息返回值
字段 类型 字段说明
@odata.context 字符串 KVM信息资源模型的OData 描述信息
@odata.id 字符串 KVM信息资源的访问路径
@odata.type 字符串 KVM信息资源的类型
MaximumNumberOfSessions 数值 KVM最大会话数
NumberOfActivatedSessions 数值 KVM当前会话数
PersistentUSBConnectionEnabled 布尔型 虚拟键盘、鼠标持续连接使能
SessionTimeoutMinutes 数值 会话超时时间
【修改记录】
(1) HDM-1.30.10 接口新增
### 4.4.40 设置KVM信息
【功能描述】
设置KVM信息。
【所属权限模块】
安全控制
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/KvmService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
SessionTimeoutMinutes_value
"SessionTimeoutMinutes":
}
【参数说明】
表4-164 设置KVM信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
305

<!-- PDF 第 341 页 -->
参数 参数说明 取值
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应
ifmatch_value 请求消息的匹配参数
头中获取（对应于“ETag”参数）
SessionTimeoutMinutes 数值 会话超时时间（分钟）
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/Managers/1/KvmService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"SessionTimeoutMinutes":10
}
响应码：
200
【输出说明】
{
"@odata.context":
"/redfish/v1/$metadata#KvmService.KvmService(PersistentUSBConnectionEnabled,NumberOfActi
vatedSessions,SessionTimeoutMinutes,MaximumNumberOfSessions)",
"@odata.id": "/redfish/v1/Managers/1/KvmService",
"@odata.type": "#KvmService.v1_0_0.KvmService",
"MaximumNumberOfSessions": 4,
"NumberOfActivatedSessions": 0,
"PersistentUSBConnectionEnabled": true,
"SessionTimeoutMinutes": 13
}
返回状态码200，表示操作成功。
表4-165 设置KVM信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 KVM信息资源模型的OData 描述信息
@odata.id 字符串 KVM信息资源的访问路径
@odata.type 字符串 KVM信息资源的类型
306

<!-- PDF 第 342 页 -->
字段 类型 字段说明
MaximumNumberOfSessions 数值 KVM最大会话数
NumberOfActivatedSessions 数值 KVM当前会话数
PersistentUSBConnectionEnabled 布尔型 虚拟键盘、鼠标持续连接使能
SessionTimeoutMinutes 数值 会话超时时间
【修改记录】
(1) HDM-1.30.10 接口新增
### 4.4.41 查询串口列表
【功能描述】
查询串口列表。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/SerialInterfaces
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-166 查询串口列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET http://192.168.25.83/redfish/v1/Managers/1/SerialInterfaces
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
307

<!-- PDF 第 343 页 -->
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#SerialInterfaceCollection.SerialInterfaceCollection",
"@odata.id": "/redfish/v1/Managers/1/SerialInterfaces",
"@odata.type": "#SerialInterfaceCollection.SerialInterfaceCollection",
"Description": "Collection of Serial Interfaces for this System",
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/SerialInterfaces/IPMI-SOL"
}
],
"Members@odata.count": 1,
"Name": "Serial Interface Collection"
}
响应码：
200
【输出说明】
表4-167 查询串口列表信息返回值
字段 类型 字段说明
@odata.context 字符串 串口集合资源模型
@odata.id 字符串 串口集合资源的访问路径
@odata.type 字符串 串口集合资源类型
Description 字符串 串口集合资源描述信息
Members 数组 串口信息查询路径
Members@odata.count 数值 串口个数
Name 字符串 名称
【修改记录】
(1) HDM-1.30.09 接口新增
### 4.4.42 查询指定串口信息
【功能描述】
查询指定串口信息。
【所属权限模块】
查询模块
308

<!-- PDF 第 344 页 -->
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/SerialInterfaces/serialinterface_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-168 查询指定串口信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
manager_id 管理资源的ID 当前所有机型取值为1
serialinterface_id 串口id 由串口列表中查询
【使用实例】
【请求样例】
GET http://192.168.25.83/redfish/v1/Managers/1/SerialInterfaces/IPMI-SOL
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SerialInterface.SerialInterface",
"@odata.id": "/redfish/v1/Managers/1/SerialInterfaces/IPMI-SOL",
"@odata.type": "#SerialInterface.v1_1_2.SerialInterface",
"BitRate": "115200",
"DataBits": "8",
"Description": "IPMI Serial over LAN",
"FlowControl": "Hardware",
"Id": "IPMI-SOL",
"InterfaceEnabled": true,
"Name": "IPMI-SOL",
"Parity": "None",
"StopBits": "1"
}
响应码：
200
309

<!-- PDF 第 345 页 -->
【输出说明】
表4-169 查询串口信息返回值
字段 类型 字段说明
@odata.context 字符串 指定串口资源模型的OData描述信息
@odata.id 字符串 指定串口资源的访问路径
@odata.type 字符串 指定串口资源类型
波特率：
BitRate 字符串 "1200", "2400", "4800", "9600", "19200", "38400",
"57600", "115200", "230400"
数据位：
DataBits 字符串
"5", "6", "7", "8"
Description 字符串 串口描述信息
流控制方式：
FlowControl 字符串
"None", "Software", "Hardware"
Id 字符串 串口id
InterfaceEnabled 布尔型 串口是否开启
Name 字符串 串口名称
校验方式：
Parity 字符串
"None", "Even", "Odd", "Mark", "Space"
停止位：
StopBits 字符串
"1", "2"
【修改记录】
(1) HDM-1.30.09 接口新增
### 4.4.43 查询LLDP服务配置资源信息
【功能描述】
查询LLDP服务配置资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/LldpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
310

<!-- PDF 第 346 页 -->
无
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.20.208/redfish/v1/Managers/1/LldpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/LldpService",
"@odata.type": "#HwLldpService.v1_0_0.HwLldpService",
"Description": "LLDP Service",
"Id": "LldpService",
"LLDP": [
{
"ChassisMac": "N/A",
"ChassisName": "N/A",
"EthIndex": "eth0",
"PortDesc": "N/A",
"PortIfName": "N/A",
"VlanId": 0
},
{
"ChassisMac": "38:ad:be:fc:8d:e6",
"ChassisName": "H3C",
"EthIndex": "eth1",
"PortDesc": "GigabitEthernet1/0/1 Interface",
"PortIfName": "GigabitEthernet1/0/1",
"VlanId": 1
}
],
"LldpEnabled": false,
"Name": "LldpService",
"WorkMode": "Tx"
311

<!-- PDF 第 347 页 -->
}
响应码：
200
【输出说明】
字段 类型 字段说明
LLDP服务配置资源模型的OData 描述信
@odata.context 字符串
息
@odata.id 字符串 LLDP服务配置资源的访问路径
@odata.type 字符串 LLDP服务配置资源的 OData 描述信息
Description 字符串 LLDP服务配置资源接口功能描述
Id 字符串 LldpService ID
ChassisMac 字符串 交换机MAC地址
ChassisName 字符串 交换机系统名字
EthIndex 字符串 服务器接收LLDP信息的网络接口
PortDesc 字符串 上联交换机端口的信息
PortIfName 字符串 上联交换机端口号
VlanId 数值 Vlan ID号
LldpEnabled 布尔型 LLDP发送消息使能
LLDP工作模式
Tx：发送模式
WorkMode 字符串
Rx：发送模式(不支持)
TxRx：发送模式(不支持)
Name 字符串 LldpService名称
【修改记录】
(1) HDM-1.30.10接口新增
(2) HDM-1.30.13字段删除EthRate
(3) HDM-2.11.93，HDM-2.25 新增字段WorkMode
(4) HDM-2.42，新增字段@odata.type
### 4.4.44 修改LLDP服务资源属性
【功能描述】
修改LLDP服务资源属性
312

<!-- PDF 第 348 页 -->
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id /LldpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"LldpEnabled": enable
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
可通过对相应资源发起GET 操作，从响应头中获取
ifmatch_value 请求消息的匹配参数
（对应于“ETag”参数）
LLDP发送消息使能：
LldpEnabled 布尔型
true false
【使用实例】
【请求样例】
PATCH http://172.16.13.176/redfish/v1/Managers/1/LldpService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"LldpEnabled": true
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/LldpService",
"@odata.type": "#HwLldpService.v1_0_0.HwLldpService",
"Description": "LLDP Service",
"Id": "LldpService",
"LLDP": [
313

<!-- PDF 第 349 页 -->
{
"ChassisMac": "N/A",
"ChassisName": "N/A",
"EthIndex": "eth0",
"PortDesc": "N/A",
"PortIfName": "N/A",
"VlanId": 0
},
{
"ChassisMac": "38:ad:be:fc:8d:e6",
"ChassisName": "H3C",
"EthIndex": "eth1",
"PortDesc": "GigabitEthernet1/0/1 Interface",
"PortIfName": "GigabitEthernet1/0/1",
"VlanId": 1
}
],
"LldpEnabled": true,
"Name": "LldpService",
"WorkMode": "Tx"
}
响应码：
200
【输出说明】
同“查询LLDP服务配置资源信息”接口
【修改记录】
(1) HDM-1.30.10接口新增
### 4.4.45 查询无线管理资源信息
【功能描述】
查询无线管理资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/Managers/manager_id/Oem/Public/Wireless
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
314

<!-- PDF 第 350 页 -->
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET https://192.168.33.120/redfish/v1/Managers/1/Oem/Public/Wireless
请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Wireless.Wireless",
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Wireless",
"@odata.type": "#Wireless.v1_0_0.Wireless",
"Clients": [
{
"ClientId":1,
"MacAddress":"26:70:77:d8:db:bd ",
"IPAddress":"192.168.199.3",
"HostName":" HUAWEI_P40_Pro+"
}
],
"DHCPServers": [
{
"DHCPAddrEnd": "192.168.155.199",
"DHCPAddrStart": "192.168.155.56",
"IPAddress": "192.168.155.20",
"Id": 1
}
],
"Ssids": [
{
"ClientMaxNum": 2,
"EncryptionMode": "None",
"Id": 1,
"Name": "111111222222333",
"Password": "01234567890123456789"
}
315

<!-- PDF 第 351 页 -->
],
"Status": {
"Health": "OK",
"State": "Disabled"
},
"WlanChannel": 11,
"WlanCurrentState": "Disabled",
"WlanEnabled": true,
"WlanTimeout": 150
}
响应码：
200
【输出说明】
字段 类型 字段说明
无线管理资源信息模型的OData 描述信
@odata.context 字符串
息
@odata.id 字符串 无线管理资源信息的访问路径
@odata.type 字符串 无线管理资源信息资源类型
WlanChannel 数值 无线信道，默认为11
WlanCurrentState 字符串 无线的使能状态
WlanEnabled 布尔型 无线使能
无线定时关闭时间,范围0~200,单位：小
WlanTimeout 数值
时,0表示不关闭
Clients.ClientId 数值 客户端的ID
Clients.MacAddress 字符串 客户端的MAC地址
Clients.IPAddress 字符串 客户端的IPV4地址
Clients.HostName 字符串 客户端的主机名
DHCPServers.Id 数值 无线DHCP地址池的ID
DHCPServers.IPAddress 字符串 无线的IP地址
DHCPServers.DHCPAddrStart 字符串 无线DHCP地址池
DHCPServers.DHCPAddrEnd 字符串 无线DHCP地址池
Ssids.ClientMaxNum 数字 客户端的最大连接数量
无线加密方式
Ssids.EncryptionMode 字符串 “None”,
“WPA2-PSK”
Ssids.Id 数值 无线的ID
316

<!-- PDF 第 352 页 -->
字段 类型 字段说明
Ssids.Name 字符串 无线名称
Ssids.Password 字符串 无线密码
【修改记录】
(1) HDM-2.17.00接口新增
### 4.4.46 修改无线管理属性
【功能描述】
修改无线管理属性
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/Managers/manager_id/Oem/Public/Wireless
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"DHCPServers": [
{
"DHCPAddrEnd": "192.168.155.189",
"DHCPAddrStart": "192.168.155.35",
"IPAddress": "192.168.155.30"
}
],
"Ssids": [
{
"EncryptionMode": "WPA2-PSK",
"Name": "111111222222",
"Password": "dfsgdgdsfgsdg"
}
],
"WlanEnabled": true,
"WlanTimeout": 0
}
317

<!-- PDF 第 353 页 -->
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
请求消息的认证令 由/redfish/v1/SessionService/Sessions创建会话时
TOKEN
牌 获得。
manager_id 管理资源的ID 当前所有机型取值为1
请求消息的匹配参 可通过对相应资源发起GET 操作，从响应头中获取
ifmatch_value
数 （对应于“ETag”参数）
WlanEnabled 布尔型 无线使能
无线定时关闭时间,范围0~200,单位：小时,0表示不
WlanTimeout 数值
关闭
DHCPServers.IPAddress 字符串 无线的IP地址，仅支持IPv4
DHCPServers.DHCPAddrStart 字符串 无线DHCP地址池，仅支持IPv4
DHCPServers.DHCPAddrEnd 字符串 无线DHCP地址池，仅支持IPv4
无线加密方式
Ssids.EncryptionMode 字符串 “None”： 不加密
“WPA2-PSK”
Ssids.Name 字符串 无线名称，1~31字符
Ssids.Password 字符串 无线密码，8~63个字符
【使用实例】
【请求样例】
PATCH https://192.168.30.85/redfish/v1/Managers/1/Oem/Public/Wireless
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"1043aaa69f0ade5f8a7a7e0d987a274b"
【请求消息体】
{
"DHCPServers": [
{
"DHCPAddrEnd": "192.168.155.150",
"DHCPAddrStart": "192.168.155.35",
"IPAddress": "192.168.155.34"
}
],
"Ssids": [
{
"EncryptionMode": "WPA2-PSK",
318

<!-- PDF 第 354 页 -->
"Name": "111111222222",
"Password": "dfsgdgdsfgsdg"
}
],
"WlanEnabled": true,
"WlanTimeout": 0
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Wireless.Wireless",
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Wireless",
"@odata.type": "#Wireless.v1_0_0.Wireless",
"Clients": [],
"DHCPServers": [
{
"DHCPAddrEnd": "192.168.155.150",
"DHCPAddrStart": "192.168.155.35",
"IPAddress": "192.168.155.34",
"Id": 1
}
],
"Ssids": [
{
"ClientMaxNum": 2,
"EncryptionMode": "WPA2-PSK",
"Id": 1,
"Name": "111111222222",
"Password": "dfsgdgdsfgsdg"
}
],
"Status": {
"Health": "OK",
"State": "Disabled"
},
"WlanChannel": 11,
"WlanCurrentState": "Disabled",
"WlanEnabled": true,
"WlanTimeout": 0
}
响应码：
200
【输出说明】
同“查询无线管理资源信息”接口
【修改记录】
(1) HDM-2.17.00接口新增
319

<!-- PDF 第 355 页 -->
### 4.4.47 导入BIOS、BMC和RAID控制器配置
【功能描述】
导入BIOS、BMC和RAID控制器配置
【所属权限模块】
维护诊断
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/Actions/Oem/Public/Manager.ImportConfigura
tion
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
或
cifs sftp
{
"Type":type_value,
"Content":”cifs://username:password@ip/filename”,
"Oem": {
"Public": {
"ConfigType":type
}
}
}
、 、 或
http tftp nfs https
{
"Type":type_value,
"Content":” http://ip/filename”,
"Oem": {
"Public": {
"ConfigType":type
}
}
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
Type 导入配置文件的方法 URI
320

<!-- PDF 第 356 页 -->
参数 参数说明 取值
• 文件传输协议：sftp、https、http、nfs、
cifs、tftp
• 操作路径：不支持中文
Content 导入配置文件路径
• 文件名字、账号、密码：长度最长为31，总长
度不超过255，特殊符号支持
@!$^&()_+.;[]{}-=~`，不支持中文
Oem.Public.ConfigTyp
导入配置类别 “HDM”，”BIOS”，”RAID”
e
【使用实例】
【请求样例】
POST
https://192.168.188.188/redfish/v1/Managers/1/Actions/Oem/Public/Manager.ImportConfigura
tion
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":"URI",
"Content": "nfs://192.168.20.177/Share1/bios-config.json",
"Oem": {
"Public": {
"ConfigType":"BIOS"
}
}
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"@odata.type": "#TaskCollection.TaskCollection",
"Id": "1",
"Messages": [],
"Name": "Configuration Import Task",
"StartTime": "2020-10-25T13:59:17+01:00",
"TaskState": "Importing"
}
响应码：
202
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData 描述信息
321

<!-- PDF 第 357 页 -->
字段 类型 字段说明
@odata.id 字符串 指定角色资源的访问路径
@odata.type 字符串 指定角色资源的类型
Id 字符串 任务ID
Name 字符串 任务的名称
Messages 字符串 任务的消息描述
StartTime 字符串 任务的起始时间
TaskState 字符串 任务执行状态
【修改记录】
(1) HDM-2.19：接口新增
### 4.4.48 导出BIOS、BMC和RAID控制器配置
【功能描述】
导出BIOS、BMC和RAID控制器配置。
【所属权限模块】
维护诊断
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/Actions/Oem/Public/Manager.ExportConfigura
tion
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
或
cifs sftp
{
"Type":type_value,
"Content":”cifs://username:password@ip/filename”,
"Oem": {
"Public": {
"ConfigType":type
}
}
}
、 、 或
http tftp nfs https
{
"Type":type_value,
322

<!-- PDF 第 358 页 -->
"Content":” http://ip/filename”,
"Oem": {
"Public": {
"ConfigType":type
}
}
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
Type 导出配置文件的方法 URI
• 文件传输协议：sftp、https、http、nfs、
cifs、tftp
• 操作路径：不支持中文
Content 导出配置文件路径
• 文件名字、账号、密码：长度最长为31，总长
度不超过255，特殊符号支持
@!$^&()_+.;[]{}-=~`，不支持中文
Oem.Public.ConfigTyp
导出配置类别 “HDM”，”BIOS”，”RAID”
e
【使用实例】
【请求样例】
POST
https://192.168.188.188/redfish/v1/Managers/1/Actions/Oem/Public/Manager.ExportConfigura
tion
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":"URI",
"Content": "nfs://192.168.20.177/Share1/bios-config.json",
"Oem": {
"Public": {
"ConfigType":"BIOS"
}
}
}
【应答示例】
323

<!-- PDF 第 359 页 -->
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/TaskService/Tasks/2",
"@odata.type": "#TaskCollection.TaskCollection",
"Id": "2",
"Messages": [],
"Name": "Configuration Export Task",
"StartTime": "2020-10-25T14:11:35+01:00",
"TaskState": "Exporting"
}
响应码：
202
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData 描述信息
@odata.id 字符串 指定角色资源的访问路径
@odata.type 字符串 指定角色资源的类型
Id 字符串 任务ID
Name 字符串 任务的名称
Messages 字符串 任务的消息描述
StartTime 字符串 任务的起始时间
TaskState 字符串 任务执行状态
【修改记录】
(1) HDM-2.19：接口新增
### 4.4.49 获取串口日志服务器配置
【功能描述】
获取远程串口日志服务器配置信息
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Managers/manager_id/Oem/Public/Manager.RemoteHostLogConfigu
ration
【请求头】
X-Auth-Token:TOKEN
324

<!-- PDF 第 360 页 -->
Content-Type: application/json
【请求消息体】
无
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET
https://192.168.77.77/redfish/v1/Managers/1/Oem/Public/Manager.RemoteHostLogConfiguratio
n
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Manager.RemoteHostLogConfiguration",
"@odata.type": "#RemoteHostLogConfiguration.v1_0_0.RemoteHostLogConfiguration",
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514
}
响应码：
200
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData描述信息
@odata.id 字符串 指定角色资源的访问路径
@odata.type 字符串 指定角色资源的类型
syslog使能：
SysLogEnabled 布尔型 false表示关闭
true表示开启
325

<!-- PDF 第 361 页 -->
字段 类型 字段说明
传输协议：
TransportProtocol 字符串 UDP
TCP
HostIP 字符串 服务器地址，支持IPV4/IPV6/域名
HostPort 数值 端口号
【修改记录】
(1) HDM-2.33：接口新增
### 4.4.50 设置串口日志服务器配置
【功能描述】
设置远程串口日志服务器配置信息。
【所属权限模块】
常规配置
【命令格式】
PATCH
https://device_ip/redfish/v1/Managers/manager_id/Oem/Public/Manager.RemoteHostLogConfigu
ration
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
SysLogEnabled 布尔型 syslog使能：
326

<!-- PDF 第 362 页 -->
参数 参数说明 取值
false表示关闭
true表示开启
传输协议：
TransportProtocol 字符串 UDP
TCP
HostIP 字符串 服务器地址，支持IPV4/IPV6/域名
HostPort 数值 端口号
【使用实例】
【请求样例】
PATCH
https://192.168.77.77/redfish/v1/Managers/1/Oem/Public/Manager.RemoteHostLogConfiguratio
n
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Manager.RemoteHostLogConfiguration",
"@odata.type": "#RemoteHostLogConfiguration.v1_0_0.RemoteHostLogConfiguration",
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514
}
响应码：
200
【输出说明】
同【获取串口日志服务器配置】
【修改记录】
(1) HDM-2.33：接口新增
327

<!-- PDF 第 363 页 -->
### 4.4.51 获取SDR日志服务器配置
【功能描述】
获取SDR日志服务器配置
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/Managers/manager_id/Oem/Public/Manager.RemoteSDRLogConfigu
ration
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
【使用实例】
【请求样例】
GET
https://192.168.77.77/redfish/v1/Managers/manager_id/Oem/Public/Manager.RemoteSDRLogConf
iguration
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Manager.RemoteSDRLogConfiguration",
"@odata.type": "#RemoteSDRLogConfiguration.v1_0_0.RemoteSDRLogConfiguration",
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514,
328

<!-- PDF 第 364 页 -->
：
"TimeInterval" "10"
}
响应码：
200
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData 描述信息
@odata.id 字符串 指定角色资源的访问路径
@odata.type 字符串 指定角色资源的类型
syslog使能：
SysLogEnabled 布尔型 false表示关闭
true表示开启
传输协议：
TransportProtocol 字符串 UDP
TCP
HostIP 字符串 服务器地址，支持IPV4/IPV6/域名
HostPort 数值 端口号
TimeInterval 字符串 时间间隔：10-2592000s
【修改记录】
(1) HDM-2.33：接口新增
### 4.4.52 设置SDR日志服务器配置
【功能描述】
设置SDR日志服务器配置。
【所属权限模块】
常规配置
【命令格式】
PATCH
https://device_ip/redfish/v1/Managers/manager_id/Oem/Public/Manager.RemoteSDRLogConfigu
ration
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"SysLogEnabled": true,
329

<!-- PDF 第 365 页 -->
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514,
：
"TimeInterval" "10"
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
syslog使能：
SysLogEnabled 布尔型 false表示关闭
true表示开启
传输协议：
TransportProtocol 字符串 UDP
TCP
HostIP 字符串 服务器地址，支持IPV4/IPV6/域名
HostPort 数值 端口号
TimeInterval 字符串 时间间隔：10-2592000s
【使用实例】
【请求样例】
PATCH
https://192.168.77.77/redfish/v1/Managers/manager_id/Oem/Public/Manager.RemoteSDRLogConf
iguration
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 51,
：
"TimeInterval" "10"
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/Managers/1/Oem/Public/Manager.RemoteSDRLogConfiguration",
330

<!-- PDF 第 366 页 -->
"@odata.type": "#RemoteSDRLogConfiguration.v1_0_0.RemoteSDRLogConfiguration",
"SysLogEnabled": true,
"TransportProtocol": "UDP",
"HostIP": "192.168.34.217",
"HostPort": 514,
：
"TimeInterval" "10"
}
响应码：
200
【输出说明】
同【获取SDR日志服务器配置】
【修改记录】
(1) HDM-2.33：接口新增AccountService 资源的操作
### 4.4.53 导出BIOS固件
【功能描述】
导出BIOS固件。
【所属权限模块】
维护诊断
【命令格式】
POST
https://device_ip/redfish/v1/Managers/manager_id/Actions/Oem/Public/Manager.dumpBios
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
或
cifs sftp
{
"Content":”cifs://username:password@ip/filename”,
}
、
tftp nfs
{
"Content":” nfs:filename”,
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
331

<!-- PDF 第 367 页 -->
参数 参数说明 取值
manager_id 管理资源的ID 当前所有机型取值为1
• 文件传输协议：sftp、nfs、cifs、tftp
• 操作路径：不支持中文
Content 导出配置文件路径
• 文件名字、账号、密码：长度最长为31，总长
度不超过255，特殊符号支持
@!$^&()_+.;[]{}-=~`，不支持中文
【使用实例】
【请求样例】
POST https://192.168.188.188/redfish/v1/Managers/1/Actions/Oem/Public/Manager.dumpBIOS
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Content": "nfs://192.168.20.177/Share1/BIOS.bin",
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata",
}
响应码：
202
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData描述信息
【修改记录】
(1) HDM-2.93：接口新增
### 4.4.54 导出日志
【功能描述】
导出SDS或EVENT日志。
【所属权限模块】
维护诊断
【命令格式】
POST https://device_ip/redfish/v1/Managers/manager_id/Actions/Oem/Public/Manager.Dump
【请求头】
332

<!-- PDF 第 368 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
或
cifs sftp
{
"StartTime":"",
"EndTime":"",
"Name":"",
"Telephone":"",
"EmailAddress":"",
"Type":"URI",
"LogType":"EVENT"
"Content": "cifs://username:password@ip/sharefilename/filename"
}
sftp
{
"StartTime":"",
"EndTime":"",
"Name":"",
"Telephone":"",
"EmailAddress":"",
"Type":"URI",
"LogType":"SDS"
"Content": "sftp:// username:password@ip/filename "
}
、
tftp nfs
tftp:
{
"StartTime":"",
"EndTime":"",
"Name":"",
"Telephone":"",
"EmailAddress":"",
"Type":"URI",
"LogType":"EVENT"
"Content": "tftp://ip/filename"
}
{
"StartTime":"",
"EndTime":"",
"Name":"",
"Telephone":"",
"EmailAddress":"",
"Type":"URI",
"LogType":"SDS"
"Content": "nfs://ip/share/filname"
}
333

<!-- PDF 第 369 页 -->
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得。
manager_id 管理资源的ID 当前所有机型取值为1
Content 导出路径 • 文件传输协议：sftp、nfs、cifs、tftp
• 操作路径：不支持中文
• Filename格式导出SDS*.sds格式
• 导出EVENT*.tar.gz格式
• 文件名字、账号、密码：长度最长为31，总
长度不超过255，特殊符号支持
@!$^&()_+.;[]{}-=~`，不支持中文
LogType 导出日志类型 SDS 或 EVENT 或 不填LogType参数则默认下载
SDS
StartTime 不需要填写
EndTime 不需要填写
Name 不需要填写
Telephone 不需要填写
EmailAddress 不需要填写
【使用实例】
【请求样例】
POST https://172.14.120.8/redfish/v1/Managers/1/Actions/Oem/Public/Manager.Dump
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"StartTime":"",
"EndTime":"",
"Name":"",
"Telephone":"",
"EmailAddress":"",
"Type":"URI",
"LogType":"EVENT"
"Content": "tftp://172.14.81.73/20230131.tar.gz "
}
【应答示例】
{
334

<!-- PDF 第 370 页 -->
"@odata.context": "/redfish/v1/$metadata",
}
响应码：
202
【输出说明】
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData 描述信息
【修改记录】
(1) HDM-3.33：接口新增。支持LogType区分下载类型。
## 4.5 AccountService 资源的操作
### 4.5.1 查询用户服务信息
【功能描述】
查询服务器当前用户服务信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/AccountService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-170 查询用户服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/AccountService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
335

<!-- PDF 第 371 页 -->
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#AccountService.AccountService",
"@odata.id": "/redfish/v1/AccountService",
"@odata.type": "#AccountService.v1_3_0.AccountService",
"AccountLockoutDuration": 5,
"AccountLockoutThreshold": 5,
"Accounts": {
"@odata.id": "/redfish/v1/AccountService/Accounts"
},
"Description": "BMC User Accounts",
"Id": "AccountService",
"MaxPasswordLength": 20,
"MinPasswordLength": 2,
"Name": "Account Service",
"Oem": {
"Public": {
"PassWordRule": {
"PasswordComplexityCheckEnabled": false
},
"TwoFactorAuthenticationInformation": {
"TwoFactorAuthenticationStateEnabled": false,
"OTPServerAddress": "192.168.1.36",
"OTPServerPort": 1812,
"OTPServerSharedKey": "admin"
}
}
},
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles"
},
"ServiceEnabled": true,
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
336

<!-- PDF 第 372 页 -->
【输出说明】
表4-171 查询用户列表信息返回值
字段 类型 字段说明
@odata.context 字符串 AccountService 资源模型的 OData 描述信息
@odata.id 字符串 AccountService 资源节点的访问路径
@odata.type 字符串 AccountService 资源类型
Description 字符串 用户服务资源描述信息
Id 字符串 AccountService 资源的 ID
Name 字符串 AccountService 资源的名称
MinPasswordLength 数值 密码最小长度
MaxPasswordLength 数值 密码最大长度
允许错误密码次数，即输入错误密码次数超过此参数时，用户
AccountLockoutThreshold 数值
被锁定。
AccountLockoutDuration 数值 用户登录失败后被锁定的锁定时长。
Accounts 用户资源
@odata.id 字符串 Account资源节点的访问路径
Oem.Public 指定用户服务自定义信息
PassWordRule.
PasswordComplexityCheckEna 布尔型 密码复杂度使能
bled
TwoFactorAuthenticationInform
对象，刀箱产品不支持
ation
TwoFactorAuthenticationStateE
布尔型 双因素认证使能
nabled
OTPServerAddress 字符串 OTP Server网络地址
OTPServerPort 数值 OTP Server的服务端口号
OTPServerSharedKey 字符串 OTP Server的共享密钥，长度为1-64
Roles 角色资源
@odata.id 字符串 Roles资源节点的访问路径
ServiceEnabled 布尔型 服务使能
Status.Health 字符串 用户服务信息健康状态
Status.State 字符串 用户服务信息使能状态
337

<!-- PDF 第 373 页 -->
【修改记录】
(1) HDM-2.25：字段新增TwoFactorAuthenticationInformation
(2) HDM-2.26：删除未实现的URL字段Oem.Public.Configuration
### 4.5.2 修改用户服务信息
【功能描述】
修改服务器当前用户服务信息。
【所属权限模块】
用户配置
【命令格式】
PATCH https://device_ip/redfish/v1/AccountService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"Oem": {
"Public": {
"PassWordRule": {
"PasswordComplexityCheckEnabled": true
},
"TwoFactorAuthenticationInformation": {
"TwoFactorAuthenticationStateEnabled": false,
"OTPServerAddress": "192.168.1.36",
"OTPServerPort": 1812,
"OTPServerSharedKey": "admin"
}
}
}
}
【参数说明】
表4-172 修改当前用户服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
可通过对相应资源发起GET 操作，从
ifmatch_value 请求消息的匹配参数
响应头中获取（对应于“ETag”参数）
338

<!-- PDF 第 374 页 -->
参数 参数说明 取值
PassWordRule 对象
PasswordComplexityCheckEnabled 布尔型 密码复杂度使能
TwoFactorAuthenticationInformation 对象，刀箱产品不支持
TwoFactorAuthenticationStateEnabled 布尔型 双因素认证使能
OTPServerAddress 字符串 OTP Server网络地址
OTPServerPort 数值 OTP Server的服务端口号
OTPServerSharedKey 字符串 OTP Server的共享密钥，长度为1-64
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/AccountService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"Oem": {
"Public": {
"PassWordRule": {
"PasswordComplexityCheckEnabled": true
}
"TwoFactorAuthenticationInformation": {
"TwoFactorAuthenticationStateEnabled": false,
"OTPServerAddress": "192.168.1.36",
"OTPServerPort": 1812,
"OTPServerSharedKey": "admin"
}
}
}
}
响应码：
200
【输出说明】
返回状态码200，响应体如下：
{
"@odata.context": "/redfish/v1/$metadata#AccountService.AccountService",
"@odata.id": "/redfish/v1/AccountService",
"@odata.type": "#AccountService.v1_3_0.AccountService",
"AccountLockoutDuration": 5,
339

<!-- PDF 第 375 页 -->
"AccountLockoutThreshold": 5,
"Accounts": {
"@odata.id": "/redfish/v1/AccountService/Accounts"
},
"Description": "BMC User Accounts",
"Id": "AccountService",
"MaxPasswordLength": 20,
"MinPasswordLength": 8,
"Name": "Account Service",
"Oem": {
"Public": {
"PassWordRule": {
"PasswordComplexityCheckEnabled": true
},
"TwoFactorAuthenticationInformation": {
"TwoFactorAuthenticationStateEnabled": false,
"OTPServerAddress": "192.168.1.36",
"OTPServerPort": 1812,
"OTPServerSharedKey": "admin"
}
}
},
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles"
},
"ServiceEnabled": true,
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
【修改记录】
(1) HDM-1.30.09修改响应码为200，增加响应体
(2) HDM-2.25：字段新增TwoFactorAuthenticationInformation
### 4.5.3 查询用户列表信息
【功能描述】
查询用户列表信息。非admin用户只能查询自身。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/AccountService/Accounts
【请求头】
340

<!-- PDF 第 376 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-173 查询用户列表信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得
【请求样例】
GET https://192.168.18.18/redfish/v1/AccountService/Accounts
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#ManagerAccountCollection.ManagerAccountCollection",
"@odata.id": "/redfish/v1/AccountService/Accounts",
"@odata.type": "#ManagerAccountCollection.ManagerAccountCollection",
"Members": [
{
"@odata.id": "/redfish/v1/AccountService/Accounts/1"
}
{
"@odata.id": "/redfish/v1/AccountService/Accounts/2"
}
],
"Members@odata.count": 2,
"Name": "Accounts Collection"
}
【输出说明】
表4-174 查询用户列表信息返回值
字段 类型 字段说明
@odata.context 字符串 用户集合资源模型的 OData 描述信息
@odata.id 字符串 用户集合资源节点的访问路径
341

<!-- PDF 第 377 页 -->
字段 类型 字段说明
@odata.type 字符串 用户集合资源类型
Name 字符串 用户资源集合的名称
Members 数组 用户信息查询路径
Members@odata.count 数值 用户个数
Members@odata.id 字符串 指定用户资源节点的访问路径
### 4.5.4 查询指定用户信息
【功能描述】
查询指定的用户信息。非admin用户只能查询自身。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/AccountService/Accounts/user_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-175 查询指定的用户信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得
user _id 用户ID 由用户集合中查询
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/AccountService/Accounts/2
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
342

<!-- PDF 第 378 页 -->
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#ManagerAccount.ManagerAccount(Id,Links,Name,Oem,RoleId,Descriptio
n,Enabled,Locked,UserName)",
"@odata.id": "/redfish/v1/AccountService/Accounts/2",
"@odata.type": "#ManagerAccount.v1_1_2.ManagerAccount",
"Description": "Default Account",
"Enabled": true,
"Id": "2",
"Links": {
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
}
},
"Locked": false,
"Name": "Default Account",
"Oem": {
"Public": {
"IPMIEnable": "true",
"WebEnable": "true",
"SnmpV3Enable": true,
"SnmpV3AccessPermission": "read_only",
"SnmpV3AuthProtocol": "sha",
"SnmpV3PrivProtocol": "des",
"SnmpEncryptPwdInit": true,
"SnmpV3Password": null
}
},
"RoleId": "Administrator",
"UserName": "admin",
"Password": null
}
响应码：
200
【输出说明】
表4-176 查询指定的用户信息返回值
字段 类型 字段说明
@odata.context 字符串 指定用户信息资源模型的 OData 描述信息
@odata.id 字符串 指定用户信息资源节点的访问路径
@odata.type 字符串 指定用户信息 资源类型
Description 字符串 指定用户信息描述
Enabled 布尔型 是否启用
343

<!-- PDF 第 379 页 -->
字段 类型 字段说明
Id 数值 用户ID
Links.Roles 字符串 所在权限的查询路径
Locked 布尔型 账户是否被锁定
Name 字符串 指定用户资源名称
Oem.Public.IPMIEnable 布尔型 IPMI扩展权限使能
Oem.Public.WebEnable 布尔型 Web扩展权限使能
角色资源ID：
Administrator、Operator、User、None
自定义1，默认CustomRole1
RoleId 字符串 自定义2，默认CustomRole2
自定义3，默认CustomRole3
自定义4，默认CustomRole4
自定义5，默认CustomRole5
UserName 字符串 用户名
Password null GET是返回null
Oem.Public.SnmpV3Enable 布尔型 SnmpV3扩展权限使能
SnmpV3读写权限：
Oem.Public.SnmpV3AccessPermission 字符串 read_only
read_write
SnmpV3鉴权算法：
Oem.Public.SnmpV3AuthProtocol 字符串 sha
md5
SnmpV3加密算法：
Oem.Public.SnmpV3PrivProtocol 字符串 des
aes
Oem.Public.SnmpV3Password 字符串 输出密码默认为空
Oem.Public.SnmpEncryptPwdInit 布尔型 新增的用户SNMPv3是否添加独立密码
true 设置独立密码
false 未设置独立密码
【修改记录】
(1) HDM-1.30.06：返回值 Oem.Public 新增字段 SnmpV3Enable、SnmpV3AccessPermission、
SnmpV3AuthProtocol、SnmpV3PrivProtocol
(2) HDM-2.0.04：字段删除Oem.Public.KvmEnable、Oem.Public.VmediaEnable
344

<!-- PDF 第 380 页 -->
(3) HDM-2.06.00：RoleId中取值Custom1-5修改成CustomRole1-5
(4) HDM-2.11.92：新增字段Password(返回null)
(5) HDM-6.13：返回值中新增SnmpV3Password和SnmpEncryptPwdInit字段
### 4.5.5 添加用户信息
【功能描述】
添加用户信息。
【所属权限模块】
用户配置
【命令格式】
POST https://device_ip/redfish/v1/AccountService/Accounts
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Enabled": true,
"Password": password,
"UserName": name,
"RoleId": role,
"Locked": false,
"Oem": {
"Public": {
"IPMIEnable": true,
"WebEnable": true,
"SnmpV3Enable": true,
"SnmpV3AccessPermission": "read_only",
"SnmpV3AuthProtocol": "sha",
"SnmpV3PrivProtocol": "des",
"SnmpV3Password": "Password@_"
}
}
}
【参数说明】
表4-177 添加用户信息参数说明
参数 参数说明 取值
登录设备的IP地
device_ip IPv4或IPv6
址
请求消息的认证 由/redfish/v1/SessionService/Sessions创建会话
TOKEN
令牌 时获得
345

<!-- PDF 第 381 页 -->
参数 参数说明 取值
Enabled 布尔型 用户账户是否启用
UserName 字符串 用户名
用户密码
Password 字符串
注：密码最长20位
角色资源ID：
Administrator、Operator、User、None
自定义1，默认CustomRole1
RoleId 字符串 自定义2，默认CustomRole2
自定义3，默认CustomRole3
自定义4，默认CustomRole4
自定义5，默认CustomRole5
Locked 布尔型 账户是否被锁定。目前仅支持false
Oem.Public.IPMIEnable 布尔型 IPMI扩展权限使能
Oem.Public.WebEnable 布尔型 Web扩展权限使能
Oem.Public.SnmpV3Enable 布尔型 SnmpV3扩展权限使能
SnmpV3读写权限：
Oem.Public.SnmpV3AccessPermission 字符串 read_only
read_write
SnmpV3鉴权算法：
Oem.Public.SnmpV3AuthProtocol 字符串 sha
md5
SnmpV3加密算法：
Oem.Public.SnmpV3PrivProtocol 字符串 des
aes
Oem.Public.SnmpV3Password 字符串 被用于SNMP v3鉴权的用户的加密密码，如果不
下发，默认使用用户登录密码，页面显示黑点，
WEB下发采用RSA加密，redfish接口层面设置密
码时使用明文，获取密码时密码为空
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/AccountService/Accounts
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Enabled": true,
346

<!-- PDF 第 382 页 -->
"Password": "test@test123",
"UserName": "User123",
"RoleId": "User",
"Locked": false,
"Oem": {
"Public": {
"IPMIEnable": true,
"WebEnable": true,
"SnmpV3Enable": true,
"SnmpV3AccessPermission": "read_only",
"SnmpV3AuthProtocol": "sha",
"SnmpV3PrivProtocol": "des",
"SnmpV3Password": "Password@_"
}
}
}
【返回消息体】
响应码：
201
返回状态码 ，表示创建成功。
201
{
"@odata.type": "#ManagerAccount.v1_1_2.ManagerAccount",
"Description": "User Account",
"Enabled": true,
"Id": "3",
"Links": {
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles/User"
}
},
"Locked": false,
"Name": "User Account",
"Oem": {
"Public": {
"IPMIEnable": true,
"SnmpV3AccessPermission": "read_only",
"SnmpV3AuthProtocol": "sha",
"SnmpV3Enable": true,
"SnmpV3PrivProtocol": "des",
"WebEnable": true
"SnmpV3Password": null,
"SnmpEncryptPwdInit": true
}
},
"RoleId": "User",
"UserName": "User123",
"Password": null
}
347

<!-- PDF 第 383 页 -->
【输出说明】
参数 参数说明 取值
Enabled 布尔型 是否启用
Locked 布尔型 账户是否被锁定。目前仅支持false
Role 字符串 权限
RoleId 字符串 权限ID
UserName 字符串 用户名
【修改记录】
(1) HDM-1.30.06：请求体 Oem.Public 新增字段 IPMIEnable、WebEnable、SnmpV3Enable 、
SnmpV3AccessPermission、SnmpV3AuthProtocol、SnmpV3PrivProtocol
(2) 仅HDM-1.30.18SP5X：角色资源ID:User修改成Commonuser,None修改成Noaccess
(3) HDM-2.0.04：字段删除Oem.Public.KvmEnable、Oem.Public.VmediaEnable
(4) HDM-2.06.00：RoleId中取值Custom1-5修改成CustomRole1-5
(5) HDM-6.13：请求体中新增 SnmpV3Password、返回值中新增 SnmpV3Password 和
SnmpEncryptPwdInit字段
### 4.5.6 修改用户信息
【功能描述】
修改指定用户信息。非admin用户只能修改自身。
【所属权限模块】
用户配置|配置自身
【命令格式】
PATCH https://device_ip/redfish/v1/AccountService/Accounts/userid
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"Enabled": true,
"Password": password,
"UserName": name,
"RoleId": role,
"Locked": false,
"Oem": {
"Public": {
348

<!-- PDF 第 384 页 -->
"IPMIEnable": true,
"WebEnable": true,
"SnmpV3Enable": true,
"SnmpV3AccessPermission": "read_only",
"SnmpV3AuthProtocol": "sha",
"SnmpV3PrivProtocol": "des",
"SnmpV3Password": "Password@_"
}
}
}
【参数说明】
表4-178 修改用户信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或Ipv6
userid 修改用户的userid 用户的userid数值
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
Enabled 布尔型 用户账户是否启用
UserName 字符串 用户名
用户密码
Password 字符串
注：密码最长20位
角色资源ID：
Administrator、Operator、User、None
自定义1，默认CustomRole1
RoleId 字符串 自定义2，默认CustomRole2
自定义3，默认CustomRole3
自定义4，默认CustomRole4
自定义5，默认CustomRole5
Locked 布尔型 账户是否被锁定。目前仅支持false
Oem.Public.IPMIEnable 布尔型 IPMI扩展权限使能
Oem.Public.WebEnable 布尔型 Web扩展权限使能
Oem.Public.SnmpV3Enable 布尔型 SnmpV3扩展权限使能
SnmpV3读写权限：
Oem.Public.SnmpV3AccessPermis
字符串 read_only
sion
read_write
349

<!-- PDF 第 385 页 -->
参数 参数说明 取值
SnmpV3鉴权算法：
Oem.Public.SnmpV3AuthProtocol 字符串 sha
md5
SnmpV3加密算法：
Oem.Public.SnmpV3PrivProtocol 字符串 des
aes
Oem.Public.SnmpV3Password 字符串 被用于SNMPv3鉴权的用户的加密密码，页面
显示黑点，redfish接口层面使用明文
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/AccountService/Accounts/3
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"Enabled": true,
"Password": "test@test123",
"RoleId": "User",
"UserName": "User123",
"Locked": false,
"Oem": {
"Public": {
"IPMIEnable": true,
"WebEnable": true,
"SnmpV3Enable": true,
"SnmpV3AccessPermission": "read_only",
"SnmpV3AuthProtocol": "sha",
"SnmpV3PrivProtocol": "des",
"SnmpV3Password": "Password@_"
}
}
}
响应码：
200
【输出说明】
返回状态码 ，响应体：
200
{
"@odata.type": "#ManagerAccount.v1_1_2.ManagerAccount",
"Description": "User Account",
"Enabled": true,
350

<!-- PDF 第 386 页 -->
"Id": "3",
"Links": {
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles/User"
}
},
"Locked": false,
"Name": "User Account",
"Oem": {
"Public": {
"IPMIEnable": true,
"SnmpV3AccessPermission": "read_write",
"SnmpV3AuthProtocol": "sha",
"SnmpV3Enable": true,
"SnmpV3PrivProtocol": "des",
"WebEnable": true,
"SnmpV3Password": null,
"SnmpEncryptPwdInit": true
}
},
"RoleId": "User",
"UserName": "User123",
"Password": null
}
【修改记录】
(1) HDM-1.30.06：请求体 Oem.Public 新增字段 IPMIEnable、WebEnable、SnmpV3Enable 、
SnmpV3AccessPermission、SnmpV3AuthProtocol、SnmpV3PrivProtocol
(2) HDM-1.30.09修改响应码为200，增加响应体
(3)仅HDM-1.30.18P5X,B05：角色资源ID:User修改成Commonuser,None修改成Noaccess
(4) HDM-2.0.04：字段删除Oem.Public.KvmEnable、Oem.Public.VmediaEnable
(5) HDM-2.06.00：RoleId中取值Custom1-5修改成CustomRole1-5
(6) HDM-6.13：请求体中新增 SnmpV3Password、返回值中新增 SnmpV3Password 和
SnmpEncryptPwdInit字段
### 4.5.7 删除用户信息
【功能描述】
删除用户信息。
【所属权限模块】
用户配置
【命令格式】
DELETE https://device_ip/redfish/v1/AccountService/Accounts/id
351

<!-- PDF 第 387 页 -->
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-179 删除用户信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话
TOKEN 请求消息的认证令牌
时获得
【使用实例】
【请求样例】
DELETE https://192.168.18.18/redfish/v1/AccountService/Accounts/3
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
响应码：
200
【输出说明】
返回状态码 ，响应体：
200
{
"error": {
"@Message.ExtendedInfo": [
{
"@Message.ExtendedInfo": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageR
egistry",
"Message": "The account was successfully removed.",
"MessageArgs": [],
"MessageId": "Base.1.0.AccountRemoved",
"RelatedProperties": [],
"Resolution": "None",
"Severity": "OK"
}
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.
"
}
352

<!-- PDF 第 388 页 -->
}
【修改记录】
(1) HDM-1.30.09 修改响应码为200，增加响应体
### 4.5.8 查询角色集合资源信息
【功能描述】
查询角色集合资源信息。非admin用户只能查询自身。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/AccountService/Roles
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-180 查询角色集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions
TOKEN 请求消息的认证令牌
创建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/AccountService/Roles
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#RoleCollection.RoleCollection",
"@odata.id": "/redfish/v1/AccountService/Roles",
"@odata.type": "#RoleCollection.RoleCollection",
"Members": [
{
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
353

<!-- PDF 第 389 页 -->
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/Operator"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/User"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole1"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole2"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole3"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole4"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole5"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/None"
}
],
"Members@odata.count": 9,
"Name": "Roles Collection"
}
响应码：
200
【输出说明】
表4-181 查询角色列表信息返回值
字段 类型 字段说明
@odata.context 字符串 角色列表资源模型的 OData 描述信息
@odata.id 字符串 角色列表资源节点的访问路径
@odata.type 字符串 角色列表资源类型
角色资源列表：Operator, Administrator,
Members 数组 User, None, CustomRole1~5或自定义名
称
Members@odata.count 数值 服务器当前存在的角色类型的个数
354

<!-- PDF 第 390 页 -->
### 4.5.9 查询指定角色信息
【功能描述】
查询指定角色信息。非admin用户只能查询自身。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/AccountService/Roles/role_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-182 查询指定角色资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得
role_id 角色ID 由查询角色列表信息获取
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/AccountService/Roles/Administrator
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Role.Role(*)",
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator",
"@odata.type": "#Role.v1_2_1.Role",
"AssignedPrivileges": [
"ConfigureUsers",
"ConfigureComponents",
"Login",
"ConfigureSelf"
],
"Description": "Administrator User Role",
355

<!-- PDF 第 391 页 -->
"Id": "Administrator",
"IsPredefined": true,
"Name": "User Role",
"OemPrivileges": [
"OemKvm",
"OemVmm",
"OemSecurityMgmt",
"OemPowerControl",
"OemDiagnosis"
]
}
响应码：
200
【输出说明】
表4-183 查询指定角色信息返回值
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData 描述信息
@odata.id 字符串 指定角色资源的访问路径
@odata.type 字符串 指定角色资源的类型
指定权限
"ConfigureUsers"：用户配置
AssignedPrivileges 数组 "ConfigureComponents"：常规配置
"Login"：查询权限
"ConfigureSelf"：配置自身
Description 字符串 指定角色资源描述信息
Id 字符串 角色组ID名
IsPredefined 布尔型 是否预设启用
Name 字符串 指定角色资源名称
服务器自定义的权限，类
"OemKvm"：远程控制
"OemVmm"：远程媒体
OemPrivileges 数组
"OemSecurityMgmt"：安全配置
"OemPowerControl"：电源控制
"OemDiagnosis"：维护诊断
【修改记录】
(1) HDM-1.30.06：增加字段OemPrivileges
356

<!-- PDF 第 392 页 -->
(2) HDM-2.0.04：统一权限修改，修改字段AssignedPrivileges,OemPrivileges中取值
### 4.5.10 修改指定角色信息
【功能描述】
修改指定角色信息。
【所属权限模块】
用户配置
【命令格式】
PATCH https://device_ip/redfish/v1/AccountService/Roles/role_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"AssignedPrivileges": [
"ConfigureComponents",
"ConfigureSelf"
],
"OemPrivileges": [
"OemKvm",
"OemVmm",
"OemSecurityMgmt",
"OemPowerControl",
"OemDiagnosis"
]
}
【参数说明】
表4-184 修改用户信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或Ipv6
由查询角色列表信息获取
role_id 角色ID
说明：只能修改role_id为自定义角色组权限
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
OemKvm 布尔型 远程控制
OemVmm 布尔型 远程媒体
357

<!-- PDF 第 393 页 -->
参数 参数说明 取值
OemSecurityMgmt 布尔型 安全配置
ConfigureComponents 布尔型 常规配置
OemPowerControl 布尔型 电源控制
OemDiagnosis 布尔型 维护诊断
ConfigureSelf 布尔型 配置自身
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/AccountService/Roles/CustomRole1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"AssignedPrivileges": [
"ConfigureComponents",
"ConfigureSelf"
],
"OemPrivileges": [
"OemKvm",
"OemVmm",
"OemSecurityMgmt",
"OemPowerControl",
"OemDiagnosis"
]
}
响应码：
200
【输出说明】
返回状态码 ，响应体：
200
{
"@odata.context": "/redfish/v1/$metadata#Role.Role(*)",
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole1",
"@odata.type": "#Role.v1_2_1.Role",
"AssignedPrivileges": [
"ConfigureUsers",
"ConfigureComponents",
"Login",
358

<!-- PDF 第 394 页 -->
"ConfigureSelf"
],
"Description": "CustomRoel1 User Role",
"Id": "CustomRole1",
"IsPredefined": true,
"Name": "User Role",
"OemPrivileges": [
"OemKvm",
"OemVmm",
"OemSecurityMgmt",
"OemPowerControl",
"OemDiagnosis"
]
}
【修改记录】
(1) HDM-2.0.04：接口新增
(2) HDM-2.06.00：字段位置修改：将各模块字段放置到AssignedPrivileges或OemPrivileges
(3) HDM-2.08.00：权限模块由安全配置修改成用户配置
### 4.5.11 查询角色名称
【功能描述】
查询角色名称。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/AccountService/Roles/Oem/Public/RoleNames
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-185 查询角色组名称资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
359

<!-- PDF 第 395 页 -->
参数 参数说明 取值
由/redfish/v1/SessionService/Sessions创建会话时
TOKEN 请求消息的认证令牌
获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/AccountService/Roles/Oem/Public/RoleNames
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#RoleCollection.RoleCollection",
"@odata.id": "/redfish/v1/AccountService/Roles/Oem/Public/RoleNames",
"@odata.type": "#RoleCollection.RoleCollection",
"Administrator": "Administrator",
"CustomRoleName1": "CustomRole1",
"CustomRoleName2": "CustomRole2",
"CustomRoleName3": "CustomRole3",
"CustomRoleName4": "CustomRole4",
"CustomRoleName5": "CustomRole5",
"Operator": "Operator",
"User": "User"
}
响应码：
200
【输出说明】
表4-186 查询角色组名称资源返回值
字段 类型 字段说明
@odata.context 字符串 指定角色资源模型的OData 描述信息
@odata.id 字符串 指定角色资源的访问路径
@odata.type 字符串 指定角色资源的类型
自定义角色1（长度为1～16个字符，仅支
持字母、数字、句点（.）、连接符（-）和
CustomRoleName1 字符串
下划线（_）和特殊字符（@），区分大小
写）
自定义角色2（长度为1～16个字符，仅支
持字母、数字、句点（.）、连接符（-）和
CustomRoleName2 字符串
下划线（_）和特殊字符（@），区分大小
写）
360

<!-- PDF 第 396 页 -->
字段 类型 字段说明
自定义角色3（长度为1～16个字符，仅支
持字母、数字、句点（.）、连接符（-）和
CustomRoleName3 字符串
下划线（_）和特殊字符（@），区分大小
写）
自定义角色4（长度为1～16个字符，仅支
持字母、数字、句点（.）、连接符（-）和
CustomRoleName4 字符串
下划线（_）和特殊字符（@），区分大小
写）
自定义角色5（长度为1～16个字符，仅支
持字母、数字、句点（.）、连接符（-）和
CustomRoleName5 字符串
下划线（_）和特殊字符（@），区分大小
写）
Administrator 字符串 Administrator
Operator 字符串 Operator
User 字符串 User
【修改记录】
(1) HDM-2.33：接口新增
(2) HDM-6.16：修正勘误，HDM软件使用CustomRoleName1~CustomRoleName5作为自定义角
色1~自定义角色5
### 4.5.12 修改角色名称
【功能描述】
修改指定角色名称。
【所属权限模块】
用户配置
【命令格式】
PATCH https://device_ip/redfish/v1/AccountService/Roles/Oem/Public/RoleNames
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
"CustomRoleName1": "CustomNameRole1",
"CustomRoleName2": "CustomNameRole2",
"CustomRoleName3": "CustomNameRole3",
"CustomRoleName4": "CustomNameRole4",
"CustomRoleName5": "CustomNameRole5"
}
361

<!-- PDF 第 397 页 -->
【参数说明】
表4-187 修改角色组名称参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或Ipv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
自定义角色1（长度为1～16个字符，仅支持字
CustomRoleName1 字符串 母、数字、句点（.）、连接符（-）和下划线
（_）和特殊字符（@），区分大小写）
自定义角色2（长度为1～16个字符，仅支持字
CustomRoleName2 字符串 母、数字、句点（.）、连接符（-）和下划线
（_）和特殊字符（@），区分大小写）
自定义角色3（长度为1～16个字符，仅支持字
CustomRoleName3 字符串 母、数字、句点（.）、连接符（-）和下划线
（_）和特殊字符（@），区分大小写）
自定义角色4（长度为1～16个字符，仅支持字
CustomRoleName4 字符串 母、数字、句点（.）、连接符（-）和下划线
（_）和特殊字符（@），区分大小写）
自定义角色5（长度为1～16个字符，仅支持字
CustomRoleName5 字符串 母、数字、句点（.）、连接符（-）和下划线
（_）和特殊字符（@），区分大小写）
【使用实例】
【请求样例】
PATCH https://192.168.18.18/AccountService/Roles/Oem/Public/RoleNames
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"CustomRoleName1": "abc",
"CustomRoleName2": "123",
"CustomRoleName3": "zxc",
"CustomRoleName4": "h3c",
"CustomRoleName5": "vbn",
}
响应码：
200
【输出说明】
返回状态码 ，响应体：
200
362

<!-- PDF 第 398 页 -->
{
"@odata.context": "/redfish/v1/$metadata#RoleCollection.RoleCollection",
"@odata.id": "/redfish/v1/AccountService/Roles/Oem/Public/RoleNames",
"@odata.type": "#RoleCollection.RoleCollection",
"Administrator": "Administrator",
"CustomRoleName1": "abc",
"CustomRoleName2": "123",
"CustomRoleName3": "zxc",
"CustomRoleName4": "h3c",
"CustomRoleName5": "vbn",
"Operator": "Operator",
"User": "User"
}
【修改记录】
(1) HDM-2.33：接口新增
(2) HDM-6.16：修正勘误，HDM软件使用CustomRoleName1~CustomRoleName5作为自定义角
色1~自定义角色5
### 4.5.13 导入弱口令字典
【功能描述】
导入弱口令字典
【所属权限模块】
用户配置
【命令格式】
POST
https://device_ip/redfish/v1/AccountService/Actions/Oem/Public/AccountService.ImportWeakPas
swordDictionary
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":"URI",
"Content":"sftp:// username:password@ip/filename"
}
363

<!-- PDF 第 399 页 -->
【参数说明】
表4-188 导入弱口令密码参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4
TOKEN 请求消息的认证令牌 由/redfish/v1/SessionService/Sessions创建会话时获得
Type 字符串 URI
文件传输协议：sftp
2、操作路径：不支持中文
3、文件名字、账号、密码：长度最长为31，总长度不超过
255，特殊符号支持 @!$^&()_+.[]{}-=~
Content 文件路径 4、仅支持.txt文件类型，当前仅支持Unxi格式的字典文件
5、导入文件大小不超过100K，单行弱口令不超过40个字
符，文件内容支持换行符、大小写字母、数字、空格和特
殊字符`~!@#$%^&*()_+-=[]\{}|;':",./<>?（不符合规则的字
符或超长的部分将会被格式化裁剪），格式化后文件内容
不能为空
【使用实例】
【请求样例】
POST
http://172.14.105.149/redfish/v1/AccountService/Actions/Oem/Public/AccountService.ImportWeakPa
sswordDictionary
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":"URI",
"Content":"sftp://sys45167:sys45167@172.14.11.13/weakpwdict.txt"
}
【应答示例】
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.ImportOKNone",
"RelatedProperties": "[]",
"Message": "",
"MessageArgs": "[]",
"Severity": "OK",
"Resolution": "None"
}
364

<!-- PDF 第 400 页 -->
]
}
}
响应码：
200
【输出说明】
表4-189 导入弱口令密码返回值
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性
Severity 字符串 Redfish支持的严重级别包括： OK、 Warning、
Critical
Resolution 字符串 解决建议
【修改记录】
(1) HDM-6.06：接口新增
### 4.5.14 导出弱口令字典
【功能描述】
导出弱口令字典
【所属权限模块】
用户配置
【命令格式】
POST
https://device_ip/redfish/v1/AccountService/Actions/Oem/Public/AccountService.ExportWeak
PasswordDictionary
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
365

<!-- PDF 第 401 页 -->
"Type":"URI",
"Content":"sftp:// username:password@ip/filename "
}
【参数说明】
表4-190 导出弱口令密码参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessions
创建会话时获得
Type 字符串 URI
1． 文件传输协议：sftp
2、操作路径：不支持中文
Content 文件路径
3、文件名字、账号、密码：长度最长
为31，总长度不超过255，特殊符号
支持 @!$^&()_+.[]{}-=~
【使用实例】
【请求样例】
POST
http://172.14.105.149/redfish/v1/AccountService/Actions/Oem/Public/AccountService.ExportWeakPa
sswordDictionary
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Type":"URI",
"Content":"sftp://sys45167:sys45167@172.14.11.13/weakpwdict.txt"
}
【应答示例】
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.ExportOKNone",
"RelatedProperties": "[]",
"Message": "",
"MessageArgs": "[]",
"Severity": "OK",
366

<!-- PDF 第 402 页 -->
"Resolution": "None"
}
]
}
}
响应码：
200
【输出说明】
表4-191 导出弱口令密码返回值
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs
数组 信息参数
严重性
Severity 字符串
Redfish支持的严重级别包括： OK、 Warning、
Critical
Resolution 字符串 解决建议
【修改记录】
(1) HDM-6.06：接口新增
## 4.6 SessionService 资源的操作
### 4.6.1 创建会话
【功能描述】
创建新会话。
【所属权限模块】
安全配置
【功能说明】
当前Redfish最大能够创建10个会话。
367

<!-- PDF 第 403 页 -->
【命令格式】
POST https://device_ip/redfish/v1/SessionService/Sessions
【请求头】
Content-Type: application/json
【请求消息体】
{
"UserName":name,
"Password":password
}
【参数说明】
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
name 新建会话对应的用户 HDM系统的用户
HDM系统的用户对应的密码
password 新建会话对应的用户的密码
注：密码最长20位
【使用指南】
在对服务器的Redfish操作过程中，该POST操作是首先要执行的。因为后续大部分操作，都需要
在“ Headers”中携带“ X-Auth-Token”值用于鉴权，而“ X-Auth-Token”可通过本操作获得。
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/SessionService/Sessions
【请求头】
Content-Type: application/json
【请求消息体】
{
"UserName":"admin",
"Password":"Password@_"
}
【应答示例】 部分
Body
{
"@odata.context": "/redfish/v1/$metadataSessionService/Sessions",
"@odata.etag": "W/\"1611832123\"",
"@odata.id": "/redfish/v1/SessionService/Sessions/db3311a9e26e8214551100534853c327",
"@odata.type": "#Session.v1_1_0.Session",
"Description": "Session for user admin",
"Id": "db3311a9e26e8214551100534853c327",
"Name": "admin Session",
"UserName": "admin"
}
【应答示例】 部分
Header
→
Strict-Transport-Security max-age=31536000; includeSubdomains
→
Server AMI MegaRAC Redfish Service
368

<!-- PDF 第 404 页 -->
→
Location /redfish/v1/SessionService/Sessions/db3311a9e26e8214551100534853c327
→
X-Auth-Token LivOsTWPrllXaVck4Wgy64tkMt5KvGYAhYTcAyTU/38=
→
ETag W/"cc1b4233d7e5f28d830d03aeabcea0ce"
→
Access-Control-Allow-Origin *
→
Access-Control-Expose-Headers X-Auth-Token
→
Access-Control-Allow-Headers X-Auth-Token
→
Access-Control-Allow-Credentials true
→
Cache-Control no-cache, must-revalidate
→
Link <http://redfish.dmtf.org/schemas/v1/Session.v1_1_0.json>; rel=describedby
→
Link </redfish/v1/SessionService/Sessions/db3311a9e26e8214551100534853c327>; path=
→
Content-Type application/json; charset=UTF-8
→
OData-Version 4.0
→
Content-Length 342
→
Date Thu, 28 Jan 2021 11:08:44 GMT
响应码：
201
表4-192 创建会话返回值
字段 类型 字段说明
@odata.context 字符串 会话信息资源模型的OData描述信息
@odata.etag 字符串 ETAG参数
@odata.id 字符串 会话信息资源节点的访问路径
@odata.type 字符串 会话信息 资源类型
Description 字符串 会话描述信息
Id 字符串 会话ID
Name 字符串 会话名称
UserName 字符串 用户名称
【输出说明】
响应码：201，表示创建成功。
### 4.6.2 查询会话集合资源信息
【功能描述】
查询服务器当前所有会话信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/SessionService/Sessions
【请求头】
369

<!-- PDF 第 405 页 -->
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-193 查询会话参数说明
参数 参数说明 取值
IP 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/SessionService/Sessions
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SessionCollection.SessionCollection",
"@odata.id": "/redfish/v1/SessionService/Sessions",
"@odata.type": "#SessionCollection.SessionCollection",
"Members": [
{
"@odata.id":
"/redfish/v1/SessionService/Sessions/735fe1ce672b88382a79fb0ff7e20a2e"
}
],
"Members@odata.count": 1,
"Name": "Session Collection"
}
响应码：
200
【输出说明】
表4-194 查询会话集合资源信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 会话集合资源信息模型的OData描述信息
@odata.id 字符串 会话集合资源信息节点的访问路径
@odata.type 字符串 会话集合资源信息的类型
370

<!-- PDF 第 406 页 -->
字段 类型 字段说明
Members 数组 会话列表
Members@odata.count 数值 会话数量
Name 字符串 会话资源的名称
### 4.6.3 查询指定会话资源信息
【功能描述】
查询服务器当前指定会话资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/SessionService/Sessions/session_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-195 查询会话参数说明
参数 参数说明 取值
IP 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
session_id 会话ID 由“查询会话集合资源信息”中获取
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/SessionService/Sessions/107
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Session.Session",
"@odata.id": "/redfish/v1/SessionService/Sessions/107",
371

<!-- PDF 第 407 页 -->
"@odata.type": "#Session.v1_1_0.Session",
"Description": "Session for user admin",
"Id": "107",
"Name": "admin Session",
"Oem": {
"UserIP": "10.99.160.48",
"UserRole": "Administrator",
"UserTag": "Web HTTPS"
},
"UserName": "admin"
}
响应码：
200
【输出说明】
表4-196 查询指定会话信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 指定会话资源模型的访问路径
@odata.id 字符串 指定会话信息资源节点的访问路径
@odata.type 字符串 指定会话信息 资源类型
Id 字符串 指定会话资源的唯一标识
Name 字符串 指定会话的名称
UserName 字符串 指定会话的用户名称
Oem.UserIP 字符串 该会话对应的用户的地址
Oem.UserTag 字符串 该会话对应的登录接口：Redfish
Oem.UserRole 字符串 用户角色
【修改记录】
(1) HDM-1.30.09：接口新增
(2) HDM-1.30.10：字段UserId删除
### 4.6.4 删除指定会话
【功能描述】
删除指定会话。
【所属权限模块】
安全配置
372

<!-- PDF 第 408 页 -->
【命令格式】
DELETE https://device_ip/redfish/v1/SessionService/Sessions/session_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【使用指南】
本接口只可删除redish侧会话，不可删除非redfish侧会话。
【参数说明】
表4-197 修改会话服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
session_id 会话ID 由“查询会话集合资源信息”中获取
【使用实例】
【请求样例】
DELETE https://device_ip/redfish/v1/SessionService/Sessions/session_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
响应码：
200
【响应样例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@Message.ExtendedInfo": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageArgs": "[]",
"MessageId": "Base.1.0.Success",
"RelatedProperties": "[]",
"Resolution": "None",
"Severity": "OK"
}
}
373

<!-- PDF 第 409 页 -->
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
}
}
【输出说明】
表4-198 删除指定会话服务信息返回值
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
message 字符串 与消息注册表中的消息对应的易读的错误消息。
@Message.ExtendedInfo 对象 错误消息扩展信息
@odata.type 字符串 消息资源的OData描述信息
Message 字符串 详细信息
MessageArgs 数组 信息参数
MessageId 字符串 信息ID
RelatedProperties 数组 消息相关属性
Resolution 字符串 解决建议
严重性，Redfish支持的严重级别包括：
Severity 字符串
OK、 Warning、Critical
【修改记录】
(1) HDM-1.30.12: 接口新增
### 4.6.5 查询会话服务信息
【功能描述】
查询服务器当前会话服务的信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/SessionService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
374

<!-- PDF 第 410 页 -->
【参数说明】
表4-199 查询会话服务信息参数说明
参数 参数说明 取值
IP 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
【使用指南】
无。
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/SessionService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SessionService.SessionService",
"@odata.id": "/redfish/v1/SessionService",
"@odata.type": "#SessionService.v1_1_3.SessionService"
"Description": "Session Service",
"Id": "SessionService",
"Name": "Session Service",
"ServiceEnabled": true,
"SessionTimeout": 1800,
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
【输出说明】
表4-200 查询会话服务信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 SessionService资源模型的OData描述信息
375

<!-- PDF 第 411 页 -->
字段 类型 字段说明
@odata.id 字符串 SessionService资源节点的访问路径
@odata.type 字符串 SessionService 资源类型
Id 字符串 SessionService 的资源ID
Name 字符串 SessionService 资源的名称
ServiceEnabled 布尔型 SessionService使能
SessionTimeout 数值 Redfish会话超时时长，默认时长1800s
Sessions 对象 会话列表
@odata.id 字符串 会话列表的访问路径
会话管理的状态， 包括：
Status 对象 Health：会话管理健康状态
State：会话管理使能状态
### 4.6.6 修改会话服务信息
【功能描述】
修改会话服务信息。
【所属权限模块】
安全配置
【命令格式】
PATCH https://device_ip/redfish/v1/SessionService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
【请求消息体】
{
，
"ServiceEnabled": true
"SessionTimeout": 1800
}
【参数说明】
表4-201 修改会话服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
TOKEN 请求消息的认证令牌 由/redfish/v1/SessionService/Sessions创建
376

<!-- PDF 第 412 页 -->
参数 参数说明 取值
会话时获得
可通过对相应资源发起GET 操作，从响应头中
ifmatch_value 请求消息的匹配参数
获取（对应于“ETag”参数）
ServiceEnabled 布尔型 是否使能
SessionTimeout 数值 会话超时时长；范围：30～86400；单位s
【使用实例】
【请求样例】
PATCH https://192.168.18.18/redfish/v1/SessionService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
，
"ServiceEnabled": true
"SessionTimeout": 1800
}
响应码：
200
【响应样例】
{
"@odata.context": "/redfish/v1/$metadata",
"@odata.id": "/redfish/v1/SessionService",
"@odata.type": "#SessionService.v1_1_3.SessionService"
"Description": "Session Service",
"Id": "SessionService",
"Name": "Session Service",
"ServiceEnabled": true,
"SessionTimeout": 1800,
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
},
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
377

<!-- PDF 第 413 页 -->
【输出说明】
表4-202 修改会话服务信息返回值
字段 类型 字段说明
@odata.context 字符串 SessionService资源模型的OData描述信息
@odata.id 字符串 SessionService资源节点的访问路径
@odata.type 字符串 SessionService资源类型
Id 字符串 SessionService资源的ID
Name 字符串 SessionService资源的名称
SessionTimeout 数字 Redfish会话超时时长
Sessions 会话列表
@odata.id 字符串 会话列表的访问路径
Status.Health 字符串 健康状态
Status.State 字符串 使能状态
【修改记录】
(1) HDM-1.30.09：修改响应码为200，增加响应体
## 4.7 UpdateService 资源的操作
### 4.7.1 查询服务器当前升级服务资源的信息
【功能描述】
查询服务器当前升级服务资源的信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/UpdateService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
378

<!-- PDF 第 414 页 -->
【参数说明】
表4-203 查询服务器当前升级服务资源的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/UpdateService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#UpdateService.UpdateService",
"@odata.id": "/redfish/v1/UpdateService",
"@odata.type": "#UpdateService.v1_2_1.UpdateService",
"Actions": {
"#UpdateService.SimpleUpdate": {
"@Redfish.ActionInfo": "/redfish/v1/UpdateService/SimpleUpdateActionInfo",
"target": "/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate"
}
},
"Description": "Redfish Update Service",
"FirmwareInventory": {
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory"
},
"Id": "UpdateService",
"Name": "Update Service",
"ServiceEnabled": true,
"Status": {
"Health": "OK",
"State": "Enabled"
}
}
响应码：
200
注意：Oem字段升级过程与升级状态仅在升级进行时显示，没有升级进行时为null
379

<!-- PDF 第 415 页 -->
表4-204 查询服务器当前升级服务资源的信息返回参数说明
字段 类型 字段说明
服务器升级资源模型的OData描
@odata.context 字符串
述信息
@odata.id 字符串 服务器升级资源节点的访问路径
@odata.type 字符串 服务器升级资源类型
Actions Actions指定管理资源可执行的操作
UpdateService.SimpleUpdate 对象 固件升级操作资源路径
Id 字符串 指定升级服务资源的 ID
Name 字符串 指定升级服务资源的名称
ServiceEnabled 布尔型 升级服务使能状态
Status.Health 字符串 指定升级服务资源的健康状态
Status.State 字符串 指定升级服务资源的使能状态
FirmwareInventory 对象 可升级固件列表的链接
【修改记录】
(1) HDM-1.30.09 删除Oem字段，此部分在TaskService接口中呈现
### 4.7.2 查询可升级固件集合资源信息
【功能描述】
查询服务器当前可升级的固件集合资源的信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/UpdateService/FirmwareInventory
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
380

<!-- PDF 第 416 页 -->
【参数说明】
表4-205 查询服务器当前可升级的固件集合资源的信息参数说明
参数 参数说明 取值
IP 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/UpdateService/FirmwareInventory
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#SoftwareInventoryCollection.SoftwareInvento
ryCollection",
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory",
"@odata.type": "#SoftwareInventoryCollection.SoftwareInventoryCollection",
"Description": "Collection of Firmware Inventory resources available to the UpdateSe
rvice",
"Members": [
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/HDM"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/CPLD"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/BIOS"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/PSU"
}
],
"Members@odata.count": 4,
"Name": "Firmware Inventory Collection"
}
响应码：
200
381

<!-- PDF 第 417 页 -->
【参数说明】
表4-206 查询服务器当前可升级的固件集合资源的信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 服务器可升级固件集合资源模型的OData描述信息
@odata.id 字符串 服务器可升级固件集合资源节点的访问路径
@odata.type 字符串 服务器可升级固件集合资源类型
Description 字符串 服务器可升级固件集合资源的信息描述
Members 数组 可升级固件资源的名称
Members@odata.count 数值 可升级固件的个数
Name 字符串 可升级固件集合资源的名称
### 4.7.3 查询指定的可升级固件资源的信息
【功能描述】
查询服务器指定的可升级固件资源的信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/UpdateService/FirmwareInventory/softid
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-207 查询服务器指定的可升级固件资源的信息参数说明
参数 参数说明 取值
IP 登录设备的IP地址 IPv4或IPv6
TOKEN 请求消息的认证令牌 由/redfish/v1/SessionService/Sessions创建会话时获得
softid 固件类型 固件类型，由“查询可升级固件集合资源信息”获取
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/UpdateService/FirmwareInventory/HDM
382

<!-- PDF 第 418 页 -->
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#UpdateService/FirmwareInventory/Members/$en
tity",
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/HDM",
"@odata.type": "#SoftwareInventory.v1_2_0.SoftwareInventory",
"Id": "HDM",
"Name": "HDM",
"RelatedItem": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
],
"SoftwareId": "HDM",
"Status": {
"Health": "OK",
"State": "Enabled"
},
"Updateable": true,
"Version": "2.10.00 HDM V100R001B05D012"
}
响应码：
200
【输出说明】
表4-208 查询服务器指定的可升级固件资源的信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 服务器指定可升级固件资源模型的OData描述信息
@odata.id 字符串 服务器指定可升级固件资源节点的访问路径
@odata.type 字符串 服务器指定可升级固件资源类型
Id 字符串 可升级固件资源的 ID
Name 字符串 可升级固件资源的名称
RelatedItem 数组 导航资源：关联的部件资源
Status. Health 字符串 可升级固件资源的健康状态
Status. State 字符串 可升级固件资源的使能状态
固件类型（HDM/BIOS/各类CPLD/PSU）
SoftwareId 字符串
CPLD包含CPLD，AUXCPLD，STBCPLD，
383

<!-- PDF 第 419 页 -->
字段 类型 字段说明
DBCPLD，PDBCPLD，NDCPLD，
PDBSCPLD， GPUFPGA(仅R5300G5 Redstone)，
FANMCU(仅R5500G5 AMD/INTEL)，REPO类型；
当前设备具体支持类型由“查询可升级固件集合资
源信息”获取
Updateable 布尔型 固件有效性
Version 字符串 固件版本
【修改记录】
(1) HDM-2.26：新增对GPUFPGA固件(仅R5300G5 Redstone)升级支持
(2) HDM-2.33：新增对FANMCU固件(仅R5500G5 AMD/INTEL)升级支持
(3) HDM-2.42：新增对REPO固件升级支持
### 4.7.4 升级固件
【功能描述】
升级服务器固件。
【所属权限模块】
维护诊断
【命令格式】
POST https://device_ip/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
及 ：
HTTP TFTP
{
"ImageURI":"http://IP/image.bin",(tftp://IP/image.bin)
"TransferProtocol": protocol,
"Oem": {
"Public": {
"ImageType":type,
"PreserveConfig":true,
"Reboot":false,
"BiosUpdateFlag":"all",
仅 固件类型下使用
"ForceUpgrade":true // REPO
仅 固件类型下使用
"ImageMd5URI":"http://IP/md5.txt",(tftp://IP/md5.txt), // REPO
}
}
}
SFTP:
{
384

<!-- PDF 第 420 页 -->
"ImageURI":"sftp://username:passwd@IP/HDM-1.11.29P21_signed.bin",
"TransferProtocol":"SFTP",
"Oem": {
"Public": {
"ImageType":type,
"PreserveConfig":true,
"Reboot":false,
"BiosUpdateFlag":"all",
仅 固件类型下使用
"ForceUpgrade":true // REPO
仅 固件类型下使用
"ImageMd5URI":"sftp://username:passwd@IP/md5.txt", // REPO
}
}
}
【参数说明】
表4-209 升级固件参数说明
参数 参数说明 取值
IP 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创
TOKEN 请求消息的认证令牌
建会话时获得
ImageURI 字符串 升级包所在路径
TransferProtocol 字符串 传输协议：HTTP/TFTP/SFTP
固件类型（HDM/BIOS/各类CPLD/PSU/
REPO）
CPLD包含CPLD，AUXCPLD，STBCPLD，
Oem.Public.ImageType 字符串
DBCPLD，PDBCPLD，NDCPLD，
PDBSCPLD， GPUFPGA(仅R5300G5
Redstone) ，FANMCU(仅R5500G5
AMD/INTEL)类型；当前设备具体支持类型
由“查询可升级固件集合资源信息”获取
配置保留标志：
Oem.Public.PreserveConfig 布尔型 true：保留
false：覆盖
重启标志：
Oem.Public.Reboot 布尔型 true：重启
false: 不重启
bios升级固件类型，无此字段默认为all
"all"：升级bios+ME
Oem.Public.BiosUpdateFlag 字符串
"bios"：仅升级bios
"me"：仅升级ME
385

<!-- PDF 第 421 页 -->
参数 参数说明 取值
仅REPO固件升级，强制升级选项：
Oem.Public.ForceUpgrade 布尔型 false：仅高版本升级
true：强制升级
升级包镜像的md5值文件所在路径，仅
Oem.Public.ImageMd5URI 字符串
REPO固件升级使用
【使用实例】
【请求样例】
POST https://192.168.18.18/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"ImageURI":"http://192.168.190.51/HDM-1.11.20_signed.dbg.bin",
"TransferProtocol": "HTTP",
"Oem": {
"Public": {
"ImageType":"HDM",
"PreserveConfig":true,
"Reboot":false,
"BiosUpdateFlag":"all"
}
}
}
响应码：
202
【输出说明】
响应码：202，表示操作成功，响应体为：
{
"@odata.context": "/redfish/v1/$metadata#TaskCollection.TaskCollection",
"@odata.type": "#TaskCollection.TaskCollection",
"Description": "Task Collection",
"Members": [
{
"@odata.id": "/redfish/v1/TaskService/Tasks/1"
}
],
"Members@odata.count": 1,
"Name": "Task Collection"
}
386

<!-- PDF 第 422 页 -->
【修改记录】
(1) HDM-1.30.07：支持SFTP升级
(2) HDM-1.30.09：修改响应码，且升级后增加响应体
(3) HDM-1.30.17：新增字段BiosUpdateFlag，同时合入HDM-1.30.15P02
(4) HDM-2.11.93：TFTP支持IPv6
(5) HDM-2.27：新增对GPUFPGA固件(仅R5300G5 Redstone)升级支持
(6) HDM-2.33：新增对FANMCU固件(仅R5500G5 AMD/INTEL)升级支持
(7) HDM-2.42：新增对 REPO 固件升级支持，包括新增字段 Oem.Public.ImageMd5URI、
Oem.Public.ForceUpgrade
## 4.8 TaskService 资源的操作
### 4.8.1 查询服务器当前任务服务资源的信息
【功能描述】
查询服务器当前任务服务资源的信息。
【所属权限模块】
查询模块
【命令格式】
GET
https://device_ip/redfish/v1/TaskService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-210 查询任务服务资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/TaskService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
387

<!-- PDF 第 423 页 -->
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#TaskService.TaskService",
"@odata.id": "/redfish/v1/TaskService",
"@odata.type": "#TaskService.v1_1_1.TaskService",
"CompletedTaskOverWritePolicy": "Oldest",
"DateTime": "2019-08-21T17:08:34+08:00",
"Description": "Task Service",
"Id": "TaskService",
"LifeCycleEventOnTaskStateChange": false,
"Name": "Task Service",
"ServiceEnabled": true,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"Tasks": {
"@odata.id": "/redfish/v1/TaskService/Tasks"
}
}
响应码：
200
【输出说明】
表4-211 任务服务资源信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 任务服务资源模型的OData描述信息
@odata.id 字符串 指定任务资源的访问路径
@odata.type 字符串 任务服务资源的类型
Id 字符串 任务服务资源的ID
Name 字符串 指任务服务资源的名称
DateTime 字符串 系统时间
对已完成的任务的处理方法
CompletedTaskOverWritePolicy 字符串
Oldest：新任务覆盖最早的任务
任务状态变化时是否上报事件
LifeCycleEventOnTaskStateChange 布尔型
false：不上报事件
任务服务资源的状态，包括：
Status 对象 Status：使能状态
Health：健康状态
ServiceEnabled 布尔型 任务服务使能状态。
388

<!-- PDF 第 424 页 -->
字段 类型 字段说明
Tasks 任务列表
@odata.id 字符串 指定任务的访问路径
【修改记录】
(1) HDM-1.30.06：接口新增
### 4.8.2 查询服务器当前任务集合资源的信息
【功能描述】
查询服务器当前任务集合资源的信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/TaskService/Tasks
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-212 查询任务集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/TaskService/Tasks
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#TaskCollection.TaskCollection",
389

<!-- PDF 第 425 页 -->
"@odata.id": "/redfish/v1/TaskService/Tasks",
"@odata.type": "#TaskCollection.TaskCollection",
"Name": "Task Collection",
"Members@odata.count": 3,
"Members": [
{
"@odata.id": "/redfish/v1/TaskService/Tasks/1"
},
{
"@odata.id": "/redfish/v1/TaskService/Tasks/2"
},
{
"@odata.id": "/redfish/v1/TaskService/Tasks/3"
}
]
}
响应码：
200
【输出说明】
表4-213 任务集合资源信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 任务服务资源模型的OData描述信息
@odata.id 字符串 指定任务资源的访问路径
@odata.type 字符串 任务服务资源的类型
Name 字符串 任务集合资源的名称
Members@odata.count 数值 当前运行的任务数量
Members 任务列表
@odata.id 字符串 指定任务的访问路径
【修改记录】
(1) HDM-1.30.06：接口新增
### 4.8.3 查询服务器指定任务资源的信息
【功能描述】
查询服务器指定任务资源的信息。
【所属权限模块】
查询模块
390

<!-- PDF 第 426 页 -->
【命令格式】
GET https://device_ip/redfish/v1/TaskService/Tasks/task_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-214 查询服务器指定任务资源的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
task_id 待查询任务的ID 可从任务集合资源中获取
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/TaskService/Tasks/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#Task.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"@odata.type": "#Task.v1_2_0.Task",
"Description": "BMC Update Task",
"EndTime": "2020-12-10T00:30:56+-8:00",
"Id": "1",
"Messages": {
"Message": "Update The BMC Firmware",
"MessageArgs": [
"BMC Firmware"
],
"MessageId": "HDM.1.0.FirmwareUpdateComponent",
"RelatedProperties": [
"BMC"
],
"Severity": "OK",
"Trigger Condition": "BMC Reset."
391

<!-- PDF 第 427 页 -->
},
"Name": "Update Task",
"Oem": {
"Public": {
"Task Description": "BMC Update Task",
"Task Percentage": "33%"
}
},
"StartTime": "2020-12-10T00:30:50+-8:00",
"TaskState": "Verifying",
"TaskStatus": "OK"
}
响应码：
200
【输出说明】
表4-215 服务器指定任务资源的信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 任务服务资源模型的OData描述信息
@odata.id 字符串 指定任务资源的访问路径
@odata.type 字符串 任务服务资源的类型
Id 字符串 指定任务资源的ID
Description 字符串 指定任务资源的描述信息
Name 字符串 指定任务资源的名称
指定任务资源的状态
• Running
• Uploading
• Verifying
• Updating
• Waiting For Effect
TaskState 字符串
• Going To Effect
• Completed
• Failed
• Cancelled
• Mounted
• Downloading
StartTime 字符串 任务当前状态起始时间
EndTime 字符串 任务当前状态的预计结束时间
TaskStatus 字符串 任务的运行状态
392

<!-- PDF 第 428 页 -->
字段 类型 字段说明
• OK
• FAILED
注：针对多电源升级的任务，当所有电源升级失败或
无需升级时显示FAILED，具体电源升级是否成功需
参考操作日志
Messages 对象 任务的相关信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性级别
• OK
Severity 字符串
• Warning
• Critical
触发条件（功能的生效方式，任务注册时输入），如
有：
• BMC Reset
• OS Reset
Trigger Condition 字符串
• OS Power Off
• Automatic
• Power Cycle
• PSU Reset
Task Description 字符串 任务描述
Task Percentage 字符串 任务完成进度
【修改记录】
(1) HDM-1.30.06：接口新增
(2) HDM-1.30.08：新增支持SDS一键收集，MCA收集，KVM镜像挂载，配置导入导出任务
### 4.8.4 删除服务器指定任务资源
【功能描述】
删除服务器指定任务资源
【所属权限模块】
维护诊断
393

<!-- PDF 第 429 页 -->
【命令格式】
DELETE https://device_ip/redfish/v1/TaskService/Tasks/task_id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-216 查询服务器指定任务资源的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
task_id 待查询任务的ID 可从任务集合资源中获取
【使用实例】
【请求样例】
DELETE https://192.168.18.18/redfish/v1/TaskService/Tasks/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"error": {
"@Message.ExtendedInfo": [
{
"@Message.ExtendedInfo": {
"@odata.type":
"/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"Message": "Successfully Completed Request",
"MessageArgs": [],
"MessageId": "Base.1.0.Success",
"RelatedProperties": [],
"Resolution": "None",
"Severity": "OK"
}
}
],
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information."
394

<!-- PDF 第 430 页 -->
}
}
响应码：
200
【输出说明】
表4-217 服务器指定任务资源的信息返回参数说明
字段 类型 字段说明
@odata.context 字符串 任务服务资源模型的OData描述信息
@odata.type 字符串 任务服务资源的类型
Messages 对象 任务的相关信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
严重性级别
• OK
Severity 字符串
• Warning
• Critical
【修改记录】
(1)HDM-2.93: 接口新增
## 4.9 EventService 资源操作
### 4.9.1 查询事件服务资源
【功能描述】
查询服务器事件服务资源。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/EventService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
395

<!-- PDF 第 431 页 -->
【参数说明】
表4-218 查询事件服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
【使用实例】
【请求样例】
GET https://192.168.18.18/redfish/v1/EventService
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#EventService.EventService",
"@odata.id": "/redfish/v1/EventService",
"@odata.type": "#EventService.v1_1_0.EventService",
"Actions": {
"#EventService.SubmitTestEvent": {
"@Redfish.ActionInfo": "/redfish/v1/EventService/SubmitTestEventActionInfo",
"target": "/redfish/v1/EventService/Actions/EventService.SubmitTestEvent"
}
},
"DeliveryRetryAttempts": 3,
"DeliveryRetryIntervalSeconds": 60,
"Description": "Event Service",
"EventTypesForSubscription": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"Id": "EventService",
"Name": "Event Service",
"ServiceEnabled": true,
"Status": {
"Health": "OK",
"State": "Enabled"
},
"Subscriptions": {
396

<!-- PDF 第 432 页 -->
"@odata.id": "/redfish/v1/EventService/Subscriptions"
}
}
响应码：
200
【输出说明】
表4-219 EventService资源信息说明
字段 类型 字段说明
@odata.context 字符串 EventService资源模型的OData描述信息
@odata.id 字符串 EventService资源节点的访问路径
@odata.type 字符串 EventService资源类型
Actions EventService可执行的操作【暂不支持】
#EventService.SubmitTestE
对象 发送测试事件
vent
@Redfish.ActionInfo 字符串 发送测试事件操作信息的查询路径
DeliveryRetryAttempts 数字 指事件订阅发送失败最大尝试次数
DeliveryRetryIntervalSeconds 数字 指发送任何给定事件的重试尝试之间的秒数
指可以订阅的事件的类型，取值为以下合法值的组
合：
StatusChange：资源状态改变事件
EventTypesForSubscription 枚举 ResourceUpdated：资源更新事件
ResourceAdded：资源添加事件
ResourceRemoved：资源移除事件
Alert：告警事件
ServiceEnabled 布尔 事件上报开关状态
Id 字符串 EventService资源的ID
Name 字符串 事件订阅资源名称
事件订阅资源的状态，包括：
Status 对象 Status：使能状态
Health：健康状态
Subscriptions 对象 指事件目标资源的集合的导航资源
【修改记录】
(1) HDM-1.30.09：接口新增
397

<!-- PDF 第 433 页 -->
### 4.9.2 创建事件订阅资源
【功能描述】
创建事件订阅资源。
【所属权限模块】
常规配置
【命令格式】
POST https://device_ip/redfish/v1/EventService/Subscriptions
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Destination": "https://172.16.11.95",
"EventTypes": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"HttpHeaders": {
"Content-Type": "application/json",
"OData-Version": "4.0",
"X-Auth-Token":"2e751b825163447d30d3021c98116221"
},
"Context": "event subscription context string",
"Protocol":"Redfish",
"MessageIds":[ ],
"OriginResources":[ ]
}
【参数说明】
表4-220 创建事件订阅资源的请求参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由/redfish/v1/SessionService/Sessions创建
TOKEN 请求消息的认证令牌
会话时获得
Destination 字符串 事件订阅接收地址
数组事件订阅监听的事件类型
EventTypes 数组 注：不支持订阅指定的事件，仅支持全部上
报
398

<!-- PDF 第 434 页 -->
参数 参数说明 取值
事件订阅 HTTP 头参数，事件上报时携带。
X-Auth-Token由
HttpHeaders 数组
/redfish/v1/SessionService/Sessions创建会
话时获得
Context 字符串 事件订阅上下文信息
事件订阅使用的协议, 当前取值只能为
Protocol 字符串
Redfish
MessageIds 数组 事件订阅消息 Id 匹配列表
事件订阅事件源匹配列表, 当前仅支持全部
OriginResources 数组
订阅，填写空，有其他填写都默认全部订阅
【使用实例】
【请求样例】
post https://192.168.30.151/redfish/v1/EventService/Subscriptions
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
{
"Destination": "https://172.16.11.95",
"EventTypes": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"HttpHeaders": {
"Content-Type": "application/json",
"OData-Version": "4.0",
"X-Auth-Token":"2e751b825163447d30d3021c98116221"
},
"Context": "event subscription context string",
"Protocol":"Redfish",
"MessageIds":[
],
"OriginResources":[ ]
}
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#EventDestination.EventDestination",
"@odata.id": "/redfish/v1/EventService/Subscriptions/1",
"@odata.type": "#EventDestination.v1_3_0.EventDestination",
"Context": "event subscription context string",
399

<!-- PDF 第 435 页 -->
"Description": "Event Subscription",
"Destination": "https://192.168.1.44",
"EventTypes": [
"ResourceRemoved",
"ResourceAdded",
"StatusChange",
"ResourceUpdated",
"Alert"
],
"HttpHeaders": null,
"Id": "2",
"MessageIds": [],
"Name": "Subscription 2",
"OriginResources": [],
"OriginResources@odata.count": 0,
"Protocol": "Redfish"
}
响应码：
201
【输出说明】
201表示创建成功。
【修改记录】
(1) HDM-1.30.09：接口新增
(2) 仅HDM-1.30.18P5X,B05：返回体中字段@odata.id修改成指定事件订阅资源1的路径
(3) HDM-2.06.00字段Id类型从数值修改成字符串
(4) HDM-2.11.97：返回体新增字段HttpHeaders，值为null
### 4.9.3 查询事件订阅资源集合
【功能描述】
查询事件订阅集合资源。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/EventService/Subscriptions
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
400

<!-- PDF 第 436 页 -->
【参数说明】
表4-221 查询事件订阅集合资源的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
【使用实例】
【请求样例】
GET https://192.168.30.151/redfish/v1/EventService/Subscriptions
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context":
"/redfish/v1/$metadata#EventDestinationCollection.EventDestinationCollection",
"@odata.id": "/redfish/v1/EventService/Subscriptions",
"@odata.type": "#EventDestinationCollection.EventDestinationCollection",
"Description": "Collection for Event Subscriptions",
"Members": [
{
"@odata.id": "/redfish/v1/EventService/Subscriptions/1"
},
{
"@odata.id": "/redfish/v1/EventService/Subscriptions/2"
}
],
"Members@odata.count": 2,
"Name": "Event Subscriptions Collection"
}
响应码：
200
【输出说明】
表4-222 查询事件订阅集合资源的返回参数说明
字段 类型 字段说明
@odata.context 字符串 事件订阅集合资源模型的OData描述信息
@odata.id 字符串 事件订阅集合资源的访问路径
401

<!-- PDF 第 437 页 -->
字段 类型 字段说明
@odata.type 字符串 事件订阅集合资源的类型
Name 字符串 事件订阅集合资源的名称
Description 字符串 事件订阅集合描述
Members@odata.count 数值 事件订阅集合资源数量
Members 事件订阅资源列表
@odata.id 字符串 单个事件订阅资源节点的访问路径
【修改记录】
(1) HDM-1.30.09：接口新增
### 4.9.4 查询事件订阅资源信息
【功能描述】
查询事件订阅资源信息。
【所属权限模块】
查询模块
【命令格式】
GET https://device_ip/redfish/v1/EventService/Subscriptions/id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【参数说明】
表4-223 查询事件订阅信息的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
可从“查询事件订阅资源集合”中
Id 事件订阅资源的ID
获取
【使用实例】
【请求样例】
402

<!-- PDF 第 438 页 -->
GET https://192.168.30.151/redfish/v1/EventService/Subscriptions/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"@odata.context": "/redfish/v1/$metadata#EventDestination.EventDestination",
"@odata.id": "/redfish/v1/EventService/Subscriptions/1",
"@odata.type": "#EventDestination.v1_3_0.EventDestination",
"Context": "event subscription context string",
"Description": "Event Subscription",
"Destination": "https://172.16.11.95",
"EventTypes": [
"ResourceRemoved",
"ResourceUpdated",
"StatusChange",
"ResourceAdded",
"Alert"
],
"HttpHeaders": null,
"Id": "1",
"MessageIds": [
"Events.2.5.PSInputLostInfo"
],
"Name": "Subscription 1",
"OriginResources": [
"/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
],
"OriginResources@odata.count": 1,
"Protocol": "Redfish",
"SubscriptionType": "RedfishEvent"
}
响应码：
200
【输出说明】
表4-224 查询事件订阅资源信息的返回参数说明
字段 类型 字段说明
@odata.context 字符串 事件订阅资源模型的OData描述信息
@odata.id 字符串 事件订阅资源节点的访问路径
@odata.type 字符串 事件订阅资源类型
Description 字符串 事件订阅资源的描述信息
403

<!-- PDF 第 439 页 -->
字段 类型 字段说明
Id 字符串 事件订阅资源的ID
Name 字符串 事件订阅资源的名称
Destination 字符串 目的地事件服务的URI
包含将要发送到指定的事件的类型：
"ResourceRemoved"
"ResourceAdded",
EventTypes 数组 "StatusChange",
"ResourceUpdated",
"Alert"
注：暂仅支持全部上报
HttpHeaders 对象 事件订阅HTTP头
Protocol 字符串 事件连接的协议类型, 当前取值只能为Redfish
Context 字符串 客户端提供的与事件目标订阅一起存储的字符串
MessageIds 数组 事件消息Id匹配列表
OriginResources 数组 事件源匹配列表
OriginResources@odata.count 数值 事件源数量
SubscriptionType 字符串 订阅事件的类型
【修改记录】
(1) HDM-1.30.09：接口新增
(2) HDM-1.30.10：字段Actions删除,字段HttpHeaders值修改为"null"
(3) HDM-2.11.97：字段HttpHeaders返回值修改为null
### 4.9.5 修改事件订阅资源
【功能描述】
修改事件订阅资源。
【所属权限模块】
常规配置
【命令格式】
PATCH https://device_ip/redfish/v1/EventService/Subscriptions/id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: ifmatch_value
404

<!-- PDF 第 440 页 -->
【请求消息体】
{
"HttpHeaders": http_headers,
"Context":"abcdefg"
}
【参数说明】
表4-225 修改事件订阅资源的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
可从“查询事件订阅资源集合”中
Id 事件订阅资源的ID
获取
可通过对相应资源发起GET 操作，
ifmatch_value 请求消息的匹配参数 从响应头中获取（对应于“ETag”
参数）
HttpHeaders 对象 HTTP标头信息
Context 字符串 事件订阅上下文
【使用实例】
【请求样例】
patch https://192.168.30.151/redfish/v1/EventService/Subscriptions/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
If-Match: W/"6e8c96325a9b7c6a6e5e9f23616fbce0"
【请求消息体】
{
"HttpHeaders": {
"Content-Type": "application/json",
"OData-Version": "4.0",
"X-Auth-Token":"2e751b825163447d30d3021c98116221"
},
"Context":"abcdefg"
}
【应答示例】
响应码：
200
{
"@odata.context": "/redfish/v1/$metadata#EventDestination.EventDestination",
405

<!-- PDF 第 441 页 -->
"@odata.id": "/redfish/v1/EventService/Subscriptions/1",
"@odata.type": "#EventDestination.v1_3_0.EventDestination",
"Context": "abcdefg",
"Description": "Event Subscription",
"Destination": "https://172.16.11.95",
"EventTypes": [
"ResourceRemoved",
"StatusChange",
"ResourceAdded",
"ResourceUpdated",
"Alert"
],
"HttpHeaders": null,
"Id": "1",
"MessageIds": [],
"Name": "Subscription 1",
"OriginResources": [],
"OriginResources@odata.count": 0,
"Protocol": "Redfish",
"SubscriptionType": "RedfishEvent"
}
【修改记录】
(1)HDM-1.30.09新增接口
(2)HDM-1.30.10修改响应码为200，新增响应体
(3) 仅HDM-1.30.18P5X,B05：请求头增加HttpHeaders
### 4.9.6 删除事件订阅资源
【功能描述】
删除事件订阅资源。
【所属权限模块】
常规配置
【命令格式】
DELETE https://device_ip/redfish/v1/EventService/Subscriptions/id
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
406

<!-- PDF 第 442 页 -->
【参数说明】
表4-226 删除事件订阅资源的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6
由
TOKEN 请求消息的认证令牌 /redfish/v1/SessionService/Sessio
ns创建会话时获得
可从“查询事件订阅资源集合”中
Id 事件订阅资源的ID
获取
【使用实例】
【请求样例】
delete https://192.168.30.151/redfish/v1/EventService/Subscriptions/1
【请求头】
X-Auth-Token:TOKEN
Content-Type: application/json
【请求消息体】
无
【应答示例】
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#Message.v1_0_5.Message",
"MessageId":"Base.1.0.Success",
"RelatedProperties": [],
"Message": "SuccessfullyCompleted Request",
"MessageArgs": [],
"Severity": "OK",
"Resolution":"None"
}
]
}
}
响应码：
200
【输出说明】
返回状态码200，表示操作成功。
字段 类型 字段说明
code 字符串 指示消息注册表中特定消息ID的字符串
407

<!-- PDF 第 443 页 -->
字段 类型 字段说明
message 字符串 与消息注册表中的消息对应的易读的错误消息。
@Message.ExtendedInfo 对象 错误消息扩展信息
@odata.type 字符串 消息资源的OData描述信息
Message 字符串 详细信息
MessageArgs 数组 信息参数
MessageId 字符串 信息ID
RelatedProperties 数组 消息相关属性
Resolution 字符串 解决建议
严重性，Redfish支持的严重级别包括：
Severity 字符串
OK、 Warning、Critical
【修改记录】
(1) HDM-1.30.09 新增接口
(2) 仅HDM-1.30.18P5X,B05: 返回体中字段Message.ExtendedInfo放到errors下
### 4.9.7 故障告警上报接口
【功能描述】
故障告警上报报文解析。
注：非Redfish接口
【上报示例】
headers:
IOrderedDict([
('User-Agent', 'LuaSocket 3.0-rc1'),
('TE', 'trailers'),
('Content-Length', '800'),
('Connection', 'close, TE'),
('Content-Type', 'application/json'),
('Host', '192.168.25.11')
])
bodydata:
{
"@odata.context":"/redfish/v1/$metadata#Event.Event",
"@odata.id":"/redfish/v1/EventService/Events/7",
"@odata.type":"#Event.v1_2_1.Event",
"Context":"Public",
"Events":[{
"EventId":"26",
408

<!-- PDF 第 444 页 -->
"EventTimestamp":"2020-05-08T17:58:05+08:00",
"EventType":"Alert",
"MemberId":"26",
"Message":"Drive(Drive Slot/Bay): Drive fault --- Bay Slot: 0, HDD Slot: 0",
"MessageArgs":[],
"MessageId":"EventLog.1.0.0.Alert",
"MessageId":"EventLog.1.0.0.DriveFault",
"Oem":{
"Public":{
"Addinfo":"",
"alarmStatus":1,
"locationInfo":"Drive",
"neName":"(none)",
"neType":"server",
"neUID":"210200A00QH17C000001",
"objectName":"Drive",
"objectType":"Drive Slot/Bay",
"objectUID":"",
"specificProblem":"Drive fault",
"specificProblemID":"0x0d6f0100"
}
},
"OriginOfCondition":{
"@odata.id":"/redfish/v1/Chassis/1/Drives"
},
"Severity":"Major"
}],
"Events@odata.count":1,
"Id":"7",
"Name":"Event Array"
}
【输出说明】
表4-227 告警信息请求头参数说明
字段 类型 字段说明
headers 消息头描述信息
User-Agent 字符串 用户代理
TE 字符串 用户代理使用的传输编码类型
Content-Length 字符串 HTTP消息实体的传输长度
Connection 字符串 是否需要持久连接
Content-Type 字符串 MIME类型
409

<!-- PDF 第 445 页 -->
字段 类型 字段说明
服务器的域名和端口号
Host 字符串
说明：端口号取决于创建订阅时的目的地址
表4-228 接收数据说明
字段 类型 字段说明
bodydata 响应体描述信息
@odata.context 字符串 事件消息的OData描述信息
@odata.id 字符串 事件消息的访问路径
@odata.type 字符串 事件消息的类型
Context 字符串 事件订阅上下文信息
Events 数组 事件信息
本次告警事件的ID，告警事件流水号。同一部件，
EventId 字符串 同类型活动告警连续产生时的EventId相同，活动告
警与已清除的告警EventId相同
EventTimestamp 字符串 事件发生时间
告警类型
• StatusChange：资源状态改变事件
• ResourceUpdated：资源更新事件
EventType 字符串
• ResourceAdded：资源添加事件
• ResourceRemoved：资源移除事件
• Alert：告警事件
MemberId 字符串 告警消息ID
Message 字符串 告警事件或标题
MessageArgs 字符串 信息参数
MessageId 字符串 消息ID
告警辅助信息，告警的详细描述。Key和Value之
Oem.Public.Addinfo 字符串 间":"分割，多个Key-Value对用";"分割。Key和
Value不得包含":"和";"
Oem.Public.alarmStatus 字符串 告警状态。1：活动告警；0：已清除的告警
Oem.Public.locationInfo 字符串 告警定位信息
Oem.Public.neName 字符串 告警服务器的名称，取值为服务器资产编码
Oem.Public.neType 字符串 告警设备的类型，取值：server
410

<!-- PDF 第 446 页 -->
字段 类型 字段说明
Oem.Public.neUID 字符串 告警服务器的ID，取值为服务器SerialNumber
Oem.Public.objectName 字符串 告警部件的名称
Oem.Public.objectType 字符串 告警部件的类型
Oem.Public.objectUID 字符串 告警部件的ID
Oem.Public.specificProblem 字符串 告警描述
Oem.Public.specificProblemID 字符串 告警码
OriginOfCondition 对象 Origin Of Condition的链接
告警级别：1：Critical；2：Major；3：Minor；4：
Severity 字符串
Warning，5:Info；
(对应)触发告警级别：1：Critical；2：Major；3：
Oem.Public.EventAssertedSeverity 字符串
Minor；4：Warning，5:Info；
Events@odata.count 数值 事件数量
Id 字符串 故障告警ID号
Name 字符串 故障告警上报接口名称
【修改记录】
(1) 仅HDM-2.06.00：字段neType的取值从Server修改成server
(2) HDM-2.11.92, HDM-2.25：字段addinfo修改成Addinfo
(3) HDM-3.16：字段新增EventId、specificProblem、specificProblemID、EventAssertedSeverity
# 5 BIOS选项参数及说明
## 5.1 G3服务器BIOS选项参数及说明
部分选项在 Setup上设置的参数为 Disabled/Enabled，在 Redfish配置时统一为 Disable/Enable。
默认值是在特定设备上的初始值，在不同的设备上会有一定的差异，这里只是作为参考。
BIOS配置项相关依赖关系请参照BIOS配置文档。
### 5.1.1 Advanced 相关BIOS选项参数及说明
表5-1 Advanced 相关BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
EnableACPIAutoC
• Disable Disable ACPI自动配置设置
onfiguration
411

<!-- PDF 第 447 页 -->
• Enable
• Disable 休眠设置
EnableHibernation Enable
• Enable EnableACPIAutoConfiguration置为Disable时有效
LockLegacyResou • Disable Legacy资源锁设置
Disable
rces • Enable EnableACPIAutoConfiguration置为Disable时有效
Out-of-BandMgmt
• COM0 COM0 带外管理端口
Port
ConsoleRedirectio • Disable 串口重定向设置
Enable
n • Enable (带外管理端口)
• VT100
• VT100+ 终端类型配置
TerminalType VT100+
• VT-UTF8 ConsoleRedirection置为Enable时有效
• ANSI
• 9600
• 19200 波特率设置
BitsPerSecond 115200
• 57600 ConsoleRedirection置为Enable时有效
• 115200
• 7
DataBits 8 数据位设置ConsoleRedirection置为Enable时有效
• 8
• None
• Even
奇偶校验设置
Parity • Odd None
ConsoleRedirection置为Enable时有效
• Mark
• Space
• 1 停止位设置
StopBits 1
• 2 ConsoleRedirection置为Enable时有效
• None 流控设置
FlowControl • Hardware None ConsoleRedirection置为Enable时有效
RTS/CTS
VT-UTF8ComboK • Enable VT-UTF8组合键支持
Enable
eySupport • Disable ConsoleRedirection置为Enable时有效
• Enable 记录器模式设置
RecorderMode Disable
• Disable ConsoleRedirection置为Enable时有效
Resolution100× • Enable 扩展终端分辨率设置ConsoleRedirection置为Enable
Enable
31 • Disable 时有效
• VT100
Putty键盘类型设置ConsoleRedirection置为Enable时
PuttyKeyPad • LINUX VT100
有效
• XTERMR6
412

<!-- PDF 第 448 页 -->
• SCOESCN
• VT400
• Enable
ComRedirect Disable 串口重定向设置
• Disable
• VT100
• VT100+ 串口终端类型设置
ComType VT100+
• VT-UTF8 ComRedirect置为Enable时有效
• ANSI
• 9600
• 19200 串口波特率设置
ComBaudRate 115200
• 57600 ComRedirect置为Enable时有效
• 115200
• None 流控设置
ComFlowCtrl • Hardware None ComRedirect置为Enable时有效
RTS/CTS
LegacyUSBSuppo • Enable
Enable 支持传统USB设备功能
rt • Disable
• Auto
XHCIHand-Off • Disable Enable XHCI切换
• Enable
USBMassStorage • Enable
Enable 支持大容量USB存储设备
DriverSupport • Disable
• Auto 配置OptionROM的加载策略
OptionROMPolicy Auto
• Custom
• UEFI 设置网卡Option ROM的加载方式
Network UEFI
• Legacy OptionROMPolicy置为Custom时有效
• UEFI 设置存储设备Option ROM的加载方式
Storage UEFI
• Legacy Option ROM Policy置为Custom时有效
• UEFI 设置显示设备Option ROM的加载方式
Video UEFI
• Legacy Option ROM Policy置为Custom时有效
• UEFI 设置其他PCI设备Option ROM的加载方式
OtherPCIdevices UEFI
• Legacy Option ROM Policy置为Custom时有效
• Disable
IPv4PXESupport Enable IPV4 PXE支持
• Enable
• Disable
Ipv6PXESupport Disable IPv6 PXE支持
• Enable
PXEbootwaittime • 0~5 0 PXE引导等待时间
413

<!-- PDF 第 449 页 -->
Mediadetectcount • 1~50 1 启动设备检测计数
PXERetryCount • 0~50 1 设置PXE轮询次数
### 5.1.2 Platform Configuration的BIOS选项参数及说明
表5-2 Platform Configuration的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Enable
SATAController Enable SATA控制器设置
• Disable
• AHCI
ConfigureSATAAs AHCI SATA模式设置SATAController置为Enable时有效
• RAID
SATA Test模式设置SATAController置为Enable时有
• Enable
SATATestMode Disable
效
• Disable
SATATestMode为Enable时，所有SATA端口无效
端口n设置
• Enable
SataPnEn Enable 端口号0-7
• Disable
SATAController置为Enable时有效
• Enable
SataPnHotPlug Enable 端口n热插拔设置端口号0-7
• Disable
• Enable
SataPneSata Disable 端口n eSATA设置端口号0-7
• Disable
• Hard Disk
Drive Hard Disk
SataPnType 端口n 驱动类型设置端口号0-7
• Solid State Driver
Drive
• Unknown
• ISATA
SataPnTopoy • Direct Unknown 端口n 接口拓扑设置端口号0-7
Connect
• Flex
• M2
USBPer-Connecto • Enable USB单个连接器配置设置
Disable
rDisable • Disable 使能后才能单独配置USB连接器
RearLeftUSBPort2 • Enable
Enable 后面板左边的USB端口2.0能力集设置
.0Capability • Disable
RearRightUSBPor • Enable
Disable 后面板右边的USB端口2.0能力集设置
t2.0Capability • Disable
414

<!-- PDF 第 450 页 -->
BIOS选项 可设置的参数 默认值 选项说明
InternalTopUSBPo • Enable
Enable 内部上面的USB端口2.0能力集设置
rt2.0Capability • Disable
InternalBottomUS • Enable
Enable 内部下面的USB端口2.0能力集设置
BPort2.0Capability • Disable
FrontLeftTopUSB • Enable
Enable 前面板左边上面的USB端口2.0能力集设置
Port2.0Capability • Disable
FrontLeftBottomU • Enable
SBPort2.0Capabili Enable 前面板左边下面的USB端口2.0能力集设置
ty • Disable
FrontRightUSBPor • Enable
Enable 前面板右边的USB端口2.0能力集设置
t2.0Capability • Disable
SDCardSlotUSBP • Enable
Enable SD卡USB端口2.0能力集设置
ort2.0Capability • Disable
SDCardSlotUSBP • Enable
Enable SD卡USB端口3.0能力集设置
ort3.0Capability • Disable
FrontRightUSBPor • Enable
Enable 前面板右边的USB端口3.0能力集设置
t3.0Capability • Disable
RearLeftUSBPort3 • Enable
Enable 后面板左边的USB端口3.0能力集设置
.0Capability • Disable
RearRightUSBPor • Enable
Enable 后面板右边的USB端口3.0能力集设置
t3.0Capability • Disable
InternalTopUSBPo • Enable
Enable 内部上面的USB端口3.0能力集设置
rt3.0Capability • Disable
InternalBottomUS • Enable
Enable 内部下面的USB端口3.0能力集设置
BPort3.0Capability • Disable
USBHSPhysicalC • Enable
Enable 高速连接器0 使能设置
onnector#0Disable • Disable
USBHSPhysicalC • Enable
Disable 高速连接器1 使能设置
onnector#1Disable • Disable
USBHSPhysicalC • Enable
Disable 高速连接器8 使能设置
onnector#8Disable • Disable
USBHSPhysicalC • Enable
Disable 高速连接器9 使能设置
onnector#9Disable • Disable
USBHSPhysicalC • Enable
onnector#11Disabl Disable 高速连接器11 使能设置
e • Disable
USBHSPhysicalC • Enable Disable 高速连接器13 使能设置
onnector#13Disabl
415

<!-- PDF 第 451 页 -->
BIOS选项 可设置的参数 默认值 选项说明
e • Disable
USBSSPhysicalC • Enable
Disable SuperSpeed 连接器0 使能设置
onnector#6Disable • Disable
USBSSPhysicalC • Enable
Disable SuperSpeed 连接器1 使能设置
onnector#7Disable • Disable
USBSSPhysicalC • Enable
Disable SuperSpeed 连接器8 使能设置
onnector#8Disable • Disable
USBSSPhysicalC • Enable
Disable SuperSpeed 连接器9 使能设置
onnector#9Disable • Disable
• Auto
• Onboard
OnBoard
ActiveVideo Device 显示设备选择
Device
• PCIe
Device
• Enable
DebugMode Disable BIOS串口日志输出设置，默认关闭
• Disable
• Enable
SOLMode Enable SOL功能设置DebugMode设置为Enable时有效
• Disable
• Enable
MlomLldpAgent Enable 控制MLOM卡LLDP功能的打开与关闭
• Disable
平台位置的海拔高度
Altitude • 0~65535 32768
需要转换为十进制
MCTP总线占有者
MCTPBusOwner • 0~65535 0
需要转换为十进制
• Enable
SystemErrors Enable 系统错误记录
• Disable
NVRAMChecksum • Enable
Disable NVRAM 效验和检查
Support • Disable
S/WErrorInjection • Enable 软件错误注入支持设置SystemErrors设置为Enable时
Disable
Support • Disable 有效
SystemMemoryPo • Enable 系统内存Poison设置SystemErrors设置为Enable时有
Enable
ison • Disable 效
• Enable
ViralStatus • Disable Auto 病毒状态配置SystemErrors设置为Enable时有效
• Auto
ClearViralStatus • Enable Disable 病毒状态清除SystemErrors设置为Enable时有效
416

<!-- PDF 第 452 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disable
• Enable 系统Cloaking功能配置SystemErrors设置为Enable时
SystemCloaking Enable
• Disable 有效
UboxToPcuMcaEn • Enable Ubox To Pcu Mca设置
Enable
abling • Disable SystemErrors设置为Enable时有效
• Enable 致命错误Debug Halt
FatalErrDebugHalt Disable
• Disable SystemErrors设置为Enable时有效
EMCALoggingSup • Enable EMCA记录支持设置SystemErrors设置为Enable时有
Enable
port • Disable 效
• Enable
LMCESupport Enable LMCE支持设置
• Disable
IgnoreOSEMCAO • Enable 忽略OS EMCA选入功能EMCALoggingSupport设置
Disable
pt-in • Disable 为Enable时有效
• Disable
EMCACMCI-SMI • EMCA gen EMCA gen 2 EMCA CMCI-SMI 变形 选项EMCALoggingSupport设
1 Lite
Morphing CSMI 置为Enable时有效
• EMCA gen
2 CSMI
• Disable
• EMCA gen
EMCAMCE-SMIE 1 Dual EMCA gen 2 EMCA MCE-SMI启用设置EMCALoggingSupport设置
nable Mode - MSMI 为Enable时有效
• EMCA gen
2 - MSMI
CorrectedErroreLo • Enable 可修正错误eLog
Enable
g • Disable EMCALoggingSupport设置为Enable时有效
• Enable 内存错误eLog
MemoryErroreLog Enable
• Disable EMCALoggingSupport设置为Enable时有效
ProcessorErroreL • Enable 处理器错误eLog
Enable
og • Disable EMCALoggingSupport设置为Enable时有效
• Enable
WHEASupport Enable WHEA支持设置
• Disable
WHEALogMemory • Enable WHEA记录内存错误
Enable
Error • Disable HEASupport设置为Enable时有效
WHEALogProcess • Enable WHEA 记录处理器错误
Enable
orError • Disable WHEASupport设置为Enable时有效
WHEALogPCIErro
• Enable Enable WHEASupport设置为Enable时有效
r
417

<!-- PDF 第 453 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disable
McaBankErrorInje • Enable
Disable McaBank错误注入功能设置
ctionSupport • Disable
• Enable
AEPErrorInjection Disable AEP错误注入功能设置
• Disable
WHEAErrorInjecti • Enable
Disable WHEA错误注入功能设置
onSupport • Disable
EnableHAParityCh • Enable
Disable HA奇偶效验检查设置
eck • Disable
McaBankWarmBo • Enable
Disable MCA Bank 热启动清除错误
otClearErrors • Disable
WHEAErrorInjecti • Enable WHEA错误注入5.0支持
Disable
on5.0Extension • Disable WHEAErrorInjectionSupport设置为Enable时有效
WHEAPCIeErrorIn • Enable WHEA PCIe 错误注入动作表设置
Disable
jectionActionTable • Disable WHEAErrorInjectionSupport设置为Enable时有效
WHEAPCIeErrorIn • Enable WHEA PCIe 错误注入设置
Disable
jectionSupport • Disable WHEAErrorInjectionSupport设置为Enable时有效
MESegErrorInjecti • Enable ME 段错误注入支持
Disable
onSupport • Disable WHEAErrorInjectionSupport设置为Enable时有效
SMIUPILaneFailov • Enable
Disable UPI Lane发生错误时触发SMI中断设置
er • Disable
• Enable
MemoryError Enable 内存错误使能设置
• Disable
MemoryCorrected • Enable 内存可纠正错误使能设置MemoryError设置为Enable
Enable
Error • Disable 时有效
内存漏桶值
MemoryLeakyBuc
• 0~65535 0 MemoryError设置为Enable时有效
ketValue
需要转换为十进制
• Disable
• SMI 备用中断 设置MemoryCorrectedError设置为Enable
SpareInterrupt SMI
• Error Pin
时有效
• CMCI
• Disable NVMCTLR错误
NVMCTLRErrors Enable
• Enable MemoryError设置为Enable时有效
NVMCTLRHighPri
• Disable SMI NVMCTLR高优先级错误信号
orityErrorSignaling
418

<!-- PDF 第 454 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• SMI MemoryError设置为Enable时有效
• ERR0# Pin
• Disable
NVMCTLRLowPri
NVMCTLR低优先级错误信号
• SMI SMI
orityErrorSignaling MemoryError设置为Enable时有效
• ERR0# Pin
MailboxforDDRTAl • DDRT 用于DDRT警报处理的邮箱
DDRT
ertHandling • SMBUS MemoryError设置为Enable时有效
SetNGNAddressR • Enable 设置NGN地址范围擦除
Disable
angeScrub • Disable MemoryError设置为Enable时有效
SetNGNHostAlert • Poison 社会自NGN主机AIT错误告警策略
Poison
PolicyforAITError • Viral MemoryError设置为Enable时有效
SetNGNHostAlert • Poison 设置NGN主机的DPA错误告警策略
Poison
PolicyforDPAError • Viral MemoryError设置为Enable时有效
SetNGNHostAlert • Enable 设置NGN主机的Patrol
PolicyforPatrolScr Enable
ub • Disable MemoryError设置为Enable时有效
EnableReportingS • Enable SPA上报操作系统 设置
Enable
PAtoOS • Disable MemoryError设置为Enable时有效
IIO/PCHGlobalErr • Enable
Enable IIO/PCH全局错误支持功能配置
orSupport • Disable
• Enable IIO MCA支持
IIOMCASupport Enable
• Disable IIO/PCHGlobalErrorSupport置为Enable时有效
IIOErrorPinProgra • Enable
Disable IIOMCASupport设置为Disable时有效
mming • Disable
IIOErrorRegisters • Enable
Enable IIO/PCHGlobalErrorSupport置为Enable时有效
Clear • Disable
• Enable
IIOLERSupport Disable IIO/PCHGlobalErrorSupport置为Enable时有效
• Disable
LERMAErrorLoggi • Enable
Enable IIOLERSupport设置为Enable时有效
ng • Disable
IIOCoherentInterfa • Enable
Enable IIO/PCHGlobalErrorSupport置为Enable时有效
ceError • Disable
IIOIRP0protocolpa • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
rityerror • Disable
IIOIRP0protocolqt • Enable
overflowunderflow Enable IIOCoherentInterfaceError置为Enable时有效
error • Disable
419

<!-- PDF 第 455 页 -->
BIOS选项 可设置的参数 默认值 选项说明
IIOIRP0protocolrc • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
vdunexprsp • Disable
IIOIRP0csracc32b • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
unaligned • Disable
IIOIRP0wrcacheu • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
ncecccs0error • Disable
IIOIRP0wrcacheu • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
ncecccs1error • Disable
IIOIRP0protocolrc • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
vdpoisonerror • Disable
IIOIRP0wrcacheco • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
rrecccs0error • Disable
IIOIRP0wrcacheco • Enable
Enable IIOCoherentInterfaceError置为Enable时有效
rrecccs1error • Disable
• Enable 杂项错误设置
IIOMisc.Error Enable
• Disable IIO/PCHGlobalErrorSupport置为Enable时有效
• Enable VT-d错误设置
IIOVtdError Enable
• Disable IIO/PCHGlobalErrorSupport置为Enable时有效
• Enable DMA错误设置
IIODMAError Enable
• Disable IIO/PCHGlobalErrorSupport置为Enable时有效
• Enable DMI 错误设置
IIODMIError Enable
• Disable IIO/PCHGlobalErrorSupport置为Enable时有效
### 5.1.3 Socket Configuration的BIOS选项参数及说明
表5-3 Socket Configuration的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
CPU n Core关闭位图
BIT为1表示禁止对应的Core
CoreDisableBitma • 0~0xFFFFF 0 n与设备的CPU数量相关
p(Hex)[n] FFF
参数范围与设备CPU型号相关
设置时需转换为10 进制
Hyper-Threading[ • Disable
Enable 超线程功能启用
ALL] • Enable
Monitor/MWAIT • Disable Enable Monitor/MWAIT功能启用
420

<!-- PDF 第 456 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enable
• Disable
EnableTXT Disable Intel TXT启用设置
• Enable
• Disable Intel硬件辅助虚拟化技术设置EnableTXT置为Disable
VMX Enable
• Enable
时有效
• Disable 安全模式扩展功能设置
EnableSMX Enable
• Enable EnableTXT置为Disable时有效
硬件预取设置
HardwarePrefetch • Disable
Enable 将数据或指令从内存中预取到L2缓存中，提高系统性
er • Enable
能
AdjacentCachePre • Disable
Enable 邻近高速缓存预取
fetch • Enable
DCUStreamerPref • Disable
Enable DCU流预取是L1数据高速缓存预取
etcher • Enable
• Disable
DCUIPPrefetcher Enable DCU IP Prefetcher设置
• Enable
• Disable
LLCPrefetch Disable LLC Prefetch 设置
• Enable
• 32KB 8Way
Without
32KB 8Way
DCUMode ECC DCU模式设置
Without ECC
• 16KB 4Way
With ECC
• Disable
AES-NI Enable AES-NI设置
• Enable
• Disable
ExtendedAPIC Disable 扩展APIC支持设置
• Enable
• 1G
• 1.5G
• 1.75G
MMCFGBase 2G Memory Map configuration Base 设置
• 2G
• 2.25G
• 3G
• 56T
MMIOHighBase • 40T 56T 4G以上MMIO基址配置
• 24T
421

<!-- PDF 第 457 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 16T
• 4T
• 1T
• 1G
• 4G
MMIOHighGranula • 16G
64G 4G以上MMIO高位地址大小配置
ritySize • 64G
• 256G
• 1024G
• Auto
IsocMode • Disable Auto Isoc设置
• Enable
• Disable
NUMA Enable NUMA设置
• Enable
• 9.6GT/s
LinkFrequencySel
• 10.4GT/s Auto UPI的链路速率设置
ect
• Auto
• Auto
SNC • Disable Disable SNC功能配置
• Enable
• Auto
XPTPrefetch • Disable Auto XPT Prefetch设置
• Enable
• Disable
KTIPrefetch Enable KTI Prefetch 设置
• Enable
• Auto
RdCurforXPTPref
• Disable Auto Rd Cur for XPT Prefetch设置
etch
• Enable
• Auto
POR设置，系统自动按照POR的规则对DDR4的频率
EnforcePOR • Disable Auto
进行设置
• Enable
• Auto
• 1600
• 1866
MemoryFrequency Auto 内存速率设置
• 2133
• 2400
• 2666
422

<!-- PDF 第 458 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Auto
AttemptFastBoot • Disable Auto Fast Boot 设置
• Enable
• Auto
AttemptFastColdB
• Disable Auto Fast Cold Boot设置
oot
• Enable
• Auto
• 256B
Target,
1LMMemoryInterle 256B Auto 1LM内存交织颗粒配置选项
aveGranularity Channel
• 64B Target,
64B
Channel
• Auto
• 1-way IMC交织设置1LMMemoryInterleaveGranularity设置
IMCInterleaving Interleave Auto
为Auto时有效Auto，其它值隐藏
• 2-way
Interleave
• Auto
• 1-way
Interleave
ChannelInterleavin
g • 2-way Auto 内存通道交织设置
Interleave
• 3-way
Interleave
• Auto
• way
Interleave
• 2-way
RankInterleaving Interleave Auto 内存Bank交织设置
• 4-way
Interleave
• 8-way
Interleave
SocketInterleaveB • Disable
Disable 4GiB以下内存交织设置
elow4GB • Enable
• Disable
MirrorMode • Enable Disable
MirrorMode设置，Mirror Mode将设置系统中所有1LM
Mirror Mode
内存被镜像,因而减少一半内存容量
(1LM)
MemoryRankSpari • Disable MemoryRankSparing设置MirrorMode置为Disable时
Disable
ng • Enable 有效
423

<!-- PDF 第 459 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• One Rank
MultiRankSparing Two Rank MemoryRankSparing置为Enable时有效
• Two Rank
CorrectableErrorT
• 0~32767 4096 可修正错误阈值
hreshold
MemoryRankSparing置为Enable时有效
Leakybucketlowbit • 0～63 16
需要转换为十进制
Leakybuckethighbi
MemoryRankSparing置为Enable时有效
• 0～63 17
t 需要转换为十进制
• Disable 自适应双设备数据校正备用设置,可纠正两个内存颗粒
ADDDCSparing Disable
• Enable
上的数据错误MirrorMode置为Disable时有效
EnableADDDCErr • Disable ADDC错误注入设置
Enable
orInjection • Enable ADDDCSparing置为Enable时有效
• Disable Patrol Scrub设置，CPU主动对内存的数据进行检测并
PatrolScrub Enable
• Enable
纠正可纠正的内存错误
PatrolScrubInterva Patrol Scrub间隔
• 0~24 24
l PatrolScrub设置为Enable时有效
• Disable
VT-d Enable Intel® VT-d设置
• Enable
InterruptRemappin • Disable VT-d中断映射设置
Enable
g • Enable VT-d设置为Enable时有效
• Disable 非Isoch VT-d引擎Pass Through DMA 设置
PassThroughDMA Enable
• Enable VT-d设置为Enable时有效
• Disable ATS 设置
ATS Enable
• Enable VT-d设置为Enable时有效
• Disable 发布中断设置
PostedInterrupt Enable
• Enable VT-d设置为Enable时有效
CoherencySupport • Disable 非Isoch VT-d引擎一致性支持设置
Enable
(Non-Isoch) • Enable VT-d设置为Enable时有效
UncoreFreqScalin • Disable Uncore自主频率缩放设置
Enable
g(UFS) • Enable
• Disable
EIST(P-States) Enable EIST（P状态）设置
• Enable
• Nominal
配置TDP等级
ConfigTDP • Level 1 Nominal
EIST（P-States）设置为Enable时有效
• Level 2
PStateDomain • ALL ALL P状态作用域
424

<!-- PDF 第 460 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• ONE
• Base
IntelSpeedSelect • Config1 Base Intel® Speed Select设置
• Config2
• HW_ALL
EISTPSDFunction • SW_ALL HW_ALL EIST PSD Function 设置
• SW_ANY
• Disable SINGLE_PCTL使处理器中的所有核进入最近的比率
SINGLE_PCTL Disable
• Enable 请求
SinglePowerDoma • Disable 单功率阈聚集所有核的请求，最高请求比率会被应用
Disable
in(SPD) • Enable 到处理器的所有核
• Max
Performanc
e
Bootperformance • Max Max BIOS进入OS前设置的性能状态
mode Efficient Performance
• Set by Intel
Node
Manager
EnergyEfficientTur • Disable
Enable 节能Turbo设置
bo • Enable
• Disable
TurboMode Enable Turbo模式设置
• Enable
• Disable
P-StateLimitation Disable P状态限制设置
• P1 state
CPUFlexRatioOve • Disable
Disable CPU Flex 比率覆盖
rride • Enable
CPUCoreFlexRati CPU Core 频率设置
• 0~100 23
o CPUFlexRatioOverride置为Enable时有效
• Disable
• Native
Mode
• Out of Band
HardwareP-States Native Mode 硬件P状态设置
Mode
• Native
Mode with
No Legacy
Support
HardwarePMInterr • Disable 硬件PM中断设置
Disable
upt • Enable HardwareP-States为Disable时无效
425

<!-- PDF 第 461 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disable EPP设置
EPPEnable Enable
• Enable HardwareP-States为Disable时无效
• Disable 可扩展性设置
Scalability Disable
• Enable HardwareP-States为Disable时无效
AutonomousCore • Disable
Disable 自主的核心C状态设置
C-State • Enable
• Auto
CPUC6Report • Disable Disable CPU C6 报告设置
• Enable
• Auto
EnhancedHaltStat
• Disable Disable C1E设置
e(C1E)
• Enable
• ACPI C2
OSACPICx ACPI C2 操作系统ACPI Cx设置
• ACPI C3
• C0/C1 state
• C2 state
• C6(non
Retention)
PackageCState state Auto 封装C状态设置
• C6(Retentio
n) state
• No Limit
• Auto
PKGC-stateLat.Ne • Disable
Disable PKG C状态Lat. Neg. 设置
g. • Enable
SoftwareControlle • Disable
Disable 软件控制T状态设置
dT-States • Enable
• Disable
• 6.25%
• 12.5%
• 18.75%
• 25.0%
T-StateThrottleLev • 31.25% T状态节流等级设置
Disable
el • 37.5% SoftwareControlledT-States置为Enable时有效
• 43.75%
• 50.0%
• 56.25%
• 68.75%
• 75.0%
426

<!-- PDF 第 462 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 81.25%
• 87.5%
• 93.75%
• Disable
ThermalMonitor Enable 热监控设置
• Enable
PROCHOTRATIO • 0~255 0 热敏电阻比率设置
• OS
Controls
PowerPerformanc EPB BIOS
Power Performance Tuning设置
eTuning • BIOS Controls EPB
Controls
EPB
• OS controls
EPB 功率性能调节设置
PECIPCSEPB • PECI OS controls PowerPerformanceTuning设置为OS Controls EPB时
EPB
controls
有效
EPB using
PCS
• Performanc
e
• Balanced ENERGY_PERF_BIAS_CFG模式设置
ENERGY_PERF_ Performanc
BIAS_CFGMode e Performance PowerPerformanceTuning设置为BIOS Controls EPB
时有效
• Balanced
Power
• Power
FAST_RAPL_NST
RIKE_PL2_DUTY • 0~255 64 FAST_RAPL_NSTRIKE_PL2_DUTY_CYCLE设置
_CYCLE
• Disable
PL1Limit Enable PL1 限制设置
• Enable
PL1 功率限制设置
PL1PowerLimit • 0~32767 0
PL1Limit设置为Enable时有效
PL1 时间窗口设置，单位为秒
PL1TimeWindow • 0~56 1
PL1Limit设置为Enable时有效
• Disable
PL2Limit Enable PL2 限制设置
• Enable
PL2 功率限制设置
PL2PowerLimit • 0~32767 0
PL2Limit设置为Enable时有效
PL2 时间窗口设置，单位为秒
PL2TimeWindow • 0~56 1
PL2Limit设置为Enable时有效
427

<!-- PDF 第 463 页 -->
### 5.1.4 BOOT相关的BIOS选项参数及说明
表5-4 BOOT相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
BootupNumLockSt • On
On 数字锁定键状态设置
ate • Off
• Disable
iFISTBoot Enable iFIST Boot使能
• Enable
• LEGACY 启动模式设置
Bootmodeselect UEFI
• UEFI 设置后必须重启才会影响启动项等参数。
• Disable UEFI Shell使能设置
EFIShellBoot Disable
• Enable 使能后才能进入UEFI Shell启动项
• Hard Disk
• Network UEFI模式的第1启动选项
BootOption#1 Hard Disk
• CD/DVD Bootmodeselect或BootMode设置为UEFI有效
• Other Device
• Network
• Hard Disk UEFI模式的第2启动选项
BootOption#2 Network
• CD/DVD Bootmodeselect或BootMode设置为UEFI有效
• Other Device
• CD/DVD
• Hard Disk UEFI模式的第3启动选项
BootOption#3 CD/DVD
• Network Bootmodeselect或BootMode设置为UEFI有效
• Other Device
• Other Device
• Hard Disk UEFI模式的第4启动选项
BootOption#4 Other Device
• Network Bootmodeselect或BootMode设置为UEFI有效
• CD/DVD
### 5.1.5 Security相关的BIOS选项参数及说明
表5-5 Security相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Disable
SecureBoot Disable 显示安全启动
• Enable
• Standard
SecureBootMode Custom 安全启动模式配置
• Custom
428

<!-- PDF 第 464 页 -->
BIOS选项 可设置的参数 默认值 选项说明
FactoryKeyProvisi • Disable 提供出厂默认秘钥设置
Disable
on • Enable SecureBootMode为Custom时有效
### 5.1.6 Server Mgmt相关的BIOS选项参数及说明
表5-6 Server Mgmt相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Disable
FRB-2Timer Enable FRB-2时钟设置
• Enable
• 3 minutes
• 4 minutes
• 5 minutes
FRB-2Timertime
FRB-2时钟到期时间设置
• 6 minutes 15 minutes
out FRB-2Timer置为Enable时有效
• 10 minutes
• 15 minutes
• 20 minutes
• Do Nothing
FRB-2TimerPoli • Reset FRB-2时钟到期后的策略设置
Do Nothing
cy • Power Down FRB-2Timer置为Enable时有效
• Power Cycle
OSWatchdogTi • Enable
Disable OS看门狗定时器设置
mer • Disable
• Do Nothing
OSWtdTimerPoli • Reset OS看门狗定时器策略设置
Reset
cy • Power Down OSWatchdogTimer置为Enable时有效
• Power Cycle
• 5 minutes
OSWtdTimerTim • 10 minutes OS看门狗定时器超时设置
10 minutes
eout • 15 minutes OSWatchdogTimer置为Enable时有效
• 20 minutes
429

<!-- PDF 第 465 页 -->
### 5.1.7 PCI相关的BIOS选项参数及说明
表5-7 PCI相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
Above4GDecodi • Disable
Enable 4G以上地址空间进行解码设置
ng • Enable
控制主机PCIE CE错误是否上报SEL和OS
PcieCeEventRe • 1
0 1-Enabled
port • 0
0-Disabled
• Disable
SR-IOVSupport Enable 单根IO虚拟化支持
• Enable
BMEDMAMitigat • Disable
Disable 重新启用已禁用的PCI桥属性
ion • Enable
• Disable
CorrectedError Enable 可修正错误设置
• Enable
UncorrectedErro • Disable
Enable 不可修正错误设置
r • Enable
FatalErrorEnabl • Disable
Enable 致命错误设置
e • Enable
PCIeCorrectedE • Disable PCIE修正错误阈计数器设置
rrorThresholdCo Enable
unter • Enable CorrectedError为Enable时有效
PCIE修正错误阈掩码设置
PCIeCorrectedE PCIeCorrectedErrorThresholdCounter为Enable时有
rrorThresholdMa • 0～63 63
效
sk
SETUP输入的16进制值转换为10进制
PCIE修正错误阈值设置
PCIeCorrectedE PCIeCorrectedErrorThresholdCounter为Enable时有
• 0～32767 1
rrorThreshold 效
SETUP输入的16进制值转换为10进制
PCIeAERCorrec • Disable
Enable PCIE AER可修正错误
tedErrors • Enable
PCIeAERAdviso • Disable
Enable PCIE AER建议非致命错误
ryNonfatalError • Enable
PCIeAERNonFa • Disable
Enable PCIE AER非致命错误
talError • Enable
PCIeAERFatalEr • Disable
Enable PCIE AER致命错误
ror • Enable
SERRPropagati • Disable Enable SERR传播
430

<!-- PDF 第 466 页 -->
BIOS选项 可设置的参数 默认值 选项说明
on • Enable
PERRPropagati • Disable
Enable PERR传播
on • Enable
SignaltoOSonSE • Disable
Enable SERR上至OS信号
RR • Enable
SignaltoOSonPE • Disable
Enable PERR上至OS信号
RR • Enable
• Enable PCIE 端口n设置
PciePnEn • Disable Auto PCIE端口最多84个，实际端口个数与具体设备相关
• Auto PCIE端口０没有En选项。
• Auto
• Gen 1 (2.5
PciePnLinkSpee GT/s) PCIe 端口链路速度设置
d • Gen 2 (5 Auto PciePnEn 为Disable时无效
GT/s)
• Gen 3 (8
GT/s)
• 128B
PciePnMaxPayl
• 256B Auto PCIe传输最大有效载荷
oad
• Auto
### 5.1.8 Intel VMD相关的BIOS选项参数及说明
表5-8 Intel VMD相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
PStack0 VMD设置
• Enable
n表示CPU编号（从0开始编号），具体数值与设备型
SocknP0VMD • Disable Auto
号相关。
• Auto UEFI模式时有效
• Enable VMD Port 1A 设置
SocknVMDp1A Disable
• Disable SocknP0VMD为Enable时有效
• Enable VMD Port 1B 设置
SocknVMDp1B Disable
• Disable SocknP0VMD为Enable时有效
• Enable VMD Port 1C 设置
SocknVMDp1C Disable
• Disable SocknP0VMD为Enable时有效
• Enable VMD Port 1D 设置
SocknVMDp1D Disable
• Disable SocknP0VMD为Enable时有效
431

<!-- PDF 第 467 页 -->
BIOS选项 可设置的参数 默认值 选项说明
SocknP0HotPlu • Enable PStack0 热插拔设置
Disable
g • Disable SocknP0VMD为Enable时有效
VMD Cofig BAR 大小设置
SocknP0CfgBar
按BIT位表示
• 20-27 25
Size 20表示1MB / 27表示128MB
SocknP0VMD为Enable时有效
SocknP0CfgBar • 64-bit 64-bit VMD Cofig BAR 属性设置
Attr prefetchable prefetchable SocknP0VMD为Enable时有效
VMD MemBAR1 大小设置
SocknP0MemBa
按BIT位表示
• 20-39 25
r1Size 20表示1MB / 27表示128MB
SocknP0VMD为Enable时有效
• 32-bit
non-prefetch
able
SocknP0MemBa • 64-bit 32-bit VMD MemBAR1 属性设置
non-prefetch
r1Attr non-prefetch
able
SocknP0VMD为Enable时有效
able
• 64-bit
prefetchable
VMD MemBAR2 大小设置
SocknP0MemBa
按BIT位表示
• 20-39 20
r2Size 20表示1MB / 27表示128MB
SocknP0VMD为Enable时有效
• 32-bit
non-prefetch
able
SocknP0MemBa • 64-bit 64-bit VMD MemBAR2 属性设置
non-prefetch
r2Attr non-prefetch
able
SocknP0VMD为Enable时有效
able
• 64-bit
prefetchable
PStack1 VMD设置
• Enable
n表示CPU编号（从0开始编号），具体数值与设备型
SocknP1VMD • Disable Auto
号相关。
• Auto UEFI模式时有效
• Enable VMD Port 2A 设置
SocknVMDp2A Disable
• Disable SocknP1VMD为Enable时有效
• Enable VMD Port 2B 设置
SocknVMDp2B Disable
• Disable SocknP1VMD为Enable时有效
SocknVMDp2C • Enable Disable VMD Port 2C 设置
432

<!-- PDF 第 468 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disable SocknP1VMD为Enable时有效
• Enable VMD Port 2D 设置
SocknVMDp2D Disable
• Disable SocknP1VMD为Enable时有效
SocknP1HotPlu • Enable PStack1 热插拔设置
Disable
g • Disable SocknP1VMD为Enable时有效
VMD Cofig BAR 大小设置
SocknP1CfgBar
按BIT位表示
• 20-27 25
Size 20表示1MB / 27表示128MB
SocknP1VMD为Enable时有效
SocknP1CfgBar • 64-bit 64-bit VMD Cofig BAR 属性设置
Attr prefetchable prefetchable SocknP1VMD为Enable时有效
VMD MemBAR1 大小设置
SocknP1MemBa
按BIT位表示
• 20-39 25
r1Size 20表示1MB / 27表示128MB
SocknP1VMD为Enable时有效
• 32-bit
non-prefetch
able
SocknP1MemBa • 64-bit 32-bit VMD MemBAR1 属性设置
non-prefetch
r1Attr non-prefetch
able
SocknP1VMD为Enable时有效
able
• 64-bit
prefetchable
VMD MemBAR2 大小设置
SocknP1MemBa
按BIT位表示
• 20-39 20
r2Size 20表示1MB / 27表示128MB
SocknP1VMD为Enable时有效
• 32-bit
non-prefetch
able
SocknP1MemBa • 64-bit 64-bit VMD MemBAR2 属性设置
non-prefetch
r2Attr non-prefetch
able
SocknP1VMD为Enable时有效
able
• 64-bit
prefetchable
PStack2 VMD设置
• Enable
n表示CPU编号（从0开始编号），具体数值与设备型
SocknP2VMD • Disable Auto
号相关。
• Auto
UEFI模式时有效
• Enable VMD Port 3A 设置
SocknVMDp3A Disable
• Disable SocknP2VMD为Enable时有效
433

<!-- PDF 第 469 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enable VMD Port 3B 设置
SocknVMDp3B Disable
• Disable SocknP2VMD为Enable时有效
• Enable VMD Port 3C 设置
SocknVMDp3C Disable
• Disable SocknP2VMD为Enable时有效
• Enable VMD Port 3D 设置
SocknVMDp3D Disable
• Disable SocknP2VMD为Enable时有效
SocknP2HotPlu • Enable PStack2 热插拔设置
Disable
g • Disable SocknP2VMD为Enable时有效
VMD Cofig BAR 大小设置
SocknP2CfgBar
按BIT位表示
• 20-27 25
Size 20表示1MB / 27表示128MB
SocknP2VMD为Enable时有效
SocknP2CfgBar • 64-bit 64-bit VMD Cofig BAR 属性设置
Attr prefetchable prefetchable SocknP2VMD为Enable时有效
VMD MemBAR1 大小设置
SocknP2MemBa
按BIT位表示
• 20-39 25
r1Size 20表示1MB / 27表示128MB
SocknP2VMD为Enable时有效
• 32-bit
non-prefetch
able
SocknP2MemBa • 64-bit 32-bit VMD MemBAR1 属性设置
non-prefetch
r1Attr non-prefetch
able
SocknP2VMD为Enable时有效
able
• 64-bit
prefetchable
VMD MemBAR2 大小设置
SocknP2MemBa
按BIT位表示
• 20-39 20
r2Size 20表示1MB / 27表示128MB
SocknP2VMD为Enable时有效
• 32-bit
non-prefetch
able
SocknP2MemBa • 64-bit 64-bit VMD MemBAR2 属性设置
non-prefetch
r2Attr non-prefetch
able
SocknP2VMD为Enable时有效
able
• 64-bit
prefetchable
434

<!-- PDF 第 470 页 -->
### 5.1.9 G3服务器BIOS选项应答示例
【修改记录】
(1) BIOS-2.00.37 版本将 bios 选项，对于存在丝印的槽位的 Pcie 卡将 PciePxxxx 修改成
PcieSlotxxxx，且刀箱设备B5700/B5800/B7800/R5300 不作修改
## 5.2 G5(Intel)服务器BIOS选项参数及说明
### 5.2.1 Advanced 相关BIOS选项参数及说明
表5-9 Advanced 相关BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• 256B Target
• 256B 256B
1LMMemoryInterl Target
Channel Selects the 1LM memory interleave granularity
eaveGranularity 256B
• 64B Target Channel
• 64B Channel
2LMCorrErrorLog • Disabled Enable or disable 2LM correctable error logging in
Enabled
ging • Enabled m2mem.
• Auto
2xRefreshEnable • Disabled Auto Enable/Disable 2x Refresh
• Enabled
Above4GDecodin • Disabled Enables or Disables 64bit capable Devices to be
Enabled Decoded in Above 4G Address Space (Only if System
g • Enabled Supports 64 bit PCI Decoding).
• Disabled
ActiveSstBF Disabled This Option allows SST-BF to be enabled.
• Enabled
• Auto
• Onboard
ActiveVideo Auto Select active Video type
Device
• PCIE Device
• Disabled
ADDDCSparing Disabled Enable/Disable ADDDC Sparing
• Enabled
AdjacentCachePr • Disabled
Enabled MLC Spatial Prefetcher (MSR 1A4h Bit[1])
efetch • Enabled
AES-NI • Disabled Enabled Enable/disable AES-NI support
435

<!-- PDF 第 471 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled
• Performance
• Balanced
Performance Performan This option specifies if the link is considered Surprise
AltEngPerfBIAS
• Balanced ce Hot Plug capable.
Power
• Power
The altitude of the platform location above the sea
Altitude • 0~65535 32768 level, expressed in meters. The hex number is
decoded as 2's complement signed integer.
• Disabled
APD Disabled APD On/Off
• Enabled
• Disabled Selects whether caching is enabled for the memory
AppDirectCache Disabled
• Enabled region
Enable/Disable the rocketing mechanism in the HWP
• Disabled p-state selection pcode algorithm. Rocketing enables
APSrocketing Disabled
• Enabled the core ratio to jump to max turbo instantaneously as
opposed to a smooth ramp up
If supported by hardware and set to 'Enabled', the
Downstream Port disables its traditional Device
• Disabled Number field being 0 enforcement when turning a
ARIForwarding Disabled Type1 Configuration Request into a Type0
• Enabled Configuration Request, permitting access to
Extended Functions in an ARI Device immediately
below the Port. Default value: Disabled
ARMMirrorPercent Enter the percentage to be mirrored in basis points.
• 0~5000 0
age 12.75% is represented 1275
• Disabled
ASPMSupport • Per-Port Disabled Set the ASPM Level:
• L1 Only
AssertNMIonPER • Disabled
Enabled On PERR, generate an NMI and log an error.
R • Enabled
AssertNMIonSER • Disabled
Enabled On SERR, generate an NMI and log an error.
R • Enabled
AtomicOpEgressB • Disabled If supported by hardware and set to 'Enabled',
Disabled outbound AtomicOp Requests via Egress Ports will
locking • Enabled be blocked.
AtomicOpRequest • Disabled If supported by hardware and set to 'Enabled', this
Disabled function initiates AtomicOp Requests only if Bus
erEnable • Enabled Master Enable bit is in the Command Register Set.
• Disabled
ATS Enabled Enable/Disable Non-Isoch VT_D Engine ATS support
• Enabled
AttemptFastBoot • Disabled Enabled Enable - Portions of memory reference code will be
skipped when possible to increase boot speed on
436

<!-- PDF 第 472 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled warm boots. Disable - Disables this feature.Current
default is Enable.
Enable - Portions of memory reference code will be
AttemptFastColdB • Disabled skipped when possible to increase boot speed on
Enabled
oot • Enabled cold boots. Disable - Disables this feature.Current
default is Enable.
If ENABLED allows BIOS build in Hot-Plug support.
BiosHotPlugSupp • Out-of-Band
Enabled Use this feature if OS does not support PCI Express
ort MgmtPort
and SHPC hot-plug natively.
• 9600
• 19200
Selects serial port transmission speed. The speed
BitsPerSecond • 38400 115200 must be matched on the other side. Long or noisy
lines may require lower speeds.
• 57600
• 115200
• 9600
BitsPerSecondEM • 19200 Selects serial port transmission speed. The speed
115200 must be matched on the other side. Long or noisy
S • 57600 lines may require lower speeds.
• 115200
BmeDmaMitigatio • Disabled Re-enable Bus Master Attribute disabled during Pci
Disabled
n • Enabled enumeration for PCI Bridges after SMM Locked
• UEFI The boot mode to use instead of the mode requested
BootMode UEFI
• Legacy in NMFS register.
• Max
Performance
Max
BootPerformance • Max Efficient Select the performance state that the BIOS will set
Performan
Mode before OS hand off.
• Set by Intel ce
Node
Manager
BSSARankMargin • Disabled
Enabled Enables the BSSA Rank Margin Tool
Tool • Enabled
BSSARMTonFast • Disabled Enable/Disable the BSSA Rank Margin Tool on a
Disabled
ColdBoot • Enabled Fast Cold Boot
• Disabled Core C1E auto promotion Control. Takes effect after
C1E Disabled
• Enabled reboot.
Default = 0, means [AUTO]. C2 to C3 Transition
C2C3TT • 0~255 0
Timer, PPDN_INIT = 1:10:1:74 Bit[11:0].
CheckCPUBISTR • Disabled Disable failed BIST core when enabled, otherwise,
Enabled
esult • Enabled ignore BIST result
437

<!-- PDF 第 473 页 -->
BIOS选项 可设置的参数 默认值 选项说明
CKE Idle Timer in ns. Value should be greater than 20
CKEIdleTimer • 0~255 20
ns
• Auto
CKEThrottling Auto Configures CKE Throttling
• Maunual
ClearPccForIioNo • Disabled
Enabled Enable/Disable PCC equal 0 for IIO severity 1 error.
nFatalError • Enabled
If supported by hardware and set to 'Enabled', the
ClockPowerMana • Disabled device is permitted to use CLKREQ# signal for power
Disabled
gement • Enabled management of Link clock in accordance to protocol
defined in appropriate form factor specification.
On non-PCI Express aware OS's (Pre Windows
Vista) some devices may not be correctly reinitialized
CoherencySuppor • Disabled after S3. Enabling this restors PCI Express device
Enabled
t • Enabled configurations on S3 resume. Warning: Enabling this
may cause issues with other hardware after S3
resume.
• Default In device Functions that support Completion Timeout
programmability, allows system software to modify
CompletionTimeo • Shorter the Completion Timeout value. 'Default' 50us to
Default
ut • Longer 50ms. If 'Shorter' is selected, software will use shorter
timeout ranges supported by hardware. If 'Longer' is
• Disabled selected, software will use longer timeout ranges.
If supported by hardware and set to 'Enabled', this will
• Disabled force LTSSM to send SKP Ordered Sets between
ComplianceSOS Disabled
• Enabled sequences when sending Compliance Pattern or
Modified Compliance Pattern.
• Disabled
ConfigTDPLock Enabled Config TDP CONTROL Lock Bit
• Enabled
• AHCI
ConfigureSATAAs AHCI This will configure SATA as RAID or AHCI.
• RAID
ConfiguresSATAA • AHCI
AHCI This will configure sSATA as RAID or AHCI.
s • RAID
This Option allows BIOS to configure SST-BF High
ConfigureSstBF • PCI-EPort Enabled
Priority Cores so that SW does not have to configure.
ConsoleRedirectio • Disabled
Enabled Console redirection enable / disable.
n • Enabled
ConsoleRedirectio • Disabled
Disabled Console redirection enable / disable.
nEMS • Enabled
CorrectableErrorT • 0~32767 8192 Correctable error threshold (0 - 32767) used for
hreshold sparing, tagging, and leaky bucket,value 0 means no
438

<!-- PDF 第 474 页 -->
BIOS选项 可设置的参数 默认值 选项说明
thresholding exists.
• Disabled
CorrectedError Enabled Enable & escalate Correctable Errors to error pins.
• Enabled
CorrectedErroreLo • Disabled
Enabled Enable/Disable Corrected Error eLog
g • Enabled
• Default In device Functions that support Completion Timeout
programmability, allows system software to modify
CompletionTimeo • Shorter the Completion Timeout value. 'Default' 50us to
Disabled
ut • Longer 50ms. If 'Shorter' is selected, software will use shorter
timeout ranges supported by hardware. If 'Longer' is
• Disabled selected, software will use longer timeout ranges.
• 50us to 10ms
• 16ms to
55ms
• 65ms to
210ms
CompletionTimeo 260ms to Program the Completion Timeout Value (D:x F:0
utValue • 260ms to 900ms O:B8h B:3-0) where x is 0-3
900ms
• 1s to 3.5s
• 4s to 13s
• 17s to 64s
• 0~Available
CoreDisableNumb
Core Bitmap 0 0: Enable all cores.other: Disable core number
er
• Number
• Auto
This option enables / disables the ASPM (L1) support
PciePort0ASPM • Disabled L1 Only
for the downstream devices.
• L1 Only
• Auto
• Gen 1 (2.5
GT
• s)
PciePort0LinkSpe
Auto Choose Link Speed for this PCIe port
ed • Gen 2 (5 GT
• s)
• Gen 3 (8 GT
• s)
439

<!-- PDF 第 475 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 128B
PciePort0MaxPayl Configure Max Payload Size Supported field in PCIe
• 256B Auto
oad root port Device Capabilities register
• Auto
• Disabled
PciePort0MSI Disabled BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
• Enabled
• Auto
This option enables / disables the ASPM (L1) support
PciePort1AASPM • Disabled L1 Only
for the downstream devices.
• L1 Only
• Disabled This option disables the link so that the no training
PciePort1ALink Disabled
• Enabled occurs but the CFG space is still active.
• Auto
• Gen 1 (2.5
GT
• s)
PciePort1ALinkSp
Auto Choose Link Speed for this PCIe port
eed • Gen 2 (5 GT
• s)
• Gen 3 (8 GT
• s)
440

<!-- PDF 第 476 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 128B
PciePort1AMaxPa Configure Max Payload Size Supported field in PCIe
• 256B Auto
yload root port Device Capabilities register
• Auto
• Disabled
PciePort1AMSI Disabled BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
• Enabled
• 32-bit
non-prefetch
able
64-bit
VMDIou0CfgBarAt • 64-bit Set up VMD Config BAR attribute, like 64-bit or
prefetchabl
tr non-prefetch prefetchable
e
able
• 64-bit
prefetchable
VMDIou0CfgBarSi
• 0~27 25 Setup VMD Config BAR size (in bits Min
ze
• Disabled
VMDIou0En Disabled Setup VMD Config BAR size (in bits Min
• Enabled
• 32-bit
non-prefetch
able
32-bit
VMDIou0MemBar • 64-bit Set up VMD Memory BAR1 attribute, like 64-bit or
non-prefetc
1Attr non-prefetch prefetchable
hable
able
• 64-bit
prefetchable
441

<!-- PDF 第 477 页 -->
BIOS选项 可设置的参数 默认值 选项说明
VMDIou0MemBar
• 20~39 25 Setup VMD Memory BAR1 size (in bits Min
1Size
• Disabled
CPUC6Report • Enabled Disabled Enable/Disable CPU C6(ACPI C3) report to OS
• Auto
CPUCoreFlexRati Non-Turbo Mode Processor Core Ratio
• 0-100 23
o Multiplier,range from 0 to 100
CPUFlexRatioOve • Disabled
Disabled Enable/Disable CPU Flex Ratio Programming
rride • Enabled
CsmiDynamicDisa • Disabled [Enable] - BIOS disables CSMI when error threshold
Enabled
ble • Enabled reached.
• Disabled
CSMSupport Enabled Enable/Disable CSM Support.
• Enabled
CustomRefreshEn • Disabled
Disabled Enable/disable a custom memory refresh rate
able • Enabled
CustomRefreshRa Refresh Rate in 0.1x units of the standard 7.8 usec
• 20-40 20
te interval. Valid range is 20 to 40 (i.e. 2x to 4x)
• 7
DataBits 8 Data Bits
• 8
• Disabled DCU IP prefetcher is an L1 data cache prefetcher
DCUIPPrefetcher Enabled
• Enabled (MSR 1A4h [3]).
Normal: The whole DCU used for caching;
DCUMode • Normal Normal Mirror-Mode: DCU organized as 2x16KB mirrored
copies
DCUStreamerPref • Disabled DCU streamer prefetcher is an L1 data cache
Enabled
etcher • Enabled prefetcher (MSR 1A4h [2]).
• Disabled When enabled, MRC will train the memory and then
DDRCycling Disabled
• Enabled power cycle over and over to stress MRC
• Disabled
DebugMode Disabled Enable/Disable the debug mode
• Enabled
• Topology Choose Topology Precedence to degrade features if
Topology
DegradePreceden Precedence system options are in conflict or choose Feature
Precedenc
ce • Feature e Precedence to degrade topology if system options
are in conflict.
Precedence
DirectoryModeEna
• Disabled Auto Directory Mode Enable
ble
442

<!-- PDF 第 478 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled
• Auto
• Disabled
Enable/Disable eADR capability in the platform,
eAdrSupport • Enabled Disabled
Pmem/AppDirect caching knob takes precedence
• Auto
In auto mode the BIOS will remove the EXP port if
• Disabled there is no device or errors on that device and the
EIST Enabled device is not HP capable. Enable/Disable is used to
• Enabled enable/disable the port and expose/hide its CFG
space.
• HW_ALL，
EISTPSDFunction HW_ALL Choose HW_ALL/SW_ALL in _PSD return
SW_ALL
• Disabled，
EmcaCmciSmiMor EMCA gen
EMCA gen 2 Enable/Disable EMCA CSMI
phing 2 CSMI
CSMI
EmcaCmciSmiThr
• 0-32767 8192 BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
eshold
EmcaLoggingSup • Disabled
Enabled Enable/Disable EMCA Logging
port • Enabled
In auto mode the BIOS will remove the EXP port if
• Disabled there is no device or errors on that device and the
EmcaMceSmiEna EMCA gen
ble • EMCA gen 2 2 - MSMI device is not HP capable. Enable/Disable is used to
enable/disable the port and expose/hide its CFG
CSMI
space.
EnableACPIAutoC • Disabled
Disabled Enables or Disables BIOS ACPI Auto Configuration.
onfiguration • Enabled
EnableADDDCErr • Disabled Enable/Disable ADDDC error injection. This requires
Enabled to force the interleave granularity to 64B for B/L step
orInjection • Enabled parts
• Disabled
EnableADR Enabled Enable/Disable the detecting and enabling of ADR
• Enabled
• Disabled Enables or Disables System ability to Hibernate
EnableHibernation Enabled (OS/S4 Sleep State). This option may not be effective
• Enabled with some operating systems.
EnableMonitorMW • Disabled
Disabled Allows Monitor and Mwait instructions.
ait • Enabled
EnableReportingS • Disabled Enable Reporting SPA to OS (Only disable for MCE
Enabled
PAtoOS • Enabled recovery validation)
• Disabled
EnableSMX Disabled Enables Safer Mode Extensions.
• Enabled
End2EndTLPPrefi
• Disabled Disabled Console redirection enable / disable.
xBlocking
443

<!-- PDF 第 479 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled
EndorsementHier • Disabled
Enabled Enable/Disable endorsement hierarchy
archy • Enabled
EnergyEfficientTur • Disabled
Enabled Energy Efficient Turbo Disable, MSR 0x1FC [19]
bo • Enabled
• Disable
Enforcement
• Enforce Enforce
Enable Memory Population POR Enforcement.
EnforcePopulation Supported Supported
Selecting Enforce Validated Populations will only
POR Populations Population
allow populations that have been validated.
s
• Enforce
Validated
Populations
Enable - Enforces Plan Of Record restrictions for
DDR4 frequency and voltage programming. Disable -
• POR Disables this feature and user is able to run at higher
EnforcePOR POR
• Disabled frequencies, specified in the DDR Frequency Limit
field (limited by processor support).Current default is
POR.
EnhancedLogPars • Disabled Enables additional output in debug log for easier
Disabled
ing • Enabled machine parsing
• Disabled When disabled, HW masks EPP in CPUID[6].10 and
EPPEnable Enabled
• Enabled uses EPB for EPP
• Performance
• Balanced
Balanced
Performance
EPPprofile Performan Choose an HWPM Profile (EPP)
• Balanced ce
Power
• Power
• Disabled
ExtendedAPIC Disabled Enable/disable extended APIC support
• Enabled
• Disabled If ENABLED allows generation of Extended
ExtendedSynch Disabled
• Enabled Synchronization patterns.
• Disabled
If ENABLED allows Device to use 8-bit Tag field as a
ExtendedTag • Enabled Disabled
requester.
• Auto
• Disabled
ExtremeEdition Enabled Enable/Disable Extreme Edition support.
• Enabled
444

<!-- PDF 第 480 页 -->
BIOS选项 可设置的参数 默认值 选项说明
FastRaplDutyCycl FAST_RAPL_NSTRIKE_PL2_DUTY_CYCLE value
• 0-255 64
e between 0 (0%) - 255 (100%)
• Disabled DEBUG loop for McBank Fatal error case ONLY.
FatalErrDebugHalt Disabled Warning: Enable this knob only in conjuction with ITP
• Enabled as thread will halt in Fatal error flow
• Disabled
FatalErrorEnable Enabled Enable & escalate fatal errors to error pins.
• Enabled
Firmware integrity check, when enabled, will check
FirmwareIntegrity • Disabled the integrity of the firmware, if the broken is detected,
Enabled it will report the SDS log and hang on the early POST
Check • Enabled interface. Note: When this item is Enabled, the POST
time will be extended by more than 20 seconds.
Flow control can prevent data loss from buffer
• None
overflow. When sending data, if the receiving buffers
• Hardware are full, a 'stop' signal can be sent to stop the data
FlowControl None
RTS flow. Once the buffers are empty, a 'start' signal can
be sent to re-start the flow. Hardware flow control
• CTS
uses two wires to send start/stop signals.
• None
Flow control can prevent data loss from buffer
• Hardware
overflow. When sending data, if the receiving buffers
RTS
are full, a 'stop' signal can be sent to stop the data
FlowControlEMS None
• CTS flow. Once the buffers are empty, a 'start' signal can
be sent to re-start the flow. Hardware flow control
• Software Xon
uses two wires to send start/stop signals.
• Xoff
FrontLeftUSBPort • Disabled This option disables the link so that the no training
Enabled
20Capability • Enabled occurs but the CFG space is still active.
445

<!-- PDF 第 481 页 -->
BIOS选项 可设置的参数 默认值 选项说明
FrontLeftUSBPort • Disabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
30Capability • Enabled into the connector will not be detected by BIOS or OS.
FrontRightUSBPor • Disabled
Enabled Enable/Disable Hot Plug for PCIe Root Ports
t20Capability • Enabled
FrontRightUSBPor • Disabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
t30Capability • Enabled into the connector will not be detected by BIOS or OS.
• 50µs to 10ms
• 16ms to
55ms
• 65ms to
210ms
GlobalCompletion 260ms to Program the Completion Timeout Value (D:x F:0
TimeoutValue • 260ms to 900ms O:B8h B:3-0) where x is 0-3
900ms
• 1s to 3.5s
• 4s to 13s
• 17s to 64s
If supported by hardware and set to 'Disabled', this
HardwareAutono • Disabled will disable the hardware's ability to change link
Enabled
mousSpeed • Enabled speed except speed rate reduction for the purpose of
correcting unstable link operation.
If supported by hardware and set to 'Disabled', this
HardwareAutono • Disabled will disable the hardware's ability to change link width
Enabled
mousWidth • Enabled except width size reduction for the purpose of
correcting unstable link operation.
HardwarePMInterr • Disabled
Disabled Enable/Disable Hardware PM Interrupt
upt • Enabled
HardwarePrefetch • Disabled
Enabled MLC Streamer Prefetcher (MSR 1A4h Bit[0])
er • Enabled
446

<!-- PDF 第 482 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disabled
• Native Mode
• Out of Band
Native Disable: Hardware chooses a P-state based on OS
HardwarePStates Mode
Mode Request (Legacy P-States)
• Native Mode
with No
Legacy
Support
• Disabled
HyperThreading Enabled BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
• Enabled
IDOCompletionEn • Disabled If supported by hardware and set to 'Enabled', this
Disabled permits setting the number of ID-Based Ordering
able • Enabled (IDO) bit (Attribute[2]) requests to be initiated.
IDORequestEnabl • Disabled If supported by hardware and set to 'Enabled', this
Disabled permits setting the number of ID-Based Ordering
e • Enabled (IDO) bit (Attribute[2]) requests to be initiated.
IgnoreOSEmcaOp • Disabled
Disabled Choose Link Speed for this PCIe port
tin • Enabled
IIOCoherentInterfa • Disabled
Enabled Enable/Disable IIO Coherent Interface Error
ceError • Enabled
• Disabled
IIODmaError Enabled Enable/Disable IIO Dma Error
• Enabled
• Disabled
IIODmiError Enabled Enable/Disable IIO Dmi Error
• Enabled
IIOeDPCErrCorM • Disabled This option specifies if the link is considered Surprise
Enabled
essage • Enabled Hot Plug capable.
• Disabled
IIOeDPCInterrupt Enabled Enable/Disable IIO eDPC Interrupt
• Enabled
• Disabled
• On Fatal
Error
IIOeDPCSupport Disabled Enable/Disable IIO eDPC Support
• On Fatal and
Non-Fatal
Errors
IIOErrorPin0Enabl • Disabled
Disabled Enable/Disable IIO Error Pin0
e • Enabled
IIOErrorRegisters • Disabled
Enabled Enable/Disable Clear IIO Error Registers
Clear • Enabled
447

<!-- PDF 第 483 页 -->
BIOS选项 可设置的参数 默认值 选项说明
IIOIRP0CsrAcc32 • Disabled Enable or disable IIO Coherent Interface CSR Access
Enabled
bUnaligned • Enabled Crossing 32-bit Boundary error reporting
IIOIRP0ProtocolP • Disabled Enable or disable Coherent Interface protocol IIO
Enabled
arityError • Enabled parity error reporting
IIOIRP0ProtocolQt • Disabled Enable or disable IIO Coherent Interface protocol
OverflowUnderflo Enabled
wError • Enabled queue table overflow or underflow error reporting
IIOIRP0ProtocolR • Disabled Enable or disable IIO Coherent Interface Protocol
Enabled
cvdpoisonError • Enabled Layer Received Poisoned Packet error reporting
IIOIRP0ProtocolR • Disabled Enable or disable IIO Coherent Interface protocol
Enabled layer received unexpected response or completion
cvdUnexprsp • Enabled error reporting
IIOIRP0WrcacheC • Disabled Enable or disable IIO Coherent Interface Write Cache
Enabled
orrecccs0Error • Enabled Correctable ECC error reporting
IIOIRP0WrcacheC • Disabled Enable or disable IIO Coherent Interface Write Cache
Enabled
orrecccs1Error • Enabled Correctable ECC error reporting
IIOIRP0WrcacheU • Disabled Enable or disable IIO Coherent Interface Write Cache
Enabled
ncecccs0Error • Enabled Un-correctable ECC error reporting
IIOIRP0WrcacheU • Disabled Enable or disable IIO Coherent Interface Write Cache
Enabled
ncecccs1Error • Enabled Un-correctable ECC error reporting
• Disabled
IIOLERSupport Disabled Enable/Disable IIO LER Support
• Enabled
• Disabled
IIOMCASupport Disabled Enable/Disable IIO MCA Support
• Enabled
• Disabled
IIOMiscError Enabled Enable/Disable IIO Misc. Error
• Enabled
IIOPchGlobalError • Disabled
Enabled Enable/Disable IIO/PCH Error Support.
Support • Enabled
IIOPCIeAddiCorrE • Disabled
Enabled Enable/Disable IIO PCIE Additional Corrected Error
rror • Enabled
448

<!-- PDF 第 484 页 -->
BIOS选项 可设置的参数 默认值 选项说明
IIOPCIeAddiRecC • Disabled Enable/Disable IIO PCIE Additional Received
Disabled
ompWithUR • Enabled Completion With UR
IIOPCIeAddiUncor • Enabled
Enabled BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
Error • Disabled
• Enabled
IIOVtdError Enabled Enable/Disable IIO Vtd Error
• Disabled
• Enabled
InitCEReport Disabled Enable/Disable Init CE report
• Disabled
InternalBMCUSBP • Disabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
ort20Capability • Enabled into the connector will not be detected by BIOS or OS.
InternalJ24USBPo • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
rt20Capability • Disabled into the connector will not be detected by BIOS or OS.
InternalJ24USBPo • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
rt30Capability • Disabled into the connector will not be detected by BIOS or OS.
449

<!-- PDF 第 485 页 -->
BIOS选项 可设置的参数 默认值 选项说明
InternalJ25USBPo • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
rt20Capability • Disabled into the connector will not be detected by BIOS or OS.
InternalJ25USBPo • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
rt30Capability • Disabled into the connector will not be detected by BIOS or OS.
• Auto
InterruptRemappin
• Enabled Auto Enable/Disable VT_D Interrupt Remapping Support
g
• Disabled
• Disabled
• Auto
• Enable for
Remote
InvItoM
Hybrid Push
• InvItoM
AllocFlow
Enables or Disables 64bit capable Devices to be
IODirectoryCache • Enable for Auto Decoded in Above 4G Address Space (Only if System
Remote Supports 64 bit PCI Decoding).
InvItoM
Hybrid
AllocNonAllo
c
• Enable for
Remote
InvItoM and
Remote
WCiLF
VT-UTF8 is the preferred terminal type for
• Disabled
out-of-band management. The next best choice is
IOResourcesPadd
• 4 K 4 K VT100+ and then VT100. See above, in Console
ing
Redirection Settings page, for more Help with
• 8 K
Terminal Type/Emulation.
450

<!-- PDF 第 486 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 16 K
• 32 K
• Enabled
IPSECCertificate Disabled Support to Enable/Disable IPSEC certificate for Ikev.
• Disabled
Enable/Disable IPv4 PXE boot support. If disabled,
• Enabled IPv4 PXE boot will not be available for all ports on all
IPv4PXESupport Enabled
• Disabled nics. Both UEFI mode and Legacy mode are
supported.
• Enabled Enable/Disable IPv6 PXE boot support. If disabled,
IPv6PXESupport Disabled IPv6 PXE boot will not be available for all ports on all
• Disabled nics. Only avaliable in UEFI mode.
• Auto
IsocMode • Enabled Auto Isoc: Disable,Enable
• Disabled
• Enabled Enable/Disable Completer Abort and Master Abort
ItcOtcCaMaErrors Disabled
• Disabled (Unsupported Request) on ITC and OTC
• Auto
KTIPrefetch • Enabled Auto KTI Prefetch
• Disabled
L2RFOPrefetchDi • Enabled
Disabled L2 RFO Prefetch (MSR 972h Bit[3])
sable • Disabled
LatchFirstCorrErro • Enabled
Enabled Enable or disable latch first corrected error in KTI.
rKTI • Disabled
LeakyBucketHigh
• 0～0x29 17 Leaky bucket high bit" (0 - 0x29)
Bit
LeakyBucketLowB
• 0～0x3F 16 Leaky bucket low bit" (0 - 0x3f)
it
• Enabled
LegacyADRMode Disabled Enable/Disable Legacy ADR Mode
• Disabled
LegacyOSRedirec • 80x24 On Legacy OS, the Number of Rows and Columns
80x24
tionResolution • 80x25 supported redirection
LegacyUSBSuppo • Auto Enabled Enables Legacy USB support. AUTO option disables
rt legacy support if no USB devices are connected.
451

<!-- PDF 第 487 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled DISABLE option will keep USB devices available only
for EFI applications.
• Disabled
LERMAErrorLoggi • Enabled
Enabled Disables logging MA error when PCIE port in LER
ng • Disabled
• 9.6GT
LinkFrequencySel
• s;10.4GT Auto Allows for selecting the UPI Link Frequency
ect
• s;Auto
• Auto
Enable - Set the c_l0p_en, Disable - Reset it, Auto -
LinkL0pEnable • Enabled Disabled
Auto decides based on Si Compatibility.
• Disabled
• Auto
Enable - Set the c_l1_en, Disable - Reset it, Auto -
LinkL1Enable • Enabled Disabled
Auto decides based on Si Compatibility.
• Disabled
• Disabled
• 2 Defines number of Retry Attempts software will take
LinkTrainingRetry 5 to retrain the link if previous training attempt was
• 3 unsuccessful.
• 5
LinkTrainingTimeo
• 10～10000 1000 Console redirection enable / disable.
ut
• Auto
Enable - opportunistically fill dead lines in LLC.
LLCDeadlineAlloc • Enabled Enabled
Disable - never fill dead lines in LLC
• Disabled
• Enabled
LLCPrefetch Disabled Enable/Disable LLC Prefetch on all threads
• Disabled
• Enabled Downgrade SRAO patrol error to be logged/signaled
LmceDowngrade Enabled
• Disabled as UCNA.
• Enabled
LmceSupport Enabled Enable/Disable Local MCE firmware support
• Disabled
• Disabled
• Auto
LocalRemoteThre
• Low Auto Enables or Disables PCI Device to Generate SERR#.
shold
• Medium
• High
LTRMechanismEn • Enabled If supported by hardware and set to 'Enabled', this
Disabled enables the Latency Tolerance Reporting (LTR)
able • Disabled Mechanism.
• Auto Set Maximum Payload of PCI Express Device or
MaximumPayload Auto
• 128 Bytes allow System BIOS to select the value.
452

<!-- PDF 第 488 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 256 Bytes
• 512 Bytes
• 1024 Bytes
• 2049 Bytes
• 4096 Bytes
• Auto
• 128 Bytes
• 256 Bytes
MaximumReadRe Set Maximum Read Request Size of PCI Express
• 512 Bytes Auto
quest Device or allow System BIOS to select the value.
• 1024 Bytes
• 2049 Bytes
• 4096 Bytes
McaBankErrorInje • Enabled
Disabled Enable/Disable Mca Bank Error Injection Support.
ctionSupport • Disabled
McaBankWarmBo • Enabled
Enabled Enable/Disable Mca Bank Warm Boot Clear Errors.
otClearErrors • Disabled
• Enabled
MCTProxyEnable Disabled Enable/Disable MCTP Proxy
• Disabled
Number of times the presence of media will be
MediaDetectCount • 1～50 1 checked. It ranges from 1 to 50. Only avaliable in
UEFI mode.
• Disabled
• Enable only
temphi
MemHotOutputThr Configure MEMHOT Output Mode options:
• Enable only Enable
ottlingModeOption Enable/Disable the Throt Output high, mid and low bit
temphi & mid only temphi
s fields.
• Enable only
temphi
• mid and low
• Disabled
• Output-Only
Configure MEMHOT Input and Output Mode: Mem
MemHotThrottling • Input-Only Disabled Hot Sense Therm Throt or Mem Hot Output Therm
Mode
• Input and Throt.
Output
Enabled
• Disabled
• 1
MemoryCEAccum • 500
Disabled Memory CE Accumulation Threshold
ulationThreshold • 1000
• 1200
• 2000
453

<!-- PDF 第 489 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 5000
• 10000
• Disabled
• 60
MemoryCEStormT
• 120 Disabled Memory CE Storm Threshold
hreshold
• 240
• 1200
• Disabled
MemoryCorrectabl
• Once Once [Disabled] - Don't deal with Memory CE flood.
eErrorFloodPolicy
• Frequency
MemoryCorrected • Enabled
Enabled Enable/Disable Memory Corrected Error
Error • Disabled
• Enabled
MemoryError Enabled Enable/Disable Memory Error
• Disabled
• Enabled
MemoryErroreLog Enabled Enable/Disable Memory Error eLog
• Disabled
• Auto
• 2400 Maximum Memory Frequency Selections in Mhz. If
MemoryFrequenc Enforce POR is disabled, user will be able to run at
• 2666 Auto
y higher frequencies than the memory support (limited
• 2933 by processor support).
• 3200
MemoryRankSpari • Enabled Enable/Disable Memory Rank Sparing. This feature
Disabled
ng • Disabled is only available on 1LM
Full Mirror Mode will set entire 1LM memory in system
• Disabled
to be mirrored, consequently reducing the memory
• Full Mirror capacity by half. Partial Mirror Mode will enable the
MirrorMode Mode Disabled required size of memory to be mirrored. If rank
sparing is enabled partial mirroring will not take effect.
• Partial Mirror
Enabling any type of Mirror Mode will disable XPT
Mode
Prefetch.
• Enabled
MirrorTAD0 Disabled Enable/Disable Mirror on entire memory for TAD0
• Disabled
• Disabled
• 1 M
• 2 M
MMIO32bitResour • 4 M Pad PCI MMIO 32-bit Resources behind the bridge
16 M
cesPadding • 8 M for Hot-Plug.
• 16 M
• 32 M
• 64 M
454

<!-- PDF 第 490 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 128 M
• Auto
MonitorMWAIT • Enabled Enabled Allows Monitor and MWAIT instructions.
• Disabled
• One Rank Set Multi Rank Sparing number, default and the
MultiRankSparing Two Rank
• Two Rank maximum is 2 ranks per channel
• UEFI
Network UEFI Choose Link Speed for this PCIe port
• Legacy
• Enabled Enables or Disables PCI Express Device No Snoop
NoSnoop Enabled
• Disabled option.
• Enabled Enable or Disable Non uniform Memory Access
NUMA Enabled
• Disabled (NUMA).
• Disabled
NvmctlrHighPriorit
• SMI SMI Nvmc CTLR High Priority Error Signaling
yErrorSignaling
• ERR0# Pin
• Disabled
NvmctlrLowPriorit
• SMI SMI BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
yErrorSignaling
• ERR0# Pin
NvramChecksum • Enabled When enabled, every NVRAM record is
Disabled
Support • Disabled checksummed.
OCPSlotUSBPort • Disabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
20Capability • Enabled into the connector will not be detected by BIOS or OS.
OnboardNicPort1 • Enabled Enable/Disable onboard NIC. If disabled, the nic will
Enabled
PXE • Disabled not be avaliable for BIOS or OS.
455

<!-- PDF 第 491 页 -->
BIOS选项 可设置的参数 默认值 选项说明
OnboardNicPort1 • Enabled Enable/Disable onboard NIC. If disabled, the nic will
Enabled
Support • Disabled not be avaliable for BIOS or OS.
OnboardNicSuppo • Enabled Enable/Disable onboard NIC. If disabled, the nic will
Enabled
rt • Disabled not be avaliable for BIOS or OS.
OpportunisticSpar • Enabled
Disabled Enable/Disable Opportunistic Spare Core support
eCore • Disabled
Auto -Launch UEFI OpROM of UEFI boot mode, and
Legacy OpROM of legacy boot mode; Custom -The
• Auto customized setting should match with the BIOS boot
OptionRomPolicy Auto
• Custom mode, incorrect settings may cause the OpROM not
be executed,so it is recommended that keep the
setting default as Auto.
• ACPI C2
OsAcpiCx ACPI C2 Report CC3/CC6 to OS ACPI C2 or ACPI C3
• ACPI C3
OsNativeAERSup • Enabled Select FFM or OS native for AER error handling. If
Disabled select OS native, BIOS also initialize FFM first until
port • Disabled handshake, which depens on OS capability
OutOfBandMgmtP
• COM0 COM0 Enable/Disable SHA512 PCR bank
ort
• Disabled
OverclockingLock Enabled Enable/Disable Overclocking.
• Enabled
• C0
• C1 state
• C2 state
• C6 (non
Retention)sta
C0/C1
PackageCState te Package C State limit
state
• C6
(Retention)
state
• No Limit
• Auto
• Closed
PagePolicy Adaptive Select Page Policy
• Adaptive
• None A parity bit can be sent with the data bits to detect
some transmission errors. Even: parity bit is 0 if the
• Even
num of 1's in the data bits is even. Odd: parity bit is 0 if
Parity None
• Odd num of 1's in the data bits is odd. Mark: parity bit is
always 1. Space: Parity bit is always 0. Mark and
• Mark Space Parity do not allow for error detection. They
456

<!-- PDF 第 492 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Space can be used as an additional data bit.
Select multiplier of 1 GB for the size of the SAD to be
PartialMirror1Size • 0~65535 0
created
• Enabled
Enable at
• Disabled
PatrolScrub End of Enable/Disable Patrol Scrub
• Enable at POST
End of POST
PatrolScrubErrorD • Enabled Downgrades patrol scrubbing uncorrectable errors to
Disabled
owngrade • Disabled correctable errors.
PatrolScrubInterva Selects the number of hours (1-24) required to
• 1～24 24
l complete full scrub. A value of zero means auto!
• Disabled
• 1
• 2
PCIBusesPadding 1 Pad PCI Buses behind the bridge for Hot-Plug.
• 3
• 4
• 5
PCIeAERAdvisory • Enabled
Disabled Enable/Disable PCIE AER Advisory Nonfatal Error
NonfatalError • Disabled
PCIeAERCorrecte • Enabled
Enabled Enable/Disable PCIE AER Corrected Errors
dErrors • Disabled
PCIeAERFatalErr • Enabled
Enabled Enable/Disable PCIE AER Fatal Error
or • Disabled
PCIeAERNonFata • Enabled
Enabled Enable/Disable PCIE AER NonFatal Error
lError • Disabled
Enable - Enforces Plan Of Record restrictions for
• Disabled DDR4 frequency and voltage programming. Disable -
PCIeAspmSupport Disables this feature and user is able to run at higher
• Per-Port Disabled
Global frequencies, specified in the DDR Frequency Limit
• L1 Only field (limited by processor support).Current default is
POR.
PCIeCEEventRep • Disabled
Enabled Enable/Disable PCIE CE Event Report to SEL
ort • Enabled
PCIeCorrectedErr • Disabled
1 0x001 - 0x7fff
orThreshold • Enabled
PCIeCorrectedErr • Enabled
orThresholdCount Disabled Enable/Disable PCIE Corrected Error Counter
er • Disabled
PCIeCorrErrorLimi • Disabled 80 Set the maximum number of corrected errors before
457

<!-- PDF 第 493 页 -->
BIOS选项 可设置的参数 默认值 选项说明
t • Enabled corrected error reporting is disabled for a device
PCIeCorrErrorLimi • Enabled Enable/Disable the feature to disable reporting PCIe
Disabled corrected errors for a device if they exceed a given
tCheck • Disabled limit
• Enabled
PCIeECRCError Enabled Enable/Disable PCIE ECRC Error
• Disabled
• Enabled
PCIeError Enabled Enable/Disable PCIE Error
• Disabled
• Enabled
PCIeHotPlug Enabled Enable/Disable PCIe Hot Plug globally
• Disabled
Enable/Disable PXE boot for all PCIE NICs(exclude
PCIeNic1Port1PX • Enabled onboard NIC). If disabled, PXE boot will not be
Enabled
E • Disabled available for all ports on all PCIE nics. Both UEFI
mode and Legacy mode are supported.
Enable/Disable PXE boot for all PCIE NICs(exclude
• Enabled onboard NIC). If disabled, PXE boot will not be
PCIeNicPXE Enabled
• Disabled available for all ports on all PCIE nics. Both UEFI
mode and Legacy mode are supported.
PCIeSurpriseLink • Enabled
Disabled Enable/Disable PCIE Surprise Link Down Error
DownError • Disabled
PCIeUnsupported • Enabled
Disabled Enable/Disable PCIE Unsupported Request Error
RequestError • Disabled
458

<!-- PDF 第 494 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 32 PCI Bus
Clocks
• 64 PCI Bus
Clocks
• 96 PCI Bus
Clocks
• 128 PCI Bus
Clocks 32 PCI Bus Value to be programmed into PCI Latency Timer
PCILatencyTimer
• 160 PCI Bus Clocks Register.
Clocks
• 192 PCI Bus
Clocks
• 224 PCI Bus
Clocks
• 248 PCI Bus
Clocks
• 32 PCI Bus
Clocks
• 64 PCI Bus
Clocks
• 96 PCI Bus
Clocks
• 128 PCI Bus
Clocks 64 PCI Bus Value to be programmed into PCI Latency Timer
PCIxLatencyTimer
• 160 PCI Bus Clocks Register.
Clocks
• 192 PCI Bus
Clocks
• 224 PCI Bus
Clocks
• 248 PCI Bus
Clocks
459

<!-- PDF 第 495 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• OS controls
EPB OS
PeciPcsEpb • PECI controls controls Controls whether PECI has control over EPB
EPB
EPB using
PCS
• Enables
PERRGeneration Disabled Enables or Disables PCI Device to Generate PERR#.
• Disables
Disbaled
• 1M
• 2M
• 4M
PFMMIO32bitRes Pad PCI MMIO 32-bit Prefetchable Resources behind
• 8M 16 M
ourcesPadding the bridge for Hot-Plug.
• 16M
• 32M
• 64M
• 128M
PFMMIO64bitRes • Enables Pad PCI MMIO 64-bit Prefetchable Resources behind
Disabled
ourcesPadding • Disables the bridge for Hot-Plug.
460

<!-- PDF 第 496 页 -->
BIOS选项 可设置的参数 默认值 选项说明
PhysicalPresence • 1.2 Select to Tell O.S. to support PPI Spec Version 1.2 or
1.3
SpecVersion • 1.3 1.3. Note some HCK tests might not support 1.3.
• Enabled Enable/Disable PL1. If this option is disabled, BIOS
PL1Limit Enabled will program the default values for PL1 Power Limit
• Disabled and PL1 Time Window.
PL1 Power Limit in Watts. The value may vary from 0
to Fused Value. If the value is 0, the fused value will
PL1PowerLimit 0~32767 0
be programmed. A value greater than fused TDP
value will not be programmed.
PL1 value in seconds. The value may vary from 0 to
56. Indicates the time window over which TDP value
PL1TimeWindow 0~448 1
should be maintained. If the value is 0, the fused
value will be programmed.
461

<!-- PDF 第 497 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled Enable/Disable PL2. If this option is disabled, BIOS
PL2Limit Enabled will program the default values for PL2 Power Limit
• Disabled and PL2 Time Window.
PL2 Power Limit in Watts. The value may vary from 0
PL2PowerLimit 0~32767 0 to Fused Value. If the value is 0, BIOS programs
125% * TDP
PL2 value in seconds. The value may vary from 0 to
56. Indicates the time window over which TDP value
PL2TimeWindow 0~448 1
should be maintained. If the value is 0, the fused
value will be programmed.
• Enabled
PlatformHierarchy Enabled Enable/Disable platform hierarchy
• Disabled
PMemFactoryRes • Enabled Enable\Disable Factory Reset/Clear. 'Average
Disabled Power Budget' setup question will override default
etClear • Disabled Average Power Budget
PmsbRouterParity • Enabled
Enabled Enable/Disable PMSB Router Parity Error
Error • Disabled
462

<!-- PDF 第 498 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled
PostedInterrupt Enabled Enable/Disable VT_D posted interrupt
• Disabled
1.OS controls EPB B I O S
PowerPerformanc
2.BIOS controls Controls Options decides who Controls EPB.
eTuning
EPB EPB
• Enabled
PPD Enabled PPD On/Off
• Disabled
ProcessorErroreL • Enabled
Enabled Enable/Disable Processor Error eLog
og • Disabled
Controls the CPU response to an inbound platform
assertion of xxPROCHOT# by capping to the
programmed ratio. Default value 0 will allow ME to
ProcHotRatio 0~255 0 control this value. If ME does not set ratio, default 0
equates to Pn. A non-zero value will override ME
setting. The min allowed ratio is defined by
PLATFORM_INFO[MIN_OPERATING_RATIO]
• Enabled
PsfUrError Enabled Enable/Disable Unsupported Request Error on PSF
• Disabled
463

<!-- PDF 第 499 页 -->
BIOS选项 可设置的参数 默认值 选项说明
1.VT100
2.LINUX
3.XTERMR6
PuttyKeyPad VT100 Select FunctionKey and KeyPad on Putty.
4.SCO
5.ESCN
6.VT400
Wait time in seconds to press ESC key to abort the
PXE boot. Use either +/- or numeric keys to set the
PXEBootWaitTime 0~5 0
value,it ranges from 0 to 5 seconds. Only avaliable in
UEFI mode.
Set PXE Retry Count (0~50), Set 0 means retry
PXERetryCount 0~50 1 endless. Both UEFI mode and Legacy mode are
supported.
1.1-way Interleave
4-way
RankInterleaving 2.2-way Interleave Select Rank Interleaving setting
Interleave
3.4-way Interleave
Enable - Enables the legacy rank margin tool to run
• Enabled after DDR4 memory training. Disable - Disables this
RankMarginTool Disabled
• Disabled feature. Current default is Enable. Should be disabled
in production releases.
464

<!-- PDF 第 500 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• None
• MIN(BASIC_
FLOW)
• MID(BASIC_
FLOW MIN
RASLogLevel FUNC_FLO (BASIC_FL RAS Log setup options.
W) OW)
• MAX
(BASIC_FLO
W
FUNC_FLO
W REG)
1.Disabled Enable - Set the suppress_mem_rd_prefetch_rdcur,
RdCurforXPTPref
2.Enabled Auto Disable - Reset it, Auto - Auto decides based on Si
etch
3.Auto Compatibility.
1.Default 0x7FF
Cache Allocation Technology mask tuning options.
RDTCATOpportun 2.Tuned 0x600 Default
NOTE: If IOT is enabled on any socket this option will
isticTuning 3.Tuned 0x003 0x7FF
override to 0x003
4.Tuned 0x700
RearBottomUSBP • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
ort20Capability • Disabled into the connector will not be detected by BIOS or OS.
RearBottomUSBP • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
ort30Capability • Disabled into the connector will not be detected by BIOS or OS.
465

<!-- PDF 第 501 页 -->
BIOS选项 可设置的参数 默认值 选项说明
RearTopUSBPort • Enabled
Enabled BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
20Capability • Disabled
RearTopUSBPort • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
30Capability • Disabled into the connector will not be detected by BIOS or OS.
• Enabled With this mode enabled only text will be sent. This is
RecorderMode Disabled
• Disabled to capture Terminal data.
When BootLoader is selected, then legacy console
redirection is disabled after booting to legacy OS.
RedirectAfterPOS 1.Always Enable Always
When always enable is selected, then legacy console
T 2.BootLoader Enable
redirection is enabled for legacy OS. Default setting
for this option is set to always enable.
RedirectionCOMP Select a COM port to display redirection of Legacy
COM0 COM0
ort OS and Legacy OPROM Messages
• Enabled Enables or Disables PCI Express Device Relaxed
RelaxedOrdering Enabled
• Disabled Ordering.
• Enabled
Resolution100x31 Enabled Enables or disables extended terminal resolution
• Disabled
On non-PCI Express aware OS's (Pre Windows
Vista) some devices may not be correctly reinitialized
RestorePCIERegi • Enabled after S3. Enabling this restors PCI Express device
Disabled
sters • Disabled configurations on S3 resume. Warning: Enabling this
may cause issues with other hardware after S3
resume.
Enable - Enables Rank Margin Tool on Cold Fast
RMTOnColdFastB • Enabled Boot. Disable - Disables this feature. Auto - Sets it to
Disabled
oot • Disabled the MRC default setting; current default is Disable.
Should be disabled in production releases.
• Enabled
SATAController Enabled Enable or Disable SATA Controller
• Disabled
• Enabled
SataP0En Enabled Enable or Disable SATA Port
• Disabled
• Enabled
SataP0HotPlug Enabled Designates this port as Hot Pluggable.
• Disabled
466

<!-- PDF 第 502 页 -->
BIOS选项 可设置的参数 默认值 选项说明
1.Unknown
2.ISATA
Identify the SATA Topology if it is Default or ISATA or
SataP0Topoy 3.Direct Connect Unknown
Flex or DirectConnect or M2
4.Flex
5.M2
• Hard Disk
Drive Hard Disk Identify the SATA port is connected to Solid State
SataP0Type
• Solid State Drive Drive or Hard Disk Drive
Drive
• Enabled
SataTestMode Disabled Enable/Disable SATA test mode
• Disabled
• Enabled Enable/Disable Core Performance to Frequency
Scalability Disabled
• Disabled Scalability Based Optimizations in the CPU
SdCardUSBPort3 • Enabled
Enabled Choose Link Speed for this PCIe port
0Capability • Disabled
• Enabled
SDDC Disabled Enable/Disable SDDC
• Disabled
SDSlotUSBPort20 • Enabled Enable/Disable this USB Physical Connector
Enabled (physical port). Once disabled, any USB devices plug
Capability • Disabled into the connector will not be detected by BIOS or OS.
SecurityDeviceSu • Enabled Enable/Disable BIOS support for security device.
Enabled O.S. will not show security device. TCG EFI protocol
pport • Disabled and INT1A interface will not be available.
• Enabled Select the communication interface to TPM 2.0
SERRGeneration Disabled
• Disabled device.
SetEmcaFwUpdat • Enabled
Disabled Enable/Disable Set EMCA FW Update
e • Disabled
467

<!-- PDF 第 503 页 -->
BIOS选项 可设置的参数 默认值 选项说明
SetNGNHostAlert • Poison Configures to signal Poison or Viral upon receiving
Poison
PolicyforDPAError • Viral DIMM Physical Address Error
SetPMemDieSpari • Enabled
Enabled Enable/Disable NGN Die Sparing
ng • Disabled
• Enabled
SHA-1PCRBank Enabled Enable/Disable SHA-1 PCR bank
• Disabled
• Enabled
SHA256PCRBank Enabled Enable/Disable SHA256 PCR bank
• Disabled
• Enabled
SHA384PCRBank Disabled Enable/Disable SHA384 PCR bank
• Disabled
• Enabled
SHA512PCRBank Disabled Enable/Disable SHA512 PCR bank
• Disabled
ShutdownSuppres • Enabled Configures Shutdown Suppression and Log MCA
Disabled
sion • Disabled IERR Support.
SM3-256PCRBan • Enabled
Disabled Enable/Disable SM3_256 PCR bank
k • Disabled
SmiUpiLaneFailov • Enabled
Disabled Enable/disables SMI when clock/data failover is set
er • Disabled
AUTO supports 1-cluster or 2-clusters depending on
• Enabled IMC interleave. SNC and IMC interleave both AUTO
SNC Disabled will support 1-cluster (XPT/KTI Prefetch enable)
• Disabled 2-IMC way interleave. SNC Enable supports Full SNC
(2 clusters) and 1-way IMC interleave.
SoftwareControlle • Enabled
Disabled BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
dTStates • Disabled
468

<!-- PDF 第 504 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disabled
• SMI
SpareInterrupt SMI Spare Interrupt Selection
• Error Pin
• CMCI
• Enabled
SRIOVSupport Enabled Enables or Disables BIOS ACPI Auto Configuration.
• Disabled
• Enabled
sSATAController Enabled Enable/Disable sSATA controller
• Disabled
• Enabled
sSataP0En Enabled Enable or Disable SATA Port
• Disabled
• Enabled
sSataP0HotPlug Enabled Designates this port as Hot Pluggable.
• Disabled
• Unknown
• ISATA
• Direct Identify the SATA Topology if it is Default or ISATA or
sSataP0Topo Unknown
Connect Flex or DirectConnect or M2
• Flex
• M2
• Hard Disk
Drive Hard Disk Identify the sSATA port is connected to Solid State
sSataP0Type
• Solid State Drive Drive or Hard Disk Drive
Drive
• Enabled
sSataTestMode Disabled Enable/Disable SATA test mode
• Disabled
• Disabled
• ValueName:
StaleAtoS Enabled Auto Stale A to S Dir optimization
• ValueName:
Auto
Stop bits indicate the end of a serial data packet. (A
• 1 start bit indicates the beginning). The standard setting
StopBits 1
• 2 is 1 stop bit. Communication with slow devices may
require more than 1 stop bit.
• Enabled
StorageHierarchy Enabled Enable/Disable storage hierarchy
• Disabled
SummaryDebugM • Enabled Disabled Enable/Disable the summary debug mode
469

<!-- PDF 第 505 页 -->
BIOS选项 可设置的参数 默认值 选项说明
ode • Disabled
SWErrorInjectionS • Enabled
Disabled Enable/Disable Hot Plug for PCIe Root Ports
upport • Disabled
• Enabled When enabled, Corrected and UCNA errors are
SystemCloaking Enabled
• Disabled masked from OS/SW visibility
• Enabled
SystemErrors Enabled System Error Enable/Disable setup options.
• Disabled
SystemMemoryPo • Enabled
Enabled Enable/Disable System Memory Poison
ison • Disabled
• Auto
• Force to 2.5
GTs
• Force to 5.0 If supported by hardware and set to 'Force to X.X
GT/s' for Downstream Ports, this sets an upper limit
GTs
on Link operational speed by restricting the values
TargetLinkSpeed • Force to 8.0 Auto advertised by the Upstream component in its training
GTs sequences. When 'Auto' is selected HW initialized
• Force to 16.0 data will be used.
GTs
• [5]Force to
32.0 GTs
Offset from factory set TCC activation temperature at
TCCActivationOffs
0~63 0 which the Thermal Control Circuit must be
et
activated,range from 0 to 0x3F.
• VT100
Emulation: ANSI: Extended ASCII char set. VT100:
• VT100+ ASCII char set. VT100+: Extends VT100 to support
TerminalType VT100+
• VT-UTF8 color, function keys, etc. VT-UTF8: Uses UTF8
encoding to map Unicode chars onto 1 or more bytes.
• ANSI
• VT100 VT-UTF8 is the preferred terminal type for
• VT100+ out-of-band management. The next best choice is
TerminalTypeEMS VT100+ VT100+ and then VT100. See above, in Console
• VT-UTF8 Redirection Settings page, for more Help with
• ANSI Terminal Type/Emulation.
• Enabled
ThermalMonitor Enabled Enable/Disable Thermal Monitor
• Disabled
470

<!-- PDF 第 506 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disabled
• OLTT
ThrottlingMode • CLTT CLTT Configure Thermal Throttling Mode.
• CLTT with
PECI
Tpm20InterfaceTy • CRB
CRB Enable/Disable SHA256 PCR bank
pe • TIS
Tpm20UefiSpecV • TCG_1_2
TCG_2 Select the TCG2 Spec Version Support,
ersion • TCG_2
TStateThrottleLev • Enabled
Disabled On-Die Thermal Throttling
el • Disabled
• Enabled Enable/Disable processor Turbo Mode (requires
TurboMode Enabled
• Disabled EMTTM enabled too).
UboxToPcuMcaE • Enabled
Enabled Enbales or disables Ubox Local errors to cause MCA.
nabling • Disabled
• Enabled Imitate behavior of UEFI based Address Range Mirror
UEFIARMMirror Disabled
• Disabled with setup option
• Enabled Enable & escalate Uncorrectable/Recoverable to
UnCorrectedError Enabled
• Disabled error pins.
• Keep Link ON Keep Link In order to save power, software will disable
UnpopulatedLinks unpopulated PCI Express links, if this option set to
• Disabled ON 'Disable Link'.
• Disabled
UPIFailoverSuppo Enable - Set the c_failover_en, Disable - Reset it,
• Enabled Auto
rt Auto - Auto decides based on Si Compatibility.
• Auto
USBMassStorage • Enabled
Enabled Enable/Disable USB Mass Storage Driver Support.
DriverSupport • Disabled
USBPerConnector • Enabled
Disabled Choose Link Speed for this PCIe port
Disable • Disabled
• Enabled Enables or Disables VGA Palette Registers
VGAPaletteSnoop Disabled
• Disabled Snooping.
471

<!-- PDF 第 507 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Auto
• Onboard
Video UEFI BUS0 DEVx FUN0 OFF 0x5A bit 0, Where X is 0-3
Device
• PCIE Device
• Enabled
ViralStatus Disabled Enable/Disable Viral
• Disabled
• Enabled Enables the Vanderpool Technology, takes effect
VMX Enabled
• Disabled after reboot.
• 1LM Selects whether 1LM or 2LM memory mode.If 2LM
VolatileMemoryMo Volatile Memory Mode, BIOS will try to configure 2LM
• 2LM 1LM
de but if BIOS is unable to configure 2LM, volatile
• 1LM+2LM memory mode will fall back to 1LM.
• Enabled Defines number of Retry Attempts software will take
VTdSupport Enabled to retrain the link if previous training attempt was
• Disabled unsuccessful.
VTUTF8ComboKe • Enabled
Enabled Enable/Disable endorsement hierarchy
ySupport • Disabled
WheaErrorInjectio • Enabled
Disabled Enable/Disable WHEA Error Injection Support
nSupport • Disabled
• Enabled
WHEASupport Enabled Enable/Disable WHEA support
• Disabled
• Balanced
WorkloadConfigurt This option specifies if the link is considered Surprise
• I Balanced
aion Hot Plug capable.
• O sensitive
• Enabled Selects serial port transmission speed. The speed
XhciHandOff Enabled must be matched on the other side. Long or noisy
• Disabled lines may require lower speeds.
• Disabled
XPTPrefetch • Enabled Auto XPT Prefetch
• Auto
### 5.2.2 BOOT相关的BIOS选项参数及说明
表5-10 BOOT相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
BootOrder1 • Hard Disk Hard Disk Sets the system boot order
472

<!-- PDF 第 508 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Network
• CD/DVD
• Other Device
• Disabled
• Hard Disk
• Network
BootOrder2 • CD/DVD Network Sets the system boot order
• Other Device
• Disabled
• Hard Disk
• Network
BootOrder3 • CD/DVD CD/DVD Sets the system boot order
• Other Device
• Disabled
• Hard Disk
• Network
BootOrder4 • CD/DVD Other Device Sets the system boot order
• Other Device
• Disabled
BootupNumLockSt • On
On Select the keyboard NumLock state
ate • Off
• Detail
EarlyVgaMode • Simple Detail Select early post screen display mode.
• LogoOnly
• Disabled Select EFI Shell Boot,Enabled or
EFIShellBoot Disabled
• Enabled Disabled,default is disabled
• Disabled
HideLogo Disabled Enable or disable Hide Logo option
• Enabled
• Disabled
iFISTBoot Enabled Enable or disable iFIST Boot
• Enabled
• Enabled
QuietBoot Disabled Enable or disable Quiet Boot option
• Disabled
• Enabled
USBBoot Enabled Enable or disable USB Boot
• Disabled
473

<!-- PDF 第 509 页 -->
### 5.2.3 Security相关的BIOS选项参数及说明
表5-11 Security相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
FactoryKeyProvisi • Disabled Install factory default Secure Boot keys after the
Disabled
on • Enabled platform reset and while the System is in Setup mode
Enable or Disable password complexity check. After
change and save this item, it will NOT take affect
PasswordComplex • Disabled immediately. A system reset is needed for the setting
Enabled
ityCheck • Enabled to take affect. Even if password complexity check is
disabled, the password length must be within the
valid range.
Enable or Disable password history check. When
enabled, the newly set password cannot be
duplicated with the password set for the last 3 times.
PasswordHistoryC • Disabled After change and save this item, it will NOT take affect
Enabled
heck • Enabled immediately. A system reset is needed for the setting
to take affect. When this item is disabled, the
recorded historical password data will be cleaned
during next boot.
• Enabled Secure Boot feature is Active if Secure Boot is
SecureBoot Disabled
• Disabled Enabled,
• Standard
SecureBootMode Custom Secure Boot mode options:
• Custom
### 5.2.4 Server Mgmt相关的BIOS选项参数及说明
表5-12 Server Mgmt相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Disabled
FRB2Timer Enabled Enable or Disable FRB-2 timer(POST timer)
• Enabled
• Do Nothing
FRB2TimerPolic • Reset
Power Cycle Enables or Disables PCI Device to Generate PERR#.
y • PowerDown
• Power CyCle
FRB2TimerTime Enables or Disables VGA Palette Registers
• 1-30min 15
out Snooping.
Before enable this function, must make sure OS has
function of feeding dog; If enabled, starts a BIOS
OSWatchdogTi • Enabled timer which can only be shut off by management
Disabled
mer • Disabled software after the OS loads. Helps determine that the
OS successfully loaded or follows the OS boot
watchdog timer policy.
OSWtdTimerPoli • Do Nothing Reset Configure how the system should respond if the OS
474

<!-- PDF 第 510 页 -->
BIOS选项 可设置的参数 默认值 选项说明
cy • Reset Boot Watchdog Timer expires. Not available if OS
Boot Watchdog Timer is disabled.
• Power Down
• Power Cycle
• 5 Minutes
OSWtdTimerTim • 10 Minutes Configure the length of the OS Boot Watchdog Timer.
10 The range is 1~30 , in one increments. Not available if
eout • 15 Minutes OS Boot Watchdog Timer is disabled.
• 20 Minutes
### 5.2.5 Main相关的BIOS选项参数及说明
表5-13 Main相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Text
SetupMode Graphic Choose the setup default mode
• Graphic
其它补充
EnhancedNVMeHP：Enhanced NVMe Hotplug Support
USBHSPhysicalConnector_0
USBSSPhysicalConnector_0
### 5.2.6 G5(Intel)服务器BIOS选项应答示例
## 5.3 G5(AMD)服务器BIOS选项参数及说明
### 5.3.1 Advanced 相关BIOS选项参数及说明
表5-14 Advanced 相关BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
对安全设备的支持使能开关，菜单选
• Enabled
SecurityDeviceSupport Enabled 项为：
• Disabled
Enabled（缺省）：使能对安全设备的
475

<!-- PDF 第 511 页 -->
BIOS选项 可设置的参数 默认值 选项说明
支持
Disabled：禁止对安全设备的支持
锁定Legacy资源设置选项，菜单选项
为：
• Enabled
LockLegacyResources Disabled • Enabled：启用Legacy资源锁
• Disabled
• Disabled（缺省）：禁用Legacy
资源锁
串口重定向配置开关，将指定的物理
串口或虚拟串口的数据映射到指定的
系统串口，菜单选项为：
• Enabled • Enabled（缺省）：开启控制台
ConsoleRedirection Enabled
• Disabled
重定向功能。开启后可对Console
Redirection Settings菜单进行配置
• Disabled：关闭控制台重定向功
能
虚拟化模式，菜单选项为：
• Enabled（缺省）：启用时，VMM
• Enabled （Virtual Machine Architecture，虚拟
SVMMode Enabled
• Disabled
机架构）可以利用CPU提供的额外硬
件性能
• Disabled：关闭虚拟化模式
是否开启内存安全加密，Secure
Memory Encryption Enable，菜单选
• Enabled 项为：
SMEE Enabled
• Disabled • Enabled（缺省）：开启安全加
密
• Disabled：关闭安全加密
• 32PCIBusClocks
• 64PCIBusClocks
• 96PCIBusClocks
• 128PCIBusClocks 32PCIBusCl PCI延时计时器寄存器将会使用此值
PCILatencyTimer
• 160PCIBusClocks ocks 编程
• 192PCIBusClocks
• 224PCIBusClocks
• 248PCIBusClocks
• 32PCIBusClocks
• 64PCIBusClocks
• 96PCIBusClocks
64PCIBusCl PCI延时计时器寄存器将会使用此值
PCIxLatencyTimer • 128PCIBusClocks
ocks 编程
• 160PCIBusClocks
• 192PCIBusClocks
• 224PCIBusClocks
476

<!-- PDF 第 512 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 248PCIBusClocks
• Enabled
VGAPaletteSnoop Disabled 启用或禁用VGA调色盘寄存器窥探
• Disabled
4G以上内存访问控制设置，当系统支
持64位PCIe解码时，在4G以上地址空
间对64位设备进行解码，菜单选项为：
• Enabled（缺省）：开启4G以上
译码
• Enabled • Disabled：关闭4G以上译码
Above4GDecoding Disabled
• Disabled • Above 4GB decoding设为
“Disabled”时会导致显存超过4GB
的PCIE设备无法解码，如M60、K80
等显卡在Above 4GB Decoding设置
为“Disabled”的情况下会停在
EarlyPOST 100%的地方，导致无法进
入BIOS Setup或者OS
• Enabled 如果系统有SR-IOV的PCIe设备,该选
SRIOVSupport Enabled
• Disabled
项启用/禁用单根IO虚拟化支持
BME（Bus Master Enable）DMA缓解，
用于防止DMA侧信道攻击，菜单选项
为：
• Enabled：开启PCIe通道的DMA
• Enabled 访问操作，该功能启用后将无法防止
BMEDMAMitigation Disabled
• Disabled
DMA测信道攻击，PCIe设备性能正常
• Disabled（缺省）：关闭该功能
后，关闭了PCIe通道的DMA操作，会
阻止DMA的访问，造成PCIe设备性能
下降
支持传统USB设备功能，菜单选项为：
• Enabled（缺省）：支持传统USB
设备
• Enabled
• Disabled：不支持传统USB设备，
LegacyUSBSupport • Disabled Enabled 服务器仅在EFI应用程序下确保USB
• Auto
设备可用
• Auto：自动选择，如果有USB设
备连接时，将开启该功能；如果没有
USB设备连接时，将关闭该功能
• Enabled
这是为不支持XHCI切换的操作系统提
XHCIHandOff Enabled 供的一个可行方案.XHCI所有权更改
• Disabled 应该由其驱动来声明
支持大容量USB存储设备，菜单选项
为：
USBMassStorageDriverS • Enabled
Enabled • Enabled（缺省）：支持大容量
upport • Disabled
USB存储设备
• Disabled：不支持大容量USB存
477

<!-- PDF 第 513 页 -->
BIOS选项 可设置的参数 默认值 选项说明
储设备
启用I/O端口60h/64h模拟.对于非USB
• Enabled 感知的操作系统,使能本项可为该操作
Port60/64Emulation Enabled
• Disabled 系统提供完整的USB键盘Legacy接口
支持
• 1sec
• 5sec 该选项用于控制,批量传输,中断传输
USBtransfertimeout 20sec
• 10sec
的超时值
• 20sec
• 10sec
• 20sec USB大容量存储设备驱动单元命令超
Deviceresettimeout 20sec
• 30sec
时
• 40sec
设备自身正确上报至主机控制器之前
• Auto 所需的最大时间.自动:使用默认值:对
Devicepowerupdelay Auto
• Manual 于root端口默认值是100毫秒,对于
Hub端口默认值延时来自Hub描述符
UEFI兼容性支持模块，对不支持UEFI
的操作系统提供兼容性支持，菜单选
项为：
• Enabled • Enabled（缺省）：开启CSM功
CSMSupport Enabled 能
• Disabled
• Disabled：关闭CSM功能
需要注意的是，Legacy启动模式下必
须启用CSM Support
自动-UEFI模式下启动UEFI对应的
OpROM,Legacy模式下启动Legacy对
• Auto 应的OpROM;自定义-用户需根据
OptionROMPolicy Auto
• Custom
BIOS启动模式设置相匹配的策略,不
正确的设置可能导致某些OpROM不
工作,建议默认配置为自动
设置网卡Option ROM的加载方式，
Option ROM Policy设置为Custom时，
该选项可用，菜单选项为：
• Do not launch • Do not launch：不加载
Network • UEFI UEFI
• UEFI（缺省）：加载网卡在UEFI
启动模式下的Option ROM
• Legacy
• Legacy：加载网卡在Legacy启动
模式下的Option ROM。Legacy启动模
式下，缺省加载Legacy模式的Option
Rom
• Do not launch 设置存储设备Option ROM的加载方
Storage • UEFI UEFI 式，Option ROM Policy设置为Custom
时，该选项可用，菜单选项为：
• Legacy
478

<!-- PDF 第 514 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Do not launch：不加载
• UEFI（缺省）：加载存储设备在
UEFI启动模式下的Option ROM
• Legacy：加载存储设备在Legacy
启动模式下的Option ROM。Legacy
启动模式下，缺省加载Legacy模式的
Option Rom
设置显示设备Option ROM的加载方
式，Option ROM Policy设置为Custom
时，该选项可用，菜单选项为：
• Do not launch • Do not launch：不加载
Video • UEFI UEFI
• UEFI（缺省）：加载显示设备在
UEFI启动模式下的Option ROM
• Legacy
• Legacy：加载显示设备在Legacy
启动模式下的Option ROM。Legacy
启动模式下，缺省加载Legacy模式的
Option Rom
设置其他PCI设备Option ROM的加载
方式，比如Input设备，Option ROM
Policy设置为Custom时，该选项可用，
菜单选项为：
• Do not launch • Do not launch：不加载
OtherPCIdevices • UEFI UEFI • UEFI（缺省）：加载其他PCI设
• Legacy 备在UEFI启动模式下的Option ROM
• Legacy：加载其他PCI设备在
Legacy启动模式下的Option ROM。
Legacy启动模式下，缺省加载Legacy
模式的Option Rom
IPv4 PXE支持，支持从IPv4网络启动
操作系统，菜单选项为：
• Enabled • Enabled（缺省）：开启IPv4 PXE
IPv4PXESupport Enabled
• Disabled
功能
• Disabled：关闭IPv4 PXE功能，
不会创建IPv4 PXE启动选项
IPv6 PXE支持，支持从IPv6网络启动
操作系统，菜单选项为：
• Enabled
IPv6PXESupport Disabled • Enabled：开启IPv6 PXE功能
• Disabled
• Disabled（缺省）：关闭IPv6 PXE
功能，不会创建IPv6 PXE启动选项
PXE启动等待时间。使用ESC键去终
止PXE启动的等待时间，使用+/-或数
PXEBootWaitTime • 0~5 0
字键设置该选项的值，取值范围为
0~5，缺省值为0，单位为秒
媒介设备检测计数，用于检测媒介在
MediaDetectCount • 1～50 1 位次数，取值范围1～50，缺省值为1，
单位为次
479

<!-- PDF 第 515 页 -->
BIOS选项 可设置的参数 默认值 选项说明
PXE轮询次数，取值范围0～50，缺省
PXERetryCount • 0～50 1 值为1，单位为次，0表示始终进行PXE
轮询
BIOS串口日志输出开关，开启该功能
后，服务器能输出BIOS串口日志，菜
单选项为：
• Enabled • Enabled：开启BIOS串口日志输
DebugMode Disabled
• Disabled 出功能。选择该选项后，您可以通过
连接串口，获取BIOS串口日志
• Disabled（缺省）：关闭BIOS串
口日志输出功能
设置SPI锁来保护ROM区域，菜单选项
• Enabled 为：
SPILocking Disabled
• Disabled • Disabled（缺省）：禁用SPI锁
• Enabled：启用SPI锁
微软Windows紧急管理服务(EMS)通
OutofBandMgmtPort • 0 COM0 过串行端口允许Windows服务器操作
系统的远程管理
重定向串口号，菜单选项为：
RedirectionCOMPort • COM0 COM0
• COM0（缺省）：串口0
分辨率，传统串口重定向的行数和列
数。菜单选项为：
LegacyOSRedirectionRes • 80*24
80x24 • 80*24（缺省）：支持80行，24
olution • 80*25 列
• 80*25：支持80行，25列
在POST后是否支持重定向，菜单选项
为：
• Always Enable AlwaysEnabl
RedirectAfterPOST • Always Enable（缺省）：始终开
• BootLoader e 启
• BootLoader：启动引导加载
终端类型配置，菜单选项为：
• VT100
• VT100：ASCII字符集
• VT100+
• VT100+（缺省）：扩展的VT100，
TerminalType VT100+ 用于支持颜色显示、功能键等
• VT-UTF8
• VT-UTF8：使用UTF8编码映射
• ANSI unicode字符到1个或多个字节。
• ANSI：扩展ASCII字符集
每秒传输比特数配置，传输速度必须
• 9600
和对端串口匹配，超长或嘈杂的线路
• 19200 可能需要较低的速度，菜单选项为：
BitsPerSecond • 38400 115200 • 9600
• 57600 • 19200
• 115200 • 38400
480

<!-- PDF 第 516 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 57600
• 115200（缺省）
每字节中实际数据所占的比特数配
• 7 置，菜单选项为：
DataBits 8
• 8 • 7
• 8（缺省）
奇偶校验功能，奇偶位与数据位一起
发送用于检测传输错误，可能的选项
有：
• None • None（缺省）：关闭校验功能
• Even • Even：偶校验
Parity • Odd None • Odd：奇校验
• Mark • Mark：标记奇偶校验。奇偶校验
• Space
位始终用值1“标记”。如果标记奇偶
校验位的值为0，否则发生错误
• Space：空间奇偶校验。奇偶校
验位始终为0，否则发生错误
停止位（单个数据包的最后一位）设
置。标准设置是1位停止位，当与低速
• 1 设备通信时可能需要1个以上停止位，
StopBits 1 菜单选项为：
• 2
• 1（缺省）
• 2
流控制配置，用于防止数据从缓冲区
溢出导致数据丢失，菜单选项为：
• None（缺省）：不进行流控制
• Hardware RTS/CTS：通过硬件
• None 请求发送协议/清除发送协议进行流控
FlowControl None 制。开启该功能后，如果使用了不支
• Hardware RTS/CTS
持硬件流控的串口设备（如USB转串
口线缆）或者未连接串口线缆，可能
会导致无法加载板载和外接PCIe设备
OptionROM、屏幕黑屏光标闪烁等问
题
VT-UTF8组合键支持，菜单选项为：
VTUTF8ComboKeySupp • Enabled
• Enabled（缺省）：开启VT-UTF8
Enabled 组合键支持ANSI/VT100终端
ort • Disabled
• Disabled：关闭VT-UTF8组合键
支持ANSI/VT100终端
记录器模式，菜单选项为：
• Enabled
• Enabled：开启记录器模式，用
RecorderMode Disabled 于捕获终端文本数据
• Disabled
• Disabled（缺省）：关闭记录器
模式
481

<!-- PDF 第 517 页 -->
BIOS选项 可设置的参数 默认值 选项说明
设置扩展终端分辨率为100x31，菜单
选项为：
• Enabled
Resolution100x31 Enabled • Enabled（缺省）：启用扩展终
• Disabled 端分辨率
• Disabled：禁用扩展终端分辨率
Putty小键盘，菜单选项为：
• VT100（缺省）
• VT100（缺省）
• LINUX
• LINUX
• XTERMR6
PuttyKeyPad VT100 • XTERMR6
• SCO
• SCO
• ESCN
• ESCN
• VT400
• VT400
• Enabled 开启或关闭PCI Express设备闲置队
RelaxedOrdering Enabled
• Disabled
列
• Enabled 如果启用，允许设备使用8-bit标签区域
ExtendedTag Disabled
• Disabled
作为请求器
• Enabled 启用或禁用PCI Express 设备去窥探
NoSnoop Enabled
• Disabled
选项
PCIe端口最大负载大小设置。菜单选
• Auto（缺省） 项为：
• 128 Bytes • Auto（缺省）
• 256 Bytes • 128 Bytes
MaximumPayload • 512 Bytes Auto • 256 Bytes
• 1024 Bytes • 512 Bytes
• 2048 Bytes • 1024 Bytes
• •4096 Bytes • 2048 Bytes
• 4096 Bytes
PCIe端口最大读请求数据大小设置。
• Auto（缺省） 菜单选项为：
• 128 Bytes • Auto（缺省）
• 256 Bytes • 128 Bytes
MaximumReadRequest Auto
• 512 Bytes • 256 Bytes
• 1024 Bytes • 512 Bytes
• 2048 Bytes • 1024 Bytes
• 2048 Bytes
PCIe ASPM（Active State power
• Auto management，活动状态电源管理）支
ASPMSupport • Force L0s Disabled 持开关。菜单选项为：
• Disabled
• Auto：BIOS自动配置
• Force L0s：强制所有链接到L0s
482

<!-- PDF 第 518 页 -->
BIOS选项 可设置的参数 默认值 选项说明
状态
• Disabled（缺省）：禁用ASPM
注意：启用ASPM可能造成连接PCIe
设备失败
• Enabled
ExtendedSynch Disabled 如果启用，允许支持所有PCI设备
• Disabled
• Disabled
• 2 此值定义了在链路训练时最大的尝试
LinkTrainingRetry 5
• 3 次数
• 5
为了节省电量，如果此选项设置为“禁
• Keep Link ON
UnpopulatedLinks KeepLinkON 用链接”，软件将禁用未填充的PCI
• Disabled Express链接
在支持完成超时可编程性的设备功能
• Shorter
中，允许系统软件修改“完成超时”
• Longer 值。 '默认'50us到50ms。 如果选择
CompletionTimeout Default
• Disabled
“Shorter”，软件将使用硬件支持的
较短超时范围。 如果选择“更长”，
• Default 软件将使用更长的超时范围。
如果硬件支持并设置为“启用”，则
在将Type1配置请求转换为Type0配
• Enabled 置请求时，下游端口禁用其传统的设
ARIForwarding Disabled
• Disabled 备号字段为0强制执行，允许访问紧靠
端口下方的ARI设备中的扩展功能。 默
认值：已禁用
如果硬件支持并设置为“启用”，则
AtomicOpRequesterEnab • Enabled
Disabled 仅当总线主控使能位在命令寄存器组
le • Disabled 中时，此功能才会启动AtomicOp请求。
如果硬件支持并设置为“启用”，则
• Enabled
AtomicOpEgressBlocking Disabled 将阻止通过出口端口的出站AtomicOp
• Disabled 请求。
如果硬件支持并设置为“启用”，则
• Enabled
IDORequestEnable Disabled 允许设置要启动的基于ID的排序
• Disabled （IDO）位（Attribute 2）请求的数量。
如果硬件支持并设置为“启用”，则
• Enabled
IDOCompletionEnable Disabled 允许设置要启动的基于ID的排序
• Disabled （IDO）位（Attribute 2）请求的数量。
• Enabled 如果硬件支持并设置为“启用”，则
LTRMechanismEnable Disabled
• Disabled
启用延迟容差报告（LTR）机制。
• Auto
• Force to 2.5 GT/s
TargetLinkSpeed Auto 目标链路速度
• Force to 5.0 GT/s
• Force to 8.0 GT/s
483

<!-- PDF 第 519 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Force to 16.0 GT/s
如果硬件支持并设置为“启用”，则
• Enabled 允许器件根据适当形状规范中定义的
ClockPowerManagement Disabled
• Disabled 协议，使用CLKREQ＃信号对链路时
钟进行电源管理。
如果硬件支持并设置为“启用”，则
• Enabled 会强制LTSSM在发送合规性模式或修
ComplianceSOS Disabled
• Disabled 改合规性模式时在序列之间发送SKP
有序集。
PCI热插拔支持。菜单选项为：
• Enabled
• Enabled（缺省）：启用PCI热插
BIOSHotPlugSupport Enabled 拔功能。如果操作系统本身不支持
• Disabled PCIe热插拔，可以启用此功能
• Disabled：禁用PCI热插拔功能
• Enabled
PCIBusesPadding 1 填充PCI总线在热拔除之后
• Disabled
• Disabled
1M
2M
MMIO32bitResourcesPad 4M 填充PCI MMIO 32比特资源在热拔除
8M 16M
ding 之后
16M
32M
64M
128M
• Disabled
1M
2M
PFMMIO32bitResources 4M 填充PCI MMIO 32比特预取资源在热
8M 16M
Padding 拔除之后
16M
32M
64M
128M
• Disabled
1M
2M
4M
8M
16M
PFMMIO64bitResources 32M 热拔除之后填充PCI MMIO 64位预取
64M Disabled
Padding 资源
128M
256M
512M
1G
2G
4G
8G
启用/禁用板载网卡支持. 如果禁用则
OnboardNicSupport • Enabled Enabled
板载网卡在BIOS以及操作系统下将无
484

<!-- PDF 第 520 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disabled 法使用
PCIE网卡PXE配置，菜单选项为：
• Enabled
• Disabled：禁用PCIE网卡PXE功
PCIeNicPXE Enabled 能
• Disabled
• Enabled（缺省）：启用PCIE网
卡PXE功能
从CZ A0上的XV Core的GCC /
• Auto C000005问题的解决方法，将
RedirectForReturnDis • 0 Auto MSRC001_1029解码配置（DE_CFG）
位14 DecfgNoRdrctForReturns设置
• 1
为1
平台首次错误处理，打开或关闭PFEH
（Platform First Error Handling）。菜
单选项为：
• Enabled
PlatformFirstErrorHandlin
• Auto：自动设置
• Disabled Enabled
g • Enabled（缺省）：开启平台首
• Auto 次错误处理
• Disabled：关闭平台首次错误处
理
核心性能加速控制。菜单选项为：
• Disabled
• Enabled（缺省）：启用核心性
CorePerformanceBoost Enabled 能加速控制
• Enabled
• Disabled：关闭核心性能加速控
制
控制是否让CPU进入C-state省电模
式。菜单选项为：
• Disabled • Auto：自动设置
GlobalCstateControl Enabled Disabled
• Enabled：启用C-state省电模式
Auto
• Disabled（缺省）：禁用C-state
省电模式
闲时供电控制。菜单选项为：
• LowCurrentIdle
• Auto（缺省）：自动设置
PowerSupplyIdleControl TypicalCurrentIdle Auto • Low Current Idle：空闲时低电流
Auto
• Typical Current Idle：空闲时典
型电流
此字段指定最大有效ASID，它会影响
• 253ASIDs 最大系统物理地址空间。 16TB的物理
SEVASIDCount 509ASIDs Auto 地址空间可用于支持253个ASID的系
Auto 统，而8TB的物理地址空间可用于支持
509个ASID的系统.
SEVESASIDSpaceLimitC • Auto Auto 无
ontrol Manual
StreamingStoresControl • Disabled Auto 开启或关闭流存储控制功能
Enabled
485

<!-- PDF 第 521 页 -->
BIOS选项 可设置的参数 默认值 选项说明
Auto
本地APIC（Advanced Programmable
Interrupt Controller）模式。菜单选项
为：
• Auto（缺省）：自动设置为xAPIC
• xAPIC
模式，当系统超过256个Core时，将自
LocalAPICMode x2APIC Auto
动切换到x2APIC模式
Auto • xAPIC：使用xAPIC模式
• x2APIC：使用x2APIC模式。
x2APIC模式支持帮助操作系统以较高
的内核数配置更高效地运行，并优化
虚拟化环境中的中断分配
MCA错误阈值启用设置。菜单选项为：
• Auto
• Auto（缺省）：自动，禁用MCA
MCAerrorthreshenable True Auto
错误阈值
False • False：禁用MCA错误阈值
• True：启用MCA错误阈值
MCA错误阈值，缺省为0xff5，十六进
MCAerrorthreshcount • 1~4095 0xff5 制数，当MCA error thresh enable设置
为True时显示
• Auto 当该选项启用时，已选择为不可纠正
SMUandPSPDebugMode True Auto 错误会被PSP FW或者SMU FW检测
False 到并挂住系统，而不是重启系统
默认情况下（自动），应用Bronze变
• Auto
通方法。\nBronze解决方法：DbReq
• No Workaround 和PDM按预期运行，断点重定向功能
Xtrig7Workaround Auto
• Bronze Workaround
受损\\n自动解决方法：DbReq，PDM
和断点重定向功能如预期，SCAN功能
• Silver Workaround 受损待填写
• Auto
PPINOptin True Auto 打开PPIN特性
False
• Disabled
RdRand Enabled Auto 禁用RdRand指令
Auto
IO内存管理单元，菜单选项为：
• Disabled • Auto（缺省）：使用默认
IOMMU Enabled Auto
• Enabled：启用IOMMU
Auto
• Disabled：禁用IOMMU
ACS（Access Control Services）启用。
• Auto 该选项启用之前，必须启用PCIe AER
ACSEnable • • Enabled Auto
才能实现功能。菜单选项为：
• Auto（缺省）：使用默认
• • Disabled
• Enabled：启用ACS
486

<!-- PDF 第 522 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Disabled：禁用ACS
• Disabled
PCIeARISupport Enabled Auto PCIe ARI 支持
Auto
• Disabled
PCIeTenBitTagSupport Enabled Auto PCIe10比特延时支持
Auto
• Disabled
HDAudioEnable Enabled Auto Enable or Disable HD Audio
Auto
• Auto
EnableAERCap Disabled Auto 启用AER Cap
Enabled
• Auto
EnableRcvErrandBadTLP Enables Masking of Receiver Error
Disabled Auto
Mask and Bad TLP at Gen4 x2
Enabled
• Auto
EarlyLinkSpeed • Gen1 Auto 设置早期链路速度
• Gen2
• A0Mode
OSFirst(NoErrorHan
dling)
HotPlugHandlingmode OSFirst(ErrorHandli Auto 控制热拔控制模式
ngNotImplemented)
FirmwareFirst(NotIm
plemented)
Auto
• Or
PresenceDetectSelectmo
• And Auto 控制当前选择模式
de
• Auto
Preferred IO Select Type\nManual:
PreferredIO • Manual Auto
Bus Number manually\nAuto: Default
• Auto
LoopbackMode Disabled Auto 启用/禁用Pcie回环模式
Enabled
• Auto 设置使能支持运行PCIECV工具.\n 自
CVtest Disabled Auto
动 - 保留硬件默认值
Enabled
• Enabled
开启/关闭周期性SMI来检测[MCA阈
RASPeriodicSMIControl • Disabled Enabled
值]错误
•
[SMI阈值]用来规定产生SMI中断时单
SMIThreshold • 0~ 65535 5
位时间触发的MCA错误个数
SMIScale • 0~ 32767 1000 SMI检测时间
487

<!-- PDF 第 523 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 毫秒
[SMI检测单位]定义了时间单位(默认:
SMIScaleUnit • 秒 millisecond
毫秒)
• 分钟
SMI周期定义了系统polling的最大周
SMIPeriod • 0~ 32767 1000 期(默认1000毫秒，最大32767毫秒,最
小0也就是关闭)
GHESNotifyType • Polled Polled 可纠正错误的通知类型
SCI
• Polled
GHESUnCorrNotifyType NMI 不可纠正情况下的通知类型
• SCI
PCIeGHESNotifyType • Polled Polled PCIe GHES提示类型
SCI
PCIeUnCorrGHESNotifyT • NMI NMI PCIe不可纠正错误通知类型
ype Polled
PCIeRootPortCorrErrMas 初始化PCIe根端口AER可纠正错误掩
• 0~ 0xFFFFFFFF 0
kReg 码寄存器
PCIeRootPortUnCorrErr 初始化PCIe根端口AER不可纠正错误
• 0~ 0xFFFFFFFF 0
MaskReg 掩码寄存器
PCIeRootPortUnCorrErro 初始化PCIe根端口AER不可纠正错误
• 0~ 0xFFFFFFFF 0x07EF6030
rSevReg 严重等级寄存器
PCIeDeviceCorrErrMask 初始化PCIe设备的PCIe AER可纠正
• 0~ 0xFFFFFFFF 0
Reg 错误掩码寄存器
PCIeDeviceUnCorrErrMa 初始化PCIe设备的AER不可纠正错误
• 0~ 0xFFFFFFFF 0x00100000
skReg 掩码寄存器
PcieDeviceUnCorrErrorS 初始化PCIe设备的PCIe AER不可纠
• 0~0xFFFFFFFF 0x07EF6030
evReg 正错误严重等级寄存
CCIXGHESDeferredErrN • Polled Polled 知CCIX延时错误的类型
otifyType SCI
DDR4DRAMHardPostPa • Disabled 此功能允许备用DRAM行通过现场修
Disabled
ckageRepair Enabled 复机制替换故障行
HESTDMCStructureSupp • Disabled
Disabled HEST DMC(延时机械校验)结构支持
ort • Enabled
• Disabled
L1StreamHWPrefetcher Enabled Auto 该选项用于开启|关闭L1流硬件预取
Auto
• Disabled
L2StreamHWPrefetcher Enabled Auto 该选项用于开启|关闭L2流硬件预取
Auto
• Disabled
DRAMscrubtime 1hour Auto 该值是擦除内存的时间
4hours
8hours
488

<!-- PDF 第 524 页 -->
BIOS选项 可设置的参数 默认值 选项说明
16hours
24hours
48hours
Auto
• Disabled 控制
Poisonscrubbercontrol Enabled Auto DF::RedirScrubCtrl[RedirScrubMode
Auto [1]]
• NPS0
NPS1
选择每处理器需要的NUMA节点，如果
NUMAnodespersocket NPS2 Auto 设置为0将会把两个处理器合并成一
NPS4 个NUMA节点
Auto
• Disabled 允许禁用内存交织.注意,每个处理器
Memoryinterleaving Auto
Auto 的NUMA节点会使系统无视这个设置
• 10Gbps
13Gbps
4linkxGMImaxspeed 16Gbps Auto 无
18Gbps
Auto
• 10Gbps
13Gbps
3linkxGMImaxspeed 16Gbps Auto 3-link xGMI最高速率
18Gbps
Auto
• Auto 对于node0通过片选DRAM地址交织
ChipselectInterleaving Auto
Disabled 内存块
• Auto 自动=使用融合的功耗策略\n手动=用
DeterminismControl Manual
Manual 户可以设置自定义的功耗策略
• Auto 自动 = 使用默认的功耗策略\n节能优
DeterminismSlider Power Performance
先\n性能优先
Performance
自动=使用填充的TDP\n手动=用户可
cTDPControl • 0 Auto 以自己设置TDP\n***TDP仅用于定义
RC功率模式
cTDP • 0~ 0xffffffff 0 cTDP [W] 0 = Invalid value
• Auto 手动=用户可以自己设置CLD0_VPP
CLDO_VDDPControl Auto
Manual 电压
警告：用户必须手动冷复位系统，以
便CLDO重新锁存，否则电压变化不会
CLDO_VDDPvoltage • 0x2bc~ 0xffffffff 700 生效。\n \nCLDO_VDDP电压[mV] =
（支持范围为700mV至
'VDDIO-100mV'）
0 =使用性能优化的CCLK DPM设置
EfficiencyModeEn • Disabled Disabled \n1 =使用功率效率优化的CCLK DPM
Enabled
设置
PackagePowerLimitContr Auto =使用融合PPT \nManual =用户
• Auto Auto
ol 可以设置自定义PPT \n *** PPT将用
489

<!-- PDF 第 525 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Manual 作ASIC功率限制***
PackagePowerLimit • 0~ 0xffffffff 0 package功率限制(PPT) [W]
• Auto
自动=使用默认xGMI链路带宽控制设
xGMILinkWidthControl Auto 置\n手动=用户自己设置xGMI链路带
• Manual 宽
0 = 强制xGMI链接宽度为x2 \n1 = 强
xGMIForceLinkWidthCont • unforce Unforce 制xGMI链接宽度为x8 \n2 = 强制xGMI
rol force
链接宽度为x16
xGMIMaxLinkWidthContr • Auto 非强制=xGMI的带宽不固定\n强制=将
Auto
ol Manual xGMI链接强制固定为用户指定的带宽
• 0
0 =不是APBDIS（任务模式）\n1 =
APBDIS • 1 Auto
APBDIS
• Auto
• Auto Enabled =启用DF C状态\nDisabled =
DFCstates Disabled Disabled
禁用DF C状态
Enabled
• Auto
CPPC Disabled Auto FEATURE_CPPC_MASK
Enabled
• Auto
Select HSMP support enable or
HSMPSupport Disabled Auto
disable
Enabled
• Auto
DiagnosticMode Disabled Auto Select Diag mode enable or disable
Enabled
• Auto
S elect DLWM support enable or
DLWMSupport Disabled Auto
disable
Enabled
• Auto Specify the boost Fmax frequency
BoostFmaxEn Auto
Manual limit to apply to all cores (MHz)
• Auto
NBIORASGlobalControl Auto NBIO RAS 全局控制
• Manual
• Disabled
NBIORASControl • MCA MCA (0) 关闭, (1) MCA, (2) Legacy
• Leagcy
Each bit set to 1 enables HIGH
EgressPoisonSeverityHig severity on the associated IOHC
• 0~ 0xffffffff 196625
h egress port. A bit of 0 indicates LOW
severity
Each bit set to 1 enables HIGH
EgressPoisonSeverityLo severity on the associated IOHC
• 0~ 0xffffffff 4
w egress port. A bit of 0 indicates LOW
severity
490

<!-- PDF 第 526 页 -->
BIOS选项 可设置的参数 默认值 选项说明
This value may be used to mask
• Disabled SyncFlood caused by NBIO RAS
NBIOSyncFloodGenerati options. When set to TRUE
• Enabled Auto
on SyncFlood from NBIO is masked.
• Auto When set to FALSE NBIO is capable
of generating SyncFlood
This value may be used to enable
• Disabled SyncFlood reporting to APML. When
NBIOSyncFloodReporting Disabled set to TRUE SyncFlood will be
• Enabled reported to APML. When set to
FALSE that reporting well be disabled
这些设置了屏蔽
EGRESS_POISON_STATUS中记录
EgressPoisonMaskHigh • 0~ 0xffffffff 2147483647 的错误的启用掩码。 对于设置为1的每
个位，将屏蔽错误。 对于设置为0的每
个位，错误会触发响应操作
这些设置了屏蔽
EGRESS_POISON_STATUS中记录
EgressPoisonMaskLow • 0~ 0xffffffff 2147483647 的错误的启用掩码。 对于设置为1的每
个位，将屏蔽错误。 对于设置为0的每
个位，错误会触发响应操作
这些设置了启用掩码，用于屏蔽内部
阵列上无法纠正的奇偶校验错误。 对
UncorrectedConvertedto 于设置为1的每个位，将触发与该出口
• 0~ 0xffffffff 196608
PoisonEnableMaskHigh 端口关联的阵列上的UCP错误的系统
致命错误事件。 对于设置为0的每个
位，都会屏蔽错误
这些设置了启用掩码，用于屏蔽内部
阵列上无法纠正的奇偶校验错误。 对
UncorrectedConvertedto 于设置为1的每个位，将触发与该出口
• 0~0xffffffff 4
PoisonEnableMaskLow 端口关联的阵列上的UCP错误的系统
致命错误事件。 对于设置为0的每个
位，将屏蔽错误
SystemHubWatchdogTim 此值指定SYSHUB监视程序计时器的
• 0~0xffff 2600
er 计时器间隔（以毫秒为单位）
此值指定SLINK读取响应错误是否转
• Disabled
换为Okay响应。 当此值设置为TRUE
SLINKReadResponseOK Disabled 时，读取响应错误将转换为具有所有
• Enabled FF数据的Okay响应。 设置为FALSE
时，不会转换读取响应错误
此值指定SLINK写入响应错误是否转
换为Okay响应。 当此值设置为0时，
SLINKReadResponseErr • 0 Disabled LogErrorsin 将在MCA中记录写入响应错误。 设置
orHandling • Enabled MCA 为1时，写入响应错误将触发
MCOMMIT错误。 当此值设置为2时，
写入响应错误将转换为Okay响应
LogPoisonDatafromSLIN • Disabled 此值指定从SLINK传播的有害数据是
Disabled 否会生成延迟错误。 设置为TRUE时，
K • Enabled
启用延迟错误。 设置为FALSE时，不
491

<!-- PDF 第 527 页 -->
BIOS选项 可设置的参数 默认值 选项说明
会生成错误
• FirmwareFirst 此值选择从PCI Express报告AER错\n
PCIeAerReportingMecha OSFirst 误的方法。值为0表示硬件将通过MCA
Auto
nism MCA 报告错误。值1允许OS首先通过生成
Auto 系统控制中断（SCI）来处理错误
• Auto
EdpcControl Disabled Disabled （0）已禁用; （1）启用; （3）自动
Enabled
• Auto
NBIOPoisonConsumption Disabled Auto NBIO Poison Consumptio
Enabled
当“PCIe致命错误上的Sync Flood”
为True时，
PcdAmdPcieSyncFloodOnFatal应设
• Auto 置为True。\n \n当'PCIe致命错误上的
SyncFloodonPCIeFatalEr Sync Flood'为False时，
• Disabled Auto
ror PcdAmdPcieSyncFloodOnFatal应设
• Enabled 置为False。\n \n当'同步洪水在PCIe
上时 致命错误'是自动，
PcdAmdPcieSyncFloodOnFatal应保
留其AGESA默认值
• Auto
SATAEnable • Disabled Auto 关闭或开启板载SATA控制器
• Enabled
• Auto
SATARASSupport • Disabled Auto 启用或禁用SATA RAS支持
• Enabled
• Auto
AggresiveSATADeviceSl
• Disabled Auto 竞争性SATA设备睡眠端口0
eepPort0
• Enabled
• Auto
AggresiveSATADeviceSl
• Disabled Auto 竞争性SATA设备睡眠端口1
eepPort1
• Enabled
• Auto
XHCIController0enable • Disabled Auto 启用或禁用USB3控制器
• Enabled
• Auto
XHCIController1enable • Disabled Auto 启用或禁用USB3控制器
• Enabled
• Auto
USBeccSMIEnable Auto 启用或禁用USB3控制器
• Off
492

<!-- PDF 第 528 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• Enabled
启用/禁用数据中
• Disabled 毒:\nUMC_CH::EccCtrl[UcFatalEn]
DataPoisoning Enabled Auto
UMC_CH::EccCtrl[WrEccEn]应当一
Auto
同被启用/禁用
DRAMPostPackageRepai • Enabled Disabled 启用或禁用DRAM POST包修复
r Disabled
• Disabled
RCDParity Enabled Auto 无
Auto
• Disabled
DRAMAddressCommand UMC_CH::RecCtrl[RecEn][0] and
Enabled Auto
ParityRetry UMC_CH::RecCtrl[MaxParRply]
Auto
MaxParityErrorReplay • 0~ 0x3f 8 用16进制,1,2和3都是无效的
• Disabled
WriteCRCEnable Enabled Auto Write CRC Enable
Auto
• Disabled
DRAMWriteCRCEnablea UMC_CH::RecCtrl[RecEn][1] and
Enabled Auto
ndRetryLimit UMC_CH::RecCtrl[MaxCrcRply]
Auto
MaxWriteCRCErrorRepla
• 0~ 0x3f 8 用16进制,1,2和3都是无效的
y
DisableMemoryErrorInjec • True TRUE 是: UMC::CH::MiscCfg[DisErrInj]=1
tion False
Auto = Use the default fan
LowTemperature • 0~ 0xff 0 table\nManual = User can set
customized fan table
MediumTemperature • 0~ 0xff 0 Medium Temperature ['C]
HighTemperature • 0~ 0xff 0 High Temperature ['C]
CriticalTemperature • 0~ 0ff 0 Critical Temperature ['C]
LowPwm • 0~100 0 Low Pwm [0-100]
MediumPwm • 0~100 0 Medium Pwm [0-100]
HighPwm • 0~100 0 High Pwm [0-100]
TemperatureHysteresis • 0~ 0xff 0 Temperature Hysteresis ['C]
• 100Hz
PwmFrequency 25kHz 0 = 25kHz\n1 = 100Hz
• 25kHz
• 0
FanPolarity Negative 0 = negative\n1 = positive
• 1
493

<!-- PDF 第 529 页 -->
BIOS选项 可设置的参数 默认值 选项说明
用于关闭同步多线程.如重新开启
SMTControl • Disabled Enabled SMT，下电并上电以应用新的设置。
AutoEnabled
警告-S3模式在SMT关闭时不可用
Overclock • Auto Auto 内存超频设置
Enabled
• x4 DRAM ECC容量大小（x4 / x8 / x16）
x8
DRAMECCSymbolSize Auto - UMC_CH :: EccCtrl
x16
[EccSymbolSize16，EccSymbolSize]
Auto
• Disabled 使用该选项来启用/禁用DRAM UECC
DRAMUECCRetry Enabled Auto
重试
Auto
• Enabled 开启/关闭周期性SMI来检测[MCA阈
RASPeriodicSMIControl Enabled
• Disabled
值]错误
• Disabled
EMSConsoleRedirection Disabled 串口重定向
• Enabled
• VT100
• VT100+
EMSTerminalType VT100+ 终端类型
• VT-UTF8
• ANSI
• 9600
• 19200
EMSBitsPerSecond • 57600 115200 比特率
• 115200
•
• None
EMSFlowControl • Hardware RTS/CTS None 流控制EMS
• Software Xon/Xoff
• Enabled
PERRGeneration Disabled PERR# 产生
• Disabled
• Disabled
SERRGeneration Disabled SERR# 产生
• Enabled
LinkTrainingTimeout • 10~10000 1000 链路训练超时(uS)
HardwareAutonomousWi • Disabled
Enabled 硬件自治宽度
dth • Enabled
HardwareAutonomousSp • Disabled
Enabled 硬件自主速度
eed • Enabled
• Disable
IOResourcesPadding 4K I/O资源填充
• 4K
494

<!-- PDF 第 530 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• 8K
• 16K
• 32K
• Disabled
这是为不支持XHCI切换的操作系统提
XHCIHand-Off Enabled 供的一个可行方案.XHCI所有权更改
• Enabled 应该由其驱动来声明
• 1sec
• 5sec 该选项用于控制,批量传输,中断传输
USBtransfertime-out 20sec
• 10sec 的超时值
• 20sec
• 10sec
• 20sec USB大容量存储设备驱动单元命令超
Deviceresettime-out 20sec
• 30sec
时
• 40sec
设备自身正确上报至主机控制器之前
• Auto 所需的最大时间.自动:使用默认值:对
Devicepower-updelay Auto
• Manual
于root端口默认值是100毫秒,对于
Hub端口默认值延时来自Hub描述符
• Disabled
OnboardNicPort1Support Enabled 端口1 支持
• Enabled
• Disabled
OnboardNicPort1PXE Enabled 板载网卡端口1 PXE
• Enabled
• Disabled
PCIeNic1Port1PXE Enabled 网卡1 端口1 PXE
• Enabled
• HardDisk
• Network
BootOrder1 • CD/DVD HardDisk 启动选项1
• OtherDevice
• Disabled
• HardDisk
• Network
BootOrder2 • CD/DVD Network 启动选项2
• OtherDevice
• Disabled
• HardDisk
• Network
BootOrder3 • CD/DVD CD/DVD 启动选项3
• OtherDevice
• Disabled
495

<!-- PDF 第 531 页 -->
BIOS选项 可设置的参数 默认值 选项说明
• HardDisk
• Network
BootOrder4 • CD/DVD OtherDevice 启动选项4
• OtherDevice
• Disabled
• Disabled
ACPICSTC1Declaration • Enabled Auto ACPI_CST C1申明
• Auto
Preferred IO Bus
PreferredIOBus • 0~0xFFFF 0
Number\n0x0-0xFF : Bus Number
Auto = Use the default
BoostFmax • 0~0xFFFFFFFF Auto Fmax\nManual = User can set the
boost Fmax
• Manual Auto = Use the default fan
FanTableControl Auto table\nManual = User can set
• Auto customized fan table
• Disabled
SATADisabledAHCIPrefe
Enabled Auto 禁用或启用SATA关闭AHCI预取功能
tchFunction
Auto
• Disabled
XHCI2enableSocket1 Enabled Auto 启用或禁用USB2 控制器
Auto
• Disabled
XHCI3enableSocket1 Enabled Auto 启用或禁用USB3控制器
Auto
CCIXGHESCorrectedErr • SCI
Polled CCIX可纠正错误的通知类型
NotifyType • Pooled
客制化P状态0。当选择Custom时，必
须同时设置FID/DID/VID值。
警告：使用您的AMD处理器以外的规
格或超出工厂设置所造成的损害不在
您的AMD产品保修范围内不受您的系
• Custom 统制造商保修所限制。操作您的AMD
处理器超出规格或超出出厂设置，包
Custom Pstate0 • Auto Auto
括但不限于超频，可能会损坏或缩短
• Disable 处理器或其他系统组件的使用寿命，
造成系统不稳定（例如 ，数据丢失和
损坏的图像），在极端情况下可能导
致整个系统故障。 对于因超出处理器
规格或超出出厂设置而使用AMD处理
器而导致的问题或损坏，AMD不提供
支持或服务。
P状态0 核心频率。Custom Pstate0为
Pstate0 FID • 0x10~0xff
Custom时有效且必须设置。
496

<!-- PDF 第 532 页 -->
BIOS选项 可设置的参数 默认值 选项说明
P状态0核心频率除数。Custom
Pstate0 DID • 0x8~0x30
Pstate0为Custom时有效且必须设置。
P状态0 核心电压。Custom Pstate0为
Pstate0 VID • 0x0~0xff
Custom时有效且必须设置。
客制化P状态1。当选择Custom时，必
须同时设置FID/DID/VID值。
警告：使用您的AMD处理器以外的规
格或超出工厂设置所造成的损害不在
您的AMD产品保修范围内不受您的系
统制造商保修所限制。操作您的AMD
• Custom
处理器超出规格或超出出厂设置，包
Custom Pstate1 • Auto Auto 括但不限于超频，可能会损坏或缩短
处理器或其他系统组件的使用寿命，
• Disable
造成系统不稳定（例如 ，数据丢失和
损坏的图像），在极端情况下可能导
致整个系统故障。 对于因超出处理器
规格或超出出厂设置而使用AMD处理
器而导致的问题或损坏，AMD不提供
支持或服务。
P状态1 核心频率。Custom Pstate1为
Pstate1 FID • 0x10~0xff
Custom时有效且必须设置。
P状态1核心频率除数。Custom
Pstate1 DID • 0x8~0x30
Pstate1为Custom时有效且必须设置。
P状态1 核心电压。Custom Pstate1为
Pstate1 VID • 0x0~0xff
Custom时有效且必须设置。
客制化P状态2，当选择Custom时，必
须同时设置FID/DID/VID值。
警告：使用您的AMD处理器以外的规
格或超出工厂设置所造成的损害不在
您的AMD产品保修范围内不受您的系
统制造商保修所限制。操作您的AMD
• Custom
处理器超出规格或超出出厂设置，包
Custom Pstate2 • Auto Auto 括但不限于超频，可能会损坏或缩短
处理器或其他系统组件的使用寿命，
• Disable
造成系统不稳定（例如 ，数据丢失和
损坏的图像），在极端情况下可能导
致整个系统故障。 对于因超出处理器
规格或超出出厂设置而使用AMD处理
器而导致的问题或损坏，AMD不提供
支持或服务。
P状态2核心频率。Custom Pstate2为
Pstate2 FID • 0x10~0xff
Custom时有效且必须设置。
P状态2核心频率除数。Custom
Pstate2 DID • 0x8~0x30
Pstate2为Custom时有效且必须设置。
P状态2 核心电压。Custom Pstate2为
Pstate2 VID • 0x0~0xff
Custom时有效且必须设置。
497

<!-- PDF 第 533 页 -->
BIOS选项 可设置的参数 默认值 选项说明
第三代预设掩码的配置。选择自定义
PresetSearchMaskConfig • Custom
Auto 来修改第三代预设搜索掩码。选择自
urationGen3 • Auto 动将默认为平台配置。
PresetSearchMaskGen3 • 0-1023 0 预设搜索掩码配置（第三代）。
第四代预设掩码的配置。选择自定义
PresetSearchMaskConfig • Custom
Auto 来修改第四代预设搜索掩码。选择自
urationGen4 • Auto 动将默认为平台配置。
PresetSearchMaskGen4 • 0-1023 0 预设搜索掩码（第四代）。
### 5.3.2 Server的BIOS选项参数及说明
表5-15 Server的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Disabled
FRB2Timer Enabled FRB-2时钟设置
• Enabled
• 3 minutes
• 4 minutes
• 5 minutes
FRB2Timertime
FRB-2时钟到期时间设置
• 6 minutes 15 minutes
out FRB-2Timer置为Enable时有效
• 10 minutes
• 15 minutes
• 20 minutes
• Do Nothing
FRB2TimerPolic • Reset FRB-2时钟到期后的策略设置
Power Cycle
y • Power Down FRB-2Timer置为Enable时有效
• Power Cycle
OSWatchdogTi • Enabled
Disabled OS看门狗定时器设置
mer • Disabled
• Do Nothing
OSWtdTimerPoli • Reset OS看门狗定时器策略设置
Reset
cy • Power Down OSWatchdogTimer置为Enable时有效
• Power Cycle
• 5 minutes
OSWtdTimerTim • 10 minutes OS看门狗定时器超时设置
10 minutes
eout • 15 minutes OSWatchdogTimer置为Enable时有效
• 20 minutes
498

<!-- PDF 第 534 页 -->
### 5.3.3 Security的BIOS选项参数及说明
表5-16 Security的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• Disabled
SecureBoot Disabled 显示安全启动
• Enabled
• Standard
SecureBootMode Custom 安全启动模式配置
• Custom
FactoryKeyProvisi • Disabled 提供出厂默认秘钥设置
Disabled
on • Enabled SecureBootMode为Custom时有效
PasswordComplex • Disabled
Enabled 密码复杂度检查
ityCheck • Enabled
PasswordHistoryC • Disabled
Enabled 历史密码检查
heck • Enabled
### 5.3.4 BOOT相关的BIOS选项参数及说明
表5-17 BOOT相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
BootupNumLockS • On
On 数字锁定键状态设置
tate • Off
• Disabled
iFISTBoot Enabled iFIST Boot使能
• Enabled
• Disabled UEFI Shell使能设置
EFIShellBoot Disabled
• Enabled 使能后才能进入UEFI Shell启动项
• Disabled
QuietBoot Disabled 启用或禁用静默启动
• Enabled
• Disabled
HideLogo Disabled 隐藏LOGO
• Enabled
• LogoOnly
EarlyVgaMode • Simple Detail 早期启动画面模式
• Detail
• Disabled
USBBoot Enabled USB启动
• Enabled
499

<!-- PDF 第 535 页 -->
### 5.3.5 G5(AMD)服务器BIOS选项应答示例
## 5.4 G5(Hygon)服务器BIOS选项参数及说明
### 5.4.1 Main的BIOS选项参数及说明
表5-18 Main相关BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
 en-US
PlatformLang zh-Hans 选择语言模式
 zh-Hans
### 5.4.2 Device的BIOS选项参数及说明
表5-19 Device相关BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
 Enabled 开启后可通过PCIe设备唤醒处
PCIEWake Enabled
 Disabled 于休眠状态的服务器
 Auto
 128B
PCIEMaxPayloadSize Auto 设置PCIe的最大负载值
 256B
 512B
 Auto
PCIEMaxReadRequestSi  128B
Auto 设置PCIe的最大读请求
ze  256B
 512B
PCIe ASPM（Active State
 Disabled
ASPMSupport Disabled power management，活动
 L1
状态电源管理）功能开关
 Enabled
OCP3.0 Enabled OCP3.0 PCIe槽位开关
 Disabled
 Enabled
RiserXSlotX Enabled RiserXSlotXPCIe槽位开关
 Disabled
500

<!-- PDF 第 536 页 -->
 Enabled RiserXSlotX网卡PXE功能开
RiserXPxeSlotX Enabled
 Disabled 关
 Enabled RiserXSlotX 网卡的 X端口
RiserXSlotXPortX Enabled
 Disabled PXE功能开关
 Enabled
OCP3.0Pxe Enabled OCP3.0 PXE功能开关
 Disabled
 Enabled OCP3.0 的X端口PXE功能开
OcpPortX Enabled
 Disabled 关
 IGD
PrimaryGraphicsAdapte
 PCIE IGD 设置优先选择的输出显卡
r
 ALL
 Enabled 控制该 SATA 控制器下的全部
SATAControllerX Enabled
 Disabled 端口开关
 Enabled
SATAXPortX Enabled SATA端口X控制开关
 Disabled
 Enabled
CpuXDieXUsbXPortX Enabled USBX端口控制开关
 Disabled
### 5.4.3 Advanced的BIOS选项参数及说明
表5-20 Advanced的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
 Enabled BIOS调试模式开关，开启该功能后，服务器
DebugMode Disabled
 Disabled 能输出BIOS串口日志
Above4GDecodi  Enabled
Enabled 4GiB以上内存访问控制设置
ng  Disabled
 Enabled 设置是否开启AES（Advanced Encryption
AESMode Enabled
 Disabled Standard，高级加密标准）功能
 Enabled
SMTMode Enabled 超线程功能开关
 Disabled
 Enabled
SVMControl Enabled 虚拟化模式控制
 Disabled
 Enabled
P-stateControl Enabled CPU的P状态控制选项
 Disabled
SRIOVSupport  Enabled Enabled SR-IOV（Single Root I/O Virtualization，
501

<!-- PDF 第 537 页 -->
 Disabled 单根I/O虚拟化）支持设置
 Enabled NUMA（Non-uniform memory access，
NUMA Enabled
 Disabled 非统一内存访问架构）功能控制开关
Pcie CE 手动设置PCIE CE阈值，支持输入0～10000
0~10000 0
Threshold 的数值，0表示禁用此功能
APEIEINJCPUCES  Enabled
Enabled 设置APEI CPU CE注错支持功能
upport  Disabled
PlatformFirstErro  Enabled
Enabled 设置平台优先错误处理
rHandle  Disabled
MCAErrorThresh  Enabled 设置MCA（Machine Check Architecture，
Disabled
Enable  Disabled 硬件检测架构）错误阈值启用状态
 1
 5
 10 设置MCA错误数量控制，可根据需求设置具
McaErrorThresho
 100 4095 体数值；McaErrorThresholdCount 启用时
ldCount
 1000 生效
 2000
 4095
 Disabled
 60 设置每分钟可纠正内存 ECC（Error
MemoryCeStorm
 120 Disabled Checking and Correcting，错误检查和纠
Threshold
 240 正）风暴阈值
 1200
 Disabled
 1
 5
MemoryCeAccu  500 设置内存CE（Corrected Error，可纠正错误）
mulationThresho  1000 Disabled 累积阈值，当内存可纠正错误的计数超过设
ld  1200 定的内存CE累计阈值，将向HDM发送告警
 2000
 5000
 10000
MemoryLeakyBu 内存可纠正错误漏斗重置的周期，单位为小
0~24 1
cketInterval 时，0表示禁用内存漏斗功能
MemoryLeakyBu 设置内存可纠正错误在漏斗间隔后清除的错
 1
cketDropOutCou 3600 误数量。即每个内存CE漏斗间隔后，可纠正
 60
nt 错误计数器将减去一次清除阈值的数值
502

<!-- PDF 第 538 页 -->
 120
 240
 500
 1000
 1200
 2000
 3600
 5000
 10000
 Custom
 Load Defaults
 Low Latency
 High
Performance
Compute
 GeneralPower
EfficientCom
pute
 GeneralPeakF
requencyCom
pute
 AdvancedReli
ablityMode
 GeneralThrou
WorkloadProfile
ghputCompu Custom 选择BIOS预置的应用场景配置模板
Configuration
te
 Virtualization
PowerEfficien
t
 Virtualization
Performance
 GraphicProce
ssing
 Transactional
ApplicationPr
ocessing
 I/OThroughp
ut
 FixedTurboFr
equency
503

<!-- PDF 第 539 页 -->
ConsoleRedirecti  Enabled
Enabled 串口重定向配置开关
on  Disabled
 9600
 19200
SerialPortBaudra 每秒传输比特数配置，ConsoleRedirection
 38400 115200
te 启用时有效
 57600
 115200
串 口 传 输 中 有 效 数 据 位 数，
DataBits  8 8
ConsoleRedirection启用时有效
 None
串 口 传 输 中 奇 偶 校 验 设 置，
Parity  Even None
ConsoleRedirection启用时有效
 Odd
 1 串 口 传 输 中 停 止 位 设 置，
StopBits 1
 2 ConsoleRedirection启用时有效
 None
串 口 传 输 中 流 控 制 设 置，
FlowControl  Hardware None
ConsoleRedirection启用时有效
RTS/CTS
 100 X 31 设置串口模式，ConsoleRedirection启用时
ConsoleMode 80 X 25
 80 X 25 有效
• VT100+
• VT100
• Linux
设置串口终端类型，ConsoleRedirection启
TerminalType • Xterm R6 AUTO
用时有效
• VT-400
• SCO
• AUTO
FRB2WatchdogTi • Disabled
Enabled FRB-2时钟设置
mer • Enabled
• None
FRB2WatchdogTi • Reset FRB-2时钟到期后的策略设置
Reset
merPolicy • Power Off FRB2WatchdogTimer置为Enable时有效
• Power Cycle
• 5 minutes
• 6 minutes
FRB2WatchdogTi • 7 minutes 15 FRB-2时钟到期时间设置
merTimeout • 8 minutes minutes FRB2WatchdogTimer置为Enable时有效
• 9 minutes
• 10 minutes
504

<!-- PDF 第 540 页 -->
• 15 minutes
• 30 minutes
OSBootWatchdo • Enabled
Disabled OS看门狗定时器设置
gTimer • Disabled
OSWtdTimerPoli • Reset Power OS看门狗定时器策略设置
cy • Power Off Off OSWatchdogTimer置为Enable时有效
• 5 minutes
OSWtdTimerTim • 10 minutes 10 OS看门狗定时器超时设置
eout • 15 minutes minutes OSWatchdogTimer置为Enable时有效
• 30 minutes
• Auto
RedirectForRetur
• 0 1 返回Dis重定向设置
nDis
• 1
• Auto
L2TLBAssociativit L2 TLB（Translation Lookaside Buffer，转
• 0 Auto
y 译后备缓冲区）关联性控制选项
• 1
CorePerformanc • Auto
Auto 核心性能加速开关
eBoost • Disabled
• Auto
控制IBS（Instruction Based Sampling）功
EnableIBS • Enabled Auto
能
• Disabled
• Auto
GlobalC-stateCo
• Enabled Disabled 控制是否启用CPU C-state省电模式
ntrol
• Disabled
• Auto
OpcacheControl • Enabled Auto Opcache缓存控制选项
• Disabled
SEV-ESASIDSpac 设 置 SEV-ES ASID （ Address Space
0~16 5
eLimit Identifiers，地址空间标识符）空间限制
• TWO (1 + 1)
• TWO (2 + 0)
• THREE (3 + 0)
Downcorecontro
• FOUR (2 + 2) Auto 设置要使用的核心数，重启后生效
l
• FOUR (4 + 0)
• SIX (3 + 3)
• Auto
StreamingStores • Auto Auto 控制流式存储功能
505

<!-- PDF 第 541 页 -->
Control • Enabled
• Disabled
• Auto
RDSEEDandRDR
• Enabled Auto RDSEED和RDRAND控制
ANDControl
• Disabled
• Enabled
SMEEControl Enabled 是否开启内存安全加密
• Disabled
• Auto
L1StreamHWPref
• Enable Auto 一级缓存硬件流预取
etcher
• Disable
• Auto
L2StreamHWPref
• Enable Auto 二级缓存硬件流预取
etcher
• Disable
• Enable
SOCAVSControl Enable AVS功能控制开关
• Disable
• Disabled
• 1 hour
• 4 hours
• 8 hours
DRAMscrubtime Auto 设置内存擦除时间
• 16 hours
• 24 hours
• 48 hours
• Auto
• Auto
DRAMRedirectsc
• Enabled Auto 内存重定向擦除
rubber
• Disabled
• Auto
DisableDFsyncflo • Sync flood
Auto 禁用DF同步泛洪传播设置
enabled
odpropagation
• Sync flood
disabled
• Auto
FreezeDFmodule
• Enabled Auto 发生错误时冻结DF模块队列设置
queuesonerror
• Disabled
• Auto
GMIencryptionc 控制GMI（Global Memory Interconnect，
• Enabled Auto
ontrol 全局内存互连）链接加密
• Disabled
506

<!-- PDF 第 542 页 -->
• Auto
xGMIencryptionc
• Enabled Auto 控制xGMI链接加密
ontrol
• Disabled
• Auto
CC6memoryregi 控制CC6（Core C6状态）保存或恢复内存
• Enabled Auto
onencryption 是否加密
• Disabled
• Auto
Locationofprivat 控制专用内存区域（PSP、SMU、CC6）是
• Distributed Auto
ememoryregions 位于内存顶部还是分散式
• Consolidated
• Auto
Systemprobefilte
• Enabled Auto 控制是否启用探针过滤器
r
• Disabled
• Auto
• Channel
Memoryinterleav
• Die Auto 内存交错设置
ing
• Socket
• None
• Auto
Memoryinterleav
• 256 Bytes Auto 控制内存交错大小
ingsize
• 512 Bytes
• Auto
Channelinterleav 控制在通道交错模式期间是否对地址位进行
• Enabled Auto
inghash 散列
• Disabled
• Auto 清除内存设置,禁用此功能后，BIOS在内存训
MemoryClear • Enabled Auto 练后不会进行内存清除（仅当使用非 ECC
• Disabled DIMM时）
Allowsettingme • Auto
Auto 内存速率相关设置配置项开关
moryfrequency • Enabled
• Auto 控制DDR断电模式。通过将一段时间不活动
PowerDownEnab
• Enabled Auto 的DRAM置于静止状态，可以适度地节省系
le
• Disabled 统功耗，但会增加DRAM延迟
• 1X
AutoRefreshRate • 2X 1X 内存自刷新率设置
• 4X
• Auto
DataPoisoning Auto 数据中毒功能开关
• Enabled
507

<!-- PDF 第 543 页 -->
• Disabled
• Auto
TSME （ Transparent Secure Memory
TSME • Enabled Auto
Encryption，透明安全内存加密）设置
• Disabled
• Auto
数据扰频设置，用于在数据传输时防止数据
DataScramble • Enabled Auto
泄露
• Disabled
ChipselectInterle • Auto 对于node0 通过片选DRAM地址交织内存
Auto
aving • Disabled 块
• Auto
设置内存 Bank 群组交换，该选项类似于
BankGroupSwap • Enabled Auto
bank interleaving
• Disabled
• Auto
BankGroupSwap
• Enabled Auto 内存Bank群组交换更改
Alt
• Disabled
• Auto
AddressHashBan
• Enabled Auto Bank地址哈希校验
k
• Disabled
• Auto
AddressHashCS • Enabled Auto CS地址哈希校验
• Disabled
• Auto
IOMMU • Enabled Auto IO内存管理单元设置
• Disabled
• Auto
DeterminismSlid
• Power Auto 系统决策
er
• Performance
• Auto 当前的TDP（Thermal Design Power，热设
cTDPControl Auto
• Manual 计功率）控制
cTDP • 0~ 0xffffffff 0 设置当前TDP 的值，0表示无效的值
• Auto
ACS（Access Control Services，存取控制
ACSEnable • Enable Auto
服务）启用
• Disabled
PCIE Hotplug • Auto
Enabled 热插拔功能控制
support • Enabled
508

<!-- PDF 第 544 页 -->
• Disabled
• Auto
SataRASSupport • Enabled Auto 关闭或启用SATA RAS支持
• Disabled
SataDisabledAH • Auto
CIPrefetchFuncti • Enabled Auto 关闭或启用SATA AHCI预取功能
on • Disabled
• Auto
AggresiveSATAD
• Enabled Auto 关闭或启用对应的SATA设备睡眠端口0
eviceSleepPort0
• Disabled
• Auto
AggresiveSATAD
• Enabled Auto 关闭或启用对应的SATA设备睡眠端口1
eviceSleepPort1
• Disabled
• Auto
XHCIController1
• Enabled Auto 启用或关闭对应的XHCI控制器
enable(Die1)
• Disabled
• Auto
XHCI2enable(MC
• Enabled Auto 启用或关闭对应的XHCI控制器
M1/Die0)
• Disabled
• Auto
XHCI3enable(MC
• Enabled Auto 启用或关闭对应的XHCI控制器
M1/Die1)
• Disabled
• Auto
I2C0Enable • Enabled Auto 使能对应的I2C总线
• Disabled
• Auto
I2C1Enable • Disabled Auto I2C使能控制
• Enabled
• Auto
I2C2Enable • Disabled Auto I2C使能控制
• Enabled
• Auto
I2C3Enable • Disabled Auto I2C使能控制
• Enabled
• Auto
I2C4Enable Auto I2C使能控制
• Disabled
509

<!-- PDF 第 545 页 -->
• Enabled
• Auto
I2C5Enable • Disabled Auto I2C使能控制
• Enabled
### 5.4.4 Security的BIOS选项参数及说明
表5-21 Security的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
• DTPM
TPM模块选择，DTPM使用板载TPM芯片，FTPM
TPMSelect • FTPM DTPM
表示使用Hygon CPU提供的TPM模块。
• Disabled
• Disabled 安全启动功能设置开关，包括启用/禁用功能和删除/
SecureBoot Disabled
• Enabled 恢复密钥。
### 5.4.5 BOOT相关的BIOS选项参数及说明
表5-22 BOOT相关的BIOS选项参数及说明
BIOS选项 可设置的参数 默认值 选项说明
设置启动过程中等待热键的倒计时时长，单位为
UserWaitTime 1～20 5
秒
BootupNumLock • On
On 启动后键盘上数字锁定键状态设置
State • Off
• UEFI
BootMode UEFI 启动模式选择设置
• Legacy
• Disabled UEFI Shell 使能设置，使能后才能进入 UEFI
InternalShell Disabled
• Enabled Shell启动项
• Disabled
NetworkBoot Enabled 设置是否启用PXE网络引导功能
• Enabled
PxeRetryCount 0～50 1 PXE轮询次数，0表示始终进行PXE轮询
• All
NetBootIPVersio
• IPv4 IPv4 PXE引导支持的IP版本
n
• IPv6
• Disabled
HttpBoot Disabled 设置是否启用HTTP启动功能
• Enabled
BootOrder1 • Hard Disk Hard Disk 第一优先启动项分组设置
510

<!-- PDF 第 546 页 -->
• Network
• CD/DVD
• Other
Device
• Hard Disk
• Network
BootOrder2 • CD/DVD Network 第二优先启动项分组设置
• Other
Device
• Hard Disk
• Network
BootOrder3 • CD/DVD CD/DVD 第三优先启动项分组设置
• Other
Device
• Hard Disk
• Network
BootOrder4 • CD/DVD Other Device 第四优先启动项分组设置
• Other
Device
### 5.4.6 G5(Hygon)服务器BIOS选项应答示例
# 6 使用案例
## 6.1 使用postman查询当前根服务资源信息
步骤1：使用postman新建request，并选择请求动作。
511

<!-- PDF 第 547 页 -->
图6-1 使用postman新建request，并选择请求动作
步骤2：输入Redfish接口的URL。
图6-2 输入Redfish接口的URL
步骤3：认证类型选择Basic Auth。
512

<!-- PDF 第 548 页 -->
图6-3 认证类型选择Basic Auth
步骤4：输入HDM的用户名和密码。
图6-4 输入HDM的用户名和密码
步骤5：点击Send按钮发送Redfish接口请求。
513

<!-- PDF 第 549 页 -->
图6-5 点击Send按钮发送Redfish接口请求
514

