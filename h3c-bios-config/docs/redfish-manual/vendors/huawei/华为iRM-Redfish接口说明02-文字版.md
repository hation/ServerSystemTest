<!-- 生成信息: 源文件 华为 iRM Redfish 接口说明 02.pdf | PDF 页数 892 | 提取工具 tools/extract_vendor_pdfs.py | 编码 UTF-8 -->
<!-- 说明: 本文件为可搜索文字版，逐页保留原文；若源 PDF 含点线目录则结构化为 Markdown 标题与目录条目，供后续 API 路径比对任务消费。 -->
<!-- PDF 第 1 页 -->
华为 iRM
Redfish 接口说明
文档版本 02
发布日期 2021-01-08
华为技术有限公司

<!-- PDF 第 2 页 -->
版权所有 © 华为技术有限公司 2021。 保留一切权利。
非经本公司书面许可，任何单位和个人不得擅自摘抄、复制本文档内容的部分或全部，并不得以任何形式传
播。
商标声明
和其他华为商标均为华为技术有限公司的商标。
本文档提及的其他所有商标或注册商标，由各自的所有人拥有。
注意
您购买的产品、服务或特性等应受华为公司商业合同和条款的约束，本文档中描述的全部或部分产品、服务或
特性可能不在您的购买或使用范围之内。除非合同另有约定，华为公司对本文档内容不做任何明示或默示的声
明或保证。
由于产品版本升级或其他原因，本文档内容会不定期进行更新。除非另有约定，本文档仅作为使用指导，本文
档中的所有陈述、信息和建议不构成任何明示或暗示的担保。
华为技术有限公司
地址： 深圳市龙岗区坂田华为总部办公楼 邮编：518129
网址： https://e.huawei.com
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 i

# 目录

<!-- PDF 第 3 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 4 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 5 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 6 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 7 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 8 页 -->（目录页，内容已结构化为本节条目）
<!-- PDF 第 9 页 -->（目录页，内容已结构化为本节条目）
- 1 概述
- 2 Redfish 资源树
- 3 接口介绍
  - 3.1 公共固定资源的操作
    - 3.1.1 查询Redfish版本信息
    - 3.1.2 查询当前根服务资源
    - 3.1.3 修改当前根服务资源
    - 3.1.4 查询Metadata文档
    - 3.1.5 查询所有资源的Schema文件
    - 3.1.6 查询单个Schema文件归档地址
    - 3.1.7 查询单个Schema文件资源
    - 3.1.8 查询所有归档资源
    - 3.1.9 查询单个归档资源
    - 3.1.10 查询OData服务文档
    - 3.1.11 查询系统概览信息
  - 3.2 Managers资源的操作
    - 3.2.1 查询管理集合资源信息
    - 3.2.2 查询指定管理资源信息
    - 3.2.3 修改指定管理资源信息
    - 3.2.4 卸载语言
    - 3.2.5 单双系统切换
    - 3.2.6 恢复出厂设置
    - 3.2.7 一键收集
    - 3.2.8 导入BIOS、BMC和RAID控制器配置
    - 3.2.9 导出BIOS、BMC和RAID控制器配置
    - 3.2.10 下载BMC文件
    - 3.2.11 查询NTP配置资源信息
    - 3.2.12 修改NTP资源属性
    - 3.2.13 上传NTP组密钥
    - 3.2.14 查询SNMP资源信息
    - 3.2.15 修改SNMP资源属性
    - 3.2.16 修改指定用户SNMP v3加密密码
    - 3.2.17 SNMP发送测试事件
    - 3.2.18 查询SMTP资源信息
    - 3.2.19 修改SMTP资源属性
    - 3.2.20 发送SMTP测试邮件
    - 3.2.21 查询Syslog资源信息
    - 3.2.22 修改指定Syslog资源信息
    - 3.2.23 导入Syslog根证书
    - 3.2.24 导入Syslog本地证书
    - 3.2.25 Syslog发送测试事件
    - 3.2.26 导入Syslog服务器证书吊销列表
    - 3.2.27 查询iBMC网口集合资源信息
    - 3.2.28 查询指定iBMC网口资源信息
    - 3.2.29 修改指定iBMC网口信息
    - 3.2.30 查询iBMC服务信息
    - 3.2.31 修改iBMC服务信息
    - 3.2.32 重启iBMC
    - 3.2.33 切换iBMC镜像
    - 3.2.34 查询安全服务集合资源信息
    - 3.2.35 修改安全服务集合资源信息
    - 3.2.36 更新系统主密钥
    - 3.2.37 导入远程HTTPS传输服务器根证书
    - 3.2.38 删除远程HTTPS传输服务器根证书
    - 3.2.39 导入远程HTTPS传输服务器根证书的吊销列表
    - 3.2.40 查询SSL证书资源信息
    - 3.2.41 生成CSR
    - 3.2.42 导出CSR
    - 3.2.43 导入服务器证书
    - 3.2.44 导入自定义证书
    - 3.2.45 导出NPU日志
    - 3.2.46 查询工作记录信息
    - 3.2.47 添加工作记录
    - 3.2.48 删除工作记录
    - 3.2.49 修改工作记录
    - 3.2.50 查询日志服务集合资源信息
    - 3.2.51 查询指定日志服务资源信息
    - 3.2.52 导出日志信息
    - 3.2.53 查询日志集合资源信息
    - 3.2.54 查询日志资源信息
    - 3.2.55 查询NIC集合资源
    - 3.2.56 查询指定NIC资源
    - 3.2.57 修改指定NIC资源
    - 3.2.58 查询SMS服务资源信息
    - 3.2.59 修改SMS服务资源信息
    - 3.2.60 查询DICE证书资源信息
    - 3.2.61 导出DICE CSR
    - 3.2.62 导入DICE证书
    - 3.2.63 导出DICE证书链
  - 3.3 Systems资源的操作
    - 3.3.1 查询系统集合资源信息
    - 3.3.2 查询指定系统资源信息
    - 3.3.3 修改指定系统资源属性
    - 3.3.4 清空网卡历史带宽占用率
    - 3.3.5 查询网络接口集合资源信息
    - 3.3.6 查询网络接口资源信息
    - 3.3.7 查询网络端口集合资源信息
    - 3.3.8 查询日志服务集合资源信息
    - 3.3.9 查询指定日志服务资源信息
    - 3.3.10 修改指定日志服务资源属性
    - 3.3.11 清空日志信息
    - 3.3.12 查询SEL日志
    - 3.3.13 收集SEL日志
    - 3.3.14 查询日志集合资源信息
    - 3.3.15 查询日志资源信息
    - 3.3.16 查询带内日志服务资源
    - 3.3.17 推送带内日志
    - 3.3.18 查询电子保单信息
    - 3.3.19 修改电子保单信息
  - 3.4 Chassis资源的操作
    - 3.4.1 查询机箱集合资源信息
    - 3.4.2 查询指定机箱资源信息
    - 3.4.3 更改U位标签信息
    - 3.4.4 修改机箱的三维尺寸
    - 3.4.5 导出U位标签批量配置模板
    - 3.4.6 导入U位标签批量配置文件
    - 3.4.7 修改机柜信息
    - 3.4.8 查询指定机箱散热资源信息
    - 3.4.9 修改指定机箱散热资源信息
    - 3.4.10 清空进风口历史温度数据
    - 3.4.11 查询指定机箱电源信息
    - 3.4.12 修改指定电源属性
    - 3.4.13 清空历史功率数据
    - 3.4.14 重新统计功率数据
    - 3.4.15 收集功率统计数据
    - 3.4.16 查询扩展板卡集合资源信息
    - 3.4.17 查询指定扩展板卡资源信息
    - 3.4.18 修改指定拓展板卡资源属性
    - 3.4.19 查询进风口历史温度资源信息
    - 3.4.20 查询历史功率资源信息
    - 3.4.21 查询门限传感器列表资源信息
    - 3.4.22 查询离散型传感器列表资源信息
    - 3.4.23 查询备电集合资源信息
    - 3.4.24 查询备电单个资源信息
    - 3.4.25 设置U位设备上下架
    - 3.4.26 查询交换集合资源信息
    - 3.4.27 查询指定交换资源信息
    - 3.4.28 查询交换端口集合资源信息
    - 3.4.29 查询指定交换端口资源信息
  - 3.5 SessionService资源的操作
    - 3.5.1 查询会话服务信息
    - 3.5.2 修改会话服务信息
    - 3.5.3 创建会话
    - 3.5.4 查询会话集合资源信息
    - 3.5.5 查询指定会话资源信息
    - 3.5.6 删除指定会话
    - 3.5.7 创建Web会话
    - 3.5.8 Web执行操作
    - 3.5.9 Web二次认证
    - 3.5.10 刷新Web会话活跃状态
  - 3.6 AccountService资源的操作
    - 3.6.1 查询用户服务信息
    - 3.6.2 修改用户服务信息
    - 3.6.3 查询用户集合资源信息
    - 3.6.4 查询指定用户资源信息
    - 3.6.5 创建新用户
    - 3.6.6 删除用户
    - 3.6.7 修改指定用户信息
    - 3.6.8 SSH公钥导入
    - 3.6.9 SSH公钥删除
    - 3.6.10 查询角色集合资源信息
    - 3.6.11 查询指定角色信息
    - 3.6.12 修改自定义角色权限
    - 3.6.13 查询Ldap服务资源
    - 3.6.14 修改Ldap功能开启使能
    - 3.6.15 查询Ldap域控制器集合信息
    - 3.6.16 查询具体域控制器的信息
    - 3.6.17 修改具体域控制器的信息
    - 3.6.18 具体域控制器Ldap证书的导入
    - 3.6.19 具体域控制器Ldap服务器证书吊销列表导入
    - 3.6.20 查询Kerberos服务资源
    - 3.6.21 修改Kerberos功能开启使能
    - 3.6.22 查询Kerberos域控制器集合信息
    - 3.6.23 查询具体Kerberos域控制器的信息
    - 3.6.24 修改具体Kerberos域控制器的信息
    - 3.6.25 具体Kerberos域控制器秘钥表的导入
    - 3.6.26 查询权限映射资源信息
  - 3.7 UpdateService资源的操作
    - 3.7.1 查询升级服务资源信息
    - 3.7.2 修改升级服务信息
    - 3.7.3 查询可升级固件集合资源信息
    - 3.7.4 查询指定可升级固件资源信息
    - 3.7.5 升级固件
    - 3.7.6 文件上传
  - 3.8 TaskService资源的操作
    - 3.8.1 查询任务服务资源信息
    - 3.8.2 查询任务集合资源信息
    - 3.8.3 查询指定任务资源信息
    - 3.8.4 查询指定Monitor信息
  - 3.9 EventService资源的操作
    - 3.9.1 查询事件服务资源
    - 3.9.2 修改事件服务资源
    - 3.9.3 模拟测试事件
    - 3.9.4 对未恢复的事件重新上报
    - 3.9.5 模拟精准告警
    - 3.9.6 查询事件订阅集合资源
    - 3.9.7 创建事件订阅资源
    - 3.9.8 查询事件订阅资源
    - 3.9.9 修改事件订阅资源
    - 3.9.10 删除事件订阅资源
    - 3.9.11 屏蔽系统事件上报
  - 3.10 DataAcquisitionService资源的操作
    - 3.10.1 查询数据采集服务资源
    - 3.10.2 修改数据采集服务开关状态
    - 3.10.3 导出数据表
    - 3.10.4 查询导出进度
    - 3.10.5 查询导出表
    - 3.10.6 清空“数据采集点信息表”
    - 3.10.7 查询清空进度
    - 3.10.8 查询数据表资源信息
    - 3.10.9 设置机柜数据采集项
    - 3.10.10 创建数据表筛选任务
    - 3.10.11 查询数据表筛选结果
  - 3.11 RackManagementService资源的操作
    - 3.11.1 查询已经发现设备的网络信息
    - 3.11.2 修改指定SN设备的网络信息
    - 3.11.3 查询机柜能效配置信息
    - 3.11.4 修改机柜能效配置信息
    - 3.11.5 查询机柜设备会话代理信息
    - 3.11.6 下发指定SN设备的Token
    - 3.11.7 设置机柜功耗封顶
    - 3.11.8 设置机柜周期预测功耗封顶
- 4 使用案例
  - 4.1 调试环境安装
  - 4.2 创建会话案例
    - 4.2.1 创建会话
  - 4.3 升级固件案例
    - 4.3.1 查询指定固件资源
    - 4.3.2 升级固件
    - 4.3.3 查询固件升级任务信息
    - 4.3.4 升级完成后查询升级后的固件信息
  - 4.4 导入BIOS、BMC和RAID控制器配置&设置BIOS案例
    - 4.4.1 导出BIOS、BMC和RAID控制器配置
    - 4.4.2 导入BIOS、BMC和RAID控制器配置
    - 4.4.3 查询导入任务信息
  - 4.5 证书生成和导入案例
    - 4.5.1 生成CSR证书
    - 4.5.2 查询证书生成任务信息
    - 4.5.3 查询证书信息
    - 4.5.4 导入服务器证书
  - 4.6 模拟精准告警
    - 4.6.1 模拟产生全部告警
    - 4.6.2 模拟产生部件类的全部告警
    - 4.6.3 模拟产生部件类的一条告警
    - 4.6.4 模拟产生部件类的某个部件的一条告警
    - 4.6.5 模拟恢复全部告警
    - 4.6.6 模拟恢复部件类的全部告警
    - 4.6.7 模拟恢复部件类的一条告警
    - 4.6.8 模拟恢复部件类的某个部件的一条告警
    - 4.6.9 停止所有模拟的告警
  - 4.7 数据采集服务下载附件案例
    - 4.7.1 生成csv附件
    - 4.7.2 查询csv附件生成进度
    - 4.7.3 下载csv附件
  - 4.8 文件上传案例
    - 4.8.1 客户端上传文件
- 5 附录
  - 5.1 查询ActionInfo信息
  - 5.2 Basic Auth鉴权方式
  - 5.3 筛选和分页显示（$skip, $top）

<!-- PDF 第 10 页 -->
华为 iRM
Redfish 接口说明 1 概述
1
概述
Redfish是一种基于HTTPs服务的管理标准，利用RESTful接口实现设备管理。每个
HTTPs操作都以UTF-8编码的JSON的形式，提交或返回一个资源。就像Web应用程序
向浏览器返回HTML一样，RESTful接口会通过同样的传输机制(HTTPS)，以JSON的形
式向客户端返回数据。
当前，整个互联网正逐渐向通用的新软件接口模式发展，Redfish无疑契合了这一趋
势。相比之前的技术，它们易于实施、易于使用而且提供了可扩展性优势。Redfish的
同一个数据模型既可以用于传统机架安装式服务器、刀片，也可以用于新型系统。此
优势源自于数据模型设计用来向客户端自我描述服务功能，而且从一开始便为设计灵
活性预留了足够空间。
本文档所有的描述针对的Redfish规范版本为“1.0.2”、Schema版本为“2016.1”。
资源操作
表1-1 Redfish接口支持的操作
操作 说明
GET资源URI 返回所请求的资源描述。
POST资源URI 创建新资源或执行指定资源的方法。
PATCH资源URI 修改当前资源属性。
DELETE资源URI 删除指定资源。
说明
POST请求提交到新资源所属的资源集合。向代表集合的资源提交POST请求相当于将请求提交到
该资源的Members属性。支持将成员添加到集合中的请求支持两种方式。例如，如果客户端在/
redfish/v1/EventService/Subscriptions的资源集合中添加一个新成员，它可以发送POST请求到/
redfish/v1/EventService/Subscriptions或/redfish/v1/EventService/Subscriptions/Members。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 1

<!-- PDF 第 11 页 -->
华为 iRM
Redfish 接口说明 1 概述
请求头
表1-2 请求头说明
请求头 说明
Content-Type 请求消息的格式，用于携带请求消息体的操作。
服务应接受Content-Type设置为application/json或
application/json;charset=utf-8。
建议客户端在请求中使用这些值，因为其他值可能导致错误。
Odata-Version OData版本。如果请求携带不支持的OData版本，服务应拒绝
此类请求。
如果服务收到的请求携带不支持的OData版本，应使用HTTP
412状态码拒绝该请求。
Origin 使能Web应用使用Redfish服务并防止CSRF攻击。
If-None-Match 如果资源的ETag与请求头中发送的ETag不匹配，则服务只返
回该资源。
如果该请求头中的ETag与资源的ETag匹配，则GET操作返回
HTTP 304状态码。
If-Match 为了确保客户端从已知状态更新资源，对于服务返回ETags的
资源的PATCH请求必须支持If-Match。
X-Auth-Token 对用户会话进行身份验证。
Token值与随机值不可区分。
如果服务支持此请求头，客户端可以在不建立会话的情况下访
问非安全资源。
Accept 与该客户端准备接受的媒体类型或类型的服务器通信。
服务应支持Accept消息头为application/json或application/
json;charset=utf-8的资源请求。
服务应支持Accept消息头为application/xml或application/
xml;charset=utf-8的元数据请求。
Authorization 用于基本认证。
在支持基本认证的系统中，客户端不需要此请求头就可以访问
非安全的资源。
响应头
表1-3 响应头说明
响应头 说明
OData-Version 描述响应消息中负载所遵守的OData协议版本号。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 2

<!-- PDF 第 12 页 -->
华为 iRM
Redfish 接口说明 1 概述
响应头 说明
Content-Type 用于描述消息体所使用的资源表达的媒体类型。
服务在返回JSON资源时,应指定Content-Type为application/
json。在返回XML的元数据时，应指定Content-Type为
application/xml。如果在请求的Accept头中所选的媒体类型中
指定，那么Content-Type后应加上;charset=utf-8。
Content-Length 消息体的大小。
一种使用Transfer-Encoding: chunked，不使用Content-
Length来表示消息体大小的方法。
如果服务不支持Transfer-Encoding需要使用Content-
Length，则服务应返回状态码411。
ETag 资源的特定版本的标识符，通常是消息摘要。在对
ManagerAccount资源的GET请求的响应中应包含ETag头。
Link 按照Link头的子句中的描述返回Link头。
Cache-Control 应支持并指明响应是否可以或不能缓存。
Allow 应返回405（方法不允许）响应以指示请求URL的有效方法。
应以任何GET或HEAD操作返回，以指示该资源允许的其他操
作。
返回状态码
表1-4 状态码说明
状态码 说明
200 请求成功。
201 资源成功创建。
202 创建任务执行成功。
204 请求成功，但响应消息体中不返回内容。
301 请求的资源归属于不同的URI中。
302 请求的资源暂时归属于不同的URI中。
304 服务执行了允许访问的条件GET请求，但资源内容没有改变。
400 请求非法，客户端侧发生错误并返回错误消息。
401 无效的用户请求。
403 服务端拒绝请求。
404 访问请求资源不存在。
405 不支持的操作。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 3

<!-- PDF 第 13 页 -->
华为 iRM
Redfish 接口说明 1 概述
状态码 说明
406 请求中指定了Accept头，该请求所标识的资源不能生成与
Accept头中包含的某一媒体类型相对应的资源表达。
409 请求资源的状态之间存在冲突。
410 请求的资源对服务不可用，没有转发地址。这种条件被认为是
永久的。具有超链接编辑能力的客户端应该在用户批准后删除
客户端请求中对URI的引用。如果服务不知道或者没有确定的
设施，无论该条件是否永久，都会使用状态代码404（未找
到）。除非另有说明，此响应是可缓存的。
411 请求没有使用Content-Length头（可能是使用Transfer-
Encoding: chunked）来指定其内容的长度。寻址的资源需要
Content-Length头。
412 先决条件（如OData-Version、If-Match）检查失败。
415 请求为不支持的消息体指定了Content-Type。
500 服务端内部错误。
501 所请求的功能当前尚未实现。
503 由于服务暂时超载或维护，服务目前无法处理请求。服务可能
使用该响应来指示请求URI是有效的，但服务正在对资源进行
初始化或其他维护。服务也可以使用该响应来指示服务本身正
在进行维护，例如服务重新启动后正在完成初始化。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 4

<!-- PDF 第 14 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
2
Redfish 资源树
适用于华为服务器的Redfish资源、各资源允许的操作如表1 Redfish资源树所示。
表2-1 Redfish资源树
URL 允许操作 适用的产品
公共固定资源
/redfish GET ● 机架服务器、Atlas 800 AI服
务器（型号3010）
/redfish/v1/$metadata
● 高密度服务器
/redfish/v1/
● 刀片服务器
JSONSchemas
● TaiShan服务器、Atlas 800
/redfish/v1/Registries AI服务器（型号3000）
● Atlas服务器（G2500、
/redfish/v1/Registries/
G560、G530 V5、G560
registries_id
V5）
/redfish/v1/odata ● KunLun关键业务服务器
（9008 V5）
/redfish/v1 GET/PATCH
● TCE (TCE8040/TCE8080)
● 边缘服务器
Managers资源
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 5

<!-- PDF 第 15 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers GET ● 机架服务器、Atlas 800 AI服
务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器（RH8100 V3的
managers_id/ 主节点）
Actions/Oem/Huawei/
● KunLun关键业务服务器
Manager.SetFusionPartiti
（9008 V5的主节点）
on
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
managers_id/ 务器（型号3010）
Actions/Oem/Huawei/
● 高密度服务器
Manager.DeleteLanguag
● 刀片服务器
e
● TaiShan服务器、Atlas 800
/redfish/v1/Managers/
AI服务器（型号3000）
managers_id/
● Atlas服务器（G2500、
Actions/Oem/Huawei/
G560、G530 V5、G560
Manager.RestoreFactory
V5）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 6

<!-- PDF 第 16 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ ● KunLun关键业务服务器
managers_id/ （9008 V5）
Actions/Oem/Huawei/
● TCE (TCE8040/TCE8080)
Manager.Dump
● 边缘服务器
/redfish/v1/Managers/
managers_id/
Actions/Oem/Huawei/
Manager.ImportConfigur
ation
/redfish/v1/Managers/
managers_id/
Actions/Oem/Huawei/
Manager.ExportConfigur
ation
/redfish/v1/Managers/
managers_id/
Actions/Oem/Huawei/
Manager.PowerOnPermit
/redfish/v1/Managers/
managers_id/
Actions/Oem/Huawei/
Manager.GeneralDownlo
ad
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/Actions/ 务器（型号3010）
Manager.Reset
● 高密度服务器
/redfish/v1/Managers/ ● 刀片服务器
manager_id/Actions/
● TaiShan服务器、Atlas 800
Manager.RollBack
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 7

<!-- PDF 第 17 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
EthernetInterfaces
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
EthernetInterfaces/
● 高密度服务器
ethernetinterface_id
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET ● 机架服务器、Atlas 800 AI服
manager_id/NICs 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 8

<!-- PDF 第 18 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/NICs/nic_id 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
NetworkProtocol
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET ● 机架服务器、Atlas 800 AI服
manager_id/LogServices 务器（型号3010）
● 高密度服务器
/redfish/v1/Managers/
manager_id/ ● 刀片服务器
LogServices/
● TaiShan服务器、Atlas 800
logservices_id
AI服务器（型号3000）
/redfish/v1/Managers/ ● Atlas服务器（G2500、
manager_id/ G560、G530 V5、G560
LogServices/ V5）
logservices_id/Entries ● KunLun关键业务服务器
（9008 V5）
/redfish/v1/Managers/
manager_id/ ● TCE (TCE8040/TCE8080)
LogServices/ ● 边缘服务器
logservices_id/Entries/
Entries_id
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 9

<!-- PDF 第 19 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
managers_id/ 务器（型号3010）
LogServices/
● 高密度服务器
logservice_id/
Actions/Oem/Huawei/ ● 刀片服务器
LogService.ExportLog ● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SecurityService
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器（V5）、Atlas
manager_id/ 800 AI服务器（型号3010）
SecurityService/Actions/
● 高密度服务器（V5）
SecurityService.UpdateM
● 刀片服务器（V5）
asterKey
● TaiShan服务器、Atlas 800
/redfish/v1/Managers/
AI服务器（型号3000）
manager_id/
● Atlas服务器（V5）
SecurityService/Actions/
SecurityService.ImportRe ● KunLun关键业务服务器
moteHttpsServerRootCA （9008 V5）
● TCE (TCE8040/TCE8080)
/redfish/v1/Managers/
● 边缘服务器
manager_id/
SecurityService/Actions/
SecurityService.DeleteRe
moteHttpsServerRootCA
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 10

<!-- PDF 第 20 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/
manager_id/
SecurityService/Actions/
SecurityService.ImportRe
moteHttpsServerCrl
/redfish/v1/Managers/ GET/POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SecurityService/HttpsCert
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SecurityService/
● 高密度服务器
HttpsCert/Actions/
● 刀片服务器
HttpsCert.GenerateCSR
● TaiShan服务器、Atlas 800
/redfish/v1/Managers/
AI服务器（型号3000）
manager_id/
● Atlas服务器（G2500、
SecurityService/
G560、G530 V5、G560
HttpsCert/Actions/
V5）
HttpsCert.ExportCSR
● KunLun关键业务服务器
/redfish/v1/Managers/ （9008 V5）
manager_id/
● TCE (TCE8040/TCE8080)
SecurityService/
● 边缘服务器
HttpsCert/Actions/
HttpsCert.ImportServerC
ertificate
/redfish/v1/Managers/
manager_id/
SecurityService/
HttpsCert/Actions/
HttpsCert.ImportCustom
Certificate
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 11

<!-- PDF 第 21 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
VirtualMedia
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
VirtualMedia/CD
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
VirtualMedia/CD/Oem/
● 高密度服务器
Huawei/Actions/
VirtualMedia.VmmContr ● 刀片服务器
ol ● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 12

<!-- PDF 第 22 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
VirtualMedia/USBStick
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/SnmpService 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SnmpService/Actions/
● 高密度服务器
SnmpService.ConfigSnmp
V3PrivPasswd ● 刀片服务器
● TaiShan服务器、Atlas 800
/redfish/v1/Managers/
AI服务器（型号3000）
manager_id/
SnmpService/Actions/ ● Atlas服务器（G2500、
SnmpService.SubmitTestE G560、G530 V5、G560
vent V5）
● KunLun关键业务服务器
（9008 V5）
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 13

<!-- PDF 第 23 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET/PATCH ● 机架服务器（V5）
manager_id/LldpService
● KunLun关键业务服务器
（9008 V5 Base）
● TaiShan服务器（TaiShan
2280 V2、TaiShan 5280
V2）
● 边缘服务器
说明
iBMC V2 383以上至550以下版本仅
支持2288H V5服务器，iBMC V2
550及以上版本支持以上四种系列
服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器（V5）
manager_id/
● 高密度服务器（V5）
EnergySavingService
● 刀片服务器（V5）
● Atlas服务器（G530 V5、
G560 V5）
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/KvmService 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/KvmService/ 务器（型号3010）
Actions/
● 高密度服务器
KvmService.SetKvmKey
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 14

<!-- PDF 第 24 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ ● 边缘服务器
manager_id/KvmService/
Actions/
KvmService.ExportKvmSt
artupFile
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
DiagnosticService
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
DiagnosticService/
● 高密度服务器
WorkRecord
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
DiagnosticService/
● 高密度服务器
WorkRecord/Actions/
● 刀片服务器
WorkRecord.AddRecord
● TaiShan服务器、Atlas 800
/redfish/v1/Managers/
AI服务器（型号3000）
manager_id/
● Atlas服务器（G2500、
DiagnosticService/
G560、G530 V5、G560
WorkRecord/Actions/
V5）
WorkRecord.DeleteRecor
d
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 15

<!-- PDF 第 25 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ ● KunLun关键业务服务器
manager_id/ （9008 V5）
DiagnosticService/
● TCE (TCE8040/TCE8080)
WorkRecord/Actions/
● 边缘服务器
WorkRecord.ModifyRecor
d
/redfish/v1/Managers/
manager_id/
DiagnosticService/
DiagnosticService.StopVi
deoPlayback
/redfish/v1/Managers/
manager_id/
DiagnosticService/
Actions/
DiagnosticService.Export
Video
/redfish/v1/Managers/
manager_id/
DiagnosticService/
Actions/
DiagnosticService.Export
VideoPlaybackStartupFile
/redfish/v1/Managers/
manager_id/
DiagnosticService/
Actions/
DiagnosticService.Captur
eScreenShot
/redfish/v1/Managers/
manager_id/
DiagnosticService/
Actions/
DiagnosticService.Delete
ScreenShot
/redfish/v1/Managers/
manager_id/
DiagnosticService/
Actions/
DiagnosticService.Export
BlackBox
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 16

<!-- PDF 第 26 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/
manager_id/
DiagnosticService/
Actions/
DiagnosticService.Export
SerialPortData
/redfish/v1/Managers/ POST Atlas 800 AI服务器（型号
manager_id/ 9000、9010）
DiagnosticService/
Actions/
DiagnosticService.Export
NPULog
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/SmsService 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/NtpService 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 17

<!-- PDF 第 27 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/NtpService/ 务器（型号3010）
Actions/
● 高密度服务器
NtpService.ImportNtpKey
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/SmtpService 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SmtpService/
● 高密度服务器
SmtpService.SubmitTestE
vent ● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 18

<!-- PDF 第 28 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SyslogService
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器、Atlas 800 AI服
manager_id/ 务器（型号3010）
SyslogService/Actions/
● 高密度服务器
SyslogService.ImportRoot
Certificate ● 刀片服务器
● TaiShan服务器、Atlas 800
/redfish/v1/Managers/
AI服务器（型号3000）
manager_id/
SyslogService/Actions/ ● Atlas服务器（G2500、
SyslogService.ImportClie G560、G530 V5、G560
ntCertificate V5）
/redfish/v1/Managers/ ● KunLun关键业务服务器
manager_id/ （9008 V5）
SyslogService/Actions/
● TCE (TCE8040/TCE8080)
SyslogService.SubmitTest
Event ● 边缘服务器
/redfish/v1/Managers/
manager_id/
SyslogService/Actions/
SyslogService.ImportCrl
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 19

<!-- PDF 第 29 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET/PATCH ● 机架服务器、Atlas 800 AI服
manager_id/VncService 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● 边缘服务器
/redfish/v1/Managers/ GET/PATCH ● 机架服务器（V5）、Atlas
manager_id/SpService 800 AI服务器（型号3010）
● 高密度服务器（V5）
● 刀片服务器（V5）
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ POST ● 机架服务器（V5）、Atlas
manager_id/SpService/ 800 AI服务器（型号3010）
Actions/
● 高密度服务器（V5）
SPService.DeleteFile
● 刀片服务器（V5）
/redfish/v1/Managers/
● TaiShan服务器、Atlas 800
manager_id/SpService/
AI服务器（型号3000）
Actions/
● Atlas服务器（V5）
SPService.ExportSPRAIDC
onfigurations ● KunLun关键业务服务器
（9008 V5）
/redfish/v1/Managers/
● TCE (TCE8040/TCE8080)
manager_id/SpService/
● 边缘服务器
Actions/
SPService.UpdateSchema
Files
/redfish/v1/Managers/ GET ● 机架服务器（V5）、Atlas
manager_id/SpService/ 800 AI服务器（型号3010）
SPRAIDCurrentConfigura
● 高密度服务器（V5）
tions
● 刀片服务器（V5）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 20

<!-- PDF 第 30 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ ● TaiShan服务器、Atlas 800
manager_id/SpService/ AI服务器（型号3000）
SPRAIDCurrentConfigura
● Atlas服务器（V5）
tions/raidid
● KunLun关键业务服务器
/redfish/v1/Managers/ （9008 V5）
manager_id/SpService/
● TCE (TCE8040/TCE8080)
DeviceInfo
● 边缘服务器
/redfish/v1/Managers/ GET ● 机架服务器（V5）、Atlas
manager_id/SpService/ 800 AI服务器（型号3010）
SPResult
● 高密度服务器（V5）
/redfish/v1/Managers/ ● 刀片服务器（V5）
manager_id/SpService/
● TaiShan服务器、Atlas 800
SPResult/resultid
AI服务器（型号3000）
/redfish/v1/Managers/
● Atlas服务器（V5）
manager_id/SpService/
SPCfg ● KunLun关键业务服务器
（9008 V5）
/redfish/v1/Managers/
● TCE (TCE8040/TCE8080)
manager_id/SpService/
SPCfg/cfg_id ● 边缘服务器
/redfish/v1/Managers/
manager_id/SpService/
SPFWUpdate
/redfish/v1/Managers/
manager_id/SpService/
SPFWUpdate/updetaid
/redfish/v1/Managers/ POST ● 机架服务器（V5）、Atlas
manager_id/SpService/ 800 AI服务器（型号3010）
SPFWUpdate/updetaid/
● 高密度服务器（V5）
Actions/
SPFWUpdate.SimpleUpd ● 刀片服务器（V5）
ate ● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET/POST ● 机架服务器（V5）、Atlas
manager_id/SpService/ 800 AI服务器（型号3010）
SPRAID
● 高密度服务器（V5）
● 刀片服务器（V5）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 21

<!-- PDF 第 31 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ ● TaiShan服务器、Atlas 800
manager_id/SpService/ AI服务器（型号3000）
SPOSInstallPara
● Atlas服务器（V5）
/redfish/v1/Managers/ ● KunLun关键业务服务器
manager_id/SPService/ （9008 V5）
SPDiagnose
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET ● 机架服务器（V5）、Atlas
manager_id/SpService/ 800 AI服务器（型号3010）
SPRAID/raidid
● 高密度服务器（V5）
/redfish/v1/Managers/ ● 刀片服务器（V5）
manager_id/SpService/
● TaiShan服务器、Atlas 800
SPOSInstallPara/osid
AI服务器（型号3000）
● Atlas服务器（V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Managers/ GET ● 机架服务器（V5）、Atlas
manager_id/ 800 AI服务器（型号3010）
LicenseService
● 高密度服务器（V5）
/redfish/v1/Managers/ POST
● 刀片服务器（V5）
manager_id/
● TaiShan服务器、 Atlas 800
LicenseService/Actions/
AI服务器（型号3000）
LicenseService.InstallLice
nse ● Atlas服务器（V5）
/redfish/v1/Managers/ ● KunLun关键业务服务器
manager_id/ （9008 V5）
LicenseService/Actions/
● TCE (TCE8040/TCE8080)
LicenseService.ExportLice
nse ● 边缘服务器
/redfish/v1/Managers/
manager_id/
LicenseService/Actions/
LicenseService.RevokeLic
ense
/redfish/v1/Managers/
manager_id/
LicenseService/Actions/
LicenseService.DeleteLice
nse
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 22

<!-- PDF 第 32 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Managers/ GET/PATCH ● 机架服务器（V5）、Atlas
manager_id/FDMService 800 AI服务器（型号3010）
● 高密度服务器（V5）
/redfish/v1/Managers/ GET
manager_id/FDMService/ ● 刀片服务器（V5）
alias_id/EventReports
● 边缘服务器
/redfish/v1/Managers/ POST
manager_id/FDMService/
Actions/
FDMService.ReGenerate
/redfish/v1/Managers/
manager_id/FDMService/
Actions/
FDMService.RemoveAlar
m
/redfish/v1/Managers/ GET/PATCH ● 机架服务器（2488H V6、
manager_id/ 2288H V6、1288H V6）
USBMgmtService
● TaiShan服务器（TaiShan
200 (Model 2280)(VE)）
/redfish/v1/Managers/ GET/PATCH 机架服务器（2288H V6、
manager_id/ 1288H V6）
WirelessService
Systems资源
/redfish/v1/Systems GET ● 机架服务器、Atlas 800 AI服
务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 23

<!-- PDF 第 33 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Systems/ GET/PATCH ● 机架服务器、Atlas 800 AI服
system_id 务器（型号3010）
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ POST ● 机架服务器、Atlas 800 AI服
system_id/Actions/ 务器（型号3010）
ComputerSystem.Reset
● 高密度服务器
/redfish/v1/Systems/ ● 刀片服务器
system_id/Actions/Oem/
● TaiShan服务器、Atlas 800
Huawei/
AI服务器（型号3000）
ComputerSystem.FruCon
● Atlas服务器（G2500、
trol
G560、G530 V5、G560
/redfish/v1/Systems/ V5）
system_id/Actions/Oem/ ● KunLun关键业务服务器
Huawei/ （9008 V5）
ComputerSystem.ClearN
● TCE (TCE8040/TCE8080)
etworkHistoryUsageRate
● 边缘服务器
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
EthernetInterfaces
● 高密度服务器
/redfish/v1/Systems/ ● 刀片服务器
system_id/
● TaiShan服务器、Atlas 800
EthernetInterfaces/
AI服务器（型号3000）
ethernetinterface_id
● Atlas服务器（G2500、
/redfish/v1/Systems/ POST G560、G530 V5、G560
system_id/ V5）
EthernetInterfaces/
● KunLun关键业务服务器
ethernetinterface_id/
（9008 V5）
Actions/Oem/Huawei/
● TCE (TCE8040/TCE8080)
EthernetInterface.Config
ure ● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 24

<!-- PDF 第 34 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Systems/ GET
● Atlas服务器（G2500、
system_id/
G560、G530 V5、G560
NetworkBondings
V5）
/redfish/v1/Systems/ GET/DELETE ● TCE (TCE8040/TCE8080)
system_id/
NetworkBondings/
bond_id
/redfish/v1/Systems/ POST
system_id/
NetworkBondings
/redfish/v1/Systems/
system_id/
NetworkBondings/
bond_id/Actions/
NetworkBonding.Configu
re
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
NetworkBridge/bridge
● 高密度服务器
_id
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
InfiniBandInterfaces
● 高密度服务器
/redfish/v1/Systems/ ● 刀片服务器
system_id/
● TaiShan服务器、Atlas 800
InfiniBandInterfaces/ib_id
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 25

<!-- PDF 第 35 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
EthernetInterfaces/
● 高密度服务器
ethernetinterface_id/
● 刀片服务器
VLANs
● TaiShan服务器、Atlas 800
/redfish/v1/Systems/ GET/DELETE
AI服务器（型号3000）
system_id/
● Atlas服务器（G2500、
EthernetInterfaces/
G560、G530 V5、G560
ethernetinterface_id/
V5）
VLANs/valn_id
● KunLun关键业务服务器
/redfish/v1/Systems/ POST （9008 V5）
system_id/
● TCE (TCE8040/TCE8080)
EthernetInterfaces/
● 边缘服务器
ethernetinterface_id/
VLANs/vlan_id/
Actions/Oem/Huawei/
VLanNetworkInterface.C
onfigure
/redfish/v1/Systems/
system_id/
EthernetInterfaces/
ethernetinterface_id/
VLANs
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/MemoryView 务器（型号3010）
● 高密度服务器
/redfish/v1/Systems/
system_id/Memory ● 刀片服务器
● TaiShan服务器、Atlas 800
/redfish/v1/Systems/
AI服务器（型号3000）
system_id/Memory/
memory_id ● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/Storages 务器（型号3010）
● 高密度服务器
/redfish/v1/Systems/ GET
system_id/Storages/ ● 刀片服务器
SDStorage
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 26

<!-- PDF 第 36 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Systems/ GET/PATCH ● Atlas服务器（G2500、
system_id/Storages/ G560、G530 V5、G560
storage_id V5）
● KunLun关键业务服务器
/redfish/v1/Systems/ POST
（9008 V5）
system_id/Storages/
storage_id/Actions/Oem/ ● TCE (TCE8040/TCE8080)
Huawei/ ● 边缘服务器
Storage.RestoreStorageC
ontrollerDefaultSettings
/redfish/v1/Systems/ GET/POST
system_id/Storages/
storage_id/Volumes
/redfish/v1/Systems/ GET/PATCH/Delete
system_id/Storages/
storage_id/Volumes/
volume_id
/redfish/v1/Systems/ GET ● 机架服务器（V5）、Atlas
system_id/Bios 800 AI服务器（型号3010）
● 高密度服务器（V5）
/redfish/v1/Systems/ GET/PATCH
system_id/Bios/Settings ● 刀片服务器（V5）
● TaiShan服务器（V2）、
/redfish/v1/Systems/ POST
Atlas 800 AI服务器（型号
system_id/Bios/Actions/
3000）
Bios.ResetBios
● Atlas服务器（V5）
/redfish/v1/Systems/
● KunLun关键业务服务器
system_id/Bios/Settings/
（9008 V5）
Actions/Oem/Huawei/
Settings.Revoke ● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ProcessorView 务器（型号3010）
● 高密度服务器
/redfish/v1/Systems/
system_id/Processors ● 刀片服务器
● TaiShan服务器、Atlas 800
/redfish/v1/Systems/ GET/PATCH
AI服务器（型号3000）
system_id/Processors/
cpu_id ● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 27

<!-- PDF 第 37 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
NetworkInterfaces
● 高密度服务器
/redfish/v1/Systems/ ● 刀片服务器
system_id/
● TaiShan服务器、Atlas 800
NetworkInterfaces/
AI服务器（型号3000）
interfaces_id
● Atlas服务器（G2500、
/redfish/v1/Systems/ G560、G530 V5、G560
system_id/ V5）
NetworkInterfaces/ ● KunLun关键业务服务器
interfaces_id/ （9008 V5）
NetworkPorts
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/LogServices 务器（型号3010）
● 高密度服务器
/redfish/v1/Systems/
system_id/LogServices/ ● 刀片服务器
Log_id/Entries
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
/redfish/v1/Systems/
system_id/LogServices/ ● Atlas服务器（G2500、
LogService_id/Entries/ G560、G530 V5、G560
Entries_id V5）
● KunLun关键业务服务器
/redfish/v1/Systems/ GET/PATCH
（9008 V5）
system_id/LogServices/
log_id ● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ POST
system_id/LogServices/
LogService_id/Actions/
LogService.ClearLog
/redfish/v1/Systems/
system_id/LogServices/
LogService_id/
Actions/Oem/Huawei/
LogService.QuerySelLogE
ntries
/redfish/v1/Systems/
systems_id/LogServices/
LogService_id/
Actions/Oem/Huawei/
LogService.CollectSel
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 28

<!-- PDF 第 38 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Systems/ GET ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
ProcessorsHistoryUsageR
● 高密度服务器
ate
● 刀片服务器
/redfish/v1/Systems/
● TaiShan服务器、Atlas 800
system_id/
AI服务器（型号3000）
MemoryHistoryUsageRat
● Atlas服务器（G2500、
e
G560、G530 V5、G560
/redfish/v1/Systems/ V5）
system_id/ ● KunLun关键业务服务器
NetworkHistoryUsageRat （9008 V5）
e
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Systems/ GET/PATCH ● 机架服务器、Atlas 800 AI服
system_id/ 务器（型号3010）
DigitalWarranty
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
Chassis资源
/redfish/v1/Chassis GET ● 机架服务器、Atlas 800 AI服
务器（型号3010）
/redfish/v1/Chassis/ GET/PATCH
● 高密度服务器
chassis_id
● 刀片服务器
/redfish/v1/Chassis/ POST
● TaiShan服务器、Atlas 800
Chassis_id/Oem/Huawei/
AI服务器（型号3000）
Actions/
Chassis.ControlIndicatorL ● Atlas服务器（G2500、
ED G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 29

<!-- PDF 第 39 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Chassis/ GET/PATCH ● 机架服务器、Atlas 800 AI服
chassis_id/Thermal 务器（型号3010）
● 高密度服务器
/redfish/v1/Chassis/ POST
system_id/ ● 刀片服务器
Thermal/Oem/Huawei/
● TaiShan服务器、Atlas 800
Actions/
AI服务器（型号3000）
Thermal.ClearInletHistor
yTemperature ● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Chassis/ GET/PATCH ● 机架服务器、Atlas 800 AI服
chassis_id/Power 务器（型号3010）
/redfish/v1/Chassis/ POST ● 高密度服务器
system_id/Power/Oem/ ● 刀片服务器
Huawei/Actions/
● TaiShan服务器、Atlas 800
Power.ResetHistoryData
AI服务器（型号3000）
/redfish/v1/Chassis/
● Atlas服务器（G2500、
system_id/Power/Oem/
G560、G530 V5、G560
Huawei/Actions/
V5）
Power.ResetStatistics
● KunLun关键业务服务器
/redfish/v1/Chassis/ （9008 V5）
chassis_id/power/Oem/
● TCE (TCE8040/TCE8080)
Huawei/Actions/
Power.CollectHistoryData ● 边缘服务器
/redfish/v1/Chassis/ GET ● 机架服务器、Atlas 800 AI服
chassis_id/ 务器（型号3010）
NetworkAdapters
● 高密度服务器
/redfish/v1/Chassis/ ● 刀片服务器
chassis_id/
● TaiShan服务器、Atlas 800
NetworkAdapters/
AI服务器（型号3000）
NetworkAdapters_id/
● Atlas服务器（G2500、
NetworkPorts
G560、G530 V5、G560
/redfish/v1/Chassis/ V5）
chassis_id/
● KunLun关键业务服务器
NetworkAdapters/
（9008 V5）
NetworkAdapters_id/
● TCE (TCE8040/TCE8080)
NetworkPorts/
NetworkPorts_id ● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 30

<!-- PDF 第 40 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Chassis/
chassis_id/
NetworkAdapters/
NetworkAdapters_id/
NetworkPorts/
NetworkPorts_id/
OpticalModule
/redfish/v1/Chassis/ GET/PATCH
chassis_id/
NetworkAdapters/
NetworkAdapters_id
/redfish/v1/Chassis/ GET ● 机架服务器、Atlas 800 AI服
chassis_id/Drives 务器（型号3010）
● 高密度服务器
/redfish/v1/Chassis/ GET/PATCH
chassis_id/Drives/ ● 刀片服务器
Drives_id
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
/redfish/v1/Chassis/ POST
chassis_id/Drives/ ● Atlas服务器（G2500、
drives_id/Actions/Oem/ G560、G530 V5、G560
Huawei/ V5）
Drive.CryptoErase ● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Chassis/ GET ● 机架服务器、Atlas 800 AI服
chassis_id/Boards 务器（型号3010）
/redfish/v1/Chassis/ ● 高密度服务器
chassis_id/Boards/
● 刀片服务器
Boards_id
● TaiShan服务器、Atlas 800
/redfish/v1/Chassis/ AI服务器（型号3000）
chassis_id/PCIeDevices
● Atlas服务器（G2500、
/redfish/v1/Chassis/ G560、G530 V5、G560
chassis_id/PCIeDevices/ V5）
PCIeDevices_id
● KunLun关键业务服务器
（9008 V5）
redfish/v1/Chassis/
chassis_id/PCIeDevices/ ● TCE (TCE8040/TCE8080)
pciedevices_id/Functions/
● 边缘服务器
functions_id
/redfish/v1/Chassis/ GET ● 机架服务器、Atlas 800 AI服
chassis_id/Thermal/ 务器（型号3010）
InletHistoryTemperature
● 高密度服务器
● 刀片服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 31

<!-- PDF 第 41 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Chassis/ ● TaiShan服务器、Atlas 800
chassis_id/Power/ AI服务器（型号3000）
PowerHistoryData
● Atlas服务器（G2500、
G560、G530 V5、G560
/redfish/v1/Chassis/
V5）
chassis_id/
ThresholdSensors ● KunLun关键业务服务器
（9008 V5）
/redfish/v1/Chassis/
● TCE (TCE8040/TCE8080)
chassis_id/
DiscreteSensors ● 边缘服务器
/redfish/v1/Chassis/ POST FusionPod服务器（RM210）
chassis_id/
SetDeviceInstalledStatus
SessionService资源
/redfish/v1/ GET/PATCH ● 机架服务器、Atlas 800 AI服
SessionService 务器（型号3010）
● 高密度服务器
/redfish/v1/ GET/POST/PATCH/
SessionService/Sessions DELETE ● 刀片服务器
● TaiShan服务器、Atlas 800
/redfish/v1/ GET/DELETE/POST
AI服务器（型号3000）
SessionService/Sessions/
session_id ● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
AccountService资源
/redfish/v1/ GET/PATCH/POST ● 机架服务器、Atlas 800 AI服
AccountService 务器（型号3010）
● 高密度服务器
/redfish/v1/ GET/POST
AccountService/Accounts ● 刀片服务器
● TaiShan服务器、Atlas 800
/redfish/v1/ GET/PATCH/
AI服务器（型号3000）
AccountService/ DELETE
Accounts/account_id ● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 32

<!-- PDF 第 42 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/ POST ● 机架服务器、Atlas 800 AI服
AccountService/Oem/ 务器（型号3010）
Huawei/Actions/
● 高密度服务器
AccountService.ImportRo
● 刀片服务器
otCertificate
● TaiShan服务器、Atlas 800
/redfish/v1/
AI服务器（型号3000）
AccountService/Oem/
● Atlas服务器（G2500、
Huawei/Actions/
G560、G530 V5、G560
AccountService.DeleteRo
V5）
otCertificate
● KunLun关键业务服务器
/redfish/v1/
（9008 V5）
AccountService/Oem/
● TCE (TCE8040/TCE8080)
Huawei/Actions/
AccountService.ImportCrl ● 边缘服务器
/redfish/v1/
AccountService/
Accounts/
account_id/Oem/
Huawei/Actions/
Account.ImportMutualAu
thClientCert
/redfish/v1/
AccountService/
Accounts/
account_id/Oem/
Huawei/Actions/
Account.DeleteMutualAu
thClientCert
/redfish/v1/
AccountService/
Accounts/
account_id/Oem/
Huawei/Actions/
Account.ImportSSHPublic
Key
/redfish/v1/
AccountService/
Accounts/
account_id/Oem/
Huawei/Actions/
Account.DeleteSSHPublic
Key
/redfish/v1/ GET ● 机架服务器、Atlas 800 AI服
AccountService/Roles 务器（型号3010）
● 高密度服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 33

<!-- PDF 第 43 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/ GET/PATCH ● 刀片服务器
AccountService/Roles/
● TaiShan服务器、Atlas 800
role_id
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/ GET/PATCH ● 机架服务器、Atlas 800 AI服
AccountService/ 务器（型号3010）
LdapService
● 高密度服务器
/redfish/v1/ GET ● 刀片服务器
AccountService/
● TaiShan服务器、Atlas 800
LdapService/
AI服务器（型号3000）
LdapControllers
● Atlas服务器（G2500、
/redfish/v1/ GET/PATCH G560、G530 V5、G560
AccountService/ V5）
LdapService/ ● KunLun关键业务服务器
LdapControllers/ （9008 V5）
member_id
● TCE (TCE8040/TCE8080)
/redfish/v1/ POST ● 边缘服务器
AccountService/
LdapService/
LdapControllers/
member_id/Actions/
HwLdapController.Import
Cert
/redfish/v1/
AccountService/
LdapService/
LdapControllers/
member_id/Actions/
LdapController.ImportCrl
/redfish/v1/ GET/PATCH ● 机架服务器、Atlas 800 AI服
AccountService/ 务器（型号3010）
KerberosService
● 高密度服务器
/redfish/v1/ GET ● 刀片服务器
AccountService/
● TaiShan服务器、Atlas 800
KerberosService/
AI服务器（型号3000）
KerberosControllers
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 34

<!-- PDF 第 44 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/ GET/PATCH ● Atlas服务器（G2500、
AccountService/ G560、G530 V5、G560
KerberosService/ V5）
KerberosControllers/
● KunLun关键业务服务器
member_id
（9008 V5）
/redfish/v1/ POST ● TCE (TCE8040/TCE8080)
AccountService/ ● 边缘服务器
KerberosService/
KerberosControllers/
member_id/Actions/
HwKerberosController.Im
portKeyTable
/redfish/v1/ GET ● 机架服务器、Atlas 800 AI服
AccountService/ 务器（型号3010）
Accounts/PrivilegeMap
● 高密度服务器
● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
UpdateService资源
/redfish/v1/ GET ● 机架服务器、Atlas 800 AI服
UpdateService 务器（型号3010）
● 高密度服务器
/redfish/v1/
UpdateService/ ● 刀片服务器
FirmwareInventory
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
/redfish/v1/
UpdateService/ ● Atlas服务器（G2500、
FirmwareInventory/softid G560、G530 V5、G560
V5）
/redfish/v1/ POST
● KunLun关键业务服务器
UpdateService/Actions/
（9008 V5）
UpdateService.SimpleUp
date ● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/
UpdateService/
FirmwareInventory
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 35

<!-- PDF 第 45 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
TaskService资源
/redfish/v1/TaskService GET ● 机架服务器、Atlas 800 AI服
务器（型号3010）
/redfish/v1/TaskService/
● 高密度服务器
Tasks
● 刀片服务器
/redfish/v1/TaskService/
● TaiShan服务器、Atlas 800
Tasks/taskid
AI服务器（型号3000）
/redfish/v1/TaskService/ ● Atlas服务器（G2500、
Tasks/task_id/Monitor G560、G530 V5、G560
V5）
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
EventService资源
/redfish/v1/EventService GET/PATCH ● 机架服务器、Atlas 800 AI服
务器（型号3010）
/redfish/v1/EventService/ POST
● 高密度服务器
Actions/
EventService.SubmitTestE ● 刀片服务器
vent
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
/redfish/v1/EventService/
Actions/Oem/Huawei/ ● Atlas服务器（G2500、
EventService.Rearm G560、G530 V5、G560
V5）
/redfish/v1/EventService/
● KunLun关键业务服务器
Actions/Oem/Huawei/
（9008 V5）
EventService.MockPrecise
Alarm ● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/EventService/
Actions/Oem/Huawei/
EventService.ShieldSyste
mAlert
/redfish/v1/EventService/ GET/POST
Subscriptions
/redfish/v1/EventService/ GET/PATCH/
Subscriptions/ DELETE
subscription_id
Sms资源
/redfish/v1/Sms/1/ GET ● 机架服务器、Atlas 800 AI服
UpdateService 务器（型号3010）
● 高密度服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 36

<!-- PDF 第 46 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Sms/1/ ● 刀片服务器
UpdateService/Progress
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
/redfish/v1/Sms/1/
UpdateService/ ● Atlas服务器（G2500、
SoftwareInventory G560、G530 V5、G560
V5）
/redfish/v1/Sms/1/
● KunLun关键业务服务器
UpdateService/
（9008 V5）
SoftwareInventory/
softwareid ● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Sms/1/
UpdateService/
FirmwareInventory
/redfish/v1/Sms/1/
UpdateService/
FirmwareInventory/
firmwareid
/redfish/v1/Sms/1/ POST ● 机架服务器、Atlas 800 AI服
UpdateService/Actions/ 务器（型号3010）
UpdateService.SimpleUp
● 高密度服务器
date
● 刀片服务器
/redfish/v1/Sms/1/
● TaiShan服务器、Atlas 800
UpdateService/Actions/
AI服务器（型号3000）
UpdateService.Asynchron
● Atlas服务器（G2500、
ousUpdate
G560、G530 V5、G560
/redfish/v1/Sms/1/ V5）
UpdateService/Actions/ ● KunLun关键业务服务器
UpdateService.EffectiveU （9008 V5）
pdate
● TCE (TCE8040/TCE8080)
/redfish/v1/Sms/1/ ● 边缘服务器
UpdateService/Actions/
UpdateService.UploadFil
e
/redfish/v1/Sms/1/ GET ● 机架服务器、Atlas 800 AI服
TaskService 务器（型号3010）
● 高密度服务器
/redfish/v1/Sms/1/
TaskService/Tasks ● 刀片服务器
● TaiShan服务器、Atlas 800
AI服务器（型号3000）
● Atlas服务器（G2500、
G560、G530 V5、G560
V5）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 37

<!-- PDF 第 47 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/Sms/1/ ● KunLun关键业务服务器
TaskService/Tasks/taskid （9008 V5）
● TCE (TCE8040/TCE8080)
● 边缘服务器
/redfish/v1/Sms/1/ POST ● 机架服务器
Systems/1/LogServices/
● 高密度服务器
iBMA/Actions/
LogService.CollectLog ● 刀片服务器
● TaiShan服务器
● KunLun关键业务服务器
（9008 V5）
● TCE (TCE8040/TCE8080)
Fabric资源
/redfish/v1/Fabrics GET
● Atlas服务器（G5500）
/redfish/v1/Fabrics/ ● 边缘服务器
fabric_id
/redfish/v1/Fabrics/
fabric_id/Zones
/redfish/v1/Fabrics/
fabric_id/Zones/zoneid
/redfish/v1/Fabrics/
fabric_id/Endpoints
/redfish/v1/Fabrics/
fabric_id/Endpoints/
endpoint_id
/redfish/v1/Fabrics/PCIe/ POST
Actions/Oem/Huawei/
Fabric.ConfigCompositio
nMode
DataAcquisitionService资源
/redfish/v1/ GET/PATCH ● 机架服务器（V5）、Atlas
DataAcquisitionService 800 AI服务器（型号3010）
● 高密度服务器（V5）
/redfish/v1/ POST
DataAcquisitionService/ ● 刀片服务器（V5）
Actions/
● TaiShan服务器、Atlas 800
HwDataAcquisitionServic
AI服务器（型号3000）
e.ExportAcquisitionData
● Atlas服务器（V5）
● KunLun关键业务服务器
（9008 V5）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 38

<!-- PDF 第 48 页 -->
华为 iRM
Redfish 接口说明 2 Redfish资源树
URL 允许操作 适用的产品
/redfish/v1/ ● 边缘服务器
DataAcquisitionService/
Actions/
HwDataAcquisitionServic
e.ClearHistoryData
/redfish/v1/
DataAcquisitionService/
Actions/
HwDataAcquisitionServic
e.DataFiltering
/redfish/v1/ GET
DataAcquisitionService/
DataAcquisitionReport?
ComponentType=compo
nent&MetricType=metric
&StartTime=start_time&
EndTime=end_time
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 39

<!-- PDF 第 49 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3
接口介绍
关于本章
介绍常用的Redfish接口。
下面以Google Chrome的Postman插件作为操作平台得到的操作和回显信息为例进行
说明，不同操作平台的操作界面和回显信息略有差别。
## 3.1 公共固定资源的操作
## 3.2 Managers资源的操作
## 3.3 Systems资源的操作
## 3.4 Chassis资源的操作
## 3.5 SessionService资源的操作
## 3.6 AccountService资源的操作
## 3.7 UpdateService资源的操作
## 3.8 TaskService资源的操作
## 3.9 EventService资源的操作
## 3.10 DataAcquisitionService资源的操作
## 3.11 RackManagementService资源的操作
## 3.1 公共固定资源的操作
公共固定资源的属性及各属性支持的操作如表3-1所示。
表3-1 公共固定资源属性
/redfish 属性 说明 操作
/redfish v1 Redfish版本信息 GET
/redfish/v1 RedfishVersi Redfish的详细版本信息 GET
on
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 40

<!-- PDF 第 50 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
/redfish 属性 说明 操作
UUID 设备对应的全局唯一标识符 GET/
PATCH
Systems 根路径下的系统资源 GET
Chassis 根路径下的机箱资源 GET
Managers 根路径下的管理资源 GET
Tasks 根路径下的任务资源 GET
SessionServi 根路径下的会话服务资源 GET
ce
AccountServi 根路径下的账户服务资源 GET
ce
EventService 根路径下的事件服务资源 GET
UpdateServi 根路径下的升级服务资源 GET
ce
Registries 根路径下的消息归档资源 GET
JsonSchemas 根路径下的JSON格式的模板资 GET
源
SmsUpdateS 根路径下的Sms升级服务资源 GET
ervice
Fabrics 根路径下的拓扑编排资源 GET
SystemOver 根路径下的系统概览信息资源 GET
view
DataAcquisit 根路径下的数据采集服务资源 GET
ionService
/redfish/ - 文档路径 GET
v1/$metadata
/redfish/v1/ Members 所有资源的Schemas文件 GET
JSONSchemas
/redfish/v1/Registries Members 所有资源的消息归档文件 GET
/redfish/v1/Registries/ Description 消息归档资源的描述信息 GET
registries_id
Languages 可用模式的语言代码 GET
Registry 注册表名称，主要和次要版本 GET
的值
Language 模式所在文件的语言代码 GET
Uri 链接到本地可用的模式URI GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 41

<!-- PDF 第 51 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
/redfish 属性 说明 操作
PublicationU 链接到公开可用（规范）URI的 GET
ri 模式
/redfish/v1/odata value OData服务文档路径 GET
3.1.1 查询 Redfish 版本信息
命令功能
查询当前使用的Redfish协议的版本号。
命令格式
操作类型：GET
URL: https://device_ip/redfish
请求头：无
请求消息体：无
参数说明
表3-2 公共固定资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish
请求头：无
请求消息体：无
响应样例：
{
"v1": "/redfish/v1/"
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 42

<!-- PDF 第 52 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-3 版本信息
字段 类型 说明
v1 字符串 Redfish版本信息
### 3.1.2 查询当前根服务资源
命令功能
查询服务器当前根服务资源。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1
请求头：无
请求消息体：无
参数说明
表3-4 查询当前根服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1
请求头：无
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#ServiceRoot",
"@odata.id": "/redfish/v1/",
"@odata.type": "#ServiceRoot.v1_0_2.ServiceRoot",
"Id": "RootService",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 43

<!-- PDF 第 53 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "Root Service",
"RedfishVersion": "1.0.2",
"UUID": "2BFF4014-1DD2-11B2-818C-0018E1C5D866",
"Systems": {
"@odata.id": "/redfish/v1/Systems"
},
"Chassis": {
"@odata.id": "/redfish/v1/Chassis"
},
"Managers": {
"@odata.id": "/redfish/v1/Managers"
},
"Tasks": {
"@odata.id": "/redfish/v1/TaskService"
},
"SessionService": {
"@odata.id": "/redfish/v1/SessionService"
},
"AccountService": {
"@odata.id": "/redfish/v1/AccountService"
},
"EventService": {
"@odata.id": "/redfish/v1/EventService"
},
"Links": {
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
}
},
"UpdateService": {
"@odata.id": "/redfish/v1/UpdateService"
},
"Registries": {
"@odata.id": "/redfish/v1/Registries"
},
"JsonSchemas": {
"@odata.id": "/redfish/v1/JSONSchemas"
},
"Fabrics": {
"@odata.id": "/redfish/v1/Fabrics"
},
"Oem": {
"Huawei": {
"SmsUpdateService": [
{
"@odata.id": "/redfish/v1/Sms/1/UpdateService"
}
],
"SystemOverview": {
"@odata.id": "/redfish/v1/SystemOverview"
},
"SecurityBanner": "WARNING! This system is PRIVATE and PROPRIETARY and may only be accessed by
authorized users. Unauthorized use of the system is prohibited. The owner, or its agents, may monitor any
activity or communication on the system. The owner, or its agents, may retrieve any information stored
within the system. By accessing and using the system, you are consenting to such monitoring and
information retrieval for law enforcement and other purposes.",
"ProductName": "RH1288 V3",
"ProductSerialNumber": "2M220100SL",
"HostName": "huawei",
"LanguageSet": "en,zh,fr,ja",
"Copyright": "Huawei Technologies Co., Ltd. 2004-2018. All rights reserved.",
"DownloadKVMLink": " http://support.huawei.com/onlinetoolsweb/itexpress/kvmclient/",
"DocSupportFlag": true,
"DomainName": [
"",
"",
"",
"",
"",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 44

<!-- PDF 第 54 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
""
],
"ProductPicture": "img_01",
"AccountLockoutDuration": 300,
"KerberosEnabled": false,
"ChassisHeightU": null,
"FQDN": "huawei.iBMC.com",
"SmsName": "iBMA"
}，
}
}
响应码：200
输出说明
表3-5 根服务资源信息
字段 类型 说明
@odata.context 字符串 根服务资源模型的OData
描述信息
@odata.id 字符串 根服务资源节点的访问路
径
@odata.type 字符串 根服务资源类型
Id 字符串 根服务资源的ID
Name 字符串 根服务资源的名称
RedfishVersion 字符串 Redfish的详细版本信息
UUID 字符串 设备的全局唯一标识符
Systems 对象 系统资源
Chassis 对象 机箱资源
Managers 对象 管理资源
Tasks 对象 任务服务资源
SessionService 对象 会话服务资源
AccountService 对象 账户服务资源
EventService 对象 事件服务资源
Links.Sessions 对象 会话集合资源
UpdateService 对象 升级服务资源
Registries 对象 消息归档资源
JsonSchemas 对象 数组格式的模板资源
Fabrics 对象 拓扑编排资源
Oem.Huawei 自定义属性信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 45

<!-- PDF 第 55 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SmsUpdateService 对象 系统管理软件升级资源
DataAcquisitionService 对象 数据采集服务资源
SystemOverview 对象 系统概览信息资源
@odata.id 字符串 各扩展资源的访问路径
SecurityBanner 字符串 安全公告
ProductName 字符串 产品名称
ProductSerialNumber 字符串 产品序列号
HostName 字符串 主机名称
LanguageSet 字符串 语言支持信息
Copyright 字符串 版权信息
DownloadKVMLink 字符串 Java独立远程控制台下载
链接
DocSupportFlag 布尔 产品文档二维码显示使能
DomainName 字符串数组 LDAP域名与Kerberos域名
ProductPicture 字符串 产品图片名称
AccountLockoutDuration 数字 用户登录失败后被锁定的
锁定时长，单位为秒。
KerberosEnabled 布尔 Kerberos功能使能
ChassisHeightU 数字 机框节点U位高度
FQDN 字符串 全称域名
SmsName 字符串 系统管理软件名称
### 3.1.3 修改当前根服务资源
命令功能
修改当前根服务资源。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 46

<!-- PDF 第 56 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"UUID": uuid_value
}
参数说明
表3-6 修改当前根服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
uuid_value UUID值 ● 格式满足正则表达式：
^[0-9A-F]{8}-[0-9A-F]
{4}-[0-9A-F]{4}-
[0-9A-F]{4}-[0-9A-F]
{12}$
● 00000000-0000-0000-
0000-000000000000
代表恢复UUID为默认
值
● 单板AC掉电后自动恢
复为默认值
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 47

<!-- PDF 第 57 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"UUID": "11111111-1111-1111-1111-111111111111"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#ServiceRoot",
"@odata.id": "/redfish/v1/",
"@odata.type": "#ServiceRoot.v1_0_2.ServiceRoot",
"Id": "RootService",
"Name": "Root Service",
"RedfishVersion": "1.0.2",
"UUID": "11111111-1111-1111-1111-111111111111",
"Systems": {
"@odata.id": "/redfish/v1/Systems"
},
"Chassis": {
"@odata.id": "/redfish/v1/Chassis"
},
"Managers": {
"@odata.id": "/redfish/v1/Managers"
},
"Tasks": {
"@odata.id": "/redfish/v1/TaskService"
},
"SessionService": {
"@odata.id": "/redfish/v1/SessionService"
},
"AccountService": {
"@odata.id": "/redfish/v1/AccountService"
},
"EventService": {
"@odata.id": "/redfish/v1/EventService"
},
"Links": {
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
}
},
"UpdateService": {
"@odata.id": "/redfish/v1/UpdateService"
},
"Registries": {
"@odata.id": "/redfish/v1/Registries"
},
"JsonSchemas": {
"@odata.id": "/redfish/v1/JSONSchemas"
},
"Fabrics": {
"@odata.id": "/redfish/v1/Fabrics"
},
"Oem": {
"Huawei": {
"SmsUpdateService": [
{
"@odata.id": "/redfish/v1/Sms/1/UpdateService"
}
],
"SystemOverview": {
"@odata.id": "/redfish/v1/SystemOverview"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 48

<!-- PDF 第 58 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SecurityBanner": "WARNING! This system is PRIVATE and PROPRIETARY and may only be accessed by
authorized users. Unauthorized use of the system is prohibited. The owner, or its agents, may monitor any
activity or communication on the system. The owner, or its agents, may retrieve any information stored
within the system. By accessing and using the system, you are consenting to such monitoring and
information retrieval for law enforcement and other purposes.",
"ProductName": "RH1288 V3",
"ProductSerialNumber": "2M220100SL",
"HostName": "huawei",
"LanguageSet": "en,zh,fr,ja",
"Copyright": "Huawei Technologies Co., Ltd. 2004-2018. All rights reserved.",
"DownloadKVMLink": " http://support.huawei.com/onlinetoolsweb/itexpress/kvmclient/",
"DocSupportFlag": true,
"DomainName": [
"",
"",
"",
"",
"",
""
],
"ProductPicture": "img_01",
"AccountLockoutDuration": 300,
"KerberosEnabled": false,
"ChassisHeightU": null,
"FQDN": "huawei.iBMC.com",
"Smsname"："iBMA"
}
}
}
响应码：200
输出说明
表3-7 指定服务根资源信息
字段 类型 说明
@odata.context 字符串 根服务资源模型的OData
描述信息
@odata.id 字符串 根服务资源节点的访问路
径
@odata.type 字符串 根服务资源类型
Id 字符串 根服务资源的ID
Name 字符串 根服务资源的名称
RedfishVersion 字符串 Redfish的详细版本信息
UUID 字符串 设备的全局唯一标识符
Systems 对象 系统资源
Chassis 对象 机箱资源
Managers 对象 管理资源
Tasks 对象 任务服务资源
SessionService 对象 会话服务资源
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 49

<!-- PDF 第 59 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AccountService 对象 账户服务资源
EventService 对象 事件服务资源
Links.Sessions 对象 会话集合资源
UpdateService 对象 升级服务资源
Registries 对象 消息归档资源
JsonSchemas 对象 数组格式的模板资源
Fabrics 对象 拓扑编排资源
Oem.Huawei 自定义属性信息
SmsUpdateService 对象 系统管理软件升级资源
DataAcquisitionService 对象 数据采集服务资源
SystemOverview 对象 系统概览信息资源
@odata.id 字符串 各扩展资源的访问路径
SecurityBanner 字符串 安全公告
ProductName 字符串 产品名称
ProductSerialNumber 字符串 产品序列号
HostName 字符串 主机名称
LanguageSet 字符串 语言支持信息
Copyright 字符串 版权信息
DownloadKVMLink 字符串 Java独立远程控制台下载
链接
DocSupportFlag 布尔 产品文档二维码显示使能
DomainName 字符串数组 LDAP域名与Kerberos域名
ProductPicture 字符串 产品图片名称
AccountLockoutDuration 数字 用户登录失败后被锁定的
锁定时长。单位为秒。
KerberosEnabled 布尔 Kerberos功能使能
ChassisHeightU 数字 机框节点U位高度
FQDN 字符串 全称域名
SmsName 字符串 系统管理软件名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 50

<!-- PDF 第 60 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.1.4 查询 Metadata 文档
命令功能
查询Redfish规范里的元数据文档。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/$metadata
请求头：无
请求消息体：无
参数说明
表3-8 查询Metadata文档参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/$metadata
请求头：无
请求消息体：无
响应样例：
<?xml version="1.0" encoding="UTF-8"?>
<!-- Copyright 2014-2016 Distributed Management Task Force, Inc. (DMTF). For the full DMTF copyright
policy, see http://www.dmtf.org/about/policies/copyright.-->
<edmx:Edmx xmlns:edmx="http://docs.oasis-open.org/odata/ns/edmx" Version="4.0">
<edmx:Reference Uri="http://redfish.dmtf.org/schemas/v1/ServiceRoot_v1.xml">
<edmx:Include Namespace="ServiceRoot"/>
<edmx:Include Namespace="ServiceRoot.v1_0_2"/>
</edmx:Reference>
<edmx:Reference Uri="http://redfish.dmtf.org/schemas/v1/AccountService_v1.xml">
<edmx:Include Namespace="AccountService"/>
<edmx:Include Namespace="AccountService.v1_0_2"/>
</edmx:Reference>
.............................................
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 51

<!-- PDF 第 61 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.1.5 查询所有资源的 Schema 文件
命令功能
查询服务器当前所有资源的Schema文件。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/JSONSchemas
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-9 查询所有资源的Schema文件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/JSONSchemas
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#JsonSchemas",
"@odata.id": "/redfish/v1/JSONSchemas",
"@odata.type": "#JsonSchemaFileCollection.JsonSchemaFileCollection",
"Name": "Schema Repository",
"Description": "Schema Repository",
"Members@odata.count": 218,
"Members": [
{
"@odata.id": "/redfish/v1/JSONSchemas/SoftwareInventory.v1_0_0"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 52

<!-- PDF 第 62 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
{
"@odata.id": "/redfish/v1/JSONSchemas/RedfishExtensions.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Manager.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Resource"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/JsonSchemaFile.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Bios.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/VolumeCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/TaskService.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/RoleCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/AttributeRegistry.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Drive"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/HwVncService"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/TaskCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/HwKvmService"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/SoftwareInventoryCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_1_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/SessionCollection.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/PhysicalContext.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Event.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_2_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Power.v1_0_1"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Task"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/IPAddresses.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Settings.v1_0_2"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 53

<!-- PDF 第 63 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
{
"@odata.id": "/redfish/v1/JSONSchemas/LogEntryCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_1_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/HwVncService.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/iBMCFruControl.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/HwLdapService.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Role.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Redundancy.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JsonSchemas/odata.4.0.0"
}
],
"Members@odata.nextLink": "/redfish/v1/JSONSchemas?$skip=32&$top=32"
}
响应码：200
输出说明
表3-10 查询所有资源的Schema文件资源信息
字段 类型 说明
@odata.context 字符串 Schemas资源模型的
OData描述信息
@odata.id 字符串 Schemas资源节点的访问
路径
@odata.type 字符串 Schemas资源的类型
Name 字符串 Schemas资源的名称
Members@odata.count 数字 当前Schemas资源的数量
Members Schemas资源列表
@odata.id 字符串 单个Schemas资源节点的
访问路径
Members@odata.nextLin 字符串 下一分页的链接
k
说明
由于分页限制，每页最多显
示32个成员。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 54

<!-- PDF 第 64 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.1.6 查询单个 Schema 文件归档地址
命令功能
查询服务器当前的单个Schema文件归档地址。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/JSONSchemas/member_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-11 查询单个Schema文件归档资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
member_id Schemas文件名 需要查询的Schema文件名
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/JSONSchemas/Volume.v1_0_0
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#JsonSchemasFile/Members/$entity",
"@odata.id": "/redfish/v1/JSONSchemas/Volume.v1_0_0",
"@odata.type": "#JsonSchemaFile.v1_0_2.JsonSchemaFile",
"Id": "Volume.v1_0_0",
"Description": "Volume Schema File Location",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 55

<!-- PDF 第 65 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "Volume Schema File",
"Languages": [
"en"
],
"Schema": "#Volume.v1_0_0.Volume",
"Location": [
{
"Language": "en",
"Uri": "/redfish/v1/SchemaStore/en/Volume.v1_0_0.json",
"PublicationUri": "http://redfish.dmtf.org/schemas/v1/Volume.v1_0_0.json"
}
]
}
响应码：200
输出说明
表3-12 查询单个Schema文件归档地址信息
字段 类型 说明
@odata.context 字符串 归档资源模型的OData描
述信息
@odata.id 字符串 归档资源节点的访问路径
@odata.type 字符串 归档资源类型
Name 字符串 归档资源的名称
Description 字符串 归档资源的描述信息
Languages 数组 可用模式的语言代码
Schema 字符串 归档文件名称
Location 数组
Language 字符串 Schema文件的编码语言
Uri 字符串 链接到该Schema本地可访
问的URI
PublicationUri 字符串 链接到Schema可公开访问
的URI
3.1.7 查询单个 Schema 文件资源
命令功能
查询服务器当前单个Schema文件资源。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/SchemaStore/language_id/file_id
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 56

<!-- PDF 第 66 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-13 查询单个Schema文件资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
language_id 模式所在文件的语言代码 当前的取值为“en”
file_id Schemas文件名 需要查询的Schema文件名
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/SchemaStore/en/Volume.v1_0_0.json
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"$schema": "http://redfish.dmtf.org/schemas/v1/redfish-schema.v1_1_0.json",
"title": "#HwVncService.HwVncService",
"$ref": "#/definitions/HwVncService",
"definitions": {
"HwVncService": {
"anyOf": [
{
"$ref": "http://redfish.dmtf.org/schemas/v1/odata.4.0.0.json#/definitions/idRef"
},
{
"$ref": "/redfish/v1/SchemaStore/en/HwVncService.v1_0_0.json#/definitions/HwVncService"
}
]
}
},
"copyright": "Copyright © Xuzhe Technologies Co., Ltd. 2004-2005. All rights reserved."
}
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 57

<!-- PDF 第 67 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"$schema": "http://redfish.dmtf.org/schemas/v1/redfish-schema.v1_1_0.json",
"title": "#Volume.v1_0_0.Volume",
"$ref": "#/definitions/Volume",
"definitions": {
"Initialize": {
"patternProperties": {
"^([a-zA-Z_][a-zA-Z0-9_]*)?@(odata|Redfish|Message|Privileges)\\.[a-zA-Z_][a-zA-Z0-9_.]+$": {
"type": [
"array",
"boolean",
"number",
"null",
"object",
"string"
],
"description": "This property shall specify a valid odata or Redfish property."
}
},
"type": "object",
"additionalProperties": false,
"properties": {
"title": {
"type": "string",
"description": "Friendly action name"
},
"target": {
"type": "string",
"format": "uri",
"description": "Link to invoke action"
}
},
"description": "This action is used to prepare the contents of the volume for use by the system.",
"longDescription": "This defines the name of the custom action supported on this resource."
},
"EncryptionTypes": {
"type": "string",
"enum": [
"NativeDriveEncryption",
"ControllerAssisted",
"SoftwareAssisted"
],
"enumDescriptions": {
"NativeDriveEncryption": "The volume is utilizing the native drive encryption capabilities of the
drive hardware",
"ControllerAssisted": "The volume is being encrypted by the storage controller entity",
"SoftwareAssisted": "The volume is being encrypted by software running on the system or the
operating system"
}
},
"Operations": {
"type": "object",
"patternProperties": {
"^([a-zA-Z_][a-zA-Z0-9_]*)?@(odata|Redfish|Message|Privileges)\\.[a-zA-Z_][a-zA-Z0-9_.]+$": {
"type": [
"array",
"boolean",
"number",
"null",
"object",
"string"
],
"description": "This property shall specify a valid odata or Redfish property."
}
},
"additionalProperties": true,
"properties": {
"OperationName": {
"type": [
"string",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 58

<!-- PDF 第 68 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"null"
],
"readonly": true,
"description": "The name of the operation."
},
"PercentageComplete": {
"type": [
"number",
"null"
],
"readonly": true,
"description": "The percentage of the operation that has been completed."
},
"AssociatedTask": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Task.json#/definitions/Task",
"readonly": true,
"description": "A reference to the task associated with the operation if any."
}
}
},
"Volume": {
"type": "object",
"patternProperties": {
"^([a-zA-Z_][a-zA-Z0-9_]*)?@(odata|Redfish|Message|Privileges)\\.[a-zA-Z_][a-zA-Z0-9_.]+$": {
"type": [
"array",
"boolean",
"number",
"null",
"object",
"string"
],
"description": "This property shall specify a valid odata or Redfish property."
}
},
"additionalProperties": false,
"properties": {
"@odata.context": {
"$ref": "http://redfish.dmtf.org/schemas/v1/odata.4.0.0.json#/definitions/context"
},
"@odata.id": {
"$ref": "http://redfish.dmtf.org/schemas/v1/odata.4.0.0.json#/definitions/id"
},
"@odata.type": {
"$ref": "http://redfish.dmtf.org/schemas/v1/odata.4.0.0.json#/definitions/type"
},
"Oem": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.json#/definitions/Oem",
"description": "This is the manufacturer/provider specific extension moniker used to divide the
Oem object into sections.",
"longDescription": "The value of this string shall be of the format for the reserved word
*Oem*."
},
"Id": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.json#/definitions/Id"
},
"Description": {
"anyOf": [
{
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.json#/definitions/Description"
},
{
"type": "null"
}
]
},
"Name": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.json#/definitions/Name"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 59

<!-- PDF 第 69 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Status": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.json#/definitions/Status"
},
"CapacityBytes": {
"type": [
"number",
"null"
],
"readonly": true,
"description": "The size in bytes of this Volume",
"longDescription": "This property shall contain the size in bytes of the associated volume."
},
"VolumeType": {
"anyOf": [
{
"$ref": "#/definitions/VolumeType"
},
{
"type": "null"
}
],
"readonly": true,
"description": "Is this drive currently predicting a failure in the near future",
"longDescription": "This property shall contain failure information as defined by the
manufacturer for the associated drive."
},
"Encrypted": {
"type": [
"boolean",
"null"
],
"description": "Is this Volume encrypted",
"longDescription": "This property shall contain a boolean indicator if the Volume is currently
utilizing encryption or not."
},
"EncryptionTypes": {
"type": "array",
"items": {
"$ref": "#/definitions/EncryptionTypes"
},
"description": "The types of encryption used by this Volume",
"longDescription": "This property shall contain the types of encryption used by this Volume."
},
"Identifiers": {
"type": "array",
"items": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.v1_1_0.json#/definitions/Identifier"
},
"readonly": true,
"description": "The Durable names for the volume",
"longDescription": "This property shall contain a list of all known durable names for the
associated volume."
},
"BlockSizeBytes": {
"type": [
"number",
"null"
],
"readonly": true,
"description": "The size of the smallest addressible unit (Block) of this volume in bytes",
"longDescription": "This property shall contain size of the smallest addressible unit of the
associated volume."
},
"Operations": {
"type": "array",
"items": {
"$ref": "#/definitions/Operations"
},
"readonly": true,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 60

<!-- PDF 第 70 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"description": "The operations currently running on the Volume",
"longDescription": "This property shall contain a list of all currently running on the Volume."
},
"OptimumIOSizeBytes": {
"type": [
"number",
"null"
],
"readonly": true,
"description": "The size in bytes of this Volume's optimum IO size.",
"longDescription": "This property shall contain the optimum IO size to use when performing
IO on this volume. For logical disks, this is the stripe size. For physical disks, this describes the physical
sector size."
},
"Links": {
"type": "object",
"patternProperties": {
"^([a-zA-Z_][a-zA-Z0-9_]*)?@(odata|Redfish|Message|Privileges)\\.[a-zA-Z_][a-zA-Z0-9_.]+
$": {
"type": [
"array",
"boolean",
"number",
"null",
"object",
"string"
],
"description": "This property shall specify a valid odata or Redfish property."
}
},
"additionalProperties": false,
"properties": {
"Oem": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Resource.json#/definitions/Oem",
"description": "Oem extension object.",
"longDescription": "This object represents the Oem property. All values for resources
described by this schema shall comply to the requirements as described in the Redfish specification."
},
"Drives@odata.count": {
"$ref": "http://redfish.dmtf.org/schemas/v1/odata.4.0.0.json#/definitions/count"
},
"Drives@odata.navigationLink": {
"type": "string",
"format": "uri"
},
"Drives": {
"type": "array",
"items": {
"$ref": "http://redfish.dmtf.org/schemas/v1/Drive.json#/definitions/Drive"
},
"readonly": true,
"description": "An array of references to the drives which contain this volume. This will
reference Drives that either wholly or only partly contain this volume.",
"longDescription": "The value of this property shall be a reference to the resources that
this volume is associated with and shall reference resources of type Drive. This property shall only contain
references to Drive entities which are currently members of the Volume, not hot spare Drives which are not
currently a member of the volume."
}
},
"readonly": true,
"description": "Contains references to other resources that are related to this resource.",
"longDescription": "The Links property, as described by the Redfish Specification, shall contain
references to resources that are related to, but not contained by (subordinate to), this resource."
},
"Actions": {
"type": "object",
"patternProperties": {
"^([a-zA-Z_][a-zA-Z0-9_]*)?@(odata|Redfish|Message|Privileges)\\.[a-zA-Z_][a-zA-Z0-9_.]+
$": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 61

<!-- PDF 第 71 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"type": [
"array",
"boolean",
"number",
"null",
"object",
"string"
],
"description": "This property shall specify a valid odata or Redfish property."
}
},
"additionalProperties": false,
"properties": {
"Oem": {
"type": "object",
"patternProperties": {
"^([a-zA-Z_][a-zA-Z0-9_]*)?@(odata|Redfish|Message|Privileges)\\.[a-zA-Z_][a-zA-
Z0-9_.]+$": {
"type": [
"array",
"boolean",
"number",
"null",
"object",
"string"
],
"description": "This property shall specify a valid odata or Redfish property."
}
},
"additionalProperties": true,
"properties": {}
},
"#Volume.Initialize": {
"$ref": "#/definitions/Initialize"
}
},
"readonly": true,
"description": "The available actions for this resource.",
"longDescription": "The Actions property shall contain the available actions for this resource."
}
},
"required": [
"Id",
"Name"
],
"description": "Volume contains properties used to describe a volume, virtual disk, LUN, or other
logical storage entity for any system.",
"longDescription": "This resource shall be used to represent a volume, virtual disk, logical disk, LUN,
or other logical storage for a Redfish implementation."
},
"VolumeType": {
"type": "string",
"enum": [
"RawDevice",
"NonRedundant",
"Mirrored",
"StripedWithParity",
"SpannedMirrors",
"SpannedStripesWithParity"
],
"enumDescriptions": {
"RawDevice": "The volume is a raw physical device without any RAID or other virtualization
applied",
"NonRedundant": "The volume is a non-redundant storage device",
"Mirrored": "The volume is a mirrored device",
"StripedWithParity": "The volume is a device which uses parity to retain redundant information",
"SpannedMirrors": "The volume is a spanned set of mirrored devices",
"SpannedStripesWithParity": "The volume is a spanned set of devices which uses parity to retain
redundant information"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 62

<!-- PDF 第 72 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
}
},
"copyright": "Copyright 2014-2016 Distributed Management Task Force, Inc. (DMTF). For the full DMTF
copyright policy, see http://www.dmtf.org/about/policies/copyright"
}
响应码：200
### 3.1.8 查询所有归档资源
命令功能
查询服务器当前所有的归档文件资源。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/Registries
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-14 查询所有归档资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Registries
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 63

<!-- PDF 第 73 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#Registries",
"@odata.id": "/redfish/v1/Registries",
"@odata.type": "#MessageRegistryFileCollection.MessageRegistryFileCollection",
"Name": "Registry File Collection",
"Description": "Registry Repository",
"Members@odata.count": 4,
"Members": [
{
"@odata.id": "/redfish/v1/Registries/Base.v1_0_0"
},
{
"@odata.id": "/redfish/v1/Registries/iBMC.v1_0_0"
},
{
"@odata.id": "/redfish/v1/Registries/iBMCEvents.v2_0_10"
},
{
"@odata.id": "/redfish/v1/Registries/BiosAttributeRegistry.v1_0_1"
}
]
}
响应码：200
输出说明
表3-15 查询所有归档资源信息
字段 类型 说明
@odata.context 字符串 消息归档资源模型的
OData描述信息
@odata.id 字符串 消息归档资源节点的访问
路径
@odata.type 字符串 消息归档资源类型
Name 字符串 消息归档资源的名称
Description 字符串 消息归档资源的描述信息
Members@odata.cou 数字 消息归档资源包含的扩展
nt 资源数
Members 消息归档资源下的扩展资源
@odata.id 字符串 扩展资源的访问路径
表3-16 查询注册文件参数说明
字段 类型 说明
Base.v1_0_0 字符串 官方定义错误消息注册文
件导航
iBMC.v1_0_0 字符串 BMC自定义错误消息注册
文件导航
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 64

<!-- PDF 第 74 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
iBMCEvents.v2_0_10 字符串 BMC事件上报注册文件导
航
BiosAttributeRegistry. 字符串 BIOS注册文件导航
v1_0_1
### 3.1.9 查询单个归档资源
命令功能
查询服务器当前具体的消息归档文件资源。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/Registries/registries_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-17 查询单个归档资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
registries_id 归档资源ID 可通过查询所有归档资源
获得。
使用指南
无
使用实例 1
请求样例：
GET https://device_ip/redfish/v1/Registries/Base.v1_0_0
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 65

<!-- PDF 第 75 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Registries/Members/$entity",
"@odata.id": "/redfish/v1/Registries/Base.v1_0_0",
"@odata.type": "#MessageRegistryFile.v1_0_2.MessageRegistryFile",
"Id": "Base.v1_0_0",
"Name": "Base Message Registry File",
"Description": "Base Message Registry File locations",
"Languages": [
"en"
],
"Registry": "Base.1.0",
"Location": [
{
"Language": "en",
"Uri": "/redfish/v1/RegistryStore/Messages/en/Base.v1_0_0.json",
"PublicationUri": "http://redfish.dmtf.org/schemas/registries/Base.1.0.0.json"
}
]
}
响应码：200
输出说明 1
表3-18 消息归档资源信息
字段 类型 说明
@odata.context 字符串 消息归档资源模型的
OData描述信息
@odata.id 字符串 消息归档资源节点的访问
路径
@odata.type 字符串 消息归档资源类型
Name 字符串 消息归档资源的名称
Description 字符串 消息归档资源的描述信息
Languages 数组 可用模式的语言代码
Registry 字符串 归档文件名称，主要和次
要版本的值
Location 数组
Language 字符串 模式所在文件的语言代码
Uri 字符串 链接到本地可用的模式
URI
PublicationUri 字符串 链接到公开可用（规范）
URI的模式
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 66

<!-- PDF 第 76 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例 2
请求样例：
GET https://device_ip/redfish/v1/Registries/iBMC.v1_0_0
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Registries/Members/$entity",
"@odata.id": "/redfish/v1/Registries/iBMC.v1_0_0",
"@odata.type": "#MessageRegistryFile.v1_0_2.MessageRegistryFile",
"Id": "iBMC.v1_0_0",
"Name": "iBMC Message Registry File",
"Description": "iBMC Message Registry File Locations",
"Languages": [
"en"
],
"Registry": "iBMC.1.0",
"Location": [
{
"Language": "en",
"Uri": "/redfish/v1/RegistryStore/Messages/en/iBMC.v1_0_0.json"
}
]
}
响应码：200
输出说明 2
表3-19 消息归档资源信息
字段 类型 说明
@odata.context 字符串 消息归档资源模型的
OData描述信息
@odata.id 字符串 消息归档资源节点的访问
路径
@odata.type 字符串 消息归档资源类型
Name 字符串 消息归档资源的名称
Description 字符串 消息归档资源的描述信息
Languages 数组 可用模式的语言代码
Registry 字符串 归档文件名称，主要和次
要版本的值
Location 数组
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 67

<!-- PDF 第 77 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Language 字符串 模式所在文件的语言代码
Uri 字符串 链接到本地可用的模式
URI
使用实例 3
请求样例：
GET https://device_ip/redfish/v1/Registries/iBMCEvents.v2_2_42
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Registries/Members/$entity",
"@odata.id": "/redfish/v1/Registries/iBMCEvents.v2_2_42",
"@odata.type": "#MessageRegistryFile.v1_0_2.MessageRegistryFile",
"Id": "iBMCEvents.v2_2_42",
"Name": "iBMC Event Message Registry File",
"Description": "iBMC Event Message Registry File locations",
"Languages": [
"en"
],
"Registry": "iBMCEvents.2.2",
"Location": [
{
"Language": "en",
"Uri": "/redfish/v1/RegistryStore/Messages/en/iBMCEvents.v2_2_42.json"
}
]
}
响应码：200
输出说明 3
表3-20 消息归档资源信息
字段 类型 说明
@odata.context 字符串 消息归档资源模型的
OData描述信息
@odata.id 字符串 消息归档资源节点的访问
路径
@odata.type 字符串 消息归档资源类型
Name 字符串 消息归档资源的名称
Description 字符串 消息归档资源的描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 68

<!-- PDF 第 78 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Languages 数组 可用模式的语言代码
Registry 字符串 归档文件名称，主要和次
要版本的值
Location 数组
Language 字符串 模式所在文件的语言代码
Uri 字符串 链接到本地可用的模式
URI
使用实例 4
请求样例：
GET https://device_ip/redfish/v1/Registries/BiosAttributeRegistry.v1_5_6
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Registries/Members/$entity",
"@odata.id": "/redfish/v1/Registries/BiosAttributeRegistry.v1_5_6",
"@odata.type": "#MessageRegistryFile.v1_0_2.MessageRegistryFile",
"Id": "BiosAttributeRegistry.v1_5_6",
"Name": "Bios Attribute Registry File",
"Description": "BIOS Attribute Registry File Locations",
"Languages": [
"en"
],
"Registry": "BiosAttributeRegistry.1.5",
"Location": [
{
"Language": "en",
"Uri": "/redfish/v1/RegistryStore/AttributeRegistries/en/BiosAttributeRegistry.v1_5_6.json"
}
]
}
响应码：200
输出说明 4
表3-21 消息归档资源信息
字段 类型 说明
@odata.context 字符串 消息归档资源模型的
OData描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 69

<!-- PDF 第 79 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 消息归档资源节点的访问
路径
@odata.type 字符串 消息归档资源类型
Name 字符串 消息归档资源的名称
Description 字符串 消息归档资源的描述信息
Languages 数组 可用模式的语言代码
Registry 字符串 归档文件名称，主要和次
要版本的值
Location 数组
Language 字符串 模式所在文件的语言代码
Uri 字符串 链接到本地可用的模式
URI
3.1.9.1 查询归档的 BMC 事件上报注册文件资源
命令功能
查询服务器支持的事件静态信息。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/RegistryStore/Messages/en/file_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-22 查询单个归档资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
file_id BMC事件上报注册文件名 可通过单个归档资源查询
接口：redfish/v1/
Registries/registries_id查
询iBMCEvents时获得。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 70

<!-- PDF 第 80 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/RegistryStore/Messages/en/iBMCEvents.v2_8_3.json
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.type": "#MessageRegistry.1.0.0.MessageRegistry",
"Id": "iBMCEvents.2.8.3",
"Name": "iBMC Event Registry",
"Language": "en",
"Description": "This registry defines the events for Redfish",
"RegistryPrefix": "iBMCEvents",
"RegistryVersion": "2.8.3",
"OwningEntity": "Huawei",
"Messages": {
"ResourceUpdated": {
"Description": "Resource updated.",
"Message": "Resource updated.",
"Severity": "OK",
"NumberOfArgs": 0,
"ParamTypes": [],
"Resolution": null,
"Oem": {
"Huawei": {
"@odata.type": "#HwBMCEvent.v1_0_0.HwBMCEvent",
"EventId": null,
"EventName": null,
"EventEffect": null,
"EventCause": null
}
}
},
"BMCNTPSynchronizeFailed": {
"Description": null,
"Message": "iBMC failed to synchronize time with the NTP server.",
"Severity": "OK",
"NumberOfArgs": 0,
"ParamTypes": [],
"Resolution": "1. Check whether the NTP server is configured correctly. 2. Check communication
between the iBMC and the NTP server. 3. Restart the NTP service on the iBMC.",
"Oem": {
"Huawei": {
"@odata.type": "#HwBMCEvent.v1_0_0.HwBMCEvent",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 71

<!-- PDF 第 81 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"EventId": "0x1A00002B",
"EventName": "BMCNTPSynchronizeFailed",
"EventEffect": null,
"EventCause": null
}
}
},
"ChassisInletOverTempMajor": {
"Description": null,
"Message": "The air inlet temperature (%1 degrees C) exceeds the overtemperature threshold (%2
degrees C).",
"Severity": "Warning",
"NumberOfArgs": 2,
"ParamTypes": [
"string",
"string"
],
"Resolution": "1. Check the equipment room temperature. 2. Check for air inlet blockage. 3. Check for
vacant slots and missing air baffles. Install filler panels in vacant slots and air baffles.",
"Oem": {
"Huawei": {
"@odata.type": "#HwBMCEvent.v1_0_0.HwBMCEvent",
"EventId": "0x12000003",
"EventName": "ChassisInletOverTempMajor",
"EventEffect": "The system stability is affected.",
"EventCause": "1. The ambient temperature is too high. 2. The air inlet is blocked. 3. The server has
empty slots or spaces. 4. The component holding the air inlet sensor is faulty."
}
}
}
}
响应码：200
输出说明
表3-23 BMC事件上报注册文件资源信息
字段 类型 说明
@odata.type 字符串 注册文件资源类型
Id 字符串 注册文件资源ID
Name 字符串 注册文件的名称
Language 字符串 注册文件的语言
Description 字符串 注册文件的描述信息
RegistryPrefix 字符串 注册文件名称前缀
RegistryVersion 字符串 注册文件版本
OwningEntity 字符串 注册文件所属公司
Messages 对象
MessageId 字符串 事件ID
Description 字符串 事件对象的描述信息
Message 字符串 事件描述
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 72

<!-- PDF 第 82 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性级别
● OK
● Warning
● Critical
NumberOfArgs 数字 ● 事件描述参数个数
ParamTypes 数组 ● 参数类型列表
Resolution 字符串 ● 事件处理建议
Oem.Huawei 自定义对象
@odata.type 字符串 事件资源类型
EventId 字符串 事件码
EventName 字符串 事件名
EventEffect 字符串 事件影响
EventCause 字符串 事件原因
3.1.10 查询 OData 服务文档
命令功能
查询OData服务文档。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/odata
请求头：无
请求消息体：无
参数说明
表3-24 查询OData服务文档参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 73

<!-- PDF 第 83 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/odata
请求头：无
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata",
"value": [
{
"name": "Service",
"kind": "Singleton",
"url": "/redfish/v1"
},
{
"name": "Systems",
"kind": "Singleton",
"url": "/redfish/v1/Systems"
},
{
"name": "Chassis",
"kind": "Singleton",
"url": "/redfish/v1/Chassis"
},
{
"name": "Managers",
"kind": "Singleton",
"url": "/redfish/v1/Managers"
},
{
"name": "Tasks",
"kind": "Singleton",
"url": "/redfish/v1/TaskService"
},
{
"name": "AccountService",
"kind": "Singleton",
"url": "/redfish/v1/AccountService"
},
{
"name": "SessionService",
"kind": "Singleton",
"url": "/redfish/v1/SessionService"
},
{
"name": "EventService",
"kind": "Singleton",
"url": "/redfish/v1/EventService"
},
{
"name": "JsonSchemas",
"kind": "Singleton",
"url": "/redfish/v1/JSONSchemas"
},
{
"name": "Registries",
"kind": "Singleton",
"url": "/redfish/v1/Registries"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 74

<!-- PDF 第 84 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
{
"name": "Sessions",
"kind": "Singleton",
"url": "/redfish/v1/SessionService/Sessions"
}
]
}
响应码：200
输出说明
表3-25 文档资源信息
字段 类型 说明
@odata.context 字符串 OData服务文档资源模型
的OData描述信息
Value OData服务文档资源列表
name 字符串 OData服务文档资源名称
kind 字符串 OData服务文档资源类型
url 字符串 OData服务文档资源访问
路径
### 3.1.11 查询系统概览信息
命令功能
查询系统概览信息。
命令格式
操作类型：GET
URL: https://device_ip/redfish/v1/SystemOverview
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-26 查询OData服务文档参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 75

<!-- PDF 第 85 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/SystemOverview
请求头：无
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#SystemOverview",
"@odata.id": "/redfish/v1/SystemOverview",
"@odata.type": "#SystemOverview.SystemOverview",
"Managers": [
{
"Id": "1",
"HostName": "huawei",
"FirmwareVersion": "3.70",
"UUID": "AD213176-0015-9639-B211-D21DEA377B41",
"VGAUSBDVDEnabled": null,
"SystemLockDownEnabled": false,
"FusionPartition": null,
"RemoteBMCIPv4Address": null,
"PermanentMACAddress": null,
"DefaultIPv4Info": {
"IPMode": "Static",
"IPv4Address": "192.168.2.100"
},
"DomainName": "",
"DeviceIPv4": "192.168.2.100",
"DeviceIPv6": "fd00::8008",
"LicenseService": {
"@odata.id": "/redfish/v1/Managers/1/LicenseService"
},
"FDMService": {
"@odata.id": "/redfish/v1/Managers/1/FDMService"
},
"USBMgmtService": {
"@odata.id": "/redfish/v1/Managers/1/USBMgmtService"
},
"WirelessService": {
"@odata.id": "/redfish/v1/Managers/1/WirelessService"
},
"DateTime": "2020-01-15T21:29:40+02:00",
"Platform": "X86"
}
],
"Systems": [
{
"Id": "1",
"BiosVersion": "6.83",
"OSVersion": null,
"KernalVersion": null,
"ProductAlias": "5288 V5 10GE BASE-T",
"ProductPicture": "img_01",
"SystemSerialNumber": null,
"ProductName": null,
"CPUUsagePercent": 2,
"CPUThresholdPercent": 100,
"MemoryUsagePercent": 0,
"MemoryThresholdPercent": 100,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 76

<!-- PDF 第 86 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"HardDiskThresholdPercent": 100,
"MemoryCount": 1,
"SmsEnabled": true,
"LogicalDriveSummary": {
"Count": 0,
"Status": null
},
"StorageSummary": {
"Count": 1,
"Status": {
"Severity": "Major",
"HealthRollup": "Warning"
}
},
"HealthSummary": {
"CriticalAlarmCount": 0,
"MajorAlarmCount": 1,
"MinorAlarmCount": 3
},
"ProcessorSummary": {
"Count": 0,
"Model": null,
"Status": {
"Severity": null,
"HealthRollup": "OK"
}
},
"MemorySummary": {
"TotalSystemMemoryGiB": 16,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"PartitionLists": [],
"PowerState": "On",
"iBMARunningStatus": null
}
],
"Chassis": [
{
"Id": "1",
"IndicatorLED": "Off",
"InletTemperature": 30.0,
"InletTempMinorAlarmThreshold": 46,
"InletTempMajorAlarmThreshold": 48,
"Power": {
"PowerConsumedWatts": 336,
"PowerCapacityWatts": 2050,
"PresentPSUNum": 2,
"HighPowerThresholdWatts": 60
},
"Battery": {
"RatedCapacityWattHour": 0,
"RemainCapacityWattHour": 0,
"PresentBatteryNum": 0
},
"DriveSummary": {
"Count": 13,
"Status": {
"Severity": "Major",
"HealthRollup": "Warning"
}
},
"NetworkAdaptersSummary": {
"Count": 1,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 77

<!-- PDF 第 87 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
},
"PowerSupplySummary": {
"Count": 2,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"FanSummary": {
"Count": 4,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"DeviceMaxNum": {
"MemoryNum": 24,
"PCIeNum": 2,
"CPUNum": 2,
"DiskNum": 41,
"PowerSupplyNum": 2,
"FanNum": 4,
"MezzCardNum": 0,
"SDCardNum": 0,
"SDContollerNum": 0,
"SecurityModuleNum": 1,
"BackupBatteryUnitNum": 0,
"OCPNum": 1
}
}
]
}
响应码：200
输出说明
表3-27 系统概览信息
字段 类型 说明
@odata.context 字符串 系统概览信息资源模型的
OData描述信息
@odata.id 字符串 资源的访问路径
@odata.type 字符串 资源的类型
Managers 管理资源列表
Id 字符串 管理资源的ID
HostName 字符串 BMC主机名
FirmwareVersion 字符串 管理资源的FW版本号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 78

<!-- PDF 第 88 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
VGAUSBDVDEnabled 布尔 BMC VGA/USB/DVD/端口
使能状态，9008 V5和
RH8100 V3切换到双系统
模式下才支持。包括：
● true
● false
SystemLockDownEnable 布尔 系统锁定模式使能
d
FusionPartition 字符串 服务器当前系统模式，只
有9008 V5和RH8100 V3
的系统A支持。包括：
● SingleSystem
● DualSystem
RemoteBMCIPv4Address 字符串 远端BMC的IP地址，9008
V5和RH8100 V3切换到双
系统模式下才支持。
PermanentMACAddress 字符串 iBMC网口的MAC地址
DefaultIPv4Info 对象 默认IPV4信息
IPMode 字符串 IPV4模式
IPv4Address 字符串 出厂默认IPV4地址
DomainName 字符串 BMC主机域名
DeviceIPv4 字符串 BMC的IPV4地址
DeviceIPv6 字符串 BMC的IPV6地址
LicenseService 对象 License资源访问路径
FDMService 对象 FDMService资源访问路径
USBMgmtService 对象 USBMgmtService资源访
问路径
WirelessService 对象 WirelessService资源访问
路径
DateTime 字符串 管理资源的系统时间
Platform 字符串 当前Platform的类型包
括：
● Arm
● X86
Systems 系统资源列表
Id 字符串 系统资源的ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 79

<!-- PDF 第 89 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BiosVersion 字符串 系统资源的BIOS版本
OSVersion 字符串 欧拉版本（SP 1.24及以
上）
SP版本（SP 1.23及以下）
KernalVersion 字符串 内核版本
ProductAlias 字符串 产品名称别名，支持的字
符串长度0-64
ProductPicture 字符串 产品图片名称
SystemSerialNumber 字符串 系统资源的设备序列号
ProductName 字符串 销售的产品名称
CPUUsagePercent 数字 CPU占用率
说明
● 服务器OS侧在安装iBMA
2.0并完全启动后，CPU
占用率数据从iBMA 2.0
获取，与OS侧统计的
CPU占用率一致。
● 服务器OS侧未安装iBMA
2.0或iBMA 2.0未完全启
动时，CPU占用率数据从
Intel ME（Management
Engine）获取，是由
CPU内部模块计算出的所
有核的每秒计算利用
率。
CPUThresholdPercent 数字 CPU使用率告警门限
MemoryUsagePercent 数字 内存占用率
说明
● 服务器OS侧在安装iBMA
2.0并完全启动后，内存
占用率数据从iBMA 2.0
获取，与OS侧统计的内
存占用率一致。
● 服务器OS侧未安装iBMA
2.0或iBMA 2.0未完全启
动时，内存占用率数据
从Intel ME
（Management
Engine）获取，表示内
存带宽占用率，与OS侧
统计的内存容量占用率
不同。
MemoryThresholdPercen 数字 内存使用率告警门限
t
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 80

<!-- PDF 第 90 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
HardDiskThresholdPerce 数字 磁盘使用率告警门限
nt
MemoryCount 数字 内存个数
SmsEnabled 布尔 iBMA相关信息显示使能
LogicalDriveSummary 系统资源的逻辑盘信息
Count 数字 逻辑盘个数
Status 对象 逻辑盘的健康状态
StorageSummary 系统资源的存储控制器信息
Count 数字 存储控制器的个数
Status 对象 存储控制器的健康状态
HealthSummary 系统健康状态总览
CriticalAlarmCount 数字 当前系统中致命告警的数
量
MajorAlarmCount 数字 当前系统中严重告警的数
量
MinorAlarmCount 数字 当前系统中轻微告警的数
量
ProcessorSummary 系统资源的CPU信息
Count 数字 CPU个数
Model 字符串 CPU型号
Status 对象 CPU健康状态
MemorySummary 指定系统资源的内存信息
TotalSystemMemoryGiB 数字 系统总内存容量，单位为
GB
Status 对象 内存健康状态
PartitionLists 磁盘分区列表
PartitionName 字符串 分区名称
UsagePercent 数字 分区使用率
UsedCapacityGB 数字 分区使用容量
TotalCapacityGB 数字 分区总容量
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 81

<!-- PDF 第 91 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PowerState 字符串 系统资源的上电状态，包
括：
● On
● Off
iBMARunningStatus 字符串 iBMA运行状态
Chassis 机箱资源列表
Id 字符串 机箱资源的ID，为机箱在
机箱集合中的唯一标识
IndicatorLED 字符串 指定机箱资源的定位指示
灯的状态，包括：
● Lit
● Off
● Blinking
● Unknown
InletTemperature 数字 机箱资源的进风口温度
InletTempMinorAlarmThr 数字 进风口温度一般告警门限
eshold
InletTempMajorAlarmThr 数字 进风口温度严重告警门限
eshold
Power 机箱电源信息
PowerConsumedWatts 数字 设备的当前功率
PowerCapacityWatts 数字 指定电源模块的额定功率
PresentPSUNum 数字 在位电源个数
HighPowerThresholdWat 数字 功耗过高告警阈值
ts
Battery 机箱电池信息
RatedCapacityWattHour 数字 电池额定容量
RemainCapacityWattHou 数字 电池剩余容量
r
PresentBatteryNum 数字 在位电池个数
DriveSummary 指定机箱资源的硬盘状态聚合值
Count 数字 硬盘个数
Status 对象 硬盘健康状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 82

<!-- PDF 第 92 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
NetworkAdaptersSumma 指定机箱资源的网卡状态聚合值
ry
Count 数字 网卡个数
Status 对象 网卡健康状态
PowerSupplySummary 指定机箱资源的电源状态聚合值
Count 数字 电源个数
Status 对象 电源健康状态
● On
● Off
● PoweringOn
● PoweringOff
FanSummary 指定风扇传感器的信息
Count 数字 风扇感器的个数
Status 对象 风扇传感器的健康状态
DeviceMaxNum 单板部件最大个数
MemoryNum 数字 内存最大个数
PCIeNum 数字 PCIe卡最大个数
CPUNum 数字 CPU最大个数
DiskNum 数字 硬盘最大个数
PowerSupplyNum 数字 电源最大个数
FanNum 数字 风扇最大个数
MezzCardNum 数字 Mezz卡最大个数
SDCardNum 数字 SD卡最大个数
SDContollerNum 数字 SD控制器最大个数
SecurityModuleNum 数字 安全模块最大个数
BackupBatteryUnitNum 数字 备电单元最大个数
OCPNum 数字 OCP卡最大个数
3.2 Managers 资源的操作
Managers资源的属性及各属性支持的操作如表3-28所示。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 83

<!-- PDF 第 93 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
表3-28 Managers资源属性
URL 属性 说明 操作
/redfish/v1/ Name 管理集合资源的名称 GET
Managers
Members@od 管理资源成员数量 GET
ata.count
Members 管理资源列表，提供所有管理资 GET
源URL的引用
/redfish/v1/ Id 管理资源的ID GET
Managers/
Name 管理资源的名称 GET
manager_id
ManagerType 管理资源的类型 GET
FirmwareVersi 管理资源的FW版本 GET
on
UUID 管理资源的全局唯一标识符 GET/
PATCH
Model 管理资源的型号 GET
DateTime 管理资源的系统时间 GET
DateTimeLoca 管理资源的时区 GET/
lOffset PATCH
GraphicalCons 图形控制台属性 GET/
ole PATCH
SerialConsole 串口控制台属性 GET
LogServices 日志服务资源访问路径 GET
NetworkProto 指定管理资源支持的网络协议的 GET
col 访问路径
EthernetInterf 指定管理资源的网口信息的访问 GET
aces 路径
VirtualMedia 虚拟媒体资源访问路径 GET
Oem 自定义管理资源属性 GET/
POST/
PATCH
Actions 管理资源可执行的操作 POST
Links 相关资源的链接 GET
/redfish/v1/ Name iBMC网口集合资源的名称 GET
Managers/
Members@od iBMC网口成员数量 GET
manager_id/
ata.count
EthernetInterface
s
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 84

<!-- PDF 第 94 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Members iBMC网口资源列表，提供所有 GET
网口资源URL的引用
/redfish/v1/ Id 指定iBMC网口的ID GET
Managers/
Name 指定iBMC网口名称 GET
manager_id/
EthernetInterface
PermanentMA 指定iBMC网口的MAC地址。 GET
s/
CAddress
ethernetinterface
_id HostName iBMC主机名 GET/
PATCH
FQDN iBMC的全称域名 GET/
PATCH
VLAN 指定iBMC网口的VLAN信息 GET/
PATCH
IPv4Addresses 指定iBMC网口的IPv4信息 GET/
PATCH
IPv6Addresses 指定iBMC网口的IPv6信息 GET/
PATCH
IPv6StaticAddr 指定iBMC网口的静态IPv6信息 GET/
esses PATCH
IPv6DefaultGa 指定iBMC网口的IPv6网关地址。 GET/
teway PATCH
NameServers 指定iBMC网口地址为动态模式 GET/
时，所需的DNS服务器信息。 PATCH
Oem 自定义网口资源属性 GET/
PATCH
Link 网口关联资源 GET
/redfish/v1/ Name NIC集合资源的名称 GET
Managers/
Members@od NIC成员数量 GET
manager_id/NICs
ata.count
Members NIC资源列表，提供所有NIC资源 GET
URL的引用
/redfish/v1/ Id 指定NIC资源的Id GET
Managers/
Name 指定NIC资源的Name GET
manager_id/NICs/
nic_id
@odata.type 指定NIC资源的odata类型 GET
@odata.conte 指定NIC资源的odata context GET
xt
@odata.id 指定NIC资源的odata id GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 85

<!-- PDF 第 95 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
InterfaceEnabl 指定NIC资源的使能状态 GET/
ed PATCH
PermanentMA 指定NIC资源的MAC地址 GET
CAddress
HostName 指定NIC资源的主机名 GET/
PATCH
FQDN 指定NIC资源的全称域名 GET/
PATCH
VLAN 指定NIC资源的VLAN信息 GET/
PATCH
IPv4Addresses 指定NIC资源的IPv4地址信息 GET
IPv4StaticAddr 指定NIC资源的静态IPv4地址信 GET/
esses 息 PATCH
DHCPv4 指定NIC资源的DHCP v4信息 GET/
PATCH
IPv6StaticAddr 指定NIC资源的静态IPv6地址信 GET/
esses 息 PATCH
IPv6DefaultGa 指定NIC资源的IPv6默认网关 GET
teway
IPv6StaticDefa 指定NIC资源的静态IPv6默认网 GET/
ultGateways 关 PATCH
IPv6Addresses 指定NIC资源的IPv6地址信息 GET/
PATCH
DHCPv6 指定NIC资源的DHCP v6信息 GET/
PATCH
NameServers 指定NIC资源的域名服务器地址 GET
StaticNameSe 指定NIC资源的静态域名服务器 GET/
rvers 地址 PATCH
Oem 指定NIC资源的自定义属性 GET/
PATCH
Links 指定NIC资源的相关资源链接 GET
/redfish/v1/ Id iBMC网络协议资源ID GET
Managers/
Name iBMC网络协议资源名称 GET
manager_id/
NetworkProtocol
HostName iBMC主机名 GET
FQDN iBMC的全称域名 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 86

<!-- PDF 第 96 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Oem 自定义iBMC服务属性 GET/
PATCH
HTTP/HTTPS/ iBMC支持的服务信息，交换板 GET/
SNMP/ 不支持的服务显示null。 PATCH
VirtualMedia/
IPMI/SSH/
KVMIP/
SSDP/VNC
/redfish/v1/ Name 日志服务资源名称 GET
Managers/
Members@od 日志服务资源数量 GET
manager_id/
ata.count
LogServices
Members 指定日志服务资源节点的访问路 GET
径
/redfish/v1/ Name 指定日志服务资源的名称 GET
Managers/
MaxNumberO 最大可记录日志条数 GET
manager_id/
fRecords
LogServices/
log_name
OverWritePoli 到达最大条数时，日志的写策略 GET
cy
DateTime 时间 GET
DateTimeLoca 时区 GET
lOffset
ServiceEnable 启用状态 GET
d
Oem 自定义属性 GET
Actions 指定日志资源可执行的操作 GET/
POST
Entries 日志资源节点访问路径 GET
/redfish/v1/ Name 日志服务集合资源的名称 GET
Managers/
Members@od 日志资源数量 GET
manager_id/
ata.count
LogServices/
log_name/Entries
Members 指定日志资源节点的访问路径 GET
/redfish/v1/ Name 日志资源的名称 GET
Managers/
Description 日志资源描述信息 GET
manager_id/
LogServices/
Severity 安全级别 GET
log_name/
Entries/ Created 日志创建时间 GET
logentry_id
EntryType 日志类型 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 87

<!-- PDF 第 97 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Message 日志描述信息 GET
Oem 自定义属性 GET
/redfish/v1/ Id 安全服务资源ID GET
Managers/
Name 安全服务资源名称 GET
manager_id/
SecurityService
Links 证书列表 GET
SSHCiphers SSH协议加密算法，V3产品系列 GET/
仅CH121 V3支持 PATCH
SSHKexAlgorit SSH协议密钥交换算法，V3产品 GET/
hms 系列仅CH121 V3支持 PATCH
SSHMACs SSH协议消息认证算法，V3产品 GET/
系列仅CH121 V3支持 PATCH
SSHHostKeyAl SSH协议主机公钥算法，V3产品 GET/
gorithms 系列仅CH121 V3支持 PATCH
SSLCipherSuit SSL协议加密套件 GET/
es PATCH
RMCPCipherS RMCP协议加密套件 GET/
uites PATCH
/redfish/v1/ Id HTTPS证书资源ID GET
Managers/
Name HTTPS证书资源名称 GET
manager_id/
SecurityService/
X509Certificat SSL证书信息 GET
HttpsCert
eInformation
CertificateSign CSR信息 GET
ingRequest
Actions 证书资源可执行的操作 POST
/redfish/v1/ Id 虚拟媒体资源ID GET
Managers/
Name 虚拟媒体资源名称 GET
manager_id/
VirtualMedia/CD
MediaTypes 媒体镜像类型 GET
Image 镜像URI GET
ImageName 镜像名称 GET
ConnectedVia 连接方式 GET
Oem 自定义虚拟媒体属性 GET/
POST
Inserted 是否插入 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 88

<!-- PDF 第 98 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
EncryptionEna VMM加密使能 GET/
bled PATCH
Actions 可以在虚拟媒体资源上执行的操 POST
作
/redfish/v1/ Id 虚拟SP U盘资源ID GET
Managers/
Name 虚拟SP U盘资源名称 GET
manager_id/
VirtualMedia/
MediaTypes 媒体镜像类型 GET
USBStick
Image 镜像URI GET
ImageName 镜像名称 GET
ConnectedVia 连接方式 GET
Inserted 是否插入 GET
/redfish/v1/ Id 虚拟iBMA U盘资源ID GET
Managers/
Name 虚拟iBMA U盘资源名称 GET
manager_id/
VirtualMedia/
MediaTypes 媒体镜像类型 GET
iBMAUSBStick
Image 镜像URI(当前不支持) GET
ImageName 镜像名称(当前不支持) GET
ConnectedVia 连接方式 GET
Inserted 是否插入 GET
Oem 自定义虚拟U盘属性 GET/
POST
iBMAPacketInf iBMA U盘上安装包信息 GET
ormation
iBMAPacketSt iBMA安装包可使用状态 GET
atus
Actions 链接断开虚拟iBMA U盘 POST
/redfish/v1/ Id SNMP资源ID GET
Managers/
Name SNMP资源名称 GET
manager_id/
SnmpService
SnmpV1Enabl SNMP协议版本1使能状态 GET/
ed PATCH
SnmpV2CEnab SNMP协议版本2使能状态 GET/
led PATCH
SnmpV3Enabl SNMP协议版本3使能状态 GET
ed
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 89

<!-- PDF 第 99 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
LongPassword 超长口令使能状态 GET/
Enabled PATCH
ReadOnlyCom 只读团体名 GET/
munity PATCH
ReadWriteCo 读写团体名 GET/
mmunity PATCH
SnmpV3AuthP V3鉴权算法 GET/
rotocol PATCH
SnmpV3PrivPr V3加密算法 GET/
otocol PATCH
SnmpTrapNotif 告警Trap属性 GET/
ication PATCH
Actions 发送测试事件 POST
Links 登录规则 GET
/redfish/v1/ MaximumNu KVM最大会话数 GET
Managers/ mberOfSessio
manager_id/ ns
KvmService
NumberOfActi KVM当前会话数 GET
vatedSessions
EncryptionConf KVM加密可配置状态 GET
igurable
EncryptionEna KVM加密使能 GET/
bled PATCH
PersistentUSB 虚拟键盘、鼠标持续连接使能 GET/
ConnectionEn PATCH
abled
SessionTimeo 会话超时时间 GET/
utMinutes PATCH
/redfish/v1/ Id 诊断服务资源ID GET
Managers/
Name 诊断服务资源名称 GET
manager_id/
DiagnosticService
VideoRecordin 录像使能 GET/
gEnabled PATCH
ScreenShotEn 最后一屏使能 GET/
abled PATCH
BlackBoxEnabl 黑匣子功能 GET/
ed PATCH
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 90

<!-- PDF 第 100 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
SerialPortData 系统串口数据记录功能 GET/
Enabled PATCH
VideoPlayback 录像回放数目 GET
ConnNum
VideoRecordIn 录像信息 GET
fo
ScreenShotCre 截屏图片时间信息 GET
ateTime
WorkRecord 工作记录资源访问路径 GET
Actions 诊断服务资源上执行的操作 POST
/redfish/v1/ Id 工作记录资源ID GET
Managers/
Name 工作记录资源名称 GET
manager_id/
DiagnosticService
NextAvailableI 下一个可用的工作记录ID GET
/WorkRecord
d
Records 工作记录列表详细信息 GET
Actions 工作记录资源上执行的操作 POST
/redfish/v1/ Description NTP描述信息 GET
Managers/
ServiceEnable NTP使能 GET/
manager_id/
d PATCH
NtpService
PreferredNtpS 主选服务器地址 GET/
erver PATCH
AlternateNtpS 备选服务器地址 GET/
erver PATCH
ExtraNtpServe 拓展的服务器地址 GET/
r PATCH
NtpServerCou 支持的NTP 服务器的个数 GET
nt
NtpAddressOri NTP模式 GET/
gin PATCH
MinPollingInte 最小轮询间隔值，间隔时间为2 GET/
rval 的幂次方秒， 如：6 （2^6=64 PATCH
秒）。默认值为6（64秒），取
值范围是3(8秒) 到17 (36小时)
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 91

<!-- PDF 第 101 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
MaxPollingInt 最大轮询间隔值，间隔时间为2 GET/
erval 的幂次方秒， 如：6 （2^6=64 PATCH
秒）。默认值为10（17分钟），
取值范围是3(8秒) 到17 (36小
时)
ServerAuthent 服务器身份认证使能 GET/
icationEnabled PATCH
NTPKeyStatus NTP组密钥的状态 GET
Actions NTP组密钥导入操作 POST
/redfish/v1/ Id SMTP服务资源ID GET
Managers/
Name SMTP服务资源名称 GET
manager_id/
SmtpService
ServiceEnable SMTP使能 GET/
d PATCH
ServerAddress SMTP服务器地址 GET/
PATCH
TLSEnabled 是否启用TLS GET/
PATCH
AnonymousLo 是否使用匿名 GET/
ginEnabled PATCH
SenderUserNa 发件人用户名 GET/
me PATCH
SenderPasswo 发件人密码 GET/
rd PATCH
SenderAddress 发件人电子邮箱 GET/
PATCH
EmailSubject 邮件主题 GET/
PATCH
EmailSubjectC 主题附加信息 GET/
ontains PATCH
AlarmSeverity 发送的告警级别 GET/
PATCH
RecipientAddr 接收的电子邮箱信息 –
esses
MemberId 序号 GET
Enabled 启用状态 GET/
PATCH
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 92

<!-- PDF 第 102 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
EmailAddress 收件人电子邮箱地址 GET/
PATCH
Description 描述 GET/
PATCH
Actions SMTP资源可执行的操作 POST
Id SMTP资源ID GET
Name SMTP服务资源名称 GET
/redfish/v1/ Id Syslog服务资源ID GET
Managers/
Name Syslog服务资源名称 GET
manager_id/
SyslogService
ServiceEnable Syslog服务使能 GET/
d PATCH
MessageForm 消息格式 GET/
at PATCH
ServerIdentity 主机标识 GET/
Source PATCH
AlarmSeverity 告警级别 GET/
PATCH
TransmissionP 传输协议 GET/
rotocol PATCH
Authenticate 认证模式 GET/
Mode PATCH
RootCertificat 根证书信息 GET
e
ClientCertifica 本地证书信息 GET
te
SyslogServers Syslog服务器 –
MemberId 数组序号 GET
Enabled 通道使能 GET/
PATCH
Address 服务器地址 GET/
PATCH
Port 服务器端口号 GET/
PATCH
LogType 日志类型 GET/
PATCH
Actions Syslog资源可执行的操作 POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 93

<!-- PDF 第 103 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
/redfish/v1/ SSLEncryption SSL加密使能 GET/
Managers/ Enabled PATCH
manager_id/
Password 密码 GET/
VncService
PATCH
PasswordValid 密码有效期 GET
ityDays
KeyboardLayo 键盘布局 GET/
ut PATCH
MaximumNu 最大会话数 GET
mberOfSessio
ns
NumberOfActi 当前会话数 GET
vatedSessions
SessionTimeo 会话超时时间 GET/
utMinutes PATCH
SessionMode 会话模式 GET
LoginRule 登录规则 GET/
PATCH
Links 相关资源的链接 GET
/redfish/v1/ Id SP服务资源ID GET
Managers/
Name SP服务资源名称 GET
manager_id/
SpService
SPStartEnable 是否从SP启动使能 GET/
d PATCH
SysRestartDel OS重启延时时间 GET/
aySeconds PATCH
Version SP版本信息 GET
SPRAID 指定SP的RAID卡配置的访问路径 GET
SPOSInstallPar 指定SP的OS配置的访问路径 GET
a
SPFWUpdate 指定SP的升级资源的访问路径 GET
SPResult 指定SP的配置结果的访问路径 GET
SPCfg 指定SP的自身配置的访问路径 GET
DeviceInfo 指定SP的硬件信息的访问路径 GET
FileList SP配置文件列表 GET
Actions SP服务资源可执行的操作 POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 94

<!-- PDF 第 104 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
/redfish/v1/ – SP的RAID卡配置集合资源 POST
Managers/
Name RAID卡配置集合资源的名称 GET
manager_id/
SpService/SPRAID
Members@od RAID卡配置资源成员数量 GET
ata.count
Members RAID卡配置资源列表，提供所有 GET
RAID卡配置资源URL的引用
/redfish/v1/ Id RAID卡配置资源ID GET
Managers/
Name RAID卡配置资源名称 GET
manager_id/
SpService/
RAID RAID卡配置相关属性 GET
SPRAID/raidid
/redfish/v1/ – SP的OS安装配置集合资源 POST
Managers/
Name OS安装配置集合资源的名称 GET
manager_id/
SpService/
Members@od OS安装配置资源成员数量 GET
SPOSInstallPara
ata.count
Members OS安装配置资源列表，提供所有 GET
OS安装配置资源URL的引用
/redfish/v1/ Id OS安装配置资源ID GET
Managers/
Name OS安装配置资源名称 GET
manager_id/
SpService/
InstallMode 安装模式 GET
SPOSInstallPara/
osid OSType OS类型 GET
CDKey OS系统安装秘钥 GET
RootPwd 根用户密码 GET
HostName 主机名 GET
Autopart 是否自动分区 GET
Language 语言 GET
TimeZone 时区 GET
Keyboard 键盘类型 GET
Position 安装路径 GET
CheckFirmwar 是否校验固件 GET
e
Partition 分区 GET
Software 安装软件列表 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 95

<!-- PDF 第 105 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
FirstBootScript 是否执行客户自定义首次启动脚 GET
本
/redfish/v1/ Name 配置结果集合资源的名称 GET
Managers/
Members@od 配置结果资源成员数量 GET
manager_id/
ata.count
SpService/
SPResult
Members 配置结果资源列表，提供所有配 GET
置结果资源URL的引用
/redfish/v1/ Id 配置结果资源ID GET
Managers/
Name 配置结果资源名称 GET
manager_id/
SpService/
SPResult/resultid
/redfish/v1/ Name 升级集合资源的名称 GET
Managers/
Members@od 升级集合资源成员数量 GET
manager_id/
ata.count
SpService/
SPFWUpdate
Members 升级资源列表，提供所有升级资 GET
源URL的引用
/redfish/v1/ Id 升级资源ID GET
Managers/
Name 升级资源名称 GET
manager_id/
SpService/
TransferState 文件传输状态 GET
SPFWUpdate/
updetaid TransferFileNa 传输的文件名 GET
me
TransferProgre 文件传输进度 GET
ssPercent
UpgradeProgr 升级进度 GET
ess
Messages 提示消息 GET
FileList 文件列表 GET
Actions 升级资源可执行的操作 POST
/redfish/v1/ Id 配置结果资源ID GET
Managers/
Name 配置结果资源名称 GET
manager_id/
SpService/
PCIeCards PCIe卡信息 GET
DeviceInfo
/redfish/v1/ ReportTime FDM故障诊断报告生成时间 GET
Managers/
AutoUpdate 是否支持自动刷新 GET
manager_id/
FDMService
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 96

<!-- PDF 第 106 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
RefreshInterva 自动刷新时间 GET/
lHours PATCH
PFAETimeDays 诊断数据时间段 GET/
PATCH
HealthReport 健康报告信息 GET
DiagnoseFailu FDM IERR诊断失败可配置的处 GET/
rePolicy 理策略 PATCH
DeviceTree 设备树信息 GET
Actions 故障预警资源可执行的操作 POST
/redfish/v1/ Id LLDP资源ID GET
Managers/
Name LLDP资源名称 GET
manager_id/
LldpService
Description LLDP资源描述信息 GET
LldpEnabled LLDP服务使能状态 GET/
PATCH
WorkMode LLDP服务工作状态 GET/
PATCH
TxDelaySecon LLDP报文发送延时 GET/
ds PATCH
TxIntervalSeco LLDP报文发送周期 GET/
nds PATCH
TxHold LLDP报文在邻居节点保持时间倍 GET/
数 PATCH
/redfish/v1/ Id EnergySavingService资源ID GET
Managers/
Name EnergySavingService资源名称 GET
manager_id/
EnergySavingServ
Description EnergySavingService资源描述信 GET
ice
息
ServiceEnable 智能节能服务使能状态 GET/
d PATCH
DeactiveThres 取消智能节能配置的门限 –
hold
LogicalCoreCp 逻辑核cpu占有率 GET/
uUtilisePercen PATCH
ts
ExpectedDeact 期望取消智能节能时使用的配置 –
iveConfigurati
on
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 97

<!-- PDF 第 107 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
DEMTEnabled DEMT的使能状态 GET/
PATCH
PowerControl 电源控制参数 –
PowerMode 期望的电源工作模式 GET/
PATCH
ActivePSU 期望激活使用的PSU GET/
PATCH
ExpectedActiv 期望生效的智能节能配置 –
eConfiguratio
n
DEMTEnabled DEMT的使能状态 GET/
PATCH
PowerControl 电源控制参数 –
PowerMode 期望的电源工作模式 GET/
PATCH
ActivePSU 期望激活使用的PSU GET/
PATCH
ActualActiveC 实际生效的智能节能配置 –
onfiguration
DEMTEnabled DEMT的使能状态 GET/
PATCH
PowerControl 电源控制参数 –
PowerMode 实际的电源工作模式 GET/
PATCH
ActivePSU 实际激活使用的PSU GET/
PATCH
/redfish/v1/ Id USBMgmtService资源ID GET
Managers/
Name USBMgmtService资源名称 GET
manager_id/
USBMgmtService
Description USBMgmtService资源描述信息 GET
ServiceEnable USB管理服务的使能状态 GET/
d PATCH
USBDevicePre iBMC直连管理接口上是否有USB GET
sence 设备在位
/redfish/v1/ Id WirelessService资源ID GET
Managers/
Name WirelessService资源名称 GET
manager_id/
WirelessService
Description WirelessService资源描述信息 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 98

<!-- PDF 第 108 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
ServiceEnable Wireless服务的使能状态 GET/
d PATCH
InactivityTime 无线网络自动关闭的超时限制 GET/
outMinutes PATCH
WifiInfo Wi-Fi功能配置信息 GET/
PATCH
### 3.2.1 查询管理集合资源信息
命令功能
查询服务器当前管理集合资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-29 查询管理集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 99

<!-- PDF 第 109 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers",
"@odata.id": "/redfish/v1/Managers",
"@odata.type": "#ManagerCollection.ManagerCollection",
"Name": "Manager Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
}
响应码：200
输出说明
表3-30 管理集合资源信息
字段 类型 说明
@odata.context 字符串 管理集合资源模型的
OData描述信息
@odata.id 字符串 管理集合资源节点的访问
路径
@odata.type 字符串 管理集合资源类型
Name 字符串 管理集合资源的名称
Members@odata.count 数字 当前管理资源数量
Members 管理资源列表
@odata.id 字符串 单个管理资源节点的访问
路径
### 3.2.2 查询指定管理资源信息
命令功能
查询服务器指定管理资源信息，当前仅可查询服务器自身iBMC管理资源信息。
命令格式
操作类型：GET
URL:https://device_ip/redfish/v1/Managers/manager_id
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 100

<!-- PDF 第 110 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-31 查询指定管理资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 101

<!-- PDF 第 111 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/$entity",
"@odata.id": "/redfish/v1/Managers/1",
"@odata.type": "#Manager.v1_3_0.Manager",
"Id": "1",
"Name": "Manager",
"ManagerType": "BMC",
"FirmwareVersion": "2.70",
"UUID": "36E6957C-1DD2-11B2-87FD-0018E1C5D866",
"Model": "iBMC",
"DateTime": "2017-05-22T17:06:19+00:00",
"Status": {
"Health": "Ok",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"DateTimeLocalOffset": "GMT",
"GraphicalConsole": {
"ServiceEnabled": true,
"ConnectTypesSupported": [
"KVMIP"
],
"MaxConcurrentSessions": 2
},
"LogServices": {
"@odata.id": "/redfish/v1/Managers/1/LogServices"
},
"SerialConsole": {
"ServiceEnabled": true,
"ConnectTypesSupported": [
"IPMI"
],
"MaxConcurrentSessions": 1
},
"NetworkProtocol": {
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol"
},
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces"
},
"VirtualMedia": {
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia"
},
"Oem": {
"Huawei": {
"HostName": "huawei",
"TimeZoneConfigurable": true,
"DefaultIPv4Info": {
"IPMode": "Static",
"IPv4Address": "device_ip"
},
"DeviceIPv4": "device_ip",
"DeviceIPv6": "fd00::6516",
"DomainName": "huawei",
"LanguageSet": "en,zh,ja,fr",
"BMCUpTime": "0 days 00h:10m:53s",
"ProductUniqueID": "0x10200",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 102

<!-- PDF 第 112 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"PlatformType": "0x10",
"SPStatus": "SPIsWorking",
"DSTEnabled": true,
"RemoteOEMInfo": [
1,
2,
3
],
"DeviceLocation": null,
"Stateless": {
"SysManagerId": null,
"SysManagerIP": "10.10.10.1",
"SysManagerPort": 26957,
"ControlPowerOnEnabled": true,
"AutoSearchEnabled": false
},
"SystemManagerInfo": {
"Id": "d6ef51d3-244f-4d09-a45a-6fae9b71f0d4",
"Name": "FusionDirector",
"Ip": "192.168.2.100",
"LockedTime": "2019-03-16 15:26:13"
},
"LoginRule": [
{
"MemberId": "Rule1",
"RuleEnabled": false,
"StartTime": null,
"EndTime": null,
"IP": null,
"Mac": null
},
{
"MemberId": "Rule2",
"RuleEnabled": false,
"StartTime": null,
"EndTime": null,
"IP": null,
"Mac": null
},
{
"MemberId": "Rule3",
"RuleEnabled": false,
"StartTime": null,
"EndTime": null,
"IP": null,
"Mac": null
}
],
"SecurityService": {
"@odata.id": "/redfish/v1/Managers/1/SecurityService"
},
"SnmpService": {
"@odata.id": "/redfish/v1/Managers/1/SnmpService"
},
"LldpService": {
"@odata.id": "/redfish/v1/Managers/1/LldpService"
},
"USBMgmtService": {
"@odata.id": "/redfish/v1/Managers/1/USBMgmtService"
},
"WirelessService": {
"@odata.id": "/redfish/v1/Managers/1/WirelessService "
},
"EnergySavingService": {
"@odata.id": "/redfish/v1/Managers/1/EnergySavingService"
},
"SmtpService": {
"@odata.id": "/redfish/v1/Managers/1/SmtpService"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 103

<!-- PDF 第 113 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SyslogService": {
"@odata.id": "/redfish/v1/Managers/1/SyslogService"
},
"KvmService": {
"@odata.id": "/redfish/v1/Managers/1/KvmService"
},
"DiagnosticService": {
"@odata.id": "/redfish/v1/Managers/1/DiagnosticService"
},
"NtpService": {
"@odata.id": "/redfish/v1/Managers/1/NtpService"
},
"VncService": {
"@odata.id": "/redfish/v1/Managers/1/VncService"
},
"SPService": {
"@odata.id": "/redfish/v1/Managers/1/SPService"
},
"FDMService": {
"@odata.id": "/redfish/v1/Managers/1/FDMService"
},
"LicenseService": {
"@odata.id": "/redfish/v1/Managers/1/LicenseService"
},
"FusionPartition": "DualSystem",
"RemoteBMCIPv4Address": "device_ip",
"VGAUSBDVDEnabled": true,
"FlashWriteProtectState": "flash_protect_mode",
"Platform": "platform",
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/NICs"
}
}
},
"Actions": {
"#Manager.Reset": {
"target": "/redfish/v1/Managers/1/Actions/Manager.Reset",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/ResetActionInfo"
},
"Oem": {
"Huawei": {
"#Manager.DeleteLanguage": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.DeleteLanguage",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DeleteLanguageActionInfo"
},
"#Manager.RestoreFactory": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.RestoreFactory",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/RestoreFactoryActionInfo"
},
"#Manager.RollBack": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.RollBack",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/RollBackActionInfo"
},
"#Manager.Dump": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.Dump",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DumpActionInfo"
},
"#Manager.ExportConfiguration": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ExportConfiguration",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/ExportConfigurationActionInfo"
},
"#Manager.ImportConfiguration": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ImportConfiguration",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/ImportConfigurationActionInfo"
},
"#Manager.PowerOnPermit": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.PowerOnPermit",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/PowerOnPermitActionInfo"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 104

<!-- PDF 第 114 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"#Manager.GeneralDownload": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.GeneralDownload",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/GeneralDownloadActionInfo"
},
"#Manager.SetFusionPartition": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.SetFusionPartition",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SetFusionPartitionActionInfo"
}
}
}
},
"Links": {
"ManagerForServers": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
],
"ManagerForChassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
]
}
}
响应码：200
输出说明
表3-32 指定管理资源信息
字段 类型 说明
@odata.context 字符串 指定管理资源模型的
OData描述信息
@odata.id 字符串 指定管理资源节点的访问
路径
@odata.type 字符串 指定管理资源类型
Id 字符串 指定管理资源的ID
Name 字符串 指定管理资源的名称
ManagerType 字符串 指定管理资源的详细类型
包括：
● BMC
FirmwareVersion 字符串 指定管理资源的FW版本号
UUID 字符串 指定管理资源的全局唯一
标识符
Model 字符串 指定管理资源的型号
DateTime 字符串 指定管理资源的系统时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 105

<!-- PDF 第 115 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 指定管理资源的状态，包
括：
● Health：管理资源健康
状态
● State：管理资源使能
状态
● Severity：管理资源的
自定义健康状态
DateTimeLocalOffset 字符串 指定管理资源的时区
GraphicalConsole 图形控制台属性
ServiceEnabled 布尔 图形控制台启用状态，包
括：
● true
● false
ConnectTypesSupported 数组 图形控制台支持连接类
型。
包括：
● KVMIP
● OEM
MaxConcurrentSessions 数字 图形控制台最大连接数。
LogServices 对象 日志服务资源访问路径
SerialConsole 串口控制台属性
ServiceEnabled 布尔 串口控制台使能状态，包
括：
● true
● false
ConnectTypesSupported 数组 串口控制台支持的连接类
型。
包括：
● SSH
● Telnet
● IPMI
● Oem
MaxConcurrentSessions 数字 串口控制台最大连接数。
NetworkProtocol 对象 指定管理资源支持的网络
协议的访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 106

<!-- PDF 第 116 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
EthernetInterfaces 对象 指定管理资源的网口信息
的访问路径
VirtualMedia 对象 虚拟媒体资源访问路径
Oem.Huawei 自定义属性功能
HostName 字符串 BMC主机名
TimeZoneConfigurable 布尔 是否支持设置时区
DefaultIPv4Info 对象 默认IPV4信息
IPMode 字符串 IPV4模式
IPv4Address 字符串 出厂默认IPV4地址
DeviceIPv4 字符串 BMC的IPV4地址
DeviceIPv6 字符串 BMC的IPV6地址
DomainName 字符串 BMC主机域名
LanguageSet 字符串 语言支持信息
BMCUpTime 字符串 BMC运行时间
ProductUniqueID 字符串 产品唯一识别ID
PlatformType 字符串 平台识别
SPStatus 枚举 SP状态包括：
● SPIsWorking
● SPIsOperable
● BIOSNeedsUpdate
● OSIsPoweredOff
● iBMCNeedsUpdate
● SPNeedsUpdate
● SPPartitionTableNotEx
ist
DSTEnabled 布尔 夏令时使能状态，包括：
● true
● false
RemoteOEMInfo 数组 第三方共享信息
DeviceLocation 字符串 位置信息
Stateless 无状态计算
SysManagerId 字符串 管理服务器ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 107

<!-- PDF 第 117 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SysManagerIP 字符串 管理服务器IP
SysManagerPort 数字 管理服务器端口
ControlPowerOnEnabled 布尔 是否允许受控上电
AutoSearchEnabled 布尔 是否启用自动发现
SystemManagerInfo 上层管理软件纳管信息
Id 字符串 上层管理软件ID
Name 字符串 上层管理软件Name
Ip 字符串 上层管理软件IP
LockedTime 字符串 上层管理软件纳管锁定
iBMC的时间
LoginRule 登录规则
MemberId 字符串 登录规则的编号
RuleEnabled 布尔 登录规则的使能状态
StartTime 字符串 时间字符串
格式：
YYYY-MM-DD HH:MM
YYYY-MM-DD
HH:MM
EndTime 字符串 时间字符串
格式：
YYYY-MM-DD HH:MM
YYYY-MM-DD
HH:MM
IP 字符串 IPv4地址
格式：
xxx.xxx.xxx.xxx
xxx.xxx.xxx.xxx/mask
xxx.xxx.xxx.xxx
Mac 字符串 MAC地址
格式：
xx:xx:xx
xx:xx:xx:xx:xx:xx
SecurityService 对象 安全服务资源访问路径
SnmpService 对象 SNMP资源访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 108

<!-- PDF 第 118 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
LldpService 对象 LLDP资源访问路径
USBMgmtService 对象 USBMgmt资源访问路径
WirelessService 对象 Wireless资源访问路径
EnergySavingService 对象 EnergySaving资源访问路
径
SmtpService 对象 SMTP资源访问路径
SyslogService 对象 Syslog资源访问路径
KvmService 对象 KVM资源访问路径
DiagnosticService 对象 诊断服务资源访问路径
SmsService 对象 SmsService资源访问路径
NtpService 对象 NTP配置资源访问路径
VncService 对象 VNC资源访问路径
SPService 对象 SP资源访问路径
LicenseService 对象 License资源访问路径
FDMService 对象 FDMService资源访问路径
FusionPartition 字符串 服务器当前系统模式，只
有9008 V5和RH8100 V3
的系统A支持。包括：
● SingleSystem
● DualSystem
RemoteBMCIPv4Address 字符串 远端BMC的IP地址，9008
V5和RH8100 V3切换到双
系统模式下才支持。
VGAUSBDVDEnabled 布尔 BMC VGA/USB/DVD/端口
使能状态，9008 V5和
RH8100 V3切换到双系统
模式下才支持。包括：
● true
● false
FlashWriteProtectState 字符串 当前flash的状态.包括：
● ReadOnly
● ReadWrite
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 109

<!-- PDF 第 119 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Platform 字符串 当前Platform的类型包
括：
● Arm
● X86
EthernetInterfaces 对象 NIC集合资源访问路径
Actions 指定管理资源可执行的操作
Manager.Reset 对象 重启服务器
Oem. Huawei 自定义属性功能
Manager.DeleteLanguag 对象 卸载语言
e
target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
Manager.RestoreFactory 对象 恢复出厂设置
Manager.RollBack 对象 iBMC镜像切换
Manager.Dump 对象 一键收集
Manager.ExportConfigur 对象 导出BIOS、BMC和RAID
ation 控制器配置
Manager.ImportConfigur 对象 导入BIOS、BMC、RAID
ation 控制器配置
Manager.PowerOnPermit 对象 受控上电
Manager.GeneralDownlo 对象 下载BMC文件
ad
Manager.SetFusionPartiti 对象 切换系统模式为单系统或
on 双系统
Links 指定管理资源的相关对象
ManagerForServers 数组 相关服务器管理资源的链
接
ManagerForChassis 数组 相关机箱管理资源的链接
### 3.2.3 修改指定管理资源信息
命令功能
修改服务器指定管理资源信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 110

<!-- PDF 第 120 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"UUID": uuid_value,
"DateTimeLocalOffset": datetimelocaloffset_value,
"GraphicalConsole": {
"ServiceEnabled": serviceenabled_value
},
"Oem": {
"Huawei": {
"DSTEnabled": dst_value,
"RemoteOEMInfo": remote_value,
"DeviceLocation":device_value,
"Stateless": {
"SysManagerId": sysmanagerid_value,
"SysManagerIP": sysmanagerip_value,
"SysManagerPort": sysmanagerport_value,
"ControlPowerOnEnabled": control_value,
"AutoSearchEnabled": auto_value,
"VGAUSBDVDEnabled": vga_value
},
"SystemManagerInfo": {
"Id": system_manager_id_value,
"Name": system_manager_name_value,
"Ip": system_manager_ip_value,
"LockedTime": system_manager_locked_time_value
},
"LoginRule": [
{
"RuleEnabled": ruable_value,
"StartTime": strat_time_value,
"EndTime": end_time_value,
"IP": ip_value,
"Mac": mac_value
}
]
}
}
}
参数说明
表3-33 修改指定管理资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 111

<!-- PDF 第 121 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
uuid_value 管理资源的UUID ● 格式满足正则表达式：
^[0-9A-F]{8}-[0-9A-F]
{4}-[0-9A-F]{4}-
[0-9A-F]{4}-[0-9A-F]
{12}$
● 00000000-0000-0000-
0000-000000000000
代表恢复UUID为默认
值
● 单板AC掉电后自动恢
复为默认值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 112

<!-- PDF 第 122 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
datetimelocaloffset_valu 管理资源的时区 ● 时间偏移
e
格式：+hh:mm或-hh:mm
取值范围：-12:00～
+14:00
示例：+08:59；
格式：UTC+hh:mm或
UTC-hh:mm
取值范围：UTC-12:00～
UTC+14:00
示例：UTC+8:00；
格式：GMT+hh:mm或
GMT-hh:mm
取值范围：GMT-12:00～
GMT+14:00
示例：GMT+8:00；
● 时区名称
示例：Asia/
Shanghai， America/
New_York
说明
● 默认值：“UTC”
● 当修改值不带时区标
准名或是时区名称
时，默认采用UTC时
间
serviceenabled_value 图形控制台使能状态 ● true
● false
dst_value 夏令时使能状态 ● true
● false
remote_value 第三方共享信息 0~255
device_value 位置信息 字符串类型值
sysmanagerid_value 管理服务器ID 字符串类型值
Sysmanagerip_value 管理服务器IP IPv4地址
Sysmanagerport_value 管理服务器端口 1~65535
control_value 是否允许受控上电 ● true
● false
说明
E9000H为预留接口，暂不
支持
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 113

<!-- PDF 第 123 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auto_value 是否启用自动发现 ● true
● false
vga_value 是否启用VGA，USB， ● true
DVD
● false
system_manager_id_valu 上层管理软件的ID ● 字符串类型值
e
system_manager_name_ 上层管理软件的Name ● 字符串类型值
value
system_manager_ip_valu 上层管理软件IP ● 字符串类型值
e
system_manager_locked_ 上层管理软件纳管锁定 ● 字符串类型值
time_value iBMC的时间
ruable _value 启用状态 ● true
● false
strat_time_value 开始时间 时间字符串
格式：
YYYY-MM-DD HH:MM,
YYYY-MM-DD,
HH:MM
end_time_value 结束时间 时间字符串
格式：
YYYY-MM-DD HH:MM,
YYYY-MM-DD,
HH:MM
ip_value IP IPv4
mac_value MAC MAC
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 114

<!-- PDF 第 124 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"Oem": {
"Huawei": {
"RemoteOEMInfo": [
0
],
"DeviceLocation": "",
"Stateless": {
"SysManagerId": "ZQ",
"ControlPowerOnEnabled": true,
"AutoSearchEnabled": false
},
"LoginRule": [
{
"RuleEnabled": false,
"StartTime": "",
"EndTime": "",
"IP": "",
"Mac": ""
}
]
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/$entity",
"@odata.id": "/redfish/v1/Managers/1",
"@odata.type": "#Manager.v1_3_0.Manager",
"Id": "1",
"Name": "Manager",
"ManagerType": "BMC",
"FirmwareVersion": "2.50",
"UUID": "2BFF4014-1DD2-11B2-818C-0018E1C5D866",
"Model": "iBMC",
"DateTime": "2017-05-22T20:36:48+14:00",
"Status": {
"Health": "Ok",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"DateTimeLocalOffset": "GMT+14:00",
"GraphicalConsole": {
"ServiceEnabled": true,
"ConnectTypesSupported": [
"KVMIP"
],
"MaxConcurrentSessions": 2
},
"LogServices": {
"@odata.id": "/redfish/v1/Managers/1/LogServices"
},
"SerialConsole": {
"ServiceEnabled": true,
"ConnectTypesSupported": [
"IPMI"
],
"MaxConcurrentSessions": 1
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 115

<!-- PDF 第 125 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"NetworkProtocol": {
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol"
},
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces"
},
"VirtualMedia": {
"@odata.id": "/redfish/v1/Managers/1/VirtualMedia"
},
"Oem": {
"Huawei": {
"HostName": "huawei",
"TimeZoneConfigurable": true,
"DefaultIPv4Info": {
"IPMode": "Static",
"IPv4Address": "device_ip"
},
"DeviceIPv4": "device_ip",
"DeviceIPv6": "fd00::6516",
"DomainName": "huawei",
"LanguageSet": "en,zh,ja,fr",
"BMCUpTime": "0 days 00h:10m:53s",
"ProductUniqueID": "0x10f00",
"PlatformType": "0x10",
"SPStatus": "SPIsWorking",
"DSTEnabled": true,
"RemoteOEMInfo": [0],
"DeviceLocation": null,
"Stateless": {
"SysManagerId": "ZQ",
"SysManagerIP": "10.10.10.1",
"SysManagerPort": 26957,
"ControlPowerOnEnabled": true,
"AutoSearchEnabled": false
},
"SystemManagerInfo": {
"Id": "d6ef51d3-244f-4d09-a45a-6fae9b71f0d4",
"Name": "FusionDirector",
"Ip": "192.168.2.100",
"LockedTime": "2019-03-16 15:26:13"
},
"LoginRule": [
{
"MemberId": "Rule1",
"RuleEnabled": false,
"StartTime": null,
"EndTime": null,
"IP": null,
"Mac": null
},
{
"MemberId": "Rule2",
"RuleEnabled": false,
"StartTime": null,
"EndTime": null,
"IP": null,
"Mac": null
},
{
"MemberId": "Rule3",
"RuleEnabled": false,
"StartTime": null,
"EndTime": null,
"IP": null,
"Mac": null
}
],
"SecurityService": {
"@odata.id": "/redfish/v1/Managers/1/SecurityService"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 116

<!-- PDF 第 126 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
"SnmpService": {
"@odata.id": "/redfish/v1/Managers/1/SnmpService"
},
"LldpService": {
"@odata.id": "/redfish/v1/Managers/1/LldpService"
},
"USBMgmtService": {
"@odata.id": "/redfish/v1/Managers/1/USBMgmtService"
},
"WirelessService": {
"@odata.id": "/redfish/v1/Managers/1/WirelessService "
},
"EnergySavingService": {
"@odata.id": "/redfish/v1/Managers/1/EnergySavingService"
},
"SmtpService": {
"@odata.id": "/redfish/v1/Managers/1/SmtpService"
},
"SyslogService": {
"@odata.id": "/redfish/v1/Managers/1/SyslogService"
},
"KvmService": {
"@odata.id": "/redfish/v1/Managers/1/KvmService"
},
"DiagnosticService": {
"@odata.id": "/redfish/v1/Managers/1/DiagnosticService"
},
"NtpService": {
"@odata.id": "/redfish/v1/Managers/1/NtpService"
},
"VncService": {
"@odata.id": "/redfish/v1/Managers/1/VncService"
},
"SPService": {
"@odata.id": "/redfish/v1/Managers/1/SPService"
},
"FDMService": {
"@odata.id": "/redfish/v1/Managers/1/FDMService"
},
"LicenseService": {
"@odata.id": "/redfish/v1/Managers/1/LicenseService"
},
"FusionPartition": "DualSystem",
"RemoteBMCIPv4Address": "device_ip",
"VGAUSBDVDEnabled": true,
"FlashWriteProtectState": "flash_protect_mode",
"Platform": "platform",
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Managers/1/NICs"
}
}
},
"Actions": {
"#Manager.Reset": {
"target": "/redfish/v1/Managers/1/Actions/Manager.Reset",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/ResetActionInfo"
},
"Oem": {
"Huawei": {
"#Manager.DeleteLanguage": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.DeleteLanguage",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DeleteLanguageActionInfo"
},
"#Manager.RestoreFactory": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.RestoreFactory",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/RestoreFactoryActionInfo"
},
"#Manager.RollBack": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 117

<!-- PDF 第 127 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.RollBack",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/RollBackActionInfo"
},
"#Manager.Dump": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.Dump",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DumpActionInfo"
},
"#Manager.ExportConfiguration": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ExportConfiguration",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/ExportConfigurationActionInfo"
},
"#Manager.ImportConfiguration": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ImportConfiguration",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/ImportConfigurationActionInfo"
},
"#Manager.PowerOnPermit": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.PowerOnPermit",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/PowerOnPermitActionInfo"
},
"#Manager.GeneralDownload": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.GeneralDownload",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/GeneralDownloadActionInfo"
},
"#Manager.SetFusionPartition": {
"target": "/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.SetFusionPartition",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SetFusionPartitionActionInfo"
}
}
}
},
"Links": {
"ManagerForServers": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
],
"ManagerForChassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
]
}
}
响应码：200
输出说明
表3-34 修改指定管理资源信息
字段 类型 说明
@odata.context 字符串 指定管理资源模型的
OData描述信息
@odata.id 字符串 指定管理资源节点的访问
路径
@odata.type 字符串 指定管理资源类型
Id 字符串 指定管理资源的ID
Name 字符串 指定管理资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 118

<!-- PDF 第 128 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ManagerType 字符串 指定管理资源的详细类型
● BMC
FirmwareVersion 字符串 指定管理资源的FW版本号
UUID 字符串 指定管理资源的全局唯一
标识符
Model 字符串 指定管理资源的型号
DateTime 字符串 指定管理资源的系统时间
Status 对象 指定管理资源的状态，包
括：
● Health：管理资源健康
状态
● State：管理资源使能
状态
● Severity：管理资源的
自定义健康状态
DateTimeLocalOffset 字符串 指定管理资源的时区
GraphicalConsole 图形控制台属性
ServiceEnabled 布尔 图形控制台启用状态，包
括：
● true
● false
ConnectTypesSupported 数组 图形控制台支持连接类
型。
● KVMIP
● Oem
MaxConcurrentSessions 数字 图形控制台最大连接数。
SerialConsole 串口控制台属性
ServiceEnabled 布尔 串口控制台使能状态，包
括：
● true
● false
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 119

<!-- PDF 第 129 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ConnectTypesSupported 数组 串口控制台支持的连接类
型。
● SSH
● Telnet
● IPMI
● Oem
MaxConcurrentSessions 数字 串口控制台最大连接数。
LogServices 对象 日志服务资源访问路径
NetworkProtocol 对象 指定管理资源支持的网络
协议的访问路径
EthernetInterfaces 对象 指定管理资源的网口信息
的访问路径
VirtualMedia 对象 虚拟媒体资源访问路径
Oem.Huawei 自定义属性功能
HostName 字符串 BMC主机名
TimeZoneConfigurable 布尔 是否支持设置时区
DefaultIPv4Info 对象 默认IPV4信息
IPMode 字符串 IPV4模式
IPv4Address 字符串 出厂默认IPV4地址
DeviceIPv4 字符串 BMC的IPV4地址
DeviceIPv6 字符串 BMC的IPV6地址
DomainName 字符串 BMC主机域名
LanguageSet 字符串 语言支持信息
BMCUpTime 字符串 BMC运行时间
ProductUniqueID 字符串 产品唯一识别ID
PlatformType 字符串 平台识别
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 120

<!-- PDF 第 130 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SPStatus 枚举 SP状态包括：
● SPIsWorking
● SPIsOperable
● BIOSNeedsUpdate
● OSIsPoweredOff
● iBMCNeedsUpdate
● SPNeedsUpdate
● SPPartitionTableNotEx
ist
DSTEnabled 布尔 夏令时使能状态，包括：
● true
● false
RemoteOEMInfo 数组 第三方共享信息
DeviceLocation 字符串 位置信息
Stateless 无状态计算
SysManagerId 字符串 管理服务器ID
SysManagerIP 字符串 管理服务器IP
SysManagerPort 数字 管理服务器端口
ControlPowerOnEnabled 布尔 是否允许受控上电
AutoSearchEnabled 布尔 是否启用自动发现
SystemManagerInfo 上层管理软件纳管信息
Id 字符串 上层管理软件ID
Name 字符串 上层管理软件Name
Ip 字符串 上层管理软件IP
LockedTime 字符串 上层管理软件纳管锁定
iBMC的时间
LoginRule 登录规则
MemberId 字符串 登录规则的编号
RuleEnabled 布尔 登录规则的使能状态
StartTime 字符串 开始时间
EndTime 字符串 结束时间
IP 字符串 IP地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 121

<!-- PDF 第 131 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Mac 字符串 MAC地址
SecurityService 对象 安全服务资源访问路径
SnmpService 对象 SNMP资源访问路径
LldpService 对象 LLDP资源访问路径
USBMgmtService 对象 USBMgmt资源访问路径
WirelessService 对象 Wireless资源访问路径
EnergySavingService 对象 EnergySaving资源访问路
径
SmtpService 对象 SMTP资源访问路径
SyslogService 对象 Syslog资源访问路径
KvmService 对象 KVM资源访问路径
DiagnosticService 对象 诊断服务资源访问路径
NtpService 对象 NTP配置资源访问路径
VncService 对象 VNC资源访问路径
SPService 对象 SP资源访问路径
LicenseService 对象 License资源访问路径
FDMService 对象 FDMService资源访问路径
FusionPartition 字符串 服务器当前系统模式，只
有9008 V5和RH8100 V3
的系统支持。包括：
● SingleSystem
● DualSystem
RemoteBMCIPv4Address 字符串 远端BMC的IP地址，9008
V5和RH8100 V3切换到双
系统模式下才支持。
VGAUSBDVDEnabled 布尔 BMC VGA/USB/DVD/端口
使能状态，9008 V5和
RH8100 V3切换到双系统
模式下才支持。包括：
● true
● false
FlashWriteProtectState 字符串 当前flash的状态.包括：
● ReadOnly
● ReadWrite
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 122

<!-- PDF 第 132 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Platform 字符串 当前Platform的类型包
括：
● Arm
● X86
Actions 指定管理资源可执行的操作
Manager.Reset 对象 重启服务器
Oem.Huawei 自定义属性功能
Manager.DeleteLanguag 对象 卸载语言
e
Manager.RollBack 对象 iBMC镜像切换
target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
Manager.RestoreFactory 对象 恢复出厂设置
Manager.Dump 对象 一键收集
Manager.ImportConfigur 对象 导入BIOS、BMC和RAID
ation 控制器配置
Manager.ExportConfigur 对象 导出BIOS、BMC和RAID
ation 控制器配置
Manager.PowerOnPermit 对象 受控上电
Manager.GeneralDownlo 对象 下载BMC文件
ad
Manager.SetFusionPartiti 对象 切换系统模式为单系统或
on 双系统
Links 指定管理资源的相关对象
ManagerForServers 数组 相关服务器管理资源的链
接
ManagerForChassis 数组 相关机箱管理资源的链接
### 3.2.4 卸载语言
命令功能
卸载语言
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 123

<!-- PDF 第 133 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.DeleteLanguage
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Language":language
}
参数说明
表3-35 恢复出厂设置参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 124

<!-- PDF 第 134 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
Language 请求卸载的语言 字符串，必须是已安装的语
言，中文和英文不支持卸
载，当前仅安装一种语言时
不支持卸载。
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.DeleteLanguage
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{ "Language":"fr" }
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 125

<!-- PDF 第 135 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-36 卸载语言信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.2.5 单双系统切换
命令功能
切换单、双系统
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.SetFusionPartition
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"FusionPartition": fusion_partition,
"RemoteNodeUserName":user_name,
"RemoteNodePassword":passwd
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 126

<!-- PDF 第 136 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-37 单双系统切换参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
fusion_partition 单、双系统 ● SingleSystem
● DualSystem
user_name 用户名 系统B的本地用户名
passwd 密码 系统B本地用户密码
使用指南
1. 只有9008 V5和RH8100 V3的系统A支持该功能。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 127

<!-- PDF 第 137 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.SetFusionPartition
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"FusionPartition":"SingleSystem",
"RemoteNodeUserName":"username",
"RemoteNodePassword":"password"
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
响应码：200
输出说明
表3-38 卸载语言信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 128

<!-- PDF 第 138 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.2.6 恢复出厂设置
命令功能
恢复出厂设置
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.RestoreFactory
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-39 恢复出厂设置参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 129

<!-- PDF 第 139 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.RestoreFactory
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 130

<!-- PDF 第 140 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-40 恢复出厂设置信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 131

<!-- PDF 第 141 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.2.7 一键收集
命令功能
收集单板所有模块的维护相关信息
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.Dump
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content":content_value
}
参数说明
表3-41 一键收集参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 132

<!-- PDF 第 142 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 一键收集的方法 ● URI
content_value 一键收集文件的路径 操作路径
● 本地导出："/tmp/文件
名"
● 远程导出："文件传输协
议://用户名:密码@ip地
址/目录/文件名"
文件传输协议包括五
种：sftp、https、nfs、
cifs、scp
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 133

<!-- PDF 第 143 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.Dump
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
本地导出
{ "Type":"URI", "Content": "/tmp/dump.tar.gz" }
远程导出
{ "Type":"URI", "Content": "sftp://username:password@10.10.10.191/usr/dump.tar.gz"}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity", "@odata.type":
"#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Export Dump File Task",
"TaskState": "Running",
"StartTime": "2017-05-09T16:57:14+00:00",
"Messages": [],
"Oem": {
"Huawei":
{
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-42 一键收集信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 134

<!-- PDF 第 144 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的进度
3.2.8 导入 BIOS、BMC 和 RAID 控制器配置
命令功能
导入BIOS、BMC和RAID控制器配置
注：导入BIOS配置资源表示已下发BIOS setup项，但当前还未生效，下次系统重启时
生效。下电状态导入RAID控制器配置，在下次系统重启时生效。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.ImportConfiguration
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content":content_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 135

<!-- PDF 第 145 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-43 导入BIOS、BMC和RAID控制器配置参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取
值为1
● 针对高密服务器，取
值为BladeN（N表示
节点槽位号），例如
“Blade0”
● 针对刀片服务器，取
值可以为BladeN（N
表示计算节点槽位
号）或SwiN（N表示
交换模块槽位号），
例如“Swi1”
● 针对X6800 V5，
X6000 V5，G5500，
XA320 V2服务器，取
值还可以为Enc，表示
计算节点所在的机框
资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值
为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/
Sessions创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导入配置文件的方法 ● URI
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 136

<!-- PDF 第 146 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
content_value 导入配置文件路径 操作路径
● 本地导入："/tmp/文
件名"
● 远程导入："文件传输
协议://用户名:密码
@ip地址/目录/文件
名"
文件传输协议包括五
种：sftp、https、
nfs、cifs、scp
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ImportConfiguration
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
本地导入：
{ "Type":"URI", "Content": "/tmp/config.xml" }
远程导入：
{ "Type":"URI", "Content": "sftp://username:password@10.10.10.191/usr/config.xml"}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Import Config File Task",
"TaskState": "Running",
"StartTime": "2017-05-10T22:50:14+08:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 137

<!-- PDF 第 147 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-44 导入BIOS、BMC和RAID控制器配置信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的百分比
3.2.9 导出 BIOS、BMC 和 RAID 控制器配置
命令功能
导出BIOS、BMC和RAID控制器配置。
注：RAID控制器配置需在操作系统重启完成之后导出才有效。
命令格式
操作类型：POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 138

<!-- PDF 第 148 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.ExportConfiguration
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content":content_value
}
参数说明
表3-45 导出BIOS、BMC和RAID控制器配置参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取
值为1
● 针对高密服务器，取
值为BladeN（N表示
节点槽位号），例如
“Blade0”
● 针对刀片服务器，取
值可以为BladeN（N
表示计算节点槽位
号）或SwiN（N表示
交换模块槽位号），
例如“Swi1”
● 针对X6800 V5，
X6000 V5，G5500，
XA320 V2服务器，取
值还可以为Enc，表示
计算节点所在的机框
资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值
为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/
Sessions创建会话时获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 139

<!-- PDF 第 149 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导出配置文件方法 ● URI
content_value 导出配置文件的路径 操作路径
● 本地导出："/tmp/文
件路径"
● 远程导出："文件传输
协议://用户名:密码
@ip地址/目录/文件
名"
文件传输协议包括五
种：sftp、https、
nfs、cifs、scp
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ExportConfiguration
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
本地导出：
{ "Type":"URI", "Content": "/tmp/configuration/config.xml" }
远程导出：
{ "Type":"URI", "Content": "sftp://username:password@10.10.10.191/usr/config.xml"}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": " Export Config File Task",
"TaskState": "Running",
"StartTime": "2017-05-10T22:50:14+08:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 140

<!-- PDF 第 150 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
响应码：202
输出说明
表3-46 导出BIOS、BMC和RAID控制器配置信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的百分比
3.2.10 下载 BMC 文件
命令功能
下载BMC文件
命令格式
操作类型：POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 141

<!-- PDF 第 151 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL：https://device_ip/redfish/v1/Managers/managers_id/Actions/Oem/
Huawei/Manager.GeneralDownload
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"TransferProtocol":value,
"Path"：path
}
参数说明
表3-47 下载BMC文件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 142

<!-- PDF 第 152 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
value 协议类型 支持的协议包括：
● HTTPS
path 下载路径 BMC中文件所在路径：指
"/tmp/web"及其子目录。
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.GeneralDownload
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"TransferProtocol":"HTTPS",
"Path":"/tmp/web/aaa.tar.gz"
}
响应样例：
"AAA,aaa,BBB,bbb"
响应码：200
输出说明
表3-48 下载BMC文件信息
字段 类型 说明
– 字符串 被传输文件内容
3.2.11 查询 NTP 配置资源信息
命令功能
查询NTP配置资源信息。
命令格式
操作类型：GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 143

<!-- PDF 第 153 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL：https://device_ip/redfish/v1/Managers/manager_id/NtpService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-49 查询NTP配置资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
使用指南
无
使用实例
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 144

<!-- PDF 第 154 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
GET https://device_ip/redfish/v1/Managers/1/NtpService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/Blade8/NtpService/$entity",
"@odata.id": "/redfish/v1/Managers/Blade8/NtpService",
"@odata.type": "#HwNtpService.v1_0_0.HwNtpService",
"Description": "NtpService Settings",
"ServiceEnabled": false,
"PreferredNtpServer": "",
"AlternateNtpServer": "",
"ExtraNtpServer": "",
"NtpServerCount": 3,
"NtpAddressOrigin": "Static",
"MinPollingInterval": 3,
"MaxPollingInterval": 4,
"ServerAuthenticationEnabled": false,
"NTPKeyStatus": "NotUploaded",
"Actions": {
"#NtpService.ImportNtpKey": {
"target": "/redfish/v1/Managers/Blade8/NtpService/Actions/NtpService.ImportNtpKey",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/NtpService/ImportNtpKeyActionInfo"
}
}
}
响应码：200
输出说明
表3-50 NTP配置资源信息
字段 类型 说明
@odata.context 字符串 NTP资源模型的OData描
述信息
@odata.id 字符串 NTP资源的访问路径
@odata.type 字符串 NTP资源的类型
Description 字符串 NTP资源的描述信息
ServiceEnabled 布尔 NTP使能
PreferredNtpServer 字符串 首选服务器地址
AlternateNtpServer 字符串 备用服务器地址
ExtraNtpServer 字符串 拓展的服务器地址
NtpServerCount 数字 支持的服务器的个数，默
认为3。
● 3
● 6
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 145

<!-- PDF 第 155 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
NtpAddressOrigin 字符串 NTP模式
● Static
● IPv4
● IPv6
ServerAuthenticationEna 布尔 服务器身份认证
bled
MinPollingInterval 数字 最小轮询间隔值，间隔时
间为2的幂次方秒， 如：6
（2^6=64 秒）。默认值
为6（64秒），取值范围
是3(8秒) 到17 (36小时)
MaxPollingInterval 数字 最大轮询间隔值，间隔时
间为2的幂次方秒， 如：6
（2^6=64 秒）。默认值
为10（17分钟），取值范
围是3(8秒) 到17 (36小
时)
NTPKeyStatus 字符串 NTP Key上传状态：
● Uploaded
● NotUploaded
Actions NTP组密钥导入操作
#NtpService.ImportNtpK 对象 NTP组密钥导入
ey
target 字符串 组密钥导入操作的路径
@Redfish.ActionInfo 字符串 导入NTP组密钥的操作信
息查询路径
3.2.12 修改 NTP 资源属性
命令功能
NTP资源属性设置
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/NtpService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 146

<!-- PDF 第 156 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
If-Match: ifmatch_value
请求消息体：
{
"ServiceEnabled": ServiceEnabled,
"AlternateNtpServer": AlternateNtpServer,
"PreferredNtpServer": PreferredNtpServer,
"ExtraNtpServer": ExtraNtpServer,
"ServerAuthenticationEnabled": ServerAuthenticationEnabled,
"NtpAddressOrigin": NtpAddressOrigin,
"MinPollingInterval": MinValue,
"MaxPollingInterval": MaxValue
}
参数说明
表3-51 NTP资源属性设置参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为
BladeN（N表示节点槽位
号），例如“Blade1”
● 针对刀片服务器，取值可
以为BladeN（N表示计算
节点槽位号）或SwiN（N
表示交换模块槽位号），
例如“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2服
务器，取值还可以为Enc，
表示计算节点所在的机框
资源
● 针对设备U位信息，取值可
以为UN(N表示设备U位
号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 147

<!-- PDF 第 157 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起GET操
作，从响应头中获取（对应于
“ETag”参数）
ServiceEnabled NTP服务使能 ● true：开启
● false：关闭
PreferredNtpServer 首选NTP服务器地址 ● IPv4
● IPv6
● 域名（非中文字符串类型
值）
● 设置为空字符串或0.0.0.0
时表示删除首选NTP服务
地址
AlternateNtpServer 备选NTP服务器地址 ● IPv4
● IPv6
● 域名（非中文字符串类型
值）
● 设置为空字符串或0.0.0.0
时表示删除备用NTP服务
地址
ExtraNtpServer 拓展的NTP服务器地址 ● IPv4
● IPv6
● 域名（非中文字符串类型
值）
● 设置为空字符串或0.0.0.0
时表示删除拓展NTP服务
地址
ServerAuthenticationEn 服务器身份认证 ● true：开启
abled
● false：关闭
NtpAddressOrigin 地址模式 ● IPv4：从IPv4协议栈自动
获取
● Static：手动配置
● IPv6：从IPv6协议栈自动
获取
MinValue 最小轮询间隔值 最小轮询间隔值，间隔时间为
2的幂次方秒， 如：6
（2^6=64 秒）。默认值为6
（64秒），取值范围是3(8秒)
到17 (36小时)，且取值不能
大于最大轮询间隔值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 148

<!-- PDF 第 158 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
MaxValue 最大轮询间隔值 最大轮询间隔值，间隔时间为
2的幂次方秒， 如：6
（2^6=64 秒）。默认值为10
（约17分钟），取值范围是
3(8秒) 到17 (36小时)，且取
值不能小于最小轮询间隔值
使用指南
可同时设置多个服务的参数。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/NtpService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"ServiceEnabled": false
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/NtpService/$entity",
"@odata.id": "/redfish/v1/Managers/1/NtpService",
"@odata.type": "#HwNtpService.v1_0_0.HwNtpService",
"Description": "NtpService Settings",
"ServiceEnabled": false,
"PreferredNtpServer": "",
"AlternateNtpServer": "",
"ExtraNtpServer": "",
"NtpServerCount": 3,
"NtpAddressOrigin": "Static",
"MinPollingInterval": 3,
"MaxPollingInterval": 4,
"ServerAuthenticationEnabled": false,
"NTPKeyStatus": "NotUploaded",
"Actions": {
"#NtpService.ImportNtpKey": {
"target": "/redfish/v1/Managers/1/NtpService/Actions/NtpService.ImportNtpKey",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/NtpService/ImportNtpKeyActionInfo"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 149

<!-- PDF 第 159 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-52 NTP资源信息
字段 类型 说明
@odata.context 字符串 NTP资源模型的OData描
述信息
@odata.id 字符串 NTP资源的访问路径
@odata.type 字符串 NTP资源的类型
Description 字符串 NTP资源的描述信息
ServiceEnabled 布尔 NTP使能
PreferredNtpServer 字符串 主选服务器地址
AlternateNtpServer 字符串 备选服务器地址
ExtraNtpServer 字符串 拓展的服务器地址
NtpServerCount 支持的NTP服务器的个数 支持的NTP服务器的个
数，默认为3。
● 3
● 6
NtpAddressOrigin 字符串 NTP模式
● Static
● IPv4
● IPv6
ServerAuthenticationEna 布尔 服务器身份认证
bled
MinPollingInterval 数字 最小轮询间隔值，间隔时
间为2的幂次方秒， 如：6
（2^6=64 秒）。默认值
为6（64秒），取值范围
是3(8秒) 到17 (36小时)
MaxPollingInterval 数字 最大轮询间隔值，间隔时
间为2的幂次方秒， 如：6
（2^6=64 秒）。默认值
为10（约17分钟），取值
范围是3(8秒) 到17 (36小
时)
NTPKeyStatus 字符串 NTP Key上传状态：
● Uploaded
NotUploaded
Actions NTP组密钥导入操作
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 150

<!-- PDF 第 160 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
#NtpService.ImportNtpK 对象 NTP组密钥导入
ey
target 字符串 执行组密钥导入操作的路
径
@Redfish.ActionInfo 字符串 导入NTP组密钥的操作信
息查询路径
3.2.13 上传 NTP 组密钥
命令功能
NTP组密钥导入
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/NtpService/Actions/
NtpService.ImportNtpKey
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type,
"Content":value
}
参数说明
表3-53 NTP服务器密钥导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 151

<!-- PDF 第 161 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type 上传NTP组密钥 ● text，表明value值是密
钥
● URI，表明value值是URI
（本地或者远程）
value 内容 1：若type的值是text，则
value是密钥的内容
2：若type的值是URI，则
value是证书的路径。可以
是证书本地路径（只能
在/tmp目录下）或者远程路
径（支持的文件传输的协议
有https、sftp、nfs、cifs、
scp）
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/NtpService/Actions/NtpService.ImportNtpKey
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 152

<!-- PDF 第 162 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Content":"/tmp/ntp.keys"
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.UploadNTPSecureGroupKeysuccessfully",
"RelatedProperties": [],
"Message": "The NTP group key is uploaded successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None."
}
]
}
}
响应码：200
输出说明
表3-54 NTP服务器密钥导入信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
@Message.ExtendedInfo 字符串 错误消息扩展信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 153

<!-- PDF 第 163 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Resolution 字符串 解决建议
3.2.14 查询 SNMP 资源信息
命令功能
查询服务器SNMP资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SnmpService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-55 查询SNMP资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 154

<!-- PDF 第 164 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SnmpService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SnmpService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SnmpService",
"@odata.type": "#HwSnmpService.v1_0_0.HwSnmpService",
"Name": "SnmpService",
"Id": "SnmpService",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 155

<!-- PDF 第 165 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SnmpV1Enabled": false,
"SnmpV2CEnabled": false,
"SnmpV3Enabled": true,
"SnmpV1V2CLoginRule": ["Rule1"],
"LongPasswordEnabled": true,
"RWCommunityEnabled": true,
"ReadOnlyCommunity": null,
"ReadWriteCommunity": null,
"SnmpV3AuthProtocol": "SHA",
"SnmpV3PrivProtocol": "AES",
"SnmpV3AuthUser": [
"Administrator",
"test_user"
],
"SnmpV3EngineID": "0x80001f880300180a0a0168d72c",
"SnmpTrapNotification": {
"ServiceEnabled": true,
"TrapVersion": "V1",
"TrapV3User": "root",
"TrapMode": "PreciseAlarm",
"TrapServerIdentity": "BoardSN",
"CommunityName": null,
"AlarmSeverity": "Normal",
"TrapServer": [
{
"MemberId": "0",
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ",",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"MemberId": "1",
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ",",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"MemberId": "2",
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ",",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 156

<!-- PDF 第 166 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
"MessageDisplayKeywordEnabled": true
},
{
"MemberId": "3",
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ",",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
}
]
},
"Actions": {
"#SnmpService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SnmpService/SubmitTestEventActionInfo"
},
"#SnmpService.ConfigSnmpV3PrivPasswd": {
"target": "/redfish/v1/Managers/Blade2/SnmpService/Actions/SnmpService.ConfigSnmpV3PrivPasswd",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SnmpService/
ConfigSnmpV3PrivPasswdActionInfo"
}
},
"Links": {
"LoginRule": [
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/0"
},
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/1"
},
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/2"
}
]
},
"SystemContact": "http://enterprise.huawei.com/",
"SystemLocation": null
}
响应码：200
输出说明
表3-56 SNMP资源信息
字段 类型 说明
@odata.context 字符串 SNMP资源模型的OData
描述信息
@odata.id 字符串 SNMP资源节点的访问路
径
@odata.type 字符串 SNMP资源类型
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 157

<!-- PDF 第 167 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 SNMP资源的名称
Id 字符串 SNMP资源的ID
SnmpV1Enabled 布尔 SNMP协议版本1使能状态
SnmpV2CEnabled 布尔 SNMP协议版本2使能状态
SnmpV3Enabled 布尔 SNMP协议版本3使能状态
SnmpV1V2CLoginRule 数组 成员是字符串，取值如下
● Rule1
● Rule2
● Rule3
LongPasswordEnabled 布尔 超长口令使能状态
RWCommunityEnabled 布尔 读写团体名使能状态
ReadOnlyCommunity null 只读团体名(此属性包含敏
感信息，显示为null，可
以进行PATCH操作)
ReadWriteCommunity null 读写团体名(此属性包含敏
感信息，显示为null，可
以进行PATCH操作)
SnmpV3AuthProtocol 字符串 V3鉴权算法
● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
该属性自6.63版本
(1710)，3.01.12.01版
本(1711)开始废弃，可
在Account资源下进行
查询或设置
SnmpV3PrivProtocol 字符串 V3加密算法
● DES
● AES
该属性自6.63版本
(1710)，3.01.12.01版
本(1711)开始废弃，可
在Account资源下进行
查询或设置
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 158

<!-- PDF 第 168 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SnmpV3AuthUser 数组 ● 具有用户配置权限的
iBMC用户显示所有用
户名
● 无配置自身权限的用户
显示null
● 其他用户只显示自身用
户名
SnmpV3EngineID 字符串 SNMP v3引擎ID
SnmpTrapNotification 告警Trap属性
ServiceEnabled 布尔 Trap功能使能状态
TrapVersion 字符串 Trap版本
TrapV3User 字符串 V3用户名
TrapMode 字符串 上报模式
● OID
● EventCode
● PreciseAlarm
TrapServerIdentity 字符串 主机标识
CommunityName null 团体名(此属性包含敏感信
息，显示为null，可以进
行PATCH操作)
AlarmSeverity null或字符串 告警发送级别
● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null （不发送告警）
TrapServer Trap服务器
MemberId 字符串 数组序号
BobEnabled 布尔 带内转发使能状态
Enabled 布尔 服务器使能状态
TrapServerAddress 字符串 服务器地址
TrapServerPort 数字 服务器端口号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 159

<!-- PDF 第 169 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageDelimiter 字符串 报文分隔符，支持以下四
种符号
● ,
● ;
● /
● -
MessageContent 报文显示内容
TimeSelected 布尔 选择是否显示时间
SensorNameSelected 布尔 选择是否显示传感器名称
SeveritySelected 布尔 选择是否显示级别
EventCodeSelected 布尔 选择是否显示事件码
EventDescriptionSelected 布尔 选择是否显示事件描述
MessageDisplayKeyword 布尔 报文显示关键字使能
Enabled
Actions SNMP服务资源可执行操作
#SmtpService.SubmitTest 对象 发送测试事件
Event
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作查询路径
#SnmpService.ConfigSn 对象 设置指定用户的snmpv3加
mpV3PrivPasswd 密密码
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作查询路径
Links 资源链接
LoginRule 数组 登录规则
@odata.id 字符串 登录规则路径
SystemContact 字符串 产品信息联系人
SystemLocation 字符串 位置
3.2.15 修改 SNMP 资源属性
命令功能
修改服务器SNMP资源属性信息。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 160

<!-- PDF 第 170 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/SnmpService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"SnmpV1Enabled": SnmpV1Enabled,
"SnmpV2CEnabled": SnmpV2CEnabled,
"SnmpV3Enabled": SnmpV3Enabled,
"SnmpV1V2CLoginRule": login_rule,
"LongPasswordEnabled": LongPasswordEnabled,
"RWCommunityEnabled": RWCommunityEnabled,
"ReadWriteCommunity": ReadWriteCommunity,
"ReadOnlyCommunity": ReadOnlyCommunity,
"SnmpV3AuthProtocol": SnmpV3AuthProtocol,
"SnmpV3PrivProtocol": SnmpV3PrivProtocol
"SnmpTrapNotification": {
"ServiceEnabled": ServiceEnabled,
"TrapVersion": TrapVersion,
"TrapV3User": TrapV3User,
"TrapMode": TrapMode,
"TrapServerIdentity": TrapServerIdentity,
"CommunityName": CommunityName,
"AlarmSeverity": AlarmSeverity,
"TrapServer": [
{
"BobEnabled": BobEnabled,
"Enabled": Enabled,
"TrapServerAddress": TrapServerAddress,
"TrapServerPort": TrapServerPort,
"MessageDelimiter":MessageDelimiter,
"MessageContent": {
"TimeSelected": TimeSelected,
"SensorNameSelected": SensorNameSelected,
"SeveritySelected":SeveritySelected,
"EventCodeSelected": EventCodeSelected,
"EventDescriptionSelected": EventDescriptionSelected
},
"MessageDisplayKeywordEnabled":MessageDisplayKeywordEnabled
}
]
},
"SystemContact": "http://enterprise.huawei.com/",
"SystemLocation": SystemLocation_value
}
参数说明
表3-57 修改SNMP资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 161

<!-- PDF 第 171 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
SnmpV1Enabled SNMP协议版本1使能状态 ● true
● false
SnmpV2CEnabled SNMP协议版本2使能状态 ● true
● false
SnmpV3Enabled SNMP协议版本3使能状态 ● true
● false
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 162

<!-- PDF 第 172 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
SnmpV1V2CLoginRule 登录规则，类型是字符串 字符串数组，数组元素支
数组 持以下值：
● Rule1
● Rule2
● Rule3
LongPasswordEnabled 超长口令使能状态 ● true
● false
RWCommunityEnabled 读写团体名使能状态 ● true
● false
ReadOnlyCommunity 只读团体名 字符串，格式要求：
● 不能包含空格
● 空字符串时，可删除只
读团体名
● 长度要求：
默认长度1 ~ 32字节，
开启超长口令后16 ~
32字节
● 密码复杂度校验：
开启时，长度最少为8
字节；至少包含两种字
符的组合（小写字符、
大写字符、数字、特殊
字符）
● 和上一次设置的密码至
少有两个字符位的差异
● 只读团体名和读写团体
名互不能相同
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 163

<!-- PDF 第 173 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ReadWriteCommunity 读写团体名 字符串，格式要求：
● 不能包含空格
● 空字符串时，可删除读
写团体名
● 长度要求：
默认长度1 ~ 32字节，
开启超长口令后16 ~
32字节
● 密码复杂度校验：
开启时，长度最少为8
字节；至少包含两种字
符的组合（小写字符、
大写字符、数字、特殊
字符）
● 和上一次设置的密码至
少有两个字符位的差异
● 只读团体名和读写团体
名互不能相同
SnmpV3AuthProtocol V3鉴权算法 ● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
该属性自6.63版本
(1710)，3.01.12.01版
本(1711)开始废弃，可
在Account资源下进行
查询或设置
SnmpV3PrivProtocol V3加密算法 ● DES
● AES
该属性自6.63版本
(1710)，3.01.12.01版
本(1711)开始废弃，可
在Account资源下进行
查询或设置
SnmpTrapNotification 告警Trap属性设置
ServiceEnabled Trap功能使能状态 ● true
● false
TrapVersion Trap版本 ● V1
● V2C
● V3
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 164

<!-- PDF 第 174 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
TrapV3User V3用户名 已存在的本地用户名
（当TrapVersion为V3时有
效）
TrapMode 上报模式 ● OID （OID模式）
● EventCode （事件码模
式）
● PreciseAlarm （精准告
警模式）
TrapServerIdentity 主机标识 ● BoardSN （单板序列
号）
● ProductAssetTag （产
品资产标签）
● HostName （主机名）
（TrapMode选择OID
模式或精准告警模式时
有效）
CommunityName 团体名 字符串，格式要求：
● trap版本为v3时不允许
设置trap团体名
● 密码复杂度校验：
开启时，至少两种字符
的组合（小写字符、大
写字符、数字、特殊字
符）；长度要求8– 18
字节；和上一次设置的
密码至少有两个字符位
的差异
关闭时，长度要求1–18
字节
● 不能包含空格
说明
如果使用SNMPv3 trap，团
体名称无效
AlarmSeverity 告警发送级别 ● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null （不发送告警）
TrapServer Trap服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 165

<!-- PDF 第 175 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
BobEnabled 带内转发使能状态 ● true
● false
Enabled 服务器使能状态 ● true
● false
TrapServerAddress 服务器地址 IPV4、IPV6 地址或域名字
符串
TrapServerPort 服务器端口号 数字
范围在1－65535之间
MessageDelimiter 报文分隔符 支持以下四种符号
● ,
● ;
● /
● -
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
MessageContent 报文显示内容
TimeSelected 选择是否显示时间 ● true
● false
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
SensorNameSelected 选择是否显示传感器名称 ● true
● false
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
SeveritySelected 选择是否显示级别 ● true
● false
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
EventCodeSelected 选择是否显示事件码 ● true
● false
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 166

<!-- PDF 第 176 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
EventDescriptionSelected 选择是否显示事件描述 ● true
● false
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
MessageDisplayKeyword 报文显示关键字使能 ● true
Enabled
● false
说明
该参数仅在"TrapMode"为
"EventCode"时生效。
SystemContact 信息产品联系人 字符串
SystemLocation_value 位置 字符串
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/SnmpService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"SnmpV1Enabled": false,
"SnmpV2CEnabled": false,
"SnmpV3Enabled": true,
"SnmpV1V2CLoginRule": ["Rule1"],
"LongPasswordEnabled": false,
"ReadOnlyCommunity": "Redfish@123",
"ReadWriteCommunity": "Redfish#456",
"SnmpV3AuthProtocol": "SHA",
"SnmpV3PrivProtocol": "DES",
"SnmpTrapNotification": {
"ServiceEnabled": false,
"TrapVersion": "V1",
"TrapV3User": "root",
"TrapMode": "OID",
"TrapServerIdentity": "BoardSN",
"CommunityName": "Redfish$789",
"AlarmSeverity": "Normal",
"TrapServer": [
{
"BobEnabled": true,
"Enabled": true,
"TrapServerAddress": "192.168.44.1",
"TrapServerPort": 162,
"MessageDelimiter": ";",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 167

<!-- PDF 第 177 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ";",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ";",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"BobEnabled": true,
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ";",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
}
]
},
"SystemContact": "http://enterprise.huawei.com/",
"SystemLocation": "shanghai"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SnmpService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SnmpService",
"@odata.type": "#HwSnmpService.v1_0_0.HwSnmpService",
"Name": "SnmpService",
"Id": "SnmpService",
"SnmpV1Enabled": false,
"SnmpV2CEnabled": false,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 168

<!-- PDF 第 178 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SnmpV3Enabled": true,
"LongPasswordEnabled": false,
"ReadOnlyCommunity": null,
"ReadWriteCommunity": null,
"SnmpV3AuthProtocol": "SHA",
"SnmpV3PrivProtocol": "DES",
"SnmpV3AuthUser": [
"Administrator",
"test_user"
],
"SnmpV3EngineID": "0x80001f880300180a0a0168d72c",
"SnmpTrapNotification": {
"ServiceEnabled": false,
"TrapVersion": "V1",
"TrapV3User": "root",
"TrapMode": "OID",
"TrapServerIdentity": "BoardSN",
"CommunityName": null,
"AlarmSeverity": "Normal",
"TrapServer": [
{
"BobEnabled": true,
"MemberId": "1",
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ";",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"BobEnabled": true,
"MemberId": "2",
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ";",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
},
{
"BobEnabled": true,
"MemberId": "3",
"Enabled": false,
"TrapServerAddress": "",
"TrapServerPort": 162,
"MessageDelimiter": ";",
"MessageContent": {
"TimeSelected": true,
"SensorNameSelected": true,
"SeveritySelected": true,
"EventCodeSelected": true,
"EventDescriptionSelected": true
},
"MessageDisplayKeywordEnabled": true
}
]
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 169

<!-- PDF 第 179 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
"Actions": {
"#SnmpService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SnmpService/SubmitTestEventActionInfo"
},
"#SnmpService.ConfigSnmpV3PrivPasswd": {
"target": "/redfish/v1/Managers/Blade2/SnmpService/Actions/SnmpService.ConfigSnmpV3PrivPasswd",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SnmpService/ConfigSnmpV3PrivPasswdActionInfo"
}
},
"Links": {
"LoginRule": [
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/0"
},
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/1"
},
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/2"
}
]
},
"SystemContact": "http://enterprise.huawei.com/",
"SystemLocation": "shanghai"
}
响应码：200
输出说明
表3-58 SNMP资源信息
字段 类型 说明
@odata.context 字符串 SNMP资源模型的OData
描述信息
@odata.id 字符串 SNMP资源节点的访问路
径
@odata.type 字符串 SNMP资源类型
Name 字符串 SNMP资源的名称
Id 字符串 SNMP资源的ID
SnmpV1Enabled 布尔 SNMP协议版本1使能状态
SnmpV2CEnabled 布尔 SNMP协议版本2使能状态
SnmpV3Enabled 布尔 SNMP协议版本3使能状态
SnmpV1V2CLoginRule 数组 成员是字符串，取值如下
● Rule1
● Rule2
● Rule3
LongPasswordEnabled 布尔 超长口令使能状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 170

<!-- PDF 第 180 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ReadOnlyCommunity null 只读团体名(此属性包含敏
感信息，显示为null，可
以进行PATCH操作)
ReadWriteCommunity null 读写团体名(此属性包含敏
感信息，显示为null，可
以进行PATCH操作)
SnmpV3AuthProtocol 字符串 V3鉴权算法
● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
该属性自6.63版本
(1710)，3.01.12.01版
本(1711)开始废弃，可
在Account资源下进行
查询或设置
SnmpV3PrivProtocol 字符串 V3加密算法
● DES
● AES
该属性自6.63版本
(1710)，3.01.12.01版
本(1711)开始废弃，可
在Account资源下进行
查询或设置
SnmpV3AuthUser 数组 ● 具有用户配置权限的
iBMC用户显示所有用
户名
● 无配置自身权限的用户
显示null
● 其他用户只显示自身用
户名
SnmpV3EngineID 字符串 SNMPv3引擎ID
SnmpTrapNotification 告警Trap属性
ServiceEnabled 布尔 Trap功能使能状态
TrapVersion 字符串 Trap版本
TrapV3User 字符串 V3用户名
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 171

<!-- PDF 第 181 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TrapMode 字符串 上报模式
● OID
● EventCode
● PreciseAlarm
TrapServerIdentity 字符串 主机标识
CommunityName null 团体名(此属性包含敏感信
息，显示为null，可以进
行PATCH操作)
AlarmSeverity null或字符串 告警发送级别
● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null （不发送告警）
TrapServer Trap服务器
MemberId 字符串 数组序号
BobEnabled 布尔 带内转发使能状态
Enabled 布尔 服务器使能状态
TrapServerAddress 字符串 服务器地址
TrapServerPort 数字 服务器端口号
MessageDelimiter 字符串 报文分隔符，支持以下四
种符号
● ,
● ;
● /
● -
MessageContent 报文显示内容
TimeSelected 布尔 选择是否显示时间
SensorNameSelected 布尔 选择是否显示传感器名称
SeveritySelected 布尔 选择是否显示级别
EventCodeSelected 布尔 选择是否显示事件码
EventDescriptionSelected 布尔 选择是否显示事件描述
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 172

<!-- PDF 第 182 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageDisplayKeyword 布尔 报文显示关键字使能
Enabled
Actions SNMP服务资源可执行操作
#SnmpService.SubmitTes 对象 发送测试事件
tEvent
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作查询路径
#SnmpService.ConfigSn 对象 设置指定用户的snmpv3加
mpV3PrivPasswd 密密码
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作查询路径
Links 资源链接
LoginRule 数组 登录规则
@odata.id 字符串 登录规则路径
SystemContact 字符串 信息产品联系人
SystemLocation 字符串 位置
3.2.16 修改指定用户 SNMP v3 加密密码
命令功能
修改指定用户SNMP v3加密密码。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SnmpService/Actions/
SnmpService.ConfigSnmpV3PrivPasswd
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"SnmpV3AuthUser": user_value,
"SnmpV3PrivPasswd": password_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 173

<!-- PDF 第 183 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-59 修改指定用户SNMP v3加密密码参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
user_value Snmpv3鉴权用户名 字符串，格式要求：
● 具有用户配置权限的
iBMC用户可设置任何
一个本地用户名
– 无配置自身权限的
用户无权限使用该
功能
– 其他用户仅可设置
自身用户名[l1]
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 174

<!-- PDF 第 184 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
password_value 被用于SNMPv3鉴权的用 字符串，
户的加密密码
取值原则：
关闭密码检查功能后，密
码不能为空，可以是任意
字符组成的长度不大于20
的字符串。
启用密码检查功能后，密
码复杂度要求：
长度为8 ～ 20个字符。
至少包含一个空格或者以
下特殊字符：
`~!@#$%^&*()-_=+\|
[{}];:'",<.>/?
至少包含以下字符中的两
种：
小写字母：a ～ z
大写字母：A ～ Z
数字：0 ～ 9
密码不能是用户名或用户
名的倒序。
新旧口令至少在2个字符位
上不同。
弱口令字典认证功能使能
的情况下，密码不能在弱
口令字典中。（弱口令可
通过导出弱口令字典命令
ipmcset -t user -d
weakpwddic -v export获
取。）
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.ConfigSnmpV3PrivPasswd
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 175

<!-- PDF 第 185 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"SnmpV3AuthUser": "Administrator",
"SnmpV3PrivPasswd": "Huawei12#$"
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
响应码：200
输出说明
表3-60 修改指定用户SNMP v3加密密码
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
@Message.ExtendedInfo 字符串 错误消息扩展信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 176

<!-- PDF 第 186 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.2.17 SNMP 发送测试事件
命令功能
SNMP发送测试事件。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SnmpService/Actions/
SnmpService.SubmitTestEvent
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"MemberId": value
}
参数说明
表3-61 SNMP发送测试事件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 177

<!-- PDF 第 187 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
value Trap服务器编号 字符串，格式要求：
0、1、2、3
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SnmpService/Actions/SnmpService.SubmitTestEvent
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 178

<!-- PDF 第 188 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：
{
"MemberId": "0"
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
响应码：200
输出说明
表3-62 SNMP发送测试事件信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
@Message.ExtendedInfo 字符串 错误消息扩展信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 179

<!-- PDF 第 189 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.2.18 查询 SMTP 资源信息
命令功能
查询SMTP资源信息
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SmtpService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-63 查询SMTP资源信息件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为
BladeN（N表示节点槽位
号），例如“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块
槽位号），例如“Swi1”
● 针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取
值还可以为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取值可以为
UN(N表示设备U位号)，例如
"U1"
● 针对机柜资源，取值为Rack
auth_value 执行该GET请求时，必 可通过/redfish/v1/
须在“Headers”中携 SessionService/Sessions创建会
带“X-Auth-Token”值 话时获得
用于鉴权
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 180

<!-- PDF 第 190 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SmtpService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SmtpService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SmtpService",
"@odata.type": "#HwSmtpService.v1_0_0.HwSmtpService",
"Id": "Smtp",
"Name": "Smtp",
"ServiceEnabled": false,
"ServerAddress": null,
"ServerPort": 25,
"TLSEnabled": true,
"AnonymousLoginEnabled": false,
"SenderUserName": null,
"SenderPassword": null,
"SenderAddress": null,
"EmailSubject": "Server Alert",
"EmailSubjectContains": [],
"AlarmSeverity": "Normal",
"RecipientAddresses": [
{
"MemberId": "0",
"Enabled": false,
"EmailAddress": null,
"Description": null
},
{
"MemberId": "1",
"Enabled": false,
"EmailAddress": null,
"Description": null
},
{
"MemberId": "2",
"Enabled": false,
"EmailAddress": null,
"Description": null
},
{
"MemberId": "3",
"Enabled": false,
"EmailAddress": null,
"Description": null
}
],
"Actions": {
"#SmtpService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SmtpService/Actions/SmtpService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SmtpService/SubmitTestEventActionInfo"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 181

<!-- PDF 第 191 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-64 SMTP服务资源信息
字段 类型 说明
@odata.context 字符串 SMTP服务资源模型的
OData描述信息
@odata.id 字符串 SMTP服务资源的访问路
径
@odata.type 字符串 SMTP服务资源的类型
Name 字符串 SMTP服务资源的名称
Id 字符串 SMTP服务资源的ID
ServiceEnabled 布尔 SMTP服务的使能状态
ServerAddress 字符串 SMTP服务器地址
ServerPort 数字 SMTP服务器端口
TLSEnabled 布尔 是否启用TLS
AnonymousLoginEnabled 布尔 是否使用匿名
SenderUserName 字符串 发件人用户名
SenderPassword 字符串 发件人密码
SenderAddress 字符串 发件人电子邮箱
EmailSubject 字符串 邮件主题
EmailSubjectContains 字符串 主题附加信息
● HostName
● BoardSN
● ProductAssetTag
AlarmSeverity null或字符串 告警发送级别
● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null（不发送告警）
RecipientAddresses 接收告警的邮件地址
MemberId 字符串 序号
Enabled 布尔 启用状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 182

<!-- PDF 第 192 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
EmailAddress 字符串 收件人电子邮箱地址
Description 字符串 描述
Actions SMTP服务资源可执行操作
SmtpService.SubmitTestE 对象 发送测试事件
vent
target 字符串 Action操作路径
Redfish.ActionInfo 字符串 Action操作信息查询路径
3.2.19 修改 SMTP 资源属性
命令功能
修改SMTP资源属性
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/SmtpService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"ServiceEnabled": ServiceEnabled_value,
"ServerAddress": ServerAddress_value,
"ServerPort": ServicePort_value,
"TLSEnabled": TLSEnabled_value,
"AnonymousLoginEnabled": AnonymousLoginEnabled_value,
"SenderUserName":SenderUserName_value,
"SenderPassword": SenderPassword_value,
"SenderAddress":SenderAddress_value,
"EmailSubject":EmailSubject_value,
"EmailSubjectContains":EmailSubjectContains_value,
"AlarmSeverity": AlarmSeverity_value,
"RecipientAddresses":[
{
"Enabled":Enabled_value,
"EmailAddress": EmailAddress_value,
"Description": Description_value
}
]
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 183

<!-- PDF 第 193 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-65 修改SMTP资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
ServiceEnabled_value SMTP服务使能 ● true
● false
ServerAddress_value SMTP服务地址 字符串类型值
ServerPort_value SMTP服务端口 1~65535
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 184

<!-- PDF 第 194 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
TLSEnabled_value TLS启用设置 ● true
● false
AnonymousLoginEnabled 是否使用匿名 ● true
_value
● false
SenderUserName_value 发件人用户名 字符串类型值
SenderPassword_value 发件人密码 字符串类型值
SenderAddress_value 发件人邮箱 字符串类型值
EmailSubject_value 邮箱主题 字符串类型值
EmailSubjectContains_val 主题附加信息 可设置主机名、单板序列
ue 号、产品资产标签一个或
多个
AlarmSeverity_value 告警发送级别 ● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null（不发送告警）
Enabled_value 接收告警的邮件启用状态 ● true
● false
EmailAddress_value 电子邮箱地址 字符串类型值
Description_value 描述 字符串类型值
使用指南
可以同时设置多个属性
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/SmtpService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"ServiceEnabled": false,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 185

<!-- PDF 第 195 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"ServerAddress": "device_ip",
"ServerPort": 25,
"TLSEnabled": true,
"AnonymousLoginEnabled": false,
"SenderUserName": "huawei",
"SenderPassword": "Password",
"SenderAddress": "huawei@outlook.com",
"EmailSubject": "Server Alert",
"EmailSubjectContains": [],
"AlarmSeverity": "Normal",
"RecipientAddresses": [
{
"Enabled": false,
"EmailAddress": "smtptest@it.software.com",
"Description": "smtptest"
}
]
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SmtpService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SmtpService",
"@odata.type": "#HwSmtpService.v1_0_0.HwSmtpService",
"Id": "Smtp",
"Name": "Smtp",
"ServiceEnabled": false,
"ServerAddress": null,
"ServerPort": 25,
"TLSEnabled": true,
"AnonymousLoginEnabled": false,
"SenderUserName": "huawei",
"SenderPassword": null,
"SenderAddress": null,
"EmailSubject": "Server Alert",
"EmailSubjectContains": [],
"AlarmSeverity": "Normal",
"RecipientAddresses": [
{
"MemberId": "0",
"Enabled": false,
"EmailAddress": "smtptest@it.software.com",
"Description": "smtptest"
},
{
"MemberId": "1",
"Enabled": false,
"EmailAddress": null,
"Description": null
},
{
"MemberId": "2",
"Enabled": false,
"EmailAddress": null,
"Description": null
},
{
"MemberId": "3",
"Enabled": false,
"EmailAddress": null,
"Description": null
}
],
"Actions": {
"#SmtpService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SmtpService/Actions/SmtpService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SmtpService/SubmitTestEventActionInfo"
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 186

<!-- PDF 第 196 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
响应码：200
输出说明
表3-66 SMTP服务资源信息
字段 类型 说明
@odata.context 字符串 SMTP服务资源模型的
OData描述信息
@odata.id 字符串 SMTP服务资源的访问路
径
@odata.type 字符串 SMTP服务资源的类型
Name 字符串 SMTP服务资源的名称
Id 字符串 SMTP服务资源ID
ServiceEnabled 布尔 SMTP服务的使能状态
ServerAddress 字符串 SMTP服务器地址
ServerPort 数字 SMTP服务器端口
TLSEnabled 布尔 是否启用TLS
AnonymousLoginEnabled 字符串 是否使用匿名
SenderUserName 字符串 发件人用户名
SenderPassword 字符串 发件人密码
SenderAddress 字符串 发件人电子邮箱
EmailSubject 字符串 邮件主题
EmailSubjectContains 字符串 主题附加信息
● HostName
● BoardSN
● ProductAssetTag
AlarmSeverity null或字符串 告警发送级别
● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null（不发送告警）
RecipientAddresses 接收告警的电子邮件地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 187

<!-- PDF 第 197 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MemberId 字符串 序号
Enabled 布尔 启用状态
EmailAddress 字符串 收件人电子邮箱地址
Description 字符串 描述
Actions SMTP服务资源可执行操作
SmtpService.SubmitTestE 对象 发送测试事件
vent
target 字符串 Action操作路径
Redfish.ActionInfo 字符串 Action操作信息查询路径
3.2.20 发送 SMTP 测试邮件
命令功能
发送SMTP测试邮件
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SmtpService/Actions/
SmtpService.SubmitTestEvent
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"MemberId":value
}
参数说明
表3-67 SMTP发送测试事件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 188

<!-- PDF 第 198 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
value 序号 0,1,2,3
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SmtpService/Actions/SmtpService.SubmitTestEvent
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 189

<!-- PDF 第 199 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-68 SMTP发送测试事件信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 190

<!-- PDF 第 200 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.2.21 查询 Syslog 资源信息
命令功能
查询Syslog资源信息
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SyslogService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-69 查询Syslog资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade１”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 191

<!-- PDF 第 201 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SyslogService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SyslogService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SyslogService",
"@odata.type": "#HwSyslogService.v1_0_0.HwSyslogService",
"Id": "SyslogService",
"Name": "Syslog Service",
"ServiceEnabled": false,
"MessageFormat": "Custom",
"ServerIdentitySource": "BoardSN",
"AlarmSeverity": "Normal",
"TransmissionProtocol": "TLS",
"AuthenticateMode": "TwoWay",
"CrlValidFrom": null,
"CrlValidTo": null,
"CrlVerificationEnabled": false,
"RootCertificate": {
"Issuer": "CN=huawei, OU=IT, O=Huawei, L=, S=GuangDong, C=CN",
"Subject": "CN=huawei, OU=IT, O=Huawei, L=, S=GuangDong, C=CN",
"ValidNotBefore": "Jan 28 2016 GMT",
"ValidNotAfter": "Jan 27 2019 GMT",
"SerialNumber": "d5 39 e6 3a 2d 53 de 90",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"ClientCertificate": {
"Issuer": "CN=Server, OU=IT, O=Huawei, L=, S=GuangDong, C=CN",
"Subject": "CN=Server, OU=, O=, L=, S=, C=LG",
"ValidNotBefore": "Aug 10 2016 GMT",
"ValidNotAfter": "Aug 08 2026 GMT",
"SerialNumber": "ad f2 f4 57 42 02 7a 7e",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"SyslogServers": [
{
"MemberId": "0",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 192

<!-- PDF 第 202 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
},
{
"MemberId": "1",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
},
{
"MemberId": "2",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
},
{
"MemberId": "3",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
}
],
"Actions": {
"#SyslogService.ImportRootCertificate": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportRootCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportRootCertificateActionInfo"
},
"#SyslogService.ImportClientCertificate": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportClientCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportClientCertificateActionInfo"
},
"#SyslogService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/SubmitTestEventActionInfo"
},
"#SyslogService.ImportCrl": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportCrl",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportCrlActionInfo"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 193

<!-- PDF 第 203 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-70 Syslog资源信息
字段 类型 说明
@odata.context 字符串 syslog资源模型的OData
描述信息
@odata.id 字符串 syslog资源的访问路径
@odata.type 字符串 syslog资源的类型
Name 字符串 syslog资源的名称
Id 字符串 syslog资源的ID
ServiceEnabled 布尔 syslog服务使能
MessageFormat 字符串 消息格式
● Custom
● RFC3164
ServerIdentitySource 字符串 主机标识
● BoardSN
● ProductAssetTag
● HostName
AlarmSeverity null或字符串 告警级别
● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null （不发送告警）
TransmissionProtocol 字符串 传输协议
● UDP
● TCP
● TLS
AuthenticateMode 字符串 认证模式
● OneWay
● TwoWay
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 194

<!-- PDF 第 204 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CrlVerificationEnabled 布尔 证书吊销检查使能
RootCertificate 根证书信息
RootCertificate.Subject 字符串 证书使用者
RootCertificate.Issuer 字符串 证书签发者
RootCertificate.ValidNot 字符串 生效起始日期
Before
RootCertificate.ValidNot 字符串 生效结束日期
After
RootCertificate.SerialNu 字符串 证书序列号
mber
RootCertificate.Signature 字符串 签名算法
Algorithm
RootCertificate.KeyUsage 字符串 秘钥用法
RootCertificate.PublicKey 数字 公钥长度
LengthBits
ClientCertificate 本地证书信息
ClientCertificate.Subject 字符串 证书使用者
ClientCertificate.Issuer 字符串 证书签发者
ClientCertificate.ValidNot 字符串 生效起始日期
Before
ClientCertificate.ValidNot 字符串 生效结束日期
After
ClientCertificate.SerialNu 字符串 证书序列号
mber
ClientCertificate.Signatur 字符串 签名算法
eAlgorithm
ClientCertificate.KeyUsag 字符串 秘钥用法
e
ClientCertificate.PublicKe 数字 公钥长度
yLengthBits
SyslogServers Syslog服务器
MemberId 字符串 数组序号
Enabled 布尔 通道使能
Address 字符串 服务器地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 195

<!-- PDF 第 205 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Port 数字 服务器端口号
LogType 数组 日志类型
● OperationLog
● SecurityLog
● EventLog
Actions Syslog资源的action相关操作
SyslogService.ImportRoot 对象 导入syslog根证书
Certificate
target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
SyslogService.ImportClie 对象 导入syslog本地证书
ntCertificate
SyslogService.SubmitTest 对象 发送测试事件
Event
SyslogService.ImportCrl 对象 导入syslog服务器证书吊
销列表
3.2.22 修改指定 Syslog 资源信息
命令功能
Syslog资源属性设置
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/SyslogService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"ServiceEnabled": ServiceEnabled,
"MessageFormat": MessageFormat,
"ServerIdentitySource": ServerIdentitySource,
"AlarmSeverity": AlarmSeverity,
"TransmissionProtocol": TransmissionProtocol,
"AuthenticateMode": AuthenticateMode,
"SyslogServers": [
{
"Enabled": enabled_value,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 196

<!-- PDF 第 206 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Address": add_value,
"Port": port_value,
"LogType": logtype_value
}
]
}
参数说明
表3-71 修改指定Syslog资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为
BladeN（N表示节点槽位
号），例如“Blade0”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块
槽位号），例如“Swi1”
● 针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取
值还可以为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取值可以为
UN(N表示设备U位号)，例如
"U1"
● 针对机柜资源，取值为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建会
话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起GET操作，
从响应头中获取（对应于“ETag”
参数）
ServiceEnabled Syslog服务使能 ● true：开启
● false：关闭
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 197

<!-- PDF 第 207 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
MessageFormat 消息格式 ● 自定义：Custom
● RFC3164：RFC3164
说明
设置为RFC3164消息格式时，“主机
标识”字段不支持设置，默认为主机
名
ServerIdentitySource 主机标志 ● 单板序列号：BoardSN
● 资产标签：ProductAssetTag
● 主机名：HostName
AlarmSeverity 告警级别 ● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以上）
● null （不发送告警）
TransmissionProtocol 传输协议 ● UDP
● TCP
● TLS
AuthenticateMode Syslog认证方式 ● 单向认证：OneWay
● 双向认证：TwoWay
enabled_value 通道使能 ● true：开启
● false：关闭
add_value 服务器地址 ● IPv4或IPv6地址或FQDN
port_value 服务器端口 ● 1~65535
logtype_value 日志类型 ● 操作日志：OperationLog
● 安全日志：SecurityLog
● 事件日志：EventLog
使用指南
可同时设置多个服务的参数。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/SyslogService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 198

<!-- PDF 第 208 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"ServiceEnabled": true
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SyslogService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SyslogService",
"@odata.type": "#HwSyslogService.v1_0_0.HwSyslogService",
"Id": "SyslogService",
"Name": "Syslog Service",
"ServiceEnabled": true,
"MessageFormat": "Custom",
"ServerIdentitySource": "BoardSN",
"AlarmSeverity": "Normal",
"TransmissionProtocol": "TLS",
"AuthenticateMode": "TwoWay",
"CrlValidFrom": null,
"CrlValidTo": null,
"CrlVerificationEnabled": false,
"RootCertificate": {
"Issuer": "CN=huawei, OU=IT, O=Huawei, L=, S=GuangDong, C=CN",
"Subject": "CN=huawei, OU=IT, O=Huawei, L=, S=GuangDong, C=CN",
"ValidNotBefore": "Jan 28 2016 GMT",
"ValidNotAfter": "Jan 27 2019 GMT",
"SerialNumber": "d5 39 e6 3a 2d 53 de 90",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"ClientCertificate": {
"Issuer": "CN=Server, OU=IT, O=Huawei, L=, S=GuangDong, C=CN",
"Subject": "CN=Server, OU=, O=, L=, S=, C=LG",
"ValidNotBefore": "Aug 10 2016 GMT",
"ValidNotAfter": "Aug 08 2026 GMT",
"SerialNumber": "ad f2 f4 57 42 02 7a 7e",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"SyslogServers": [
{
"MemberId": "0",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
},
{
"MemberId": "1",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
},
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 199

<!-- PDF 第 209 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MemberId": "2",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
},
{
"MemberId": "3",
"Enabled": false,
"Address": "",
"Port": 0,
"LogType": [
"OperationLog",
"SecurityLog",
"EventLog"
]
}
],
"Actions": {
"#SyslogService.ImportRootCertificate": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportRootCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportRootCertificateActionInfo"
},
"#SyslogService.ImportClientCertificate": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportClientCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportClientCertificateActionInfo"
},
"#SyslogService.SubmitTestEvent": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/SubmitTestEventActionInfo"
},
"#SyslogService.ImportCrl": {
"target": "/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportCrl",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SyslogService/ImportCrlActionInfo"
}
}
}
响应码：200
输出说明
表3-72 修改指定Syslog资源参数说明
字段 类型 说明
@odata.context 字符串 syslog资源模型的OData
描述信息
@odata.id 字符串 syslog资源的访问路径
@odata.type 字符串 syslog资源的类型
Name 字符串 syslog资源的名称
Id 字符串 syslog资源的ID
ServiceEnabled 布尔 syslog服务使能
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 200

<!-- PDF 第 210 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageFormat 字符串 消息格式
● Custom
● RFC3164
ServerIdentitySource 字符串 主机标识
● BoardSN
● ProductAssetTag
● HostName
AlarmSeverity null 或字符串 告警级别
● Critical （紧急）
● Major （严重及以上）
● Minor （轻微及以上）
● Normal （正常及以
上）
● null （不发送告警）
TransmissionProtocol 字符串 传输协议
● UDP
● TCP
● TLS
AuthenticateMode 字符串 认证模式
● OneWay
● TwoWay
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
CrlVerificationEnabled 布尔 证书吊销检查使能
RootCertificate 根证书信息
RootCertificate.Subject 字符串 证书使用者
RootCertificate.Issuer 字符串 证书签发者
RootCertificate.ValidNot 字符串 生效起始日期
Before
RootCertificate.ValidNot 字符串 生效结束日期
After
RootCertificate.SerialNu 字符串 证书序列号
mber
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 201

<!-- PDF 第 211 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
RootCertificate.Signature 字符串 签名算法
Algorithm
RootCertificate.KeyUsage 字符串 秘钥用法
RootCertificate.PublicKey 数字 公钥长度
LengthBits
ClientCertificate 本地证书信息
ClientCertificate.Subject 字符串 证书使用者
ClientCertificate.Issuer 字符串 证书签发者
ClientCertificate.ValidNot 字符串 生效起始日期
Before
ClientCertificate.ValidNot 字符串 生效结束日期
After
ClientCertificate.SerialNu 字符串 证书序列号
mber
ClientCertificate.Signatur 字符串 签名算法
eAlgorithm
ClientCertificate.KeyUsag 字符串 秘钥用法
e
ClientCertificate.PublicKe 数字 公钥长度
yLengthBits
SyslogServers Syslog服务器
MemberId 字符串 数组序号
Enabled 布尔 通道使能
Address 字符串 服务器地址
Port 数字 服务器端口号
LogType 数组 日志类型
● OperationLog
● SecurityLog
● EventLog
Actions Syslog资源的action相关操作
SyslogService.ImportRoot 对象 导入syslog根证书
Certificate
target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 202

<!-- PDF 第 212 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SyslogService.ImportClie 对象 导入syslog本地证书
ntCertificate
SyslogService.SubmitTest 对象 发送syslog测试事件
Event
SyslogService.ImportCrl 对象 导入Syslog服务器证书吊
销列表
3.2.23 导入 Syslog 根证书
命令功能
导入Syslog根证书
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SyslogService/
Actions/SyslogService.ImportRootCertificate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type,
"Content":value
}
参数说明
表3-73 导入Syslog根证书参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 203

<!-- PDF 第 213 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type 导入syslog证书的方式 ● text，表明value值是证
书内容
● URI，表明value值是
URI（本地或者远程）
value 内容 1：可以是证书的内容
2：可以是证书本地路径
（只能在/tmp目录下）或
者远程路径（支持的文件
传输的协议有https、
sftp、nfs、cifs、scp）
3：value的含义由type表
示
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 204

<!-- PDF 第 214 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportRootCertificate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"text",
"Content": "content"
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.CertImportOKNone",
"RelatedProperties": [],
"Message": "The certificate has been imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：200
输出说明
表3-74 导入Syslog根证书信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 205

<!-- PDF 第 215 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.2.24 导入 Syslog 本地证书
命令功能
导入Syslog本地证书
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SyslogService/
Actions/SyslogService.ImportClientCertificate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type,
"Content":value,
"Password":password
}
参数说明
表3-75 导入Syslog本地证书参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 206

<!-- PDF 第 216 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值为
1
● 针对高密服务器，取值为
BladeN（N表示节点槽位
号），例如“Blade0”
● 针对刀片服务器，取值可
以为BladeN（N表示计算
节点槽位号）或SwiN（N
表示交换模块槽位号），
例如“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type 导入本地证书的方式 ● text，表明value值是证
书内容。
● URI，表明value值是URI
（本地或者远程）
value 内容 1：可以是证书内容的
BASE64编码
2：可以是证书本地路径
（只能在/tmp目录下）或者
远程路径（支持的文件传输
的协议有https、sftp、nfs、
cifs、scp）
3：value的值表示什么意思
由type表示
password 解密证书的密码 为可选参数，未输入表明是
空密码
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 207

<!-- PDF 第 217 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST
https://device_ip/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportClientCertificate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"text",
"Content":"content",
"Password":"123"
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.CertImportOKNone",
"RelatedProperties": [],
"Message": "The certificate has been imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：200
输出说明
表3-76 导入Syslog本地证书信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
@Message.ExtendedInfo 字符串 错误消息扩展信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 208

<!-- PDF 第 218 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
3.2.25 Syslog 发送测试事件
命令功能
发送测试事件
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SyslogService/
Actions/SyslogService.SubmitTestEvent
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"MemberId":value
}
参数说明
表3-77 Syslog发送测试事件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 209

<!-- PDF 第 219 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
value 序号 字符，可用范围0~3
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.SubmitTestEvent
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 210

<!-- PDF 第 220 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-78 Syslog发送测试事件信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 211

<!-- PDF 第 221 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.2.26 导入 Syslog 服务器证书吊销列表
命令功能
导入Syslog服务器证书吊销列表。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SyslogService/
Actions/SyslogService.ImportCrl
请求头：
Content-Type: header_type
X-Auth-Token: auth_value
请求消息体：
文本导入：
{
"Type":"text",
"Content":crl_text
}
本地导入：
{
"Type":"URI",
"Content": tmp_uri
}
远程导入：
{
"Type":"URI",
"Content": remote_uri
}
参数说明
表3-79 Syslog服务器证书吊销列表的导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 212

<!-- PDF 第 222 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
crl_text 证书吊销列表文本 吊销列表文件的文本内容
tmp_uri 证书吊销列表的本地路径 证书的本地路径，/tmp/
目录/文件名，文件拓展名
必须是”.crl”
remote_uri 证书吊销列表的远程路径 远程导入的路径，形如：
sftp://user:password@ip/
path"；目前支持五种传输
协议，https、scp、sftp、
cifs、nfs，远程文件的扩
展名必须是“.crl”
使用指南
仅支持导入Base64编码格式的证书吊销列表。
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SyslogService/Actions/SyslogService.ImportCrl
请求头：
Content-Type: application/json
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 213

<!-- PDF 第 223 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：
文本导入：
{
"Type":"text",
"Content":""
}
本地导入：
{
"Type":"URI",
"Content":"/tmp/ca.crl"
}
远程导入：
{
"Type":"URI",
"Content":"sftp://username:password@10.10.10.191/home/usr/ca.crl"
}
响应样例：
文本和本地导入：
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
远程导入：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "syslog crl import",
"TaskState": "Running",
"StartTime": "2019-12-01T07:35:15+09:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 214

<!-- PDF 第 224 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-80 文本形式和本地文件形式
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
表3-81 远程文件形式
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 215

<!-- PDF 第 225 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.2.27 查询 iBMC 网口集合资源信息
命令功能
查询服务器指定管理资源的网口集合信息，当前仅可查询iBMC管理资源的网口集合资
源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 216

<!-- PDF 第 226 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-82 查询iBMC网口集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
使用指南
无
输出说明
表3-83 iBMC网口集合资源信息
字段 类型 说明
@odata.context 字符串 iBMC网口集合资源模型的
OData描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 217

<!-- PDF 第 227 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 iBMC网口集合资源的访问
路径
@odata.type 字符串 iBMC网口集合资源类型
Name 字符串 iBMC网口集合资源的名称
Members@odata.count 数字 iBMC网口资源数量
Members iBMC网口资源列表
@odata.id 字符串 单个iBMC网口资源节点的
访问路径
3.2.28 查询指定 iBMC 网口资源信息
命令功能
查询服务器指定iBMC网口资源信息，当前仅可查询iBMC管理网口的资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces/
ethernetinterface_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-84 查询指定iBMC网口资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 218

<!-- PDF 第 228 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
ethernetinterface_id 表示网口ID ● 网口MAC地址去掉
“:”符号后组成的字
符串
● 针对TCE：网口描述字
符串，例如
“StaticIp”
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/EthernetInterfaces/004207072288
请求头：
X-Auth-Token: 9078258166a12c8708c17eedae9ff19c
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 219

<!-- PDF 第 229 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/EthernetInterfaces/Members/$entity",
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/004207072288",
"@odata.type": "#EthernetInterface.v1_1_0.EthernetInterface",
"Id": "004207072288",
"Name": "Manager Ethernet Interface",
"PermanentMACAddress": null,
"HostName": "Huawe",
"FQDN": "Huawei.ibmc.com.",
"VLAN": {
"VLANEnable": true,
"VLANId": 60
},
"IPv4Addresses": [
{
"Address": "device_ip",
"SubnetMask": "255.255.0.0",
"Gateway": "10.10.10.1",
"AddressOrigin": "Static"
}
],
"IPv6Addresses": [
{
"Address": "fc00:0db8:3c4d:0015:0000:0000:1a2f:1a20",
"PrefixLength": 64,
"AddressOrigin": "Static"
},
{
"Address": "fe80::242:7ff:fe07:2288",
"PrefixLength": 64,
"AddressOrigin": "LinkLocal"
}
],
"IPv6StaticAddresses": [
{
"Address": "fc00:0db8:3c4d:0015:0000:0000:1a2f:1a20",
"PrefixLength": 64
}
],
"IPv6DefaultGateway": "::",
"NameServers": [
"10.10.10.254",
"10.10.10.253",
"10.10.10.252"
],
"Oem": {
"Huawei": {
"IPVersion": "IPv4AndIPv6",
"NetworkPortMode": "Automatic",
"ManagementNetworkPort": {
"Type": "Dedicated",
"PortNumber": 1
},
"ManagementNetworkPort@Redfish.AllowableValues": [
{
"Type": "Dedicated",
"PortNumber": 1,
"LinkStatus": "Connected"
},
{
"Type": "LOM",
"PortNumber": 1,
"LinkStatus": "Connected"
},
{
"Type": "LOM",
"PortNumber": 2,
"LinkStatus": "Disconnected"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 220

<!-- PDF 第 230 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
{
"Type": "LOM",
"PortNumber": 3,
"LinkStatus": "Disconnected"
},
{
"Type": "LOM",
"PortNumber": 4,
"LinkStatus": "Disconnected"
}
],
"AdaptivePort": [
{
"Type": "Dedicated",
"PortNumber": 1,
"AdaptiveFlag": true
},
{
"Type": "LOM",
"PortNumber": 1,
"AdaptiveFlag": false
},
{
"Type": "LOM",
"PortNumber": 2,
"AdaptiveFlag": false
},
{
"Type": "LOM",
"PortNumber": 3,
"AdaptiveFlag": false
},
{
"Type": "LOM",
"PortNumber": 4,
"AdaptiveFlag": false
}
],
"DNSAddressOrigin": "Static"
}
},
"Link": {
"Oem": {
"Huawei": {
"EthernetInterface": {
"@odata.id": "/redfish/v1/Systems/1/EthernetInterfaces"
}
}
}
}
}
响应码：200
输出说明
表3-85 指定iBMC网口资源信息
字段 类型 说明
@odata.context 字符串 指定iBMC网口源模型的
OData描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 221

<!-- PDF 第 231 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 指定iBMC网口资源节点的
访问路径
@odata.type 字符串 指定iBMC网口资源类型
Id 字符串 指定iBMC网口资源的ID
Name 字符串 指定iBMC网口资源的名称
PermanentMACAddress 字符串 指定iBMC网口的MAC地
址
HostName 字符串 指定iBMC的主机名
FQDN 字符串 指定iBMC的全称域名
VLAN 指定iBMC网口的VLAN信息
说明
● 仅“固定设置”模式下选择“专用网口”时，不支持VLAN
设置。其他模式下，支持使能和配置VLAN ID
● 若选择“专用网口”作为iBMC管理网口，当前配置的
VLAN信息不生效；若选择了除“专用网口”外的其他网口
作为iBMC管理网口，则当前配置的VLAN信息有效
VLANEnable 布尔 指定iBMC网口VLAN功能
的使能状态，包括：
● true
● false
VLANId 数字 指定iBMC网口所属VLAN
的ID
IPv4Addresses 指定iBMC网口的IPv4信息
Address 字符串 指定iBMC网口的IPv4地址
SubnetMask 字符串 指定iBMC网口的IPv4地址
对应的子网掩码
Gateway 字符串 指定iBMC网口的IPv4网关
地址
AddressOrigin 字符串 指定iBMC网口的IPv4地址
模式，包括：
● Static
● DHCP
IPv6Addresses 指定iBMC网口的IPv6信息
Address 字符串 指定iBMC网口的IPv6地址
PrefixLength 数字 指定iBMC网口的IPv6地址
对应的前缀长度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 222

<!-- PDF 第 232 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AddressOrigin 字符串 指定iBMC网口的IPv6地址
模式，包括：
● Static
● DHCPv6
● LinkLocal
● SLAAC
IPv6StaticAddresses 指定iBMC网口的静态IPv6信息
Address 字符串 指定iBMC网口的静态IPv6
地址
PrefixLength 数字 指定iBMC网口的静态IPv6
地址对应的前缀长度
IPv6DefaultGateway 字符串 指定iBMC网口的IPv6网关
地址
NameServers 数组 指定iBMC网口地址为动态
模式时，所需的DNS服务
器信息。
格式为：
[
"主DNS服务器IPv4或IPv6
地址",
"备DNS服务器1 IPv4或
IPv6地址",
"备DNS服务器2 IPv4或
IPv6地址"
]
Oem.Huawei 自定义数据
IPVersion 字符串 IPv4/IPv6协议使能
NetworkPortMode 字符串 网口模式
ManagementNetworkPor 字符串 指定管理网口
t
Type 字符串 网口类型
PortNumber 数字 丝印号
说明
如果是专用网口，只代表序
号，不代表丝印号
ManagementNetworkPor bmc所有可用的网口信息
t@Redfish.AllowableValu
es
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 223

<!-- PDF 第 233 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Type 字符串 网口类型
PortNumber 数字 丝印号
说明
如果是专用网口，只代表序
号，不代表丝印号
LinkStatus 字符串 网口链路状态
● Connected
● Disconnected
AdaptivePort 每一个网口的自适应信息
Type 字符串 网口类型
PortNumber 数字 丝印号
说明
如果是专用网口，只代表序
号，不代表丝印号
AdaptiveFlag 布尔 自适应标志
DNSAddressOrigin 字符串 DNS服务器信息获取模式
● Static
● IPv4
● IPv6
Link 网口关联资源
EthernetInterface 主机以太网资源集合的访问路径
3.2.29 修改指定 iBMC 网口信息
命令功能
修改服务器指定iBMC网口的信息，当前仅可修改iBMC管理网口的信息。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/EthernetInterfaces/
ethernetinterface_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 224

<!-- PDF 第 234 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"HostName": HostName,
"FQDN": fqdn,
"VLAN":vlan,
"IPv4Addresses":[ipv4addr],
"IPv6Addresses":[ipv6addr],
"IPv6StaticAddresses":[ipv6staticaddr],
"IPv6DefaultGateway":gateway6,
"NameServers":[servers] ,
"Oem": {
"Huawei": {
"IPVersion":IPVersion_value,
"NetworkPortMode": NetworkPortMode_value,
"ManagementNetworkPort": ManagementNetworkPort_value,
"AdaptivePort":[AdaptivePort_value],
"DNSAddressOrigin":DNSAddressOrigin_value
}
}
}
参数说明
表3-86 修改指定iBMC网口信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 225

<!-- PDF 第 235 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ethernetinterface_id 表示网口ID ● 网口MAC地址去掉
“:”符号后组成的字
符串
● 针对TCE：网口描述字
符串，例如
“StaticIp”
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
HostName iBMC的主机名 取值范围：1 ～ 64位的字
符串
取值原则：可由数字、英
文字母和连字符（-）组
成，且连字符不能出现在
开头和结尾
fqdn iBMC的全称域名。 格式为：主机名.域名
例如：huawei.ibmc.com
主机名：huawei
域名：ibmc.com
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 226

<!-- PDF 第 236 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
vlan iBMC网口的VLAN信息 ● state：VLAN的使能状
态，可设置为“true”
格式为：
和“false”
{
● vlanid：1~4094
"VLANEnable": state,
说明
"VLANId": vlanid
● vlanid只支持整数，当输
} 入值为小数时，会上报
属性格式错误
● 仅“固定设置”模式下
选择“专用网口”时，
不支持VLAN设置。其他
模式下，支持使能和配
置VLAN ID
● 若选择“专用网口”作
为iBMC管理网口，当前
配置的VLAN信息不生
效；若选择了除“专用
网口”外的其他网口作
为iBMC管理网口，则当
前配置的VLAN信息有效
ipv4addr iBMC网口的IPv4地址信息 ● Address：IPv4地址
格式为： ● SubnetMask：IPv4地
{ 址的子网掩码
"Address":"Address", ● AddressOrigin：IPv4
地址获取模式，可设置
"SubnetMask":"SubnetM
为“Static”或
ask",
“DHCP”
"AddressOrigin":"Address
● Gateway：IPv4网关地
Origin",
址
"Gateway":"Gateway"
说明
} 当前获取模式为DHCP时，
单独设置IP地址属性有效，
同时设置IP地址、子网掩码
和网关地址会报错
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 227

<!-- PDF 第 237 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ipv6addr iBMC网口的IPv6地址信息 ● Address：IPv6地址
格式为： ● PrefixLength：IPv6地
{ 址的前缀长度
"Address":"Address", ● AddressOrigin：IPv6
地址获取模式，可设置
"PrefixLength":"PrefixLen
为“Static”或
gth",
“DHCPv6”
"AddressOrigin":"Address
说明
Origin"
● 当前获取模式为DHCPv6
}
时，单独设置IPv6地址属
性有效，同时设置IPv6地
址、前缀长度会报错
● 当同时设置获取模式和
其他网络属性（IP地址、
前缀长度）时，获取模
式为DHCPv6时会报错
● IPv6地址的前缀长度只支
持整数，当输入值为小
数时，会报属性格式错
误
ipv6staticaddr iBMC网口的IPv6静态地址 ● Address：IPv6地址
信息
● PrefixLength：IPv6地
格式为： 址的前缀长度
{ 说明
"Address":"Address", ● 当IPv6的地址模式为
DHCPv6时，允许设置
"PrefixLength":"PrefixLen
IPv6地址、不允许设置前
gth"
缀长度
} ● IPv6地址的前缀长度只支
持整数，当输入值为小
数时，会报属性格式错
误
gateway6 iBMC网口的IPv6网关地址 数据类型为IPv6，表示形
式为
xxxx:xxxx:xxxx:xxxx:xxxx:x
xxx:xxxx:xxxx当多个xxxx
连续为0时，表现形式可缩
写为xxxx::xxxx
说明
当IPv6的获取地址模式为
DHCPv6时，不允许设置网
关
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 228

<!-- PDF 第 238 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
servers iBMC网口地址模式为 服务器的IP地址可以为
DHCP时，所需主备DNS IPv4或IPv6
服务器地址，格式为：
"主DNS服务器IP地址"，
"备DNS服务器1 IP地
址"，
"备DNS服务器2 IP地址"
IPVersion_value IPv4/IPv6协议使能 ● IPv4：只使能IPv4
● IPv6：只使能IPv6
● IPv4AndIPv6：IPv4和
IPv6都使能
NetworkPortMode_value 网口模式 ● Fixed：固定模式
● Automatic：自动模式
ManagementNetworkPor 指定管理网口 ● Type：网口类型，可设
t_value 置为Dedicated（专
格式为
用），Aggregation
{
（汇聚），LOM（板
"Type": Type, 载），ExternalPCIe
"PortNumber":PortNumb （PCIE扩展网口），
er LOM2（板载网卡2）,
OCP(OCP扩展网口)
}
● PortNumber：丝印
说明
如果是专用网口，只代表序
号，不代表丝印号
AdaptivePort_value 每一个网口的自适应信息 ● Type：网口类型，可设
置为Dedicated（专
格式为：
用），Aggregation
{
（汇聚），LOM（板
"Type": Type, 载），ExternalPCIe
"PortNumber": （PCIE扩展网口），
PortNumber, LOM2（板载网卡2）,
OCP(OCP扩展网口)
"AdaptiveFlag":
AdaptiveFlag ● PortNumber：丝印号
} ● AdaptiveFlag：自适应
标识，可取true或false
说明
如果是专用网口，只代表序
号，不代表丝印号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 229

<!-- PDF 第 239 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
DNSAddressOrigin_value DNS服务器信息获取模式 ● IPv4：从IPv4协议栈自
动获取
● Static：手动配置
● IPv6：从IPv6协议栈自
动获取
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/EthernetInterfaces/004207072288
请求头：
X-Auth-Token: 5350dee843e23f631edb6f7519375e80
Content-Type: application/json
If-Match: W/"4df18564"
请求消息体：
{
"HostName": "huawei"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/EthernetInterfaces/Members/$entity",
"@odata.id": "/redfish/v1/Managers/1/EthernetInterfaces/004207072288",
"@odata.type": "#EthernetInterface.v1_1_0.EthernetInterface",
"Id": "004207072288",
"Name": "Manager Ethernet Interface",
"PermanentMACAddress": null,
"HostName": "Huawei",
"FQDN": "Huawei.ibmc.com.",
"VLAN": {
"VLANEnable": true,
"VLANId": 60
},
"IPv4Addresses": [
{
"Address": "device_ip",
"SubnetMask": "255.255.0.0",
"Gateway": "10.10.10.1",
"AddressOrigin": "Static"
}
],
"IPv6Addresses": [
{
"Address": "fd00:60b:e3:a05:aed1:63de:c500:731a",
"PrefixLength": 64,
"AddressOrigin": "Static"
},
{
"Address": "fe80::242:7ff:fe07:2288",
"PrefixLength": 64,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 230

<!-- PDF 第 240 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"AddressOrigin": "LinkLocal"
}
],
"IPv6StaticAddresses": [
{
"Address": "fd00:60b:e3:a05:aed1:63de:c500:731a",
"PrefixLength": 64
}
],
"IPv6DefaultGateway": "::",
"NameServers": [
"10.10.10.254",
"10.10.10.253",
"10.10.10.252"
],
"Oem": {
"Huawei": {
"IPVersion": "IPv4AndIPv6",
"NetworkPortMode": "Automatic",
"ManagementNetworkPort": {
"Type": "Dedicated",
"PortNumber": 1
},
"ManagementNetworkPort@Redfish.AllowableValues": [
{
"Type": "Dedicated",
"PortNumber": 1,
"LinkStatus": "Connected"
},
{
"Type": "LOM",
"PortNumber": 1,
"LinkStatus": "Connected"
},
{
"Type": "LOM",
"PortNumber": 2,
"LinkStatus": "Disconnected"
},
{
"Type": "LOM",
"PortNumber": 3,
"LinkStatus": "Disconnected"
},
{
"Type": "LOM",
"PortNumber": 4,
"LinkStatus": "Disconnected"
}
],
"AdaptivePort": [
{
"Type": "Dedicated",
"PortNumber": 1,
"AdaptiveFlag": true
},
{
"Type": "LOM",
"PortNumber": 1,
"AdaptiveFlag": false
},
{
"Type": "LOM",
"PortNumber": 2,
"AdaptiveFlag": false
},
{
"Type": "LOM",
"PortNumber": 3,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 231

<!-- PDF 第 241 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"AdaptiveFlag": false
},
{
"Type": "LOM",
"PortNumber": 4,
"AdaptiveFlag": false
}
],
"DNSAddressOrigin": "Static"
}
},
"Link": {
"Oem": {
"Huawei": {
"EthernetInterface": {
"@odata.id": "/redfish/v1/Systems/1/EthernetInterfaces"
}
}
}
}
}
响应码：200
输出说明
表3-87 指定iBMC网口信息
字段 类型 说明
@odata.context 字符串 指定iBMC网口源模型的
OData描述信息。
@odata.id 字符串 指定iBMC网口资源节点的
访问路径。
@odata.type 字符串 指定iBMC网口资源类型。
Id 字符串 指定iBMC网口资源的ID。
Name 字符串 指定iBMC网口资源的名
称。
PermanentMACAddress 字符串 指定iBMC网口的MAC地
址。
HostName 字符串 指定iBMC的主机名。
FQDN 字符串 指定iBMC的全称域名。
VLAN 指定iBMC网口的VLAN信息
说明
● 仅“固定设置”模式下选择“专用网口”时，不支持VLAN
设置。其他模式下，支持使能和配置VLAN ID
● 若选择“专用网口”作为iBMC管理网口，当前配置的
VLAN信息不生效；若选择了除“专用网口”外的其他网口
作为iBMC管理网口，则当前配置的VLAN信息有效
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 232

<!-- PDF 第 242 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
VLANEnable 布尔 指定iBMC网口VLAN功能
的使能状态，包括：
● true
● false
VLANId 数字 指定iBMC网口所属VLAN
的ID。
IPv4Addresses 指定iBMC网口的IPv4信息
Address 字符串 指定iBMC网口的IPv4地
址。
SubnetMask 字符串 指定iBMC网口的IPv4地址
对应的子网掩码。
Gateway 字符串 指定iBMC网口的IPv4网关
地址。
AddressOrigin 字符串 指定iBMC网口的IPv4地址
模式，包括：
● Static
● DHCP
IPv6Addresses 指定iBMC网口的IPv6信息
Address 字符串 指定iBMC网口的IPv6地
址。
PrefixLength 数字 指定iBMC网口的IPv6地址
对应的前缀长度。
AddressOrigin 字符串 指定iBMC网口的IPv6地址
模式，包括：
● Static
● DHCPv6
● LinkLocal
● SLAAC
IPv6StaticAddresses 指定iBMC网口的静态IPv6信息
Address 字符串 指定iBMC网口的静态IPv6
地址。
PrefixLength 数字 指定iBMC网口的静态IPv6
地址对应的前缀长度。
IPv6DefaultGateway 字符串 指定iBMC网口的IPv6网关
地址。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 233

<!-- PDF 第 243 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
NameServers 数组 指定iBMC网口地址为动态
模式时，所需的DNS服务
器信息。
格式为：
[
"主DNS服务器IPv4或IPv6
地址",
"备DNS服务器1 IPv4或
IPv6地址"，
"备DNS服务器2 IPv4或
IPv6地址"
]
Oem.Huawei 自定义数据
IPVersion 字符串 IPv4/v6协议使能
NetworkPortMode 字符串 网口模式
ManagementNetworkPor 字符串 指定管理网口
t
Type 字符串 网口类型
PortNumber 数字 丝印号
说明
如果是专用网口，只代表序
号，不代表丝印号
ManagementNetworkPor bmc所有可用的网口信息
t@Redfish.AllowableValu
es
Type 字符串 网口类型
PortNumber 数字 丝印号
说明
如果是专用网口，只代表序
号，不代表丝印号
LinkStatus 字符串 网口链路状态
● Connected
● Disconnected
AdaptivePort 每一个网口的自适应信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 234

<!-- PDF 第 244 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Type 字符串 网口类型
● Dedicated
● Aggregation
● LOM
● ExternalPCIe
● LOM2
● OCP
PortNumber 数字 丝印号
说明
如果是专用网口，只代表序
号，不代表丝印号
AdaptiveFlag 布尔 自适应标志
DNSAddressOrigin 字符串 DNS服务器信息获取模式
● Static
● IPv4
● IPv6
Link 网口关联资源
EthernetInterface 主机以太网资源集合的访问路径
3.2.30 查询 iBMC 服务信息
命令功能
查询服务器当前iBMC支持的服务指定状态及端口信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/NetworkProtocol
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 235

<!-- PDF 第 245 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-88 查询iBMC服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
TCE不提供SSDP相关信息的查询和配置。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/NetworkProtocol
请求头：
X-Auth-Token: 9078258166a12c8708c17eedae9ff19c
请求消息体：无
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 236

<!-- PDF 第 246 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/NetworkProtocol/$entity",
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol",
"@odata.type": "#ManagerNetworkProtocol.v1_0_2.ManagerNetworkProtocol",
"Id": "NetworkProtocol",
"Name": "Manager Network Protocol",
"HostName": "Huawei2288",
"FQDN": "Huawei2288.ibmc.com.",
"HTTP": {
"ProtocolEnabled": true,
"Port": 80
},
"HTTPS": {
"ProtocolEnabled": true,
"Port": 443
},
"SNMP": {
"ProtocolEnabled": true,
"Port": 161
},
"VirtualMedia": {
"ProtocolEnabled": true,
"Port": 8208
},
"IPMI": {
"ProtocolEnabled": true,
"Port": 623
},
"SSH": {
"ProtocolEnabled": true,
"Port": 22
},
"KVMIP": {
"ProtocolEnabled": true,
"Port": 2198
},
"SSDP": {
"ProtocolEnabled": false,
"Port": 1900,
"NotifyMulticastIntervalSeconds": 600,
"NotifyTTL": 2,
"NotifyIPv6Scope": "Site"
},
"Oem": {
"Huawei": {
"VNC": {
"ProtocolEnabled": true,
"Port": 5900
},
"Video": {
"ProtocolEnabled": true,
"Port": 2199
},
"NAT": {
"ProtocolEnabled": true,
"Port": 22
},
"IPMI": {
"RMCPEnabled": false,
"RMCPPlusEnabled": true,
"Port1": 623,
"Port2": 664
},
"SSDP": {
"NotifyEnabled": false,
}
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 237

<!-- PDF 第 247 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应码：200
输出说明
表3-89 iBMC服务集合资源信息
字段 类型 说明
@odata.context 字符串 iBMC服务集合资源模型的
OData描述信息。
@odata.id 字符串 iBMC服务集合资源的访问
路径。
@odata.type 字符串 iBMC服务集合资源类型。
Id 字符串 指定iBMC服务集合资源的
ID。
Name 字符串 iBMC服务集合资源的名
称。
HostName 字符串 iBMC主机名。
FQDN 字符串 iBMC的全称域名，格式
为：主机名.域名
HTTP/HTTPS/SNMP/ iBMC支持的服务信息，交换板不支持的服务显示null。
VirtualMedia/IPMI/SSH/
KVMIP/SSDP/VNC/
Video/NAT/IPMI
ProtocolEnabled 布尔 服务的使能状态，包括：
● true
● false
说明
“IPMI”的
“ProtocolEnabled”，表示
“RMCP+”的使能状态。
Port 数字 服务的端口号。
说明
此端口号为IPMI服务的第一
个端口号。
RMCPEnabled 布尔 服务的使能状态，包括：
● true
● false
说明
表示“RMCP”的使能状
态。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 238

<!-- PDF 第 248 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
RMCPPlusEnabled 布尔 服务的使能状态，包括：
● true
● false
说明
表示“RMCP+”的使能状
态。
Port1 数字 Port 1为主用端口，默认
“623”
Port2 数字 Port 2为备用端口，默认
“664”
NotifyMulticastIntervalSe 数字 SSDP服务消息多播间隔时
conds 间。
NotifyTTL 数字 SSDP服务消息存活时间。
NotifyIPv6Scope 字符串 SSDP服务消息IPv6多播范
围。
● Link：链路本地范围
● Site：站点本地范围
● Organization：机构本
地范围
NotifyEnabled 布尔 SSDP服务消息多播使能状
态
3.2.31 修改 iBMC 服务信息
命令功能
修改服务器iBMC指定服务的使能状态及端口号。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/NetworkProtocol
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"ServerType": {
"ProtocolEnabled": state,
"Port": portid,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 239

<!-- PDF 第 249 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"NotifyMulticastIntervalSeconds": time,
"NotifyTTL": ttl,
"NotifyIPv6Scope": scope
},
"Oem": {
"Huawei": {
"OEMServerType": {
"ProtocolEnabled": state,
"Port": portid
},
"IPMI": {
"RMCPEnabled": state,
"RMCPPlusEnabled": state,
"Port1": portid,
"Port2": portid
},
"SSDP": {
"NotifyEnabled": state,
}
}
}
}
参数说明
表3-90 修改iBMC服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 240

<!-- PDF 第 250 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
ServerType 待设置的服务类型（交换 可修改的服务类型，包
板仅支持HTTPS,SSDP服 括：
务）
● HTTP
● HTTPS
● SNMP
● VirtualMedia
● IPMI
● SSH
● KVMIP
● SSDP
state 服务的使能状态 ● true
● false
portid 服务的端口号 1～65535
time SSDP服务消息多播间隔时 0～1800的整数，单位为
间 秒。
ttl SSDP服务消息存活时间 1～255的整数
scope SSDP服务消息IPv6多播范 ● Link：链路本地范围
围
● Site：站点本地范围
● Organization：机构本
地范围
Oem 厂商自定义的网络服务
Huawei 华为自定义服务
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 241

<!-- PDF 第 251 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
OEMServerType 待设置的OEM服务类型 可修改的服务类型，包
括：
● VNC
● Video
● NAT
● IPMI
IPMI OEM的IPMI服务
state 布尔 服务的使能状态，包括：
● true
● false
portid 数字 服务的端口号。
1 ~ 65535
使用指南
可同时设置多个服务的参数，TCE不提供SSDP相关信息的查询和配置。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/NetworkProtocol
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"SSH": {
"ProtocolEnabled": false,
"Port": 1022
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/NetworkProtocol/$entity",
"@odata.id": "/redfish/v1/Managers/1/NetworkProtocol",
"@odata.type": "#ManagerNetworkProtocol.v1_0_2.ManagerNetworkProtocol",
"Id": "NetworkProtocol",
"Name": "Manager Network Protocol",
"HostName": "huawei",
"FQDN": "huawei.ibmc.com",
"HTTP": {
"ProtocolEnabled": true,
"Port": 80
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 242

<!-- PDF 第 252 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"HTTPS": {
"ProtocolEnabled": true,
"Port": 443
},
"SNMP": {
"ProtocolEnabled": true,
"Port": 65100
},
"VirtualMedia": {
"ProtocolEnabled": true,
"Port": 8208
},
"IPMI": {
"ProtocolEnabled": true,
"Port": 65120
},
"SSH": {
"ProtocolEnabled": false,
"Port": 1022
},
"KVMIP": {
"ProtocolEnabled": true,
"Port": 219
},
"SSDP": {
"ProtocolEnabled": false,
"Port": 1900,
"NotifyMulticastIntervalSeconds": 600,
"NotifyTTL": 2,
"NotifyIPv6Scope": "Site"
},
"Oem": {
"Huawei": {
"VNC": {
"ProtocolEnabled": true,
"Port": 5900
},
"Video": {
"ProtocolEnabled": true,
"Port": 2599
},
"NAT": {
"ProtocolEnabled": true,
"Port": 22
},
"IPMI": {
"RMCPEnabled": false,
"RMCPPlusEnabled": true,
"Port1": 625,
"Port2": 664
},
"SSDP": {
"NotifyEnabled": false,
}
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 243

<!-- PDF 第 253 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-91 iBMC服务资源信息
字段 类型 说明
@odata.context 字符串 iBMC服务集合资源模型的
OData描述信息。
@odata.id 字符串 iBMC服务集合资源的访问
路径。
@odata.type 字符串 iBMC服务集合资源类型。
Id 字符串 指定iBMC服务集合资源的
ID。
Name 字符串 iBMC服务集合资源的名
称。
HostName 字符串 iBMC主机名。
FQDN 字符串 iBMC的全称域名，格式
为：主机名.域名
HTTP/HTTPS/SNMP/ iBMC支持的服务信息（交换板仅支持HTTPS,SSDP服
VirtualMedia/IPMI/SSH/ 务。）
KVMIP/SSDP/VNC/
Video/NAT/IPMI
ProtocolEnabled 布尔 服务的使能状态，包括：
● true
● false
说明
“IPMI”的
“ProtocolEnabled”，表示
“RMCP+”的使能状态。
Port 数字 服务的端口号。
说明
此端口号为IPMI服务的第一
个端口号。
RMCPEnabled 布尔 服务的使能状态，包括：
● true
● false
说明
表示“RMCP”的使能状
态。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 244

<!-- PDF 第 254 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
RMCPPlusEnabled 布尔 服务的使能状态，包括：
● true
● false
说明
表示“RMCP+”的使能状
态。
Port1 数字 ● Port 1为主用端口，默
认“623”
Port2 数字 ● Port 2为备用端口，默
认“664”
NotifyMulticastIntervalSe 数字 SSDP服务消息多播间隔时
conds 间。
NotifyTTL 数字 SSDP服务消息存活时间。
NotifyIPv6Scope 字符串 SSDP服务消息IPv6多播范
围。
● Link：链路本地范围
● Site：站点本地范围
● Organization：机构本
地范围
NotifyEnabled 布尔 SSDP服务消息多播使能状
态
3.2.32 重启 iBMC
命令功能
重启iBMC。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/Actions/
Manager.Reset
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"ResetType": value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 245

<!-- PDF 第 255 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-92 重启iBMC参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
value 重启操作 当前仅可选择
“ForceRestart”，即强
制重启。
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 246

<!-- PDF 第 256 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Manager.Reset
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"ResetType":"ForceRestart"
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
响应码：200
输出说明
表3-93 重启iBMC信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 247

<!-- PDF 第 257 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.2.33 切换 iBMC 镜像
命令功能
切换iBMC镜像。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/Actions/Oem/
Huawei/Manager.RollBack
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-94 切换iBMC镜像参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 248

<!-- PDF 第 258 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.RollBack
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee
Content-Type: application/json
请求消息体：
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 249

<!-- PDF 第 259 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-95 切换iBMC镜像信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 250

<!-- PDF 第 260 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.2.34 查询安全服务集合资源信息
命令功能
查询服务器当前支持的安全服务集合的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-96 查询安全服务集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 251

<!-- PDF 第 261 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SecurityService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SecurityService/$entity",
"@odata.id": "/redfish/v1/Managers/1/SecurityService",
"@odata.type": "#SecurityService.v1_0_0.SecurityService",
"Id": "SecurityService",
"Name": "Security Service",
"SessionTokenLength"：16,
"SecurityControlVersion": 1,
"MasterKeyUpdateInterval": 0,
"HttpsTransferCertVerification": false,
"SOLAutoOSLockEnabled": false,
"SOLAutoOSLockKey": 0,
"RemoteHttpsServerCertChainInfo": [
{
"CertId": 1,
"Usage": "EventSubscription",
"ServerCert": {
"IssueBy": "CN=FDCa11, OU=IT, O=Huawei, L=SHENZHEN, S=GUANGDONG, C=CN",
"IssueTo": "CN=FDCa12, OU=IT, O=Huawei, L=SHENZHEN, S=GUANGDONG, C=CN",
"ValidFrom": "Nov 10 2020 UTC",
"ValidTo": "Nov 10 2030 UTC",
"SerialNumber": "01 23 45 aa c7",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Sign, CRL Sign",
"PublicKeyLengthBits": 2048,
"FingerPrint": "4859f4e270261522c479762ef7359ea871711a78d2ad3b45dda330bbe571a2ea",
"IsImportCrl": true,
"CrlValidFrom": "Nov 11 2020 UTC",
"CrlValidTo": "Dec 11 2020 UTC"
}
}
],
"Links": {
"HttpsCert": {
"@odata.id": "/redfish/v1/Managers/1/SecurityService/HttpsCert"
},
"DiceCert": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 252

<!-- PDF 第 262 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Managers/1/SecurityService/DiceCert"
}
},
"SSHCiphers": {
"aes128-ctrEnabled": true,
"aes192-ctrEnabled": true,
"aes256-ctrEnabled": true,
"aes128-gcm@openssh.comEnabled": true,
"aes256-gcm@openssh.comEnabled": true,
"chacha20-poly1305@openssh.comEnabled": true
},
"SSHKexAlgorithms": {
"curve25519-sha256Enabled": true,
"curve25519-sha256@libssh.orgEnabled": true,
"diffie-hellman-group-exchange-sha256Enabled": true,
"diffie-hellman-group14-sha1Enabled": true,
"diffie-hellman-group-exchange-sha1Enabled": true
},
"SSHMACs": {
"hmac-sha2-512Enabled": true,
"hmac-sha2-512-etm@openssh.comEnabled": true,
"hmac-sha2-256Enabled": true,
"hmac-sha2-256-etm@openssh.comEnabled": true,
"hmac-sha1Enabled": true
},
"SSHHostKeyAlgorithms": {
"ssh-ed25519Enabled": true,
"ssh-ed25519-cert-v01@openssh.comEnabled": true,
"rsa-sha2-256Enabled": true,
"rsa-sha2-512Enabled": true,
"ssh-rsaEnabled": true,
"ssh-rsa-cert-v01@openssh.comEnabled": true
},
"SSLCipherSuites": {
"ECDHE-RSA-AES256-GCM-SHA384Enabled": true,
"ECDHE-ECDSA-AES256-GCM-SHA384Enabled": true,
"DHE-DSS-AES256-GCM-SHA384Enabled": true,
"DHE-RSA-AES256-GCM-SHA384Enabled": true,
"ECDHE-RSA-AES128-GCM-SHA256Enabled": true,
"ECDHE-ECDSA-AES128-GCM-SHA256Enabled": true,
"DHE-DSS-AES128-GCM-SHA256Enabled": true,
"DHE-RSA-AES128-GCM-SHA256Enabled": true
},
"RMCPCipherSuites": {
"CipherSuite1": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA1",
"IntegrityAlgorithm": "None",
"ConfidentialityAlgorithm": "None"
},
"CipherSuite2": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA1",
"IntegrityAlgorithm": "HMAC-SHA1-96",
"ConfidentialityAlgorithm": "None"
},
"CipherSuite3": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA1",
"IntegrityAlgorithm": "HMAC-SHA1-96",
"ConfidentialityAlgorithm": "AES-CBC-128"
},
"CipherSuite17": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA256",
"IntegrityAlgorithm": "HMAC-SHA256-128",
"ConfidentialityAlgorithm": "AES-CBC-128"
}
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 253

<!-- PDF 第 263 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Actions": {
"#SecurityService.UpdateMasterKey": {
"target": "/redfish/v1/Managers/1/SecurityService/Actions/SecurityService.UpdateMasterKey",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SecurityService/UpdateMasterKeyActionInfo"
},
"#SecurityService.ImportRemoteHttpsServerRootCA": {
"target": "/redfish/v1/Managers/Blade2/SecurityService/Actions/
SecurityService.ImportRemoteHttpsServerRootCA",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SecurityService/
ImportRemoteHttpsServerRootCAActionInfo"
},
"#SecurityService.DeleteRemoteHttpsServerRootCA": {
"target": "/redfish/v1/Managers/Blade2/SecurityService/Actions/
SecurityService.DeleteRemoteHttpsServerRootCA",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SecurityService/
DeleteRemoteHttpsServerRootCAActionInfo"
},
"#SecurityService.ImportRemoteHttpsServerCrl": {
"target": "/redfish/v1/Managers/Blade2/SecurityService/Actions/
SecurityService.ImportRemoteHttpsServerCrl",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SecurityService/
ImportRemoteHttpsServerCrlActionInfo"
}
}
}
响应码：200
输出说明
表3-97 安全服务集合资源信息
字段 类型 说明
@odata.context 字符串 安全服务集合资源模型的
OData描述信息
@odata.id 字符串 安全服务集合资源节点的
访问路径
@odata.type 字符串 安全服务集合资源类型
Id 字符串 安全服务集合资源的ID
Name 字符串 安全服务集合资源的名称
SessionTokenLength 数字 Redfish消息Token长度
SecurityControlVersion 数字 安全特性的版本
MasterKeyUpdateInterval 数字 主密钥更新间隔
HttpsTransferCertVerifica 布尔 远程HTTPS服务器证书校
tion 验开关
SOLAutoOSLockEnabled 布尔 SOL的OS自动锁屏使能状
态
SOLAutoOSLockKey 数字 SOL的OS自动锁屏按键
RemoteHttpsServerCertC 数组 远程HTTPS服务器证书链
hainInfo 及吊销列表信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 254

<!-- PDF 第 264 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CertId 数字 证书Id
说明
CertId取值范围为[1,8], 取值
为1-4的证书用于Redfish事
件订阅，取值为5-8的证书
用于远程HTTPS文件传输。
Usage 字符串 证书用途，取值如下：
● EventSubscription
● FileTransfer
ServerCert 对象 直接签发远程HTTPS服务
器证书的CA证书信息
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
SignatureAlgorithm 字符串 签名算法
KeyUsage 字符串 秘钥用法
PublicKeyLengthBits 数字 公钥长度
FingerPrint 字符串 证书指纹
IsImportCrl 布尔 是否配置证书吊销列表
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
Links 安全服务列表
HttpsCert 对象 SSL证书服务的访问路径
DiceCert 对象 DICE证书服务的访问路径
SSHCiphers 对象 SSH协议加密算法
aes128-ctrEnabled 布尔 算法aes128-ctr的使能状
态
aes192-ctrEnabled 布尔 算法aes192-ctr的使能状
态
aes256-ctrEnabled 布尔 算法aes256-ctr的使能状
态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 255

<!-- PDF 第 265 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
aes128- 布尔 算法aes128-
gcm@openssh.comEnabl gcm@openssh.com的使
ed 能状态
aes256- 布尔 算法aes256-
gcm@openssh.comEnabl gcm@openssh.com的使
ed 能状态
chacha20- 布尔 算法chacha20-
poly1305@openssh.comE poly1305@openssh.com
nabled 的使能状态
SSHKexAlgorithms 对象 SSH协议密钥交换算法
curve25519- 布尔 算法curve25519-sha256
sha256Enabled 的使能状态，CH121 V3不
支持修改该项
curve25519- 布尔 算法curve25519-
sha256@libssh.orgEnable sha256@libssh.org的使能
d 状态
diffie-hellman-group- 布尔 算法diffie-hellman-
exchange-sha256Enabled group-exchange-sha256
的使能状态
diffie-hellman-group14- 布尔 算法diffie-hellman-
sha1Enabled group14-sha1的使能状态,
支持修改该项产品列表见
{产品列表V1}
diffie-hellman-group- 布尔 算法diffie-hellman-
exchange-sha1Enabled group-exchange-sha1的
使能状态,
支持修改该项产品列表见
{产品列表V1}
SSHMACs 对象 SSH协议消息认证算法
hmac-sha2-512Enabled 布尔 算法hmac-sha2-512的使
能状态
hmac-sha2-512- 布尔 算法hmac-sha2-512-
etm@openssh.comEnabl etm@openssh.com的使能
ed 状态
hmac-sha2-256Enabled 布尔 算法hmac-sha2-256的使
能状态
hmac-sha2-256- 布尔 算法hmac-sha2-256-
etm@openssh.comEnabl etm@openssh.com的使能
ed 状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 256

<!-- PDF 第 266 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
hmac-sha1Enabled 布尔 算法hmac-sha1的使能状
态,
支持修改该项产品列表见
{产品列表V1}
SSHHostKeyAlgorithms 对象 SSH协议主机公钥算法
ssh-ed25519Enabled 布尔 算法ssh-ed25519的使能
状态
ssh-ed25519-cert- 布尔 算法ssh-ed25519-cert-
v01@openssh.comEnable v01@openssh.com的使能
d 状态
rsa-sha2-256Enabled 布尔 算法rsa-sha2-256的使能
状态
rsa-sha2-512Enabled 布尔 算法rsa-sha2-512的使能
状态
ssh-rsaEnabled 布尔 算法ssh-rsa的使能状态,
支持修改该项产品列表见
{产品列表V1}
ssh-rsa-cert- 布尔 算法ssh-rsa-cert-
v01@openssh.comEnable v01@openssh.com的使能
d 状态,
支持修改该项产品列表见
{产品列表V1}
SSLCipherSuites 对象 SSL协议加密套件
ECDHE-RSA-AES256- 布尔 套件ECDHE-RSA-AES256-
GCM-SHA384Enabled GCM-SHA384的使能状
态，需重启BMC生效
ECDHE-ECDSA-AES256- 布尔 套件ECDHE-ECDSA-
GCM-SHA384Enabled AES256-GCM-SHA384的
使能状态，需重启BMC生
效
DHE-DSS-AES256-GCM- 布尔 套件DHE-DSS-AES256-
SHA384Enabled GCM-SHA384的使能状
态，需重启BMC生效
DHE-RSA-AES256-GCM- 布尔 套件DHE-RSA-AES256-
SHA384Enabled GCM-SHA384的使能状
态，需重启BMC生效
ECDHE-RSA-AES128- 布尔 套件ECDHE-RSA-AES128-
GCM-SHA256Enabled GCM-SHA256的使能状
态，需重启BMC生效
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 257

<!-- PDF 第 267 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ECDHE-ECDSA-AES128- 布尔 套件ECDHE-ECDSA-
GCM-SHA256Enabled AES128-GCM-SHA256的
使能状态，需重启BMC生
效
DHE-DSS-AES128-GCM- 布尔 套件DHE-DSS-AES128-
SHA256Enabled GCM-SHA256的使能状
态，需重启BMC生效
DHE-RSA-AES128-GCM- 布尔 套件DHE-RSA-AES128-
SHA256Enabled GCM-SHA256的使能状
态，需重启BMC生效
RMCPCipherSuites 对象 RMCP协议加密套件
CipherSuite1 对象 ID为1的加密套件
Enabled 布尔 加密套件的使能状态
AuthenticationAlgorithm 字符串 加密套件中的认证算法
IntegrityAlgorithm 字符串 加密套件中的校验算法
ConfidentialityAlgorithm 字符串 加密套件中的加密算法
CipherSuite2 对象 ID为2的加密套件
CipherSuite3 对象 ID为3的加密套件
CipherSuite17 对象 ID为17的加密套件
Actions 可执行的操作
#SecurityService.Update 更新主密钥操作
MasterKey
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
#SecurityService.ImportR 导入远程HTTPS服务器证书操作
emoteHttpsServerRootC
A
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
#SecurityService.DeleteR 删除远程HTTPS服务器证书操作
emoteHttpsServerRootC
A
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 258

<!-- PDF 第 268 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
#SecurityService.ImportR 导入远程HTTPS服务器证书吊销列表操作
emoteHttpsServerCrl
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
产品列表V1：1288hv5，2288hv5，2488hv5_5885hv5，2488v5，9008v5advance，
9008v5base，9032，ch121v5，ch221v5，ch225v5，ch242v5，cx820，cx916，
cx930，FDController，G2500v1，g530v5，g560v5，MM510，MM650，MM920，
MM921，RM110，S920，rh8100v5，TaiShan1280v2，TaiShan2280_5280，
TaiShan2280v2，xa320，xh321v5，xh628v5，xr320，2268v5，2288v5，
MM920_MSMB，x6800，PangeaV6，PangeaV6_Atlantic，
PangeaV6_Atlantic_Smm，PangeaV6_Pacific，PangeaV6_Arctic，
PangeaV6_Atlantic_Swmm，nw8220，TaiShan2281，TaiShan5290v2，
TaiShan2480v2，TaiShan2280Ev2，bmc_card，SwitchSMM，S920XA0
### 3.2.35 修改安全服务集合资源信息
命令功能
修改服务器当前支持的安全服务集合的信息。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"SessionTokenLength"：tokenlen_value
"MasterKeyUpdateInterval": interval,
"HttpsTransferCertVerification": verification_value,
"SOLAutoOSLockEnabled": state,
"SOLAutoOSLockKey": key_value,
"SSHCiphers": {
"aes128-ctrEnabled": state,
"aes192-ctrEnabled": state,
"aes256-ctrEnabled": state，
"aes128-gcm@openssh.comEnabled": state,
"aes256-gcm@openssh.comEnabled": state,
"chacha20-poly1305@openssh.comEnabled": state
},
"SSHKexAlgorithms": {
"curve25519-sha256Enabled": state,
"curve25519-sha256@libssh.orgEnabled": state,
"diffie-hellman-group-exchange-sha256Enabled": state,
"diffie-hellman-group14-sha1Enabled": state,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 259

<!-- PDF 第 269 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"diffie-hellman-group-exchange-sha1Enabled": state
},
"SSHMACs": {
"hmac-sha2-512Enabled": state,
"hmac-sha2-512-etm@openssh.comEnabled": state,
"hmac-sha2-256Enabled": state,
"hmac-sha2-256-etm@openssh.comEnabled": state,
"hmac-sha1Enabled": state
},
"SSHHostKeyAlgorithms": {
"ssh-ed25519Enabled": state,
"ssh-ed25519-cert-v01@openssh.comEnabled": state,
"rsa-sha2-256Enabled": state,
"rsa-sha2-512Enabled": state,
"ssh-rsaEnabled": state,
"ssh-rsa-cert-v01@openssh.comEnabled": state
},
"SSLCipherSuites": {
"ECDHE-RSA-AES256-GCM-SHA384Enabled": state,
"ECDHE-ECDSA-AES256-GCM-SHA384Enabled": state,
"DHE-DSS-AES256-GCM-SHA384Enabled": state,
"DHE-RSA-AES256-GCM-SHA384Enabled": state,
"ECDHE-RSA-AES128-GCM-SHA256Enabled": state,
"ECDHE-ECDSA-AES128-GCM-SHA256Enabled": state,
"DHE-DSS-AES128-GCM-SHA256Enabled": state,
"DHE-RSA-AES128-GCM-SHA256Enabled": state
},
"RMCPCipherSuites": {
"CipherSuite1": {
"Enabled": state
},
"CipherSuite2": {
"Enabled": state
},
"CipherSuite3": {
"Enabled": state
},
"CipherSuite17": {
"Enabled": state
}
}
}
参数说明
表3-98 修改安全服务集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 260

<!-- PDF 第 270 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
tokenlen_value Redfish消息Token长度 ● 16：token长度16字节
(32个16进制字符)
● 32：token长度为32字
节（64个16进制字
符）
interval 主密钥更新间隔 ● 0 ~365的整数，单位为
天
● 0表示不自动更新主密
钥
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 261

<!-- PDF 第 271 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
verification_value 远程Https服务器证书校验 ● true
开关
● false
key_value SOL的OS自动锁屏按键 ● 0：组合键ctrl + d
● 1：字符串exit
state SOL的OS自动锁屏使能状 ● true
态、算法或加密套件的使
● false
能状态
使用指南
1. 可同时设置多种算法或加密套件的使能状态。
2. 若SSL加密套件的使能状态发生变更，需要重启BMC使变更生效。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/SecurityService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"SSHCiphers": {
"aes128-ctrEnabled": true,
"aes192-ctrEnabled": true,
"aes256-ctrEnabled": true
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/Blade1/SecurityService/$entity",
"@odata.id": "/redfish/v1/Managers/Blade1/SecurityService",
"@odata.type": "#SecurityService.v1_0_0.SecurityService",
"Id": "SecurityService",
"Name": "Security Service",
"SessionTokenLength"：16,
"SecurityControlVersion": 1,
"MasterKeyUpdateInterval": 0,
"HttpsTransferCertVerification": true,
"SOLAutoOSLockEnabled": false,
"SOLAutoOSLockKey": 0,
"RemoteHttpsServerCertChainInfo": [
{
"CertId": 1,
"Usage": "EventSubscription",
"ServerCert": {
"IssueBy": "CN=FDCa11, OU=IT, O=Huawei, L=SHENZHEN, S=GUANGDONG, C=CN",
"IssueTo": "CN=FDCa12, OU=IT, O=Huawei, L=SHENZHEN, S=GUANGDONG, C=CN",
"ValidFrom": "Nov 10 2020 UTC",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 262

<!-- PDF 第 272 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"ValidTo": "Nov 10 2030 UTC",
"SerialNumber": "01 23 45 aa c7",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Sign, CRL Sign",
"PublicKeyLengthBits": 2048,
"FingerPrint": "4859f4e270261522c479762ef7359ea871711a78d2ad3b45dda330bbe571a2ea",
"IsImportCrl": true,
"CrlValidFrom": "Nov 11 2020 UTC",
"CrlValidTo": "Dec 11 2020 UTC"
}
}
],
"Links": {
"HttpsCert": {
"@odata.id": "/redfish/v1/Managers/Blade1/SecurityService/HttpsCert"
},
"DiceCert": {
"@odata.id": "/redfish/v1/Managers/1/SecurityService/DiceCert"
}
},
"SSHCiphers": {
"aes128-ctrEnabled": true,
"aes192-ctrEnabled": true,
"aes256-ctrEnabled": true,
"aes128-gcm@openssh.comEnabled": true,
"aes256-gcm@openssh.comEnabled": true,
"chacha20-poly1305@openssh.comEnabled": true
},
"SSHKexAlgorithms": {
"curve25519-sha256Enabled": true,
"curve25519-sha256@libssh.orgEnabled": true,
"diffie-hellman-group-exchange-sha256Enabled": true,
"diffie-hellman-group14-sha1Enabled": true,
"diffie-hellman-group-exchange-sha1Enabled": true
},
"SSHMACs": {
"hmac-sha2-512Enabled": true,
"hmac-sha2-512-etm@openssh.comEnabled": true,
"hmac-sha2-256Enabled": true,
"hmac-sha2-256-etm@openssh.comEnabled": true,
"hmac-sha1Enabled": true
},
"SSHHostKeyAlgorithms": {
"ssh-ed25519Enabled": true,
"ssh-ed25519-cert-v01@openssh.comEnabled": true,
"rsa-sha2-256Enabled": true,
"rsa-sha2-512Enabled": true,
"ssh-rsaEnabled": true,
"ssh-rsa-cert-v01@openssh.comEnabled": true
},
"SSLCipherSuites": {
"ECDHE-RSA-AES256-GCM-SHA384Enabled": true,
"ECDHE-ECDSA-AES256-GCM-SHA384Enabled": true,
"DHE-DSS-AES256-GCM-SHA384Enabled": true,
"DHE-RSA-AES256-GCM-SHA384Enabled": true,
"ECDHE-RSA-AES128-GCM-SHA256Enabled": true,
"ECDHE-ECDSA-AES128-GCM-SHA256Enabled": true,
"DHE-DSS-AES128-GCM-SHA256Enabled": true,
"DHE-RSA-AES128-GCM-SHA256Enabled": true
},
"RMCPCipherSuites": {
"CipherSuite1": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA1",
"IntegrityAlgorithm": "None",
"ConfidentialityAlgorithm": "None"
},
"CipherSuite2": {
"Enabled": true,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 263

<!-- PDF 第 273 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"AuthenticationAlgorithm": "RAKP-HMAC-SHA1",
"IntegrityAlgorithm": "HMAC-SHA1-96",
"ConfidentialityAlgorithm": "None"
},
"CipherSuite3": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA1",
"IntegrityAlgorithm": "HMAC-SHA1-96",
"ConfidentialityAlgorithm": "AES-CBC-128"
},
"CipherSuite17": {
"Enabled": true,
"AuthenticationAlgorithm": "RAKP-HMAC-SHA256",
"IntegrityAlgorithm": "HMAC-SHA256-128",
"ConfidentialityAlgorithm": "AES-CBC-128"
}
},
"Actions": {
"#SecurityService.UpdateMasterKey": {
"target": "/redfish/v1/Managers/1/SecurityService/Actions/SecurityService.UpdateMasterKey",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SecurityService/UpdateMasterKeyActionInfo"
},
"#SecurityService.ImportRemoteHttpsServerRootCA": {
"target": "/redfish/v1/Managers/Blade2/SecurityService/Actions/
SecurityService.ImportRemoteHttpsServerRootCA",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SecurityService/
ImportRemoteHttpsServerRootCAActionInfo"
},
"#SecurityService.DeleteRemoteHttpsServerRootCA": {
"target": "/redfish/v1/Managers/Blade2/SecurityService/Actions/
SecurityService.DeleteRemoteHttpsServerRootCA",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SecurityService/
DeleteRemoteHttpsServerRootCAActionInfo"
},
"#SecurityService.ImportRemoteHttpsServerCrl": {
"target": "/redfish/v1/Managers/Blade2/SecurityService/Actions/
SecurityService.ImportRemoteHttpsServerCrl",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade2/SecurityService/
ImportRemoteHttpsServerCrlActionInfo"
}
}
}
响应码：200
输出说明
表3-99 安全服务集合资源信息
字段 类型 说明
@odata.context 字符串 安全服务集合资源模型的
OData描述信息
@odata.id 字符串 安全服务集合资源节点的
访问路径
@odata.type 字符串 安全服务集合资源类型
Id 字符串 安全服务集合资源的ID
Name 字符串 安全服务集合资源的名称
SessionTokenLength 数字 Redfish消息Token长度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 264

<!-- PDF 第 274 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SecurityControlVersion 数字 安全特性的版本
MasterKeyUpdateInterval 数字 主密钥更新间隔
HttpsTransferCertVerifica 布尔 远程HTTPS服务器证书校
tion 验开关
SOLAutoOSLockEnabled 布尔 SOL的OS自动锁屏使能状
态
SOLAutoOSLockKey 数字 SOL的OS自动锁屏按键
RemoteHttpsServerCertC 数组 远程HTTPS服务器证书链
hainInfo 及吊销列表信息
CertId 数字 证书Id
说明
CertId取值范围为[1,8], 取值
为1-4的证书用于Redfish事
件订阅，取值为5-8的证书
用于远程HTTPS文件传输。
Usage 字符串 证书用途，取值如下：
● EventSubscription
● FileTransfer
ServerCert 对象 直接签发远程HTTPS服务
器证书的CA证书信息
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
SignatureAlgorithm 字符串 签名算法
KeyUsage 字符串 秘钥用法
PublicKeyLengthBits 数字 公钥长度
FingerPrint 字符串 证书指纹
IsImportCrl 布尔 是否配置证书吊销列表
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
Links 安全服务列表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 265

<!-- PDF 第 275 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
HttpsCert 对象 SSL证书服务的访问路径
DiceCert 对象 DICE证书服务的访问路径
SSHCiphers 对象 SSH协议加密算法
aes128-ctrEnabled 布尔 算法aes128-ctr的使能状
态
aes192-ctrEnabled 布尔 算法aes192-ctr的使能状
态
aes256-ctrEnabled 布尔 算法aes256-ctr的使能状
态
aes128- 布尔 算法aes128-
gcm@openssh.comEnabl gcm@openssh.com的使
ed 能状态
aes256- 布尔 算法aes256-
gcm@openssh.comEnabl gcm@openssh.com的使
ed 能状态
chacha20- 布尔 算法chacha20-
poly1305@openssh.comE poly1305@openssh.com
nabled 的使能状态
SSHKexAlgorithms 对象 SSH协议密钥交换算法
curve25519- 布尔 算法curve25519-sha256
sha256Enabled 的使能状态，CH121 V3不
支持修改该项
curve25519- 布尔 算法curve25519-
sha256@libssh.orgEnable sha256@libssh.org的使能
d 状态
diffie-hellman-group- 布尔 算法diffie-hellman-
exchange-sha256Enabled group-exchange-sha256
的使能状态
diffie-hellman-group14- 布尔 算法diffie-hellman-
sha1Enabled group14-sha1的使能状
态，支持修改该项产品列
表见{产品列表V1}
diffie-hellman-group- 布尔 算法diffie-hellman-
exchange-sha1Enabled group-exchange-sha1的
使能状态，支持修改该项
产品列表见{产品列表V1}
SSHMACs 对象 SSH协议消息认证算法
hmac-sha2-512Enabled 布尔 算法hmac-sha2-512的使
能状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 266

<!-- PDF 第 276 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
hmac-sha2-512- 布尔 算法hmac-sha2-512-
etm@openssh.comEnabl etm@openssh.com的使能
ed 状态
hmac-sha2-256Enabled 布尔 算法hmac-sha2-256的使
能状态
hmac-sha2-256- 布尔 算法hmac-sha2-256-
etm@openssh.comEnabl etm@openssh.com的使能
ed 状态
hmac-sha1Enabled 布尔 算法hmac-sha1的使能状
态，支持修改该项产品列
表见{产品列表V1}
SSHHostKeyAlgorithms 对象 SSH主机公钥算法
ssh-ed25519Enabled 布尔 算法ssh-ed25519的使能
状态
ssh-ed25519-cert- 布尔 算法ssh-ed25519-cert-
v01@openssh.comEnable v01@openssh.com的使能
d 状态
rsa-sha2-256Enabled 布尔 算法rsa-sha2-256的使能
状态
rsa-sha2-512Enabled 布尔 算法rsa-sha2-512的使能
状态
ssh-rsaEnabled 布尔 算法ssh-rsa的使能状态，
支持修改该项产品列表见
{产品列表V1}
ssh-rsa-cert- 布尔 算法ssh-rsa-cert-
v01@openssh.comEnable v01@openssh.com的使能
d 状态，支持修改该项产品
列表见{产品列表V1}
SSLCipherSuites 对象 SSL协议加密套件
ECDHE-RSA-AES256- 布尔 套件ECDHE-RSA-AES256-
GCM-SHA384Enabled GCM-SHA384的使能状
态，需重启BMC生效
ECDHE-ECDSA-AES256- 布尔 套件ECDHE-ECDSA-
GCM-SHA384Enabled AES256-GCM-SHA384的
使能状态，需重启BMC生
效
DHE-DSS-AES256-GCM- 布尔 套件DHE-DSS-AES256-
SHA384Enabled GCM-SHA384的使能状
态，需重启BMC生效
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 267

<!-- PDF 第 277 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
DHE-RSA-AES256-GCM- 布尔 套件DHE-RSA-AES256-
SHA384Enabled GCM-SHA384的使能状
态，需重启BMC生效
ECDHE-RSA-AES128- 布尔 套件ECDHE-RSA-AES128-
GCM-SHA256Enabled GCM-SHA256的使能状
态，需重启BMC生效
ECDHE-ECDSA-AES128- 布尔 套件ECDHE-ECDSA-
GCM-SHA256Enabled AES128-GCM-SHA256的
使能状态，需重启BMC生
效
DHE-DSS-AES128-GCM- 布尔 套件DHE-DSS-AES128-
SHA256Enabled GCM-SHA256的使能状
态，需重启BMC生效
DHE-RSA-AES128-GCM- 布尔 套件DHE-RSA-AES128-
SHA256Enabled GCM-SHA256的使能状
态，需重启BMC生效
RMCPCipherSuites 对象 RMCP协议加密套件
CipherSuite1 对象 ID为1的加密套件
Enabled 布尔 加密套件的使能状态
AuthenticationAlgorithm 字符串 加密套件中的认证算法
IntegrityAlgorithm 字符串 加密套件中的校验算法
ConfidentialityAlgorithm 字符串 加密套件中的加密算法
CipherSuite2 对象 ID为2的加密套件
CipherSuite3 对象 ID为3的加密套件
CipherSuite17 对象 ID为17的加密套件
Actions 可执行的操作
#SecurityService.Update 更新主密钥操作
MasterKey
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
#SecurityService.ImportR 导入远程HTTPS服务器证书操作
emoteHttpsServerRootC
A
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 268

<!-- PDF 第 278 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
#SecurityService.DeleteR 删除远程HTTPS服务器证书操作
emoteHttpsServerRootC
A
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
#SecurityService.ImportR 导入远程HTTPS服务器证书吊销列表操作
emoteHttpsServerCrl
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
产品列表V1：1288hv5，2288hv5，2488hv5_5885hv5，2488v5，9008v5advance，
9008v5base，9032，ch121v5，ch221v5，ch225v5，ch242v5，cx820，cx916，
cx930，FDController，G2500v1，g530v5，g560v5，MM510，MM650，MM920，
MM921，RM110，S920，rh8100v5，TaiShan1280v2，TaiShan2280_5280，
TaiShan2280v2，xa320,xh321v5，xh628v5，xr320，2268v5，2288v5，
MM920_MSMB，x6800，PangeaV6，PangeaV6_Atlantic，
PangeaV6_Atlantic_Smm，PangeaV6_Pacific，PangeaV6_Arctic，
PangeaV6_Atlantic_Swmm，nw8220，TaiShan2281，TaiShan5290v2，
TaiShan2480v2，TaiShan2280Ev2，bmc_card，SwitchSMM，S920XA0
### 3.2.36 更新系统主密钥
命令功能
更新系统主密钥。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
Actions/SecurityService.UpdateMasterKey
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 269

<!-- PDF 第 279 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-100 更新系统主密钥参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为
BladeN（N表示节点槽位
号），例如“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块
槽位号），例如“Swi1”
● 针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取
值还可以为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取值可以为
UN(N表示设备U位号)，例如
"U1"
● 针对机柜资源，取值为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建会
话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
使用指南
无。
使用实例
请求样例：
https://device_ip/redfish/v1/Managers/1/SecurityService/Actions/SecurityService.UpdateMasterKey
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 270

<!-- PDF 第 280 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/2",
"Id": "2",
"Name": "Update Master Key Task",
"TaskState": "Running",
"StartTime": "2019-12-28T00:08:29+08:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-101 更新系统主密钥信息
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 271

<!-- PDF 第 281 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.2.37 导入远程 HTTPS 传输服务器根证书
命令功能
远程HTTPS传输服务器证书导入。
命令格式
操作类型：POST
URL：https://device_ip//redfish/v1/Managers/manager_id/SecurityService/
Actions/SecurityService.ImportRemoteHttpsServerRootCA
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
指定证书ID时的文本导入：
{
"Type":"text",
"Content":crt_text,
"RootCertId":certid_value
}
不指定证书ID时的文本导入：
{
"Type":"text",
"Content":crt_text,
"Usage":usage_value
}
指定证书ID时的本地导入：
{
"Type":"URI",
"Content": tmp_uri,
"RootCertId":certid_value
}
不指定证书ID时的本地导入：
{
"Type":"URI",
"Content": tmp_uri,
"Usage":usage_value
}
指定证书ID时的远程导入：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 272

<!-- PDF 第 282 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"Type":"URI",
"Content": remote_uri,
"RootCertId":certid_value
}
不指定证书ID时的远程导入：
{
"Type":"URI",
"Content": remote_uri,
"Usage":usage_value
}
参数说明
表3-102 远程HTTPS传输服务器证书导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 273

<!-- PDF 第 283 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
crt_text 远程HTTPS传输服务器证 远程HTTPS传输服务器证
书文本 书的文本内容
tmp_uri 远程HTTPS传输服务器证 证书的本地路径，/tmp/
书的本地路径 目录/文件名，文件扩展名
必须是“.crt”
remote_uri 远程HTTPS传输服务器证 远程导入的路径，形如：
书的远程路径 sftp://user:password@ip/
path；目前支持五种传输
协议，https、scp、sftp、
cifs、nfs，远程文件的扩
展名必须是“.crt”
certid_value 远程HTTPS传输服务器认 数值类型值，取值在1至8
证的根证书ID 之间； 1-4对应证书用于
Redfish事件订阅，5-8对
应证书用于HTTPS协议的
远程文件传输。
usage_value 证书用途 取值范围如下：
● EventSubscription
● FileTransfer
使用指南
1， 相同用途的证书不允许重复导入；
2， 指定证书ID导入时，如果此ID之前已导入一个证书，则会用新证书覆盖旧证书；
3， 不指定证书ID导入时，必须指定证书用途。
使用实例
请求样例：
POST https://device_ip//redfish/v1/Managers/1/SecurityService/Actions/
SecurityService.ImportRemoteHttpsServerRootCA
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
指定证书ID时的文本导入：
{
"Type":"text",
"Content":"",
"RootCertId": 1
}
不指定证书ID时的文本导入：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 274

<!-- PDF 第 284 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"Type":"text",
"Content":"",
"Usage": "FileTransfer"
}
指定证书ID时的本地导入：
{
"Type":"URI",
"Content": "/tmp/HuaweiCA3.crt",
"RootCertId": 1
}
不指定证书ID时的本地导入：
{
"Type":"URI",
"Content": "/tmp/HuaweiCA3.crt",
"Usage": "FileTransfer"
}
指定证书ID时的远程导入：
{
"Type":"URI",
"Content": "sftp://username:password@10.10.10.191/tmp/HuaweiCA3.crt",
"RootCertId": 1
}
不指定证书ID时的远程导入：
{
"Type":"URI",
"Content": "sftp://username:password@10.10.10.191/tmp/HuaweiCA3.crt",
"Usage": "FileTransfer"
}
文本和本地导入响应样例：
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
响应码：200
远程导入响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "remote https server ca import",
"TaskState": "Running",
"StartTime": "2020-08-10T10:07:51+08:00",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 275

<!-- PDF 第 285 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-103 文本形式和本地文件形式
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
表3-104 远程文件形式
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 276

<!-- PDF 第 286 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.2.38 删除远程 HTTPS 传输服务器根证书
命令功能
远程HTTPS传输服务器证书删除。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
Actions/SecurityService.DeleteRemoteHttpsServerRootCA
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"RootCertId": certid_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 277

<!-- PDF 第 287 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-105 HTTPS传输服务器证书删除参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
certid_value 远程HTTPS传输服务器认 数值类型值，取值在1至8
证的根证书ID 之间；且对应的根证书已
经导入。
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 278

<!-- PDF 第 288 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST
https://device_ip/redfish/v1/Managers/1/SecurityService/Actions/
SecurityService.DeleteRemoteHttpsServerRootCA
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"RootCertId": 1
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
响应码：200
输出说明
表3-106 HTTPS传输服务器证书删除信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 279

<!-- PDF 第 289 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
3.2.39 导入远程 HTTPS 传输服务器根证书的吊销列表
命令功能
导入远程HTTPS传输服务器证书的吊销列表。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
Actions/SecurityService.ImportRemoteHttpsServerCrl
请求头：
Content-Type: header_type
X-Auth-Token: auth_value
请求消息体：
指定证书ID时的文本导入：
{
"Type":"text",
"Content":crl_text,
"RootCertId":certid_value
}
不指定证书ID时的文本导入：
{
"Type":"text",
"Content":crl_text,
"Usage":usage_value
}
指定证书ID时的本地导入：
{
"Type":"URI",
"Content": tmp_uri,
"RootCertId":certid_value
}
不指定证书ID时的本地导入：
{
"Type":"URI",
"Content": tmp_uri,
"Usage":usage_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 280

<!-- PDF 第 290 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
指定证书ID时的远程导入：
{
"Type":"URI",
"Content": remote_uri,
"RootCertId":certid_value
}
不指定证书ID时的远程导入：
{
"Type":"URI",
"Content": remote_uri,
"Usage":usage_value
}
参数说明
表3-107 HTTPS传输服务器证书销列表的导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 281

<!-- PDF 第 291 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
crl_text 证书吊销列表文本 吊销列表文件的文本内容
tmp_uri 证书吊销列表的本地路径 证书的本地路径，/tmp/
目录/文件名，文件扩展名
必须是“.crl”
remote_uri 证书吊销列表的远程路径 远程导入的路径，形如：
sftp://user:password@ip/
path；目前支持五种传输
协议，https、scp、sftp、
cifs、nfs，远程文件的扩
展名必须是“.crl”
certid_value 签发吊销列表的根证书对 取值必须为查询用户服务
象ID 信息时，返回的
RootCertificate对象中某
个数组成员的CertId
usage_value 证书用途 取值范围如下：
● EventSubscription
● FileTransfer
使用指南
不指定证书ID导入时，必须指定证书用途。
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/Actions/
SecurityService.ImportRemoteHttpsServerCrl
请求头：
Content-Type: application/json
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
指定证书ID时的文本导入：
{
"Type":"text",
"Content":"123",
"RootCertId":1
}
不指定证书ID时的文本导入：
{
"Type":"text",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 282

<!-- PDF 第 292 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Content":"123",
"Usage":"FileTransfer"
}
指定证书ID时的本地导入：
{
"Type":"URI",
"Content":"/tmp/HuaweiCA3.crl",
"RootCertId":1
}
不指定证书ID时的本地导入：
{
"Type":"URI",
"Content":"/tmp/HuaweiCA3.crl",
"Usage":"FileTransfer"
}
指定证书ID时的远程导入：
{
"Type":"URI",
"Content":"sftp://username:password@10.10.10.191/tmp/HuaweiCA3.crl",
"RootCertId":1
}
不指定证书ID时的远程导入：
{
"Type":"URI",
"Content":"sftp://username:password@10.10.10.191/tmp/HuaweiCA3.crl",
"Usage":"FileTransfer"
}
响应样例：
文本和本地导入：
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
响应码：200
远程导入：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "remote https server crl import",
"TaskState": "Running",
"StartTime": "2020-08-10T18:04:55+08:00",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 283

<!-- PDF 第 293 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-108 文本形式和本地文件形式
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
表3-109 远程文件形式
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 284

<!-- PDF 第 294 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.2.40 查询 SSL 证书资源信息
命令功能
查询服务器当前支持的SSL证书资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
HttpsCert
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 285

<!-- PDF 第 295 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-110 查询SSL证书资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 286

<!-- PDF 第 296 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/Blade8/SecurityService/HttpsCert/$entity",
"@odata.id": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert",
"@odata.type": "#HttpsCert.v1_0_0.HttpsCert",
"Id": "HttpsCert",
"Name": "Https cert info",
"X509CertificateInformation": {
"ServerCert": {
"Subject": "CN=Server, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"Issuer": "CN=Server, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidNotBefore": "Jul 25 2014 GMT",
"ValidNotAfter": "Jul 22 2024 GMT",
"SerialNumber": "07 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048,
}
},
"CertificateSigningRequest": null,
"Actions": {
"#HttpsCert.GenerateCSR": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/HttpsCert.GenerateCSR",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/GenerateCSRActionInfo"
},
"#HttpsCert.ImportServerCertificate": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/
HttpsCert.ImportServerCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/
ImportServerCertificateActionInfo"
},
"#HttpsCert.ImportCustomCertificate": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/
HttpsCert.ImportCustomCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/
ImportCustomCertificateActionInfo"
},
"#HttpsCert.ExportCSR": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/HttpsCert.ExportCSR",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/ExportCSRActionInfo"
}
}
}
响应码：200
输出说明
表3-111 SSL证书资源信息
字段 类型 说明
@odata.context 字符串 SSL证书资源模型的OData
描述信息
@odata.id 字符串 SSL证书资源节点的访问
路径
@odata.type 字符串 SSL证书资源类型
Id 字符串 SSL证书资源的ID
Name 字符串 SSL证书资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 287

<!-- PDF 第 297 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
X509CertificateInformati SSL证书信息
on
ServerCert.Subject 字符串 证书使用者
ServerCert.Issuer 字符串 证书签发者
ServerCert.ValidNotBefor 字符串 生效起始日期
e
ServerCert.ValidNotAfter 字符串 生效结束日期
ServerCert.SerialNumber 字符串 证书序列号
ServerCert.SignatureAlgo 字符串 签名算法
rithm
ServerCert.KeyUsage 字符串 秘钥用法
ServerCert.PublicKeyLeng 数字 公钥长度
thBits
CertificateSigningReques 字符串 CSR信息
t
说明
导入服务器证书后，之前生
成的CSR信息清除，此处显
示为“null”。
Actions 可执行的操作
target 字符串 Actions操作路径
@Redfish.ActionInfo 字符串 操作查询路径
#HttpsCert.GenerateCSR 对象 生成CSR文件的资源路径
#HttpsCert.ImportServer 对象 导入服务器证书的资源路
Certificate 径
HttpsCert.ImportCustom 对象 导入自定义证书的资源路
Certificate 径
HttpsCert.ExportCSR 对象 导出CSR文件
3.2.41 生成 CSR
命令功能
生成SSL证书的CSR。
命令格式
操作类型：POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 288

<!-- PDF 第 298 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
HttpsCert/Actions/HttpsCert.GenerateCSR
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Country": country,
"CommonName": commonname,
"City": city,
"State": state,
"OrgName": orgname,
"OrgUnit": orgunit
}
参数说明
表3-112 生成CSR参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 289

<!-- PDF 第 299 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
country 使用者所在的国家，为必 支持字母，长度为2个字
配参数。 符。
commonname 使用者的名称为必配参 支持字母、数字、连字
数。 符、下划线、句点和空
格，最大长度64个字符。
city 使用者所在的城市，非必 支持字母、数字、连字
配参数。 符、下划线、句点和空
格，最大长度128个字
符。
state 使用者所在的省份，非必 支持字母、数字、连字
配参数。 符、下划线、句点和空
格，最大长度128个字
符。
orgname 使用者所在的公司，非必 支持字母、数字、连字
配参数。 符、下划线、句点和空
格，最大长度64个字符。
orgunit 使用者所在的部门，非必 支持字母、数字、连字
配参数。 符、下划线、句点和空
格，最大长度64个字符。
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert/Actions/HttpsCert.GenerateCSR
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Country":"CN",
"CommonName":"iBMC",
"City":"Shenzhen",
"State":"Guangdong",
"OrgName":"Huawei",
"OrgUnit":"IT"
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 290

<!-- PDF 第 300 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "csr generation task",
"TaskState": "Running",
"StartTime": "2016-07-10T11:31:02+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-113 生成CSR信息
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 291

<!-- PDF 第 301 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.2.42 导出 CSR
命令功能
导出SSL证书的CSR。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
HttpsCert/Actions/HttpsCert.ExportCSR
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content": Content
}
参数说明
表3-114 导出CSR参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 292

<!-- PDF 第 302 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导出类型 ● text
● URI
Content 导出文件路径 支持导出到本地路径和远
程路径（本地路径必须在
tmp目录下）
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert/Actions/HttpsCert.ExportCSR
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 293

<!-- PDF 第 303 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Content":"/tmp/c.csr"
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
响应码：200
输出说明
表3-115 导出CSR信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 294

<!-- PDF 第 304 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.2.43 导入服务器证书
命令功能
导入服务器证书。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
HttpsCert/Actions/HttpsCert.ImportServerCertificate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
● 文本导入1
{
"Certificate": text_value
}
● 文本导入2
{
"Type":text,
"Certificate": text_value
}
● URI导入
{
"Type":URI,
"Certificate":uri_value
}
参数说明
表3-116 导入服务器证书参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 295

<!-- PDF 第 305 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
text_value 服务器证书文件或证书链 BASE64编码的证书文件的
文件 内容
uri_value 服务器证书路径文件 BASE64编码的证书文件路
径（支持本地导入和远程
导入，本地导入文件必须
在tmp路径下）
使用指南
无
使用实例
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 296

<!-- PDF 第 306 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
POST https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert/Actions/
HttpsCert.ImportServerCertificate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Certificate": ""
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.CertImportOK",
"RelatedProperties": [],
"Message": "The certificate has been imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "Restart the iBMC for the certificate to take effect."
}
]
}
}
响应码：200
输出说明
表3-117 导入服务器证书信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 297

<!-- PDF 第 307 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Resolution 字符串 解决建议
### 3.2.44 导入自定义证书
命令功能
导入自定义的证书文件。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
HttpsCert/Actions/HttpsCert.ImportCustomCertificate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
● 文本导入1
{
"Password": pwd,
"Certificate": text_value
}
● 文本导入2
{
"Type":type_value,
"Password": pwd,
"Certificate": text_value
}
● URI导入
{
"Type":type_value,
"Password":pwd,
"Certificate":uri_value
}
参数说明
表3-118 导入自定义证书参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 298

<!-- PDF 第 308 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导入类型 ● text
● URI
pwd 自定义证书密码，非必配 –
参数。
text_value 自定义证书文件或自定义 BASE64编码的证书文件内
证书链文件 容
uri_value 自定义证书路径文件 BASE64编码的证书文件路
径（远程路径或者本地路
径，本地路径必须在tmp
目录下）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 299

<!-- PDF 第 309 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert/Actions/
HttpsCert.ImportCustomCertificate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Certificate": ""
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.CertImportOK",
"RelatedProperties": [],
"Message": "The certificate has been imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "Restart the iBMC for the certificate to take effect."
}
]
}
}
响应码：200
输出说明
表3-119 导入自定义证书信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 300

<!-- PDF 第 310 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.2.45 导出 NPU 日志
命令功能
导出NPU日志。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/DiagnosticService/
Actions/DiagnosticService.ExportNPULog
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"NpuId":npu_id,
"Type":type_value,
"Content": Content
}
参数说明
表3-120 导出串口数据参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 301

<!-- PDF 第 311 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
npu_id 需要收集日志的NPU的ID 可以从处理器集合资源中
获取
type_value 导出类型 ● URI
Content 导出文件路径 操作路径
● 本地导出：“/tmp/文
件路径”
● 远程导出：“文件传输
协议://用户名:密码@ip
地址/目录/文件名”
文件传输协议包括五种：
sftp、https、nfs、cifs、
scp
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 302

<!-- PDF 第 312 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
仅Atlas 800 (Model 9000) 及 Atlas 800 (Model 9010)支持。
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/DiagnosticService/Actions/DiagnosticService.ExportNPULog
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"NpuId":1,
"Type":"URI",
"Content":"/tmp/npu.tar.gz"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity", "@odata.type":
"#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "1",
"TaskState": "Running",
"StartTime": "2017-05-09T16:57:14+00:00",
"Messages": [],
"Oem": {
"Huawei":
{
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-121 导出NPU日志信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 303

<!-- PDF 第 313 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 任务的名称
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的进度
### 3.2.46 查询工作记录信息
命令功能
查询工作记录信息。工作记录信息保存了自己日常的工作内容，方便以后查看。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/DiagnosticService/
WorkRecord
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-122 查询工作记录参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 304

<!-- PDF 第 314 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/DiagnosticService/WorkRecord
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/DiagnosticService/WorkRecord/
$entity",
"@odata.id": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord",
"@odata.type": "#HwWorkRecord.v1_0_0.HwWorkRecord",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 305

<!-- PDF 第 315 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Id": "WorkRecord",
"Name": "WorkRecord",
"NextAvailableId": "7",
"Records": [
{
"Id": "6",
"User": "test",
"Address": "192.168.2.100",
"Time": "2018/08/21 15:56:20",
"Details": "123456"
}
],
"Actions": {
"#WorkRecord.AddRecord": {
"target": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord/Actions/WorkRecord.AddRecord",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord/
AddRecordActionInfo"
},
"#WorkRecord.DeleteRecord": {
"target": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord/Actions/
WorkRecord.DeleteRecord",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord/
DeleteRecordActionInfo"
},
"#WorkRecord.ModifyRecord": {
"target": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord/Actions/
WorkRecord.ModifyRecord",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/DiagnosticService/WorkRecord/
ModifyRecordActionInfo"
}
}
}
响应码：200
输出说明
表3-123 工作记录信息
字段 类型 说明
@odata.context 字符串 工作记录资源模型的
OData描述信息
@odata.id 字符串 工作记录资源的访问路径
@odata.type 字符串 工作记录资源的类型
Id 字符串 工作记录ID
Name 字符串 工作记录资源的名称
NextAvailableId 字符串 下一个可用的工作记录ID
Records 工作记录集合对象
User 字符串 用户名
Address 字符串 主机地址
Time 字符串 添加时间
Details 字符串 工作记录详细内容
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 306

<!-- PDF 第 316 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Actions 工作记录资源可执行操作
WorkRecord.AddRecord 对象 添加工作记录
WorkRecord.DeleteRecor 对象 删除工作记录
d
WorkRecord.ModifyRecor 对象 修改工作记录
d
### 3.2.47 添加工作记录
命令功能
添加工作记录。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/DiagnosticService/
WorkRecord/Actions/WorkRecord.AddRecord
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Details":content_value
}
参数说明
表3-124 添加工作记录参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 307

<!-- PDF 第 317 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
content_value 工作记录内容 字符串
长度（1 ~ 255）
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/DiagnosticService/WorkRecord/Actions/
WorkRecord.AddRecord
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 308

<!-- PDF 第 318 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Details":"this is a test"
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
响应码：200
输出说明
参见 表3-123 的输出说明
### 3.2.48 删除工作记录
命令功能
删除工作记录。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/DiagnosticService/
WorkRecord/Actions/WorkRecord.DeleteRecord
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Id":id_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 309

<!-- PDF 第 319 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-125 删除工作记录参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
id_value 工作记录id 字符串
使用指南
无
使用实例
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 310

<!-- PDF 第 320 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
POST https://device_ip/redfish/v1/Managers/1/DiagnosticService/WorkRecord/Actions/
WorkRecord.DeleteRecord
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Id":"9"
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
响应码：200
输出说明
参见 表3-123 的输出说明
### 3.2.49 修改工作记录
命令功能
修改工作记录。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/DiagnosticService/
WorkRecord/Actions/WorkRecord.ModifyRecord
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Id":id_value,
"Details":content_value,
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 311

<!-- PDF 第 321 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-126 修改工作记录参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址。
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
id_value 工作记录id 字符串
content_value 工作记录内容 字符串
长度（1 ~ 255）
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 312

<!-- PDF 第 322 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/DiagnosticService/WorkRecord/Actions/
WorkRecord.ModifyRecord
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Id":"9",
"Details":"this record be modified."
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
响应码：200
输出说明
参见 表3-123 的输出说明
### 3.2.50 查询日志服务集合资源信息
命令功能
查询服务器当前日志服务集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/managers_id/LogServices
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 313

<!-- PDF 第 323 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-127 查询日志服务集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
managers_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/LogServices
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 314

<!-- PDF 第 324 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/LogServices/$entity",
"@odata.id": "/redfish/v1/Managers/1/LogServices",
"@odata.type": "#LogServiceCollection.LogServiceCollection",
"Name": "LogService Collection",
"Members@odata.count": 3,
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/OperateLog"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/RunLog"
},
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/SecurityLog"
}
]
}
响应码：200
输出说明
表3-128 日志服务集合资源信息
字段 类型 说明
@odata.context 字符串 日志服务集合资源模型的
OData描述信息
@odata.id 字符串 日志服务集合资源的访问
路径
@odata.type 字符串 日志服务集合资源的类型
Name 字符串 日志服务集合资源的名称
Members@odata.count 数字 当前日志服务资源数量
Members 日志服务资源列表
@odata.id 字符串 单个日志服务资源节点的
访问路径
### 3.2.51 查询指定日志服务资源信息
命令功能
查询服务器当前日志服务资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/managers_id/LogServices/
logservices_id
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 315

<!-- PDF 第 325 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-129 查询指定日志服务资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
managers_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
logservices_id 日志服务资源的ID 样例：
OperateLog
RunLog
SecurityLog
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 316

<!-- PDF 第 326 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/LogServices/OperateLog
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/LogServices/Members/$entity",
"@odata.id": "/redfish/v1/Managers/1/LogServices/OperateLog",
"@odata.type": "#LogService.v1_0_3.LogService",
"Id": "OperateLog",
"Name": "Operate Log",
"MaxNumberOfRecords": 456,
"OverWritePolicy": "WrapsWhenFull",
"DateTime": "2018-08-30T17:42:17+00:00",
"DateTimeLocalOffset": "GMT",
"ServiceEnabled": true,
"Actions": {
"Oem": {
"Huawei": {
"#LogService.ExportLog": {
"target": "/redfish/v1/Managers/1/LogServices/OperateLog/Actions/Oem/Huawei/
LogService.ExportLog",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/LogServices/OperateLog/ExportLogActionInfo"
}
}
}
},
"Entries": {
"@odata.id": "/redfish/v1/Managers/1/LogServices/OperateLog/Entries"
}
}
响应码：200
输出说明
表3-130 指定日志服务资源信息
字段 类型 说明
@odata.context 字符串 指定日志服务资源模型的
OData描述信息
@odata.id 字符串 指定日志服务资源的访问
路径
@odata.type 字符串 指定日志服务资源的类型
Id 字符串 指定日志服务资源的ID
Name 字符串 指定日志服务资源的名称
MaxNumberOfRecords 数字 指定日志服务资源的最大
可记录日志条数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 317

<!-- PDF 第 327 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
OverWritePolicy 字符串 指定日志服务资源的覆盖
策略
● Unknown
● WrapsWhenFull
● NeverOverWrites
DateTime 字符串 指定日志服务资源的系统
时间
DateTimeLocalOffset 字符串 指定日志服务资源的时区
ServiceEnabled 布尔 指定日志服务资源的启用
状态
● true
● false
Actions Redfish允许的指定服务资源可执行操作
#LogService.ExportLog 对象 导出日志操作
target 字符串 导出日志操作的访问路径
@Redfish.ActionInfo 字符串 导出日志操作的查询路径
Entries 对象 日志集合资源的访问路径
### 3.2.52 导出日志信息
命令功能
导出日志信息。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/managers_id/LogServices/
logservice_id/Actions/Oem/Huawei/LogService.ExportLog
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content": Content
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 318

<!-- PDF 第 328 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-131 导出日志信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
managers_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
logservice_id 日志服务资源的ID 当前可为
● OperateLog
● RunLog
● SecurityLog
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导出类型 ● URI
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 319

<!-- PDF 第 329 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
Content 导出文件路径 ● 操作路径
● 1、本地导出：“/tmp/
文件路径”
● 2、远程导出：“文件
传输协议://用户名:密
码@ip地址/目录/文件
名”
文件传输协议包括五种：
sftp、https、nfs、cifs、
scp
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/LogServices/OperateLog/Actions/Oem/Huawei/
LogService.ExportLog
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
{
"Type":"URI",
"Content":"/tmp/web/operate_log"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity", "@odata.type":
"#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Export File Task",
"TaskState": "Running",
"StartTime": "2017-05-09T16:57:14+00:00",
"Messages": [],
"Oem": {
"Huawei":
{
"TaskPercentage": null
}
}
}
响应码：202
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 320

<!-- PDF 第 330 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-132 导出日志信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的进度
### 3.2.53 查询日志集合资源信息
命令功能
查询服务器当前日志集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/managers_id/LogServices/
logservice_id/Entries
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 321

<!-- PDF 第 331 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-133 查询日志集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
managers_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
logservice_id 日志服务资源的ID 当前可为
● OperateLog
● RunLog
● SecurityLog
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 322

<!-- PDF 第 332 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/LogServices/OperateLog/Entries
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/LogServices/OperateLog/$entity",
"@odata.id": "/redfish/v1/Managers/1/LogServices/OperateLog/Entries",
"@odata.type": "#LogEntryCollection.LogEntryCollection",
"Name": "Log Service Collection",
"Description": "Collection of operate Logs for this System",
"Members@odata.count": 456,
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/LogServices/OperateLog/Entries/1",
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/LogServices/OperateLog/Entries/
Members/$entity",
"@odata.type": "#LogEntry.v1_1_1.LogEntry",
"Name": "Operate Log",
"EntryType": "Oem",
"Id": 1,
"Created": "2017-01-01 00:00:26",
"Message": "root(127.0.0.1) login successfully",
"Oem": {
"Huawei": {
"Interface": "CLI",
"User": "root",
"Address": "127.0.0.1"
}
}
}
],
"Members@odata.nextLink": "/redfish/v1/Managers/1/LogServices/OperateLog/Entries?$skip=32&
$top=32"
}
响应码：200
输出说明
表3-134 日志集合资源信息
字段 类型 说明
@odata.context 字符串 日志集合资源模型的
OData描述信息
@odata.id 字符串 日志集合资源的访问路径
@odata.type 字符串 日志集合资源的类型
Name 字符串 日志集合资源的名称
Members@odata.count 数字 当前日志资源数量
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 323

<!-- PDF 第 333 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Members 日志资源列表
@odata.id 字符串 单个日志资源节点的访问
路径
Members@odata.nextLin 字符串 下一分页的链接。
k
说明
由于分页限制，每页最多显
示32个成员。
### 3.2.54 查询日志资源信息
命令功能
查询服务器当前日志资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/managers_id/LogServices/
LogService_id/Entries/Entries_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-135 查询日志资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 324

<!-- PDF 第 334 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
managers_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
logservice_id 日志服务资源的ID 当前可为
● OperateLog
● RunLog
● SecurityLog
entries_id 日志资源的ID 可从日志集合资源中获得
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/LogServices/OperateLog/Entries/1270
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 325

<!-- PDF 第 335 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/LogServices/OperateLog/Entries/
Members/$entity",
"@odata.id": "/redfish/v1/Managers/1/LogServices/OperateLog/Entries/1",
"@odata.type": "#LogEntry.v1_1_1.LogEntry",
"Id": 1,
"Name": "Operate Log",
"EntryType": "Oem",
"Created": "2017-01-01 00:00:26",
"Message": "root(127.0.0.1) login successfully",
"Oem": {
"Huawei": {
"Interface": "CLI",
"User": "root",
"Address": "127.0.0.1"
}
}
}
响应码：200
输出说明
表3-136 日志资源信息
字段 类型 说明
@odata.context 字符串 日志资源模型的OData描
述信息
@odata.id 字符串 日志资源的访问路径
@odata.type 字符串 日志资源的类型
Name 字符串 日志资源的名称
Created 字符串 日志创建时间
EntryType 字符串 日志类型
● Event
● SEL
● Oem
Message 字符串 日志描述信息
Oem 自定义属性
Interface 字符串 接口类型
User 字符串 用户
Address 字符串 主机地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 326

<!-- PDF 第 336 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.2.55 查询 NIC 集合资源
命令功能
查询NIC集合信息
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/NICs
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-137 查询NIC集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 327

<!-- PDF 第 337 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
使用指南
iBMC 3.7及以上版本支持
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/NICs
请求头：
X-Auth-Token: 9078258166a12c8708c17eedae9ff19c
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EthernetInterfaceCollection.EthernetInterfaceCollection",
"@odata.id": "/redfish/v1/Managers/1/NICs",
"@odata.type": "#EthernetInterfaceCollection.EthernetInterfaceCollection",
"Name": "Ethernet Network Interface Collection",
"Description": "Collection of EthernetInterfaces for this Manager",
"Members@odata.count": 5,
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1/NICs/DedicatedPort1"
},
{
"@odata.id": "/redfish/v1/Managers/1/NICs/LOMPort1"
},
{
"@odata.id": "/redfish/v1/Managers/1/NICs/LOMPort2"
},
{
"@odata.id": "/redfish/v1/Managers/1/NICs/LOMPort3"
},
{
"@odata.id": "/redfish/v1/Managers/1/NICs/LOMPort4"
}
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 328

<!-- PDF 第 338 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-138 NIC集合资源信息
字段 类型 说明
@odata.context 字符串 NIC集合资源模型的
OData描述信息
@odata.id 字符串 NIC集合资源的访问路径
@odata.type 字符串 NIC集合资源类型
Name 字符串 NIC集合资源的名称
Members@odata.count 数字 NIC资源数量
Members NIC资源列表
@odata.id 字符串 单个NIC资源节点的访问
路径
3.2.56 查询指定 NIC 资源
命令功能
查询指定NIC信息
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/NICs/nicid
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-139 查询指定NIC资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 329

<!-- PDF 第 339 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
nicid NIC资源ID 格式如下，id是网口编
号：
DedicatedPortid
AggregationPort1
LOMPortid
LOM2Portid
PCIePortid
OCPPortid
使用指南
iBMC 3.7及以上版本支持
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/NICs/DedicatedPort1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 330

<!-- PDF 第 340 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 9078258166a12c8708c17eedae9ff19c
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EthernetInterface.EthernetInterface",
"@odata.id": "/redfish/v1/Managers/1/NICs/DedicatedPort1",
"@odata.type": "#EthernetInterface.v1_5_0.EthernetInterface",
"Id": "DedicatedPort1",
"Name": "Manager Dedicated Network Interface Port1",
"InterfaceEnabled": true,
"PermanentMACAddress": null,
"HostName": "huawei",
"FQDN": "huawei",
"VLAN": {
"VLANEnable": false,
"VLANId": 80
},
"IPv4Addresses": [
{
"Address": "10.10.10.10",
"SubnetMask": "255.255.0.0",
"AddressOrigin": "Static",
"Gateway": "10.10.0.1"
}
],
"IPv4StaticAddresses": [
{
"Address": "10.10.10.10",
"SubnetMask": "255.255.0.0",
"Gateway": "10.10.0.1"
},
{
"Address": "192.168.2.100",
"SubnetMask": "255.255.255.0"
}
],
"DHCPv4": {
"DHCPEnabled": false,
"UseDNSServers": false
},
"IPv6StaticAddresses": [
{
"Address": "fd00::2019",
"PrefixLength": 64
}
],
"IPv6DefaultGateway": "fd00::2017",
"IPv6StaticDefaultGateways": [
{
"Address": "fd00::2017"
}
],
"IPv6Addresses": [
{
"Address": "fd00::2019",
"PrefixLength": 64,
"AddressOrigin": "Static"
},
{
"Address": "fe80::f61d:6bff:fef8:8173",
"PrefixLength": 64,
"AddressOrigin": "LinkLocal"
},
{
"Address": "fd00:226::f61d:6bff:fef8:8173",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 331

<!-- PDF 第 341 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"AddressOrigin": "SLAAC",
"PrefixLength": 64
}
],
"DHCPv6": {
"OperatingMode": "Disabled",
"UseDNSServers": false
},
"NameServers": [
"10.10.2.6",
"fd00::2010",
"10.10.2.7"
],
"StaticNameServers": [
"10.10.2.6",
"fd00::2010",
"10.10.2.7"
],
"Oem": {
"Huawei": {
"IPVersion": "IPv4AndIPv6",
"DNSAddressOrigin": "Static"
}
},
"Links": {
"Oem": {
"Huawei": {
"EthernetInterface": {
"@odata.id": null
}
}
}
}
}
响应码：200
输出说明
表3-140 指定NIC资源信息
字段 类型 说明
@odata.context 字符串 指定NIC资源模型的
OData描述信息
@odata.id 字符串 指定NIC资源的访问路径
@odata.type 字符串 指定NIC资源类型
Id 字符串 指定NIC资源的ID
Name 字符串 指定NIC资源的名称
InterfaceEnabled 布尔 指定NIC接口使能状态
PermanentMACAddress 字符串 指定NIC资源的MAC地址
HostName 字符串 指定NIC资源的主机名
FQDN 字符串 指定NIC资源的全称域名
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 332

<!-- PDF 第 342 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
VLAN 指定NIC资源的VLAN信息
说明
1. 仅“固定设置”模式下选择“专用网口”时，不支持VLAN
设置。其他模式下，支持使能和配置VLAN ID
2. 若选择“专用网口”作为iBMC管理网口，当前配置的
VLAN信息不生效；若选择了除“专用网口”外的其他网口
作为iBMC管理网口，则当前配置的VLAN信息有效
VLANEnable 布尔 指定NIC资源VLAN功能的
使能状态，包括：
● true
● false
VLANId 数字 指定NIC资源所属VLAN的
ID
IPv4Addresses 指定NIC资源的IPv4信息
IPv4StaticAddresses 指定NIC资源的静态IPv4信息
Address 字符串 IPv4地址
SubnetMask 字符串 IPv4地址对应的子网掩码
Gateway 字符串 IPv4网关地址
Address 字符串 备份IPv4地址
SubnetMask 字符串 备份IPv4地址对应的子网
掩码地址
AddressOrigin 字符串 IPv4地址模式，包括：
● Static
● DHCP
DHCPv4 指定NIC资源的DHCP v4配置
DHCPEnabled 布尔 DHCP v4的开启状态
UseDNSServers 布尔 是否使用DHCP v4分配的
DNS服务器
IPv6Addresses 指定NIC资源所有的IPv6信息
IPv6StaticAddresses 指定NIC资源的静态IPv6信息
Address 字符串 IPv6地址
PrefixLength 字符串 IPv6前缀长度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 333

<!-- PDF 第 343 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AddressOrigin 字符串 IPv6地址模式，包括：
● Static
● DHCPv6
● LinkLocal
● SLAAC
IPv6DefaultGateway 字符串 指定NIC资源当前使用的
IPv6网关地址
IPv6StaticDefaultGatewa 指定NIC资源的静态IPv6网关
ys
Address 字符串 IPv6网关地址
DHCPv6 指定NIC资源的DHCP v6配置
OperatingMode 字符串 DHCP v6的开启状态，包
括：
● Disabled：关闭
● Stateful：全状态模
式。使用DHCP v6配置
IPv6地址和其他DHCP
选项
UseDNSServers 布尔 是否使用DHCP v6分配的
DNS服务器
NameServers 数组 指定NIC资源当前使用的
域名服务器地址。数组第
一项表示主域名服务器，
第二项表示备份域名服务
器1，第三项表示备份域名
服务器2
StaticNameServers 数组 指定NIC资源的静态域名
服务器地址。数组第一项
表示主域名服务器，第二
项表示备份域名服务器1，
第三项表示备份域名服务
器2
Oem.Huawei 指定NIC资源的自定义属性
IPVersion 字符串 IPv4/IPv6协议使能，包
括：
● IPv4：只使能IPv4
● IPv6：只使能IPv6
● IPv4AndIPv6：同时使
能IPv4和IPv6
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 334

<!-- PDF 第 344 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
DNSAddressOrigin 字符串 DNS服务器地址来源，包
括：
● Static：来自手动配置
● IPv4：来自DHCP v4
● IPv6：来自DHCP v6
Link 指定NIC资源关联的其他资源
Oem.Huawei 自定义的Links
EthernetInterface 对象 主机以太网资源集合的访
问路径，专用和汇聚网口
为null
3.2.57 修改指定 NIC 资源
命令功能
修改指定NIC资源
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/NICs/nicid
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"InterfaceEnabled": interface_enabled,
"HostName": host_name,
"FQDN": fqdn,
"VLAN":vlan,
"IPv4StaticAddresses":[ipv4_static],
"DHCPv4": dhcp_v4,
"IPv6Addresses":[ipv6_addr],
"IPv6StaticAddresses":[ipv6_static],
"IPv6StaticDefaultGateways":[ipv6_static_gw],
"DHCPv6": dhcp_v6,
"StaticNameServers":[name_servers],
"Oem": {
"Huawei": {
"IPVersion":ip_version,
"DNSAddressOrigin":dns_address_origin
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 335

<!-- PDF 第 345 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-141 修改指定NIC资源属性的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权。
nicid NIC资源ID 格式如下，id是网口编
号：
DedicatedPortid
AggregationPort1
LOMPortid
LOM2Portid
PCIePortid
OCPPortid
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 336

<!-- PDF 第 346 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
interface_enabled 指定NIC接口的使能状 只能设置为true，若当前
态，布尔类型 URL表示的网口未使能，
开启使能不能和本资源内
的其他属性同时设置
host_name 主机名 取值范围：1 ～ 64位的字
符串
取值原则：可由数字、英
文字母和连字符（-）组
成，且连字符不能出现在
开头和结尾
fqdn 全称域名 格式为：主机名.域名
例如：huawei.ibmc.com
主机名：huawei
域名：ibmc.com
vlan VLAN信息 ● state：VLAN的使能状
态，可设置为“true”
格式为：
和“false”
{
● vlanid：1~4094
"VLANEnable": state,
说明
"VLANId": vlanid
1. vlanid只支持整数，当输
} 入值为小数时，会上报
属性格式错误
2. 仅“固定设置”模式下
选择“专用网口”时，
不支持VLAN设置。其他
模式下，支持使能和配
置VLAN ID
3. 若选择“专用网口”作
为iBMC管理网口，当前
配置的VLAN信息不生
效；若选择了除“专用
网口”外的其他网口作
为iBMC管理网口，则当
前配置的VLAN信息有效
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 337

<!-- PDF 第 347 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ipv4_static 静态IPv4地址信息，格式 ● Address：IPv4地址
为：
● SubnetMask：IPv4地
{ 址的子网掩码
"Address":"Address", ● Gateway：IPv4网关地
"SubnetMask":"SubnetM 址
ask",
"Gateway":"Gateway"
}
备份IPv4地址信息，格式
为：
{
"Address":"Address",
"SubnetMask":"SubnetM
ask"
}
dhcp_v4 DHCP v4信息，格式为： ● dhcpenabled：布尔类
型，true表示开启
{
DHCP v4，false表示关
"DHCPEnabled":
闭
dhcpenabled,
● use_dns：布尔类型，
"UseDNSServers":
true表示使用DHCP v4
use_dns
分配的域名服务器，
} false表示不使用
ipv6_addr IPv6信息，格式为： ● ipv6_addr： IPv6地址
{
"Address": ipv6_addr
}
ipv6_static 静态IPv6信息，格式为： ● ipv6_addr： IPv6地址
{ ● ipv6_prefix：IPV6前缀
"Address": ipv6_addr, 长度
"PrefixLength":
ipv6_prefix
}
ipv6_static_gw 静态IPv6网关信息，格式 ● ipv6_gw： IPv6静态网
为： 关地址
{
"Address": ipv6_gw
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 338

<!-- PDF 第 348 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
dhcp_v6 DHCP v6信息，格式为： ● op_mode：字符串类
型，Stateful表示开启
{
DHCP v6，Disabled表
"OperatingMode":
示关闭
op_mode,
● use_dns：布尔类型，
"UseDNSServers":
true表示使用DHCP v6
use_dns
分配的域名服务器，
} false表示不使用
name_servers 静态域名服务器地址 服务器的IP地址可以为
IPv4或IPv6。数组第一项
表示主域名服务器地址，
第二项表示备份域名服务
器1，第三项表示备份域名
服务器2
ip_version IPv4/IPv6协议使能 ● IPv4：只使能IPv4
● IPv6：只使能IPv6
● IPv4AndIPv6：IPv4和
IPv6都使能
dns_address_origin DNS服务器地址来源 ● IPv4：从IPv4协议栈自
动获取
● Static：手动配置
● IPv6：从IPv6协议栈自
动获取
使用指南
iBMC 3.7及以上版本支持
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/NICs/DedicatedPort1
请求头：
X-Auth-Token: 5350dee843e23f631edb6f7519375e80
Content-Type: application/json
If-Match: W/"4df18564"
请求消息体：
{
"HostName": "huawei"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EthernetInterface.EthernetInterface",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 339

<!-- PDF 第 349 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Managers/1/NICs/DedicatedPort1",
"@odata.type": "#EthernetInterface.v1_5_0.EthernetInterface",
"Id": "DedicatedPort1",
"Name": "Manager Dedicated Network Interface Port1",
"InterfaceEnabled": true,
"PermanentMACAddress": null,
"HostName": "huawei",
"FQDN": "huawei",
"VLAN": {
"VLANEnable": false,
"VLANId": 80
},
"IPv4Addresses": [
{
"Address": "10.10.10.10",
"SubnetMask": "255.255.0.0",
"AddressOrigin": "Static",
"Gateway": "10.10.0.1"
}
],
"IPv4StaticAddresses": [
{
"Address": "10.10.10.10",
"SubnetMask": "255.255.0.0",
"Gateway": "10.10.0.1"
},
{
"Address": "192.168.2.100",
"SubnetMask": "255.255.255.0"
}
],
"DHCPv4": {
"DHCPEnabled": false,
"UseDNSServers": false
},
"IPv6StaticAddresses": [
{
"Address": "fd00::2019",
"PrefixLength": 64
}
],
"IPv6DefaultGateway": "fd00::2017",
"IPv6StaticDefaultGateways": [
{
"Address": "fd00::2017"
}
],
"IPv6Addresses": [
{
"Address": "fd00::2019",
"PrefixLength": 64,
"AddressOrigin": "Static"
},
{
"Address": "fe80::f61d:6bff:fef8:8173",
"PrefixLength": 64,
"AddressOrigin": "LinkLocal"
},
{
"Address": "fd00:226::f61d:6bff:fef8:8173",
"AddressOrigin": "SLAAC",
"PrefixLength": 64
}
],
"DHCPv6": {
"OperatingMode": "Disabled",
"UseDNSServers": false
},
"NameServers": [
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 340

<!-- PDF 第 350 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"10.10.2.6",
"fd00::2010",
"10.10.2.7"
],
"StaticNameServers": [
"10.10.2.6",
"fd00::2010",
"10.10.2.7"
],
"Oem": {
"Huawei": {
"IPVersion": "IPv4AndIPv6",
"DNSAddressOrigin": "Static"
}
},
"Links": {
"Oem": {
"Huawei": {
"EthernetInterface": {
"@odata.id": null
}
}
}
}
}
响应码：200
输出说明
表3-142 指定NIC资源信息
字段 类型 说明
@odata.context 字符串 指定NIC资源模型的
OData描述信息
@odata.id 字符串 指定NIC资源的访问路径
@odata.type 字符串 指定NIC资源类型
Id 字符串 指定NIC资源的ID
Name 字符串 指定NIC资源的名称
InterfaceEnabled 布尔 指定NIC接口使能状态
PermanentMACAddress 字符串 指定NIC资源的MAC地址
HostName 字符串 指定NIC资源的主机名
FQDN 字符串 指定NIC资源的全称域名
VLAN 指定NIC资源的VLAN信息
说明
1. 仅“固定设置”模式下选择“专用网口”时，不支持VLAN
设置。其他模式下，支持使能和配置VLAN ID
2. 若选择“专用网口”作为iBMC管理网口，当前配置的
VLAN信息不生效；若选择了除“专用网口”外的其他网口
作为iBMC管理网口，则当前配置的VLAN信息有效
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 341

<!-- PDF 第 351 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
VLANEnable 布尔 指定NIC资源VLAN功能的
使能状态，包括：
● true
● false
VLANId 数字 指定NIC资源所属VLAN的
ID
IPv4Addresses 指定NIC资源的IPv4信息
IPv4StaticAddresses 指定NIC资源的静态IPv4信息
Address 字符串 IPv4地址
SubnetMask 字符串 IPv4地址对应的子网掩码
Gateway 字符串 IPv4网关地址
Address 字符串 备份IPv4地址
SubnetMask 字符串 备份IPv4地址对应的子网
掩码地址
AddressOrigin 字符串 IPv4地址模式，包括：
● Static
● DHCP
DHCPv4 指定NIC资源的DHCP v4配置
DHCPEnabled 布尔 DHCP v4的开启状态
UseDNSServers 布尔 是否使用DHCP v4分配的
DNS服务器
IPv6Addresses 指定NIC资源所有的IPv6信息
IPv6StaticAddresses 指定NIC资源的静态IPv6信息
Address 字符串 IPv6地址
PrefixLength 字符串 IPv6前缀长度
AddressOrigin 字符串 IPv6地址模式，包括：
● Static
● DHCPv6
● LinkLocal
● SLAAC
IPv6DefaultGateway 字符串 指定NIC资源当前使用的
IPv6网关地址
IPv6StaticDefaultGatewa 指定NIC资源的静态IPv6网关
ys
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 342

<!-- PDF 第 352 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Address 字符串 IPv6网关地址
DHCPv6 指定NIC资源的DHCP v6配置
OperatingMode 字符串 DHCP v6的开启状态，包
括：
● Disabled：关闭
● Stateful：全状态模
式。使用DHCP v6配置
IPv6地址和其他DHCP
选项
UseDNSServers 布尔 是否使用DHCP v6分配的
DNS服务器
NameServers 数组 指定NIC资源当前使用的
域名服务器地址。数组第
一项表示主域名服务器，
第二项表示备份域名服务
器1，第三项表示备份域名
服务器2
StaticNameServers 数组 指定NIC资源的静态域名
服务器地址。数组第一项
表示主域名服务器，第二
项表示备份域名服务器1，
第三项表示备份域名服务
器2
Oem.Huawei 指定NIC资源的自定义属性
IPVersion 字符串 IPv4/IPv6协议使能，包
括：
● IPv4：只使能IPv4
● IPv6：只使能IPv6
● IPv4AndIPv6：同时使
能IPv4和IPv6
DNSAddressOrigin 字符串 DNS服务器地址来源，包
括：
● Static：来自手动配置
● IPv4：来自DHCP v4
● IPv6：来自DHCP v6
Link 指定NIC资源关联的其他资源
Oem.Huawei 自定义的Links
EthernetInterface 对象 主机以太网资源集合的访
问路径，专用和汇聚网口
为null
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 343

<!-- PDF 第 353 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.2.58 查询 SMS 服务资源信息
命令功能
查询SMS配置资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SmsService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-143 查询SMS服务配置资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取
值为1
● 针对高密服务器，取
值为BladeN（N表示
节点槽位号），例如
“Blade1”
● 针对刀片服务器，取
值可以为BladeN（N
表示计算节点槽位
号）或SwiN（N表示
交换模块槽位号），
例如“Swi1”
● 针对X6800 V5，
X6000 V5，G5500，
XA320 V2服务器，取
值还可以为Enc，表示
计算节点所在的机框
资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值
为Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 344

<!-- PDF 第 354 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X-Auth- SessionService/Sessions
Token”值用于鉴权。 创建会话时获得
使用指南
无。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SmsService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#HwSmsService.HwSmsService",
"@odata.id": "/redfish/v1/Managers/1/SmsService",
"@odata.type": "#HwSmsService.v1_0_0.HwSmsService",
"Name": "SmsService",
"Id": "SmsService",
"BobService": {
"MappingTable": [
{
"Id": 0,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30000,
"Enabled": false,
"BobEnabled": false
},
{
"Id": 1,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30001,
"Enabled": false,
"BobEnabled": false
},
{
"Id": 2,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30002,
"Enabled": false,
"BobEnabled": false
},
{
"Id": 3,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30003,
"Enabled": false,
"BobEnabled": false
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 345

<!-- PDF 第 355 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
],
"MaxPort": 30015,
"MinPort": 30000,
"AlarmState": false,
"AlarmDesc": ""
},
"CdevChannelEnabled": true,
"Actions": {
"#SmsService.RefreshInstallableBma": {
"target": "/redfish/v1/Managers/1/SmsService/Actions/SmsService.RefreshInstallableBma",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SmsService/RefreshInstallableBmaActionInfo"
}
}
}
响应码：200
输出说明
表3-144 SMS服务配置资源信息
字段 类型 说明
@odata.context 字符串 SMS资源模型的OData描述信息
@odata.id 字符串 SMS资源的访问路径
@odata.type 字符串 SMS资源的类型
Name 字符串 SMS资源的名称
Id 字符串 SMS资源的ID
BobService BOB服务
说明
BOB是一个帮助带内网络远端主机通过带内组网与本机BMC进行网
络通信的转发工具，支持服务管理
MappingTable 转发端口映射表
Id 数字 Trap服务器Id
ServerAddress 字符串 Trap服务器ip
ServerPort 数字 Trap服务器端口
VethPort 数字 带内使能时BMA veth端口
Enabled 布尔 是否启用trap功能
BobEnabled 布尔 是否启用带内转发
MaxPort 数字 BMA veth最大端口号
MinPort 数字 BMA veth最小端口号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 346

<!-- PDF 第 356 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AlarmState 布尔 BOB告警状态
● true: 有告警
● false：无告警
说明
该告警由BMA上报产生，用于指示BMA根据
trap映射表建立带内转发通道是否成功
AlarmDesc 字符串 BOB告警描述
说明
该告警描述由BMA上报产生
CdevChannelEnabled 布尔 带内字符设备通道使能状态
● true: 使能
● false: 禁用
Actions 指定SMS服务资源可执行的操作
SmsService.RefreshIn 对象 刷新可安装的BMA
stallableBma
Target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
3.2.59 修改 SMS 服务资源信息
命令功能
SMS服务资源属性设置
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Managers/manager_id/SmsService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"BobService":{
"AlarmState": AlarmState_value,
"AlarmDesc": AlarmDesc_value,
"MaxPort": MaxPort_value,
"MinPort": MinPort_value
},
"CdevChannelEnabled": cdevChannel_enabled
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 347

<!-- PDF 第 357 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-145 SMS服务资源属性设置参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为BladeN
（N表示节点槽位号），例如
“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块槽
位号），例如“Swi1”
● 针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取值
还可以为Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值可以为
UN(N表示设备U位号)，例如
"U1"
● 针对机柜资源，取值为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/SessionService/
Sessions创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起GET操作，从
响应头中获取（对应于“ETag”参
数）
AlarmState_val BOB告警状态 ● true：有告警
ue lue
● false：无告警
AlarmDesc_valu BOB告警描述 告警描述
e
MaxPort_value BMA veth最大端口号 取值范围：1 ~ 65535
说明
最大端口号与最小端口号的差值需大于
14，比如MinPort_value为20，
MaxPort_value需要大于等于35
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 348

<!-- PDF 第 358 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
MinPort_value BMA veth最小端口号 取值范围：1 ~ 65535
说明
最大端口号与最小端口号的差值需大于
14，比如MaxPort_value为35，
MinPort_value需要小于等于20
cdevChannel_en 带内字符设备通道使能状 ● true：使能
abled 态
● false：禁用
说明
只能通过带外网络通道来打开字符设备
通道使能
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Managers/1/SmsService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"BobService":{
"AlarmState": false,
"AlarmDesc": "hello word",
"MaxPort": 30015,
"MinPort": 30000
},
"CdevChannelEnabled": false
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#HwSmsService.HwSmsService",
"@odata.id": "/redfish/v1/Managers/1/SmsService",
"@odata.type": "#HwSmsService.v1_0_0.HwSmsService",
"Name": "SmsService",
"Id": "SmsService",
"BobService": {
"MappingTable": [
{
"Id": 0,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30000,
"Enabled": false,
"BobEnabled": false
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 349

<!-- PDF 第 359 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"Id": 1,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30001,
"Enabled": false,
"BobEnabled": false
},
{
"Id": 2,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30002,
"Enabled": false,
"BobEnabled": false
},
{
"Id": 3,
"ServerAddress": "",
"ServerPort": 162,
"VethPort": 30003,
"Enabled": false,
"BobEnabled": false
}
],
"MaxPort": 30015,
"MinPort": 30000,
"AlarmState": false,
"AlarmDesc": "hello word"
},
"CdevChannelEnabled": false,
"Actions": {
"#SmsService.RefreshInstallableBma": {
"target": "/redfish/v1/Managers/1/SmsService/Actions/SmsService.RefreshInstallableBma",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SmsService/RefreshInstallableBmaActionInfo"
}
}
}
响应码：200
输出说明
表3-146 SMS服务资源信息
字段 类型 说明
@odata.context 字符串 SMS资源模型的OData描述信息
@odata.id 字符串 SMS资源的访问路径
@odata.type 字符串 SMS资源的类型
Name 字符串 SMS资源的名称
Id 字符串 SMS资源的ID
BobService BOB服务
说明
BOB是一个帮助带内网络远端主机通过带内组网与本机BMC进行网
络通信的转发工具，支持服务管理
MappingTable 转发端口映射表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 350

<!-- PDF 第 360 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Id 数字 Trap服务器Id
ServerAddress 字符串 Trap服务器ip
ServerPort 数字 Trap服务器端口
VethPort 数字 带内使能时BMA veth端口
Enabled 布尔 是否启用trap功能
BobEnabled 布尔 是否启用带内转发
MaxPort 数字 BMA veth最大端口号
MinPort 数字 BMA veth最小端口号
AlarmState 布尔 BOB告警状态
● true: 有告警
● false：无告警
说明
该告警由BMA上报产生，用于指示BMA根据
trap映射表建立带内转发通道是否成功
AlarmDesc 字符串 BOB告警描述
说明
该告警描述由BMA上报产生
CdevChannelEnabled 布尔 带内字符设备通道使能状态
● true: 使能
● false: 禁用
Actions 指定SMS服务资源可执行的操作
SmsService.RefreshIn 对象 刷新可安装的BMA
stallableBma
Target 字符串 操作路径
Redfish.ActionInfo 字符串 操作信息查询路径
3.2.60 查询 DICE 证书资源信息
命令功能
查询服务器当前支持的DICE证书资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
DiceCert
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 351

<!-- PDF 第 361 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-147 查询DICE证书资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SecurityService/DiceCert
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 352

<!-- PDF 第 362 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/1/SecurityService/DiceCert/$entity",
"@odata.id": "/redfish/v1/Managers/1/SecurityService/DiceCert",
"@odata.type": "#DiceCert.v1_0_0.DiceCert",
"Id": "DiceCert",
"Name": "Dice cert info",
"Actions": {
"#DiceCert.ExportDiceCSR": {
"target": "/redfish/v1/Managers/1/SecurityService/DiceCert/Actions/DiceCert.ExportDiceCSR",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SecurityService/HttpsCert/ExportDiceCSRActionInfo"
},
"#DiceCert.ImportDiceCertificate": {
"target": "/redfish/v1/Managers/1/SecurityService/DiceCert/Actions/DiceCert.ImportDiceCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SecurityService/DiceCert/
ImportDiceCertificateActionInfo"
},
"#DiceCert.ExportDiceCertficateChain": {
"target": "/redfish/v1/Managers/1/SecurityService/DiceCert/Actions/DiceCert.ExportDiceCertficateChain",
"@Redfish.ActionInfo": "/redfish/v1/Managers/1/SecurityService/DiceCert/
ExportDiceCertficateChainActionInfo"
}
}
}
响应码：200
输出说明
表3-148 DICE证书资源信息
字段 类型 说明
@odata.context 字符串 DICE证书资源模型的
OData描述信息
@odata.id 字符串 DICE证书资源节点的访问
路径
@odata.type 字符串 DICE证书资源类型
Id 字符串 DICE证书资源的ID
Name 字符串 DICE证书资源的名称
Actions 可执行的操作
target 字符串 Actions操作路径
Redfish.ActionInfo 字符串 操作查询路径
DiceCert.ExportDiceCSR 对象 导出DICE CSR文件的资源
路径
DiceCert.ImportDiceCertif 对象 导入DICE证书的资源路径
icate
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 353

<!-- PDF 第 363 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
DiceCert.ExportDiceCertfi 对象 导出DICE证书链的资源路
cateChain 径
3.2.61 导出 DICE CSR
命令功能
导出DICE CSR。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
DiceCert/Actions/DiceCert.ExportDiceCSR
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content": Content
}
参数说明
表3-149 导出DICE CSR参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 354

<!-- PDF 第 364 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导出类型 ● URI
Content 导出文件路径 支持导出到本地路径和远
程路径（本地路径必须在
tmp目录下，导出文件格
式要求.csr）
● 本地导出：“/tmp/文
件名”
● 远程导出：“文件传输
协议://用户名:密码@ip
地址/目录/文件名”
文件传输协议包括五种：
sftp、https、nfs、cifs、
scp
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 355

<!-- PDF 第 365 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/DiceCert/Actions/DiceCert.ExportDiceCSR
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Content":"/tmp/DIEC.csr"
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
响应码：200
输出说明
表3-150 导出DICE CSR信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 356

<!-- PDF 第 366 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.2.62 导入 DICE 证书
命令功能
导入DICE证书。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
DiceCert/Actions/DiceCert.ImportDiceCertificate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":URI,
"Certificate":uri_value
}
参数说明
表3-151 导入DICE证书参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 357

<!-- PDF 第 367 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 358

<!-- PDF 第 368 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
uri_value 证书路径文件 1. 证书支持格式
为：.der、.crt、.cer、.
pem
2. 支持导出到本地路径和
远程路径（本地路径必
须在tmp目录下）
● 本地导入：“/tmp/
文件名”
● 远程导入：“文件
传输协议://用户名:
密码@ip地址/目录/
文件名”
● 文件传输协议包括
五种：sftp、
https、nfs、cifs、
scp
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/manager_id/SecurityService/DiceCert/Actions/
DiceCert.ImportDiceCertificate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Certificate": "/tmp/cert0.cer"
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.CertImportOK",
"RelatedProperties": [],
"Message": "The certificate has been imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "Restart the iBMC for the certificate to take effect."
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 359

<!-- PDF 第 369 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
]
}
}
响应码：200
输出说明
表3-152 导入DICE证书信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.2.63 导出 DICE 证书链
命令功能
导出DICE证书链。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Managers/manager_id/SecurityService/
DiceCert/Actions/DiceCert.ExportDiceCertficateChain
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 360

<!-- PDF 第 370 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"Type":type_value,
"Content": Content,
"Nonce": Nonce_string
}
参数说明
表3-153 导出DICE证书链参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 导出类型 ● URI
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 361

<!-- PDF 第 371 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
Content 导出文件路径 支持导出到本地路径和远
程路径（本地路径必须在
tmp目录下）,导出的证书
链有3个文件，分别为
cert0.cer、cert1.cer、
cert2.cer。
Nonce_string 挑战随机数 16进制随机数值组成的字
符串，字符串长度不小于
16，不超过128。如随机
数为0x0F、0x12、0x8、
0x2A、0x11、0x12、
0x13、0x14，
Nonce_string则为
“0F12082A11121314”
。
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Managers/manager_id/SecurityService/DiceCert/Actions/
DiceCert.ExportDiceCertficateChain
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Content":"/tmp/",
"Nonce": “0F12082A11121314”
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "dice file export task",
"TaskState": "Running",
"StartTime": "2030-12-20T10:35:52+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 362

<!-- PDF 第 372 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应码：202
输出说明
表3-154 导出DICE证书链信息
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.3 Systems 资源的操作
Systems资源的属性及各属性支持的操作表3-155如所示。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 363

<!-- PDF 第 373 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
表3-155 Systems资源属性
URL 属性 说明 操作
/redfish/v1/ Name 系统集合资源的名称 GET
Systems
Members@od 系统资源数量 GET
ata.count
Members 系统资源列表，提供所有系统资 GET
源URL的引用
/redfish/v1/ Id 指定系统资源的ID GET
Systems/
Name 指定系统资源的名称 GET
system_id
AssetTag 指定系统资源的资产标签 GET/
PATCH
Manufacturer 指定系统资源的制造商 GET
Model 指定系统资源的型号 GET
SerialNumber 指定系统资源的序列号 GET
UUID 指定系统资源的全球唯一标识 GET/
PATCH
HostName 指定系统资源名称 GET/
PATCH
HostingRole 指定系统资源的主机角色 GET
Status 指定系统资源的状态 GET
PowerState 指定系统资源的上电状态 GET
Boot 指定系统资源的启动参数 GET/
PATCH
TrustedModul 指定系统资源的可信模块 GET
es
BiosVersion 指定系统资源的BIOS版本 GET
ProcessorSum 指定系统资源的CPU信息 GET
mary
MemorySum 指定系统资源的内存信息 GET
mary
Processors 指定系统资源的CPU属性信息 GET
Memory 指定系统资源的内存属性信息 GET
EthernetInterf 主机网卡资源节点的访问路径 GET
aces
Storage 存储资源节点的访问路径 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 364

<!-- PDF 第 374 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
NetworkInterf 网络接口资源节点的访问路径 GET
aces
LogServices 日志服务资源节点的访问路径 GET
PCIeDevices PCIe设备资源节点的访问路径 GET
PCIeFunctions PCIe功能资源节点的访问路径 GET
Bios Bios功能资源节点的访问路径 GET
Links 资源链接 GET
Oem 系统资源的自定义属性 GET/
PATCH
Actions 指定系统资源可执行的操作 GET/
POST
/redfish/v1/ Name CPU集合资源的名称 GET
Systems/
Members@od CPU资源数量 GET
system_id/
ata.count
Processors
Members CPU资源列表，提供所有CPU资 GET
源URL的引用
/redfish/v1/ Name CPU名称 GET
Systems/
Id CPU在iBMC系统中的唯一标识 GET
system_id/
Processors/cpu_id
ProcessorType CPU类型 GET
ProcessorArchi CPU架构 GET
tecture
InstructionSet CPU指令集 GET
Manufacturer CPU制造商 GET
Model CPU类型 GET
ProcessorId CPU序列号 GET
MaxSpeedMH CPU最大主频 GET
z
TotalCores CPU总核数 GET
TotalThreads CPU总线程数 GET
Socket CPU插槽号 GET
Status CPU的状态 GET
Oem CPU的自定义属性 GET/
PATCH
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 365

<!-- PDF 第 375 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
/redfish/v1/ Name 内存集合资源的名称 GET
Systems/
Members@od 内存资源数量 GET
system_id/
ata.count
Memory
Members 内存资源列表，提供所有内存资 GET
源URL的引用
/redfish/v1/ Id 内存的ID GET
Systems/
Name 内存的名称 GET
system_id/
Memory/
CapacityMiB 内存的容量 GET
memory_id
Manufacturer 内存资源的制造商 GET
OperatingSpe 内存的当前配置速度 GET
edMhz
AllowedSpeed 内存的最大速度 GET
sMHz
SerialNumber 内存资源的序列号 GET
MemoryDevic 内存的类型 GET
eType
DataWidthBits 内存的数据带宽 GET
RankCount 内存的Rank数量 GET
DeviceLocator 内存的丝印 GET
BaseModuleTy 内存的基本模块类型 GET
pe
MemoryLocati 内存的位置信息 GET
on
Status 内存资源的状态 GET
Oem 内存资源的自定义属性 GET
/redfish/v1/ Id 网口集合资源的ID GET
Systems/
Name 网口集合资源的名称 GET
system_id/
EthernetInterface
Members@od 主机网口成员数量 GET
s
ata.count
Members 主机网口成员列表，提供所有主 GET
机网口资源URL的引用
/redfish/v1/ Id 指定网口资源的ID GET
Systems/
Name 主机网口的端口号 GET
system_id/
EthernetInterface
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 366

<!-- PDF 第 376 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
s/ PermanentMA 网口的MAC地址 GET
ethernetinterface CAddress
_id
LinkStatus link状态 GET
SpeedMbps 网口速率 GET
AutoNeg 是否自动协商 GET
FullDuplex 是否全双工 GET
IPv4Addresses IPv4地址 GET
IPv6Addresses IPv6地址 GET
IPv6DefaultGa IPv6默认网关 GET
teway
VLANs VLANs资源节点的访问路径 GET
Oem 主机以太网资源的自定义属性 GET
/redfish/v1/ Name VLAN集合资源的名称 GET
Systems/
Members@od VLAN资源数量 GET
system_id/
ata.count
EthernetInterface
s/
Members 存储资源列表，提供所有VLAN GET
ethernetinterface
资源URL的引用
_id/VLANs
/redfish/v1/ Name VLAN的名称 GET
Systems/
VLANEnable VLAN的使能 GET
system_id/
EthernetInterface
VLANId VLAN的标识ID GET
s/
ethernetinterface Oem VLAN资源自定义属性 GET
_id/VLANs/valn_id
/redfish/v1/ Name 存储资源的名称 GET
Systems/
Members@od 存储资源数量 GET
system_id/
ata.count
Storages
Members 存储资源列表，提供所有存储资 GET
源URL的引用
/redfish/v1/ Id 指定存储资源的ID GET
Systems/
Name 指定存储资源的名称 GET
system_id/
Storages/
StorageContro 存储控制器个数 GET
storage_id
llers@odata.co
unt
StorageContro 存储控制器的信息
llers
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 367

<!-- PDF 第 377 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
MemberId 存储控制器的标识 GET
Name 存储控制器的名称 GET
Description 存储控制器的描述 GET
Status 存储控制器的状态 GET
SpeedGbps 存储控制器的接口速率 GET
FirmwareVersi 存储控制器的固件版本 GET
on
Model 存储控制器的型号 GET
Oem 存储控制器的属性 GET/
PATCH
Drives@odata. 存储控制器管理的驱动器个数 GET
count
Drives 驱动器列表 GET
Actions 指定系统资源可执行的操作 GET/
POST
/redfish/v1/ Name 逻辑盘集合资源名称 GET
Systems/
Members@od 逻辑盘资源数量 GET
system_id/
ata.count
Storages/
storage_id/
Members 逻辑盘资源列表 GET
Volumes
– 逻辑盘集合资源 POST
/redfish/v1/ – 指定逻辑盘 DELETE
Systems/
Name 逻辑盘名称 GET
system_id/
Storages/
CapacityBytes 逻辑盘容量 GET
storage_id/
Volumes/ VolumeType 逻辑盘冗余类型 GET
volume_id
OptimumIOSi 逻辑盘条带大小 GET
zeBytes
Status 逻辑盘的状态 GET
Oem 逻辑盘定制化信息 GET/
PATCH
Links 资源链接 GET
/redfish/v1/ Name 网络接口集合资源的名称 GET
Systems/
Members@od 网络接口资源数量 GET
system_id/
ata.count
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 368

<!-- PDF 第 378 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
NetworkInterface Members 指定网络接口节点的访问路径 GET
s
/redfish/v1/ Name 指定网络接口资源名称 GET
Systems/
NetworkPorts 网络端口资源节点的访问路径 GET
system_id/
NetworkInterface
Links 资源链接 GET
s/
networkinterfaces
_id
redfish/v1/ Name 网络端口资源名称 GET
Systems/
Members@od 网络端口资源数量 GET
system_id/
ata.count
NetworkInterface
s/
Members 网络端口资源列表 GET
networkinterfaces
_id/
NetworkPorts/
/redfish/v1/ Name 日志服务资源名称 GET
Systems/
Members@od 日志服务资源数量 GET
system_id/
ata.count
LogServices
Members 指定日志服务资源节点的访问路 GET
径
/redfish/v1/ Name 指定日志服务资源的名称 GET
Systems/
MaxNumberO 最大可记录日志条数 GET
system_id/
fRecords
LogServices/
log_id
OverWritePoli 覆盖策略 GET
cy
DateTime 时间 GET
DateTimeLoca 时区 GET/
lOffset PATCH
ServiceEnable 启用状态 GET
d
Oem 自定义属性 GET
Actions 指定日志资源可执行的操作 GET/
POST
Entries 日志资源节点访问路径 GET
/redfish/v1/ Name 日志服务集合资源的名称 GET
Systems/
Members@od 日志资源数量 GET
system_id/
ata.count
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 369

<!-- PDF 第 379 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
LogServices/ Members 指定日志资源节点的访问路径 GET
Log1/Entries
/redfish/v1/ Name 日志资源的名称 GET
Systems/
Description 日志资源描述信息 GET
system_id/
LogServices/
Severity 安全级别 GET
Log1/Entries/
logentry_id Created 日志创建时间 GET
EventTimesta 事件发生时间 GET
mp
EntryType 日志类型 GET
EventId 事件码 GET
EventType 事件类型 GET
Message 日志描述信息 GET
MessageId 消息ID GET
MessageArgs 消息参数 GET
/redfish/v1/ Id BIOS资源的ID GET
Systems/
Name BIOS资源的名称 GET
system_id/Bios
AttributeRegis BIOS属性注册资源ID GET
try
Attributes BIOS属性列表 GET
@Redfish.Setti BIOS设置资源信息 GET
ngs
Actions BIOS资源可执行操作 GET/
POST
/redfish/v1/ Id BIOS设置资源的ID GET
Systems/
Name BIOS设置资源的名称 GET
system_id/Bios/
Settings
AttributeRegis BIOS属性注册资源ID GET
try
Attributes BIOS设置资源当前设置的属性列 GET/
表 PATCH
/redfish/v1/ Id CPU历史占用率资源的ID GET
Systems/
Name CPU历史占用率资源的名称 GET
system_id/
ProcessorsHistory
Description CPU历史占用率资源的描述 GET
UsageRate
Data CPU历史占用率数据列表 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 370

<!-- PDF 第 380 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
/redfish/v1/ Id 内存历史占用率资源的ID GET
Systems/
Name 内存历史占用率资源的名称 GET
system_id/
MemoryHistoryUs
Description 内存历史占用率资源的描述 GET
ageRate
Data 内存历史占用率数据列表 GET
/redfish/v1/ Id 网络带宽历史占用率资源的ID GET
Systems/
Name 网络带宽占用率资源的名称 GET
system_id/
NetworkHistoryU
Description 网络带宽占用率资源的描述 GET
sageRate
Data 网络带宽占用率数据列表 GET
/redfish/v1/ Name 网络桥接集合资源名称 GET
Systems/
Members@od 网络桥接集合资源数量 GET
system_id/
ata.count
NetworkBridge
Members 网络桥接集合资源列表 GET
/redfish/v1/ Id 网络桥接资源的资源的ID GET
Systems/
Name 网络桥接资源的资源的名称 GET
system_id/
NetworkBridge/
Links 网络桥接资源的资源链接 GET
bridge_id
### 3.3.1 查询系统集合资源信息
命令功能
查询服务器当前系统集合资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 371

<!-- PDF 第 381 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-156 查询系统集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems",
"@odata.id": "/redfish/v1/Systems",
"@odata.type": "#ComputerSystemCollection.ComputerSystemCollection",
"Name": "Computer System Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1"
}
]
}
响应码：200
输出说明
表3-157 系统集合资源信息
字段 类型 说明
@odata.context 字符串 系统集合资源模型的
OData描述信息
@odata.id 字符串 系统集合资源的访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 372

<!-- PDF 第 382 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.type 字符串 系统集合资源的类型
Name 字符串 系统集合资源的名称
Members@odata.count 数字 当前系统资源数量
Members 系统资源列表
@odata.id 字符串 单个系统资源节点的访问
路径
### 3.3.2 查询指定系统资源信息
命令功能
查询服务器指定系统资源信息，当前仅可查询服务器本身系统资源信息。
注：查询BIOS配置信息时，查询的是BIOS配置项实时生效信息。BIOS配置信息查询受
License控制。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-158 查询指定系统资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 373

<!-- PDF 第 383 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/$entity",
"@odata.id": "/redfish/v1/Systems/1",
"@odata.type": "#ComputerSystem.v1_2_0.ComputerSystem",
"Id": "1",
"Name": "Computer System",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 374

<!-- PDF 第 384 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"AssetTag": null,
"Manufacturer": "Huawei",
"Model": null,
"SerialNumber": null,
"UUID": "421C1E9E-1DD2-11B2-986D-0018AC640A29",
"HostName": null,
"PartNumber": null,
"HostingRole": [
"ApplicationServer"
],
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"PowerState": "On",
"Boot": {
"BootSourceOverrideTarget": "None",
"BootSourceOverrideEnabled": "Disabled",
"BootSourceOverrideMode": "Legacy",
"BootSourceOverrideTarget@Redfish.AllowableValues": [
"None",
"Pxe",
"Floppy",
"Cd",
"Hdd",
"BiosSetup"
]
},
"TrustedModules": [
{
"FirmwareVersion": "v1.0",
"InterfaceType": "TPM1_2",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"state": "Absent"
}
],
"Oem": {
"Huawei": {
"ProtocolType": null,
"ProtocolVersion": null,
"Manufacturer": null,
"SelfTestResult": null
}
}
},
"BiosVersion": "3.78",
"ProcessorSummary": {
"Count": 1,
"Model": "Central Processor",
"Status": {
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"HealthRollup": "OK"
}
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 375

<!-- PDF 第 385 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MemorySummary": {
"TotalSystemMemoryGiB": 8,
"Status": {
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"HealthRollup": "OK"
}
},
"Processors": {
"@odata.id": "/redfish/v1/Systems/1/Processors"
},
"Memory": {
"@odata.id": "/redfish/v1/Systems/1/Memory"
},
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/EthernetInterfaces"
},
"Storage": {
"@odata.id": "/redfish/v1/Systems/1/Storages"
},
"NetworkInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces"
},
"LogServices": {
"@odata.id": "/redfish/v1/Systems/1/LogServices"
},
"PCIeDevices": [],
"PCIeFunctions": [],
"Bios": null,
"Links": {
"Chassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"Managers": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
},
"Oem": {
"Huawei": {
"HealthSummary": {
"CriticalAlarmCount": 0,
"MajorAlarmCount": 0,
"MinorAlarmCount": 0
},
"OSVersion": null,
"KernalVersion": null,
"HostnameSyncEnabled": true,
"MajorOSVersion": null,
"MinorOSVersion": null,
"MajorPatchVersion": null,
"MinorPatchVersion": null,
"DomainName": null,
"HostDescription": null,
"iBMAService": "1.50.085",
"iBMARunningStatus": "Running",
"iBMADriver": "0.2.7",
"SmsEnabled": true,
"NetBandwidthThresholdPercent": 100,
"LocalKvmEnabled": true,
"PartitionLists": [],
"CPUUsagePercent": 0,
"SystemMemoryBuffersGiB": 0.12,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 376

<!-- PDF 第 386 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SystemMemoryCachedGiB": 0.47,
"SystemMemoryFreeGiB": 45.44,
"SystemSerialNumber": null,
"MemoryUsagePercent": 0,
"CPUThresholdPercent": 100,
"MemoryThresholdPercent": 100,
"HardDiskThresholdPercent": 100,
"CPUPowerAdjustment": {
"CPUPLimit": 12,
"CPUTLimit": 14,
"CPUPState": 0,
"CPUTState": 0
},
"SafePowerOffTimeoutEnabled": true,
"SafePowerOffTimoutSeconds": 600,
"SafePowerOffDefaultTimeoutSeconds": 600,
"SafePowerOffMaxTimeoutSeconds": 6000,
"SafePowerOffMinTimeoutSeconds": 10,
"PanelPowerButtonEnabled": false,
"PowerOnStrategy": "TurnOn",
"LeakDetectionSupport": true,
"LeakStrategy": "ManualPowerOff",
"PowerRestoreDelayMode": "DefaultDelay",
"PowerRestoreDelaySeconds": 0.0,
"WakeOnLANStatus": true,
"SlotWidth": null,
"ProductAlias": null,
"ProductName": "2288H v3",
"ProductVersion": "V3",
"DeviceOwnerID": null,
"DeviceSlotID": 0,
"EnclosureSN": null,
"StorageConfigReady": 0,
"BootupSequence": [
"Cd",
"Hdd",
"Pxe",
"Others"
],
"SwitchIpInfo": {
"Base": {
"Address": null,
"SubnetMask": null,
"Gateway": null,
"IPv6Addresses": [
{
"Address": null,
"PrefixLength": 0
}
],
"IPv6Routes": [
{
"Address": null,
"PrefixLength": 0,
"Gateway": null
}
]
},
},
"Fabric": {
"Address": null,
"SubnetMask": null,
"Gateway": null,
"IPv6Addresses": [
{
"Address": null,
"PrefixLength": 0
}
],
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 377

<!-- PDF 第 387 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"IPv6Routes": [
{
"Address": null,
"PrefixLength": 0,
"Gateway": null
}
]
},
"FC": null
},
"SwitchInfo": {
"Base": {
"Version": null,
"StackingStatus": null,
},
"Fabric": {
"Version": null,
"StackingStatus": null,
}
},
"PresentFrus": [
{
"FruType": "OS",
"PowerState": "On"
}
],
"PchModel": null,
"StorageSummary": {
"Count": 0,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"LogicalDriveSummary": {
"Count": 0,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"StorageSubsystemSummary": {
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"StorageViewSummary": {
"RaidControllers": [
{
"Name": "RAID Card0",
"Link": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0"
},
"VolumeSupported": true,
"Volumes": [
{
"Name": "Logical Drive 0",
"Link": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
/LogicalDrive0"
},
"Spans": [
{
"Name": "Span0",
"Link": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
/LogicalDrive0"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 378

<!-- PDF 第 388 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
}
],
"HotSpare": {
"Name": "HotSpare1",
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
},
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
}
],
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
}
],
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
},
"BootModeIpmiSWDisplayEnabled": false,
"BootModeConfigOverIpmiEnabled": false,
"BSasCtrlSdkVersion": "2.1.0",
"EnergySavingEnabled": false,
"BiosDynamicParamConfig": {
"DEMTEnabled": null
},
"InfiniBandInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/InfiniBandInterfaces"
},
"NetworkBondings": {
"@odata.id": "/redfish/v1/Systems/1/NetworkBondings"
},
"NetworkBridge": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 379

<!-- PDF 第 389 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Systems/1/NetworkBridge"
},
"ProcessorView": {
"@odata.id": "/redfish/v1/Systems/1/ProcessorView"
},
"MemoryView": {
"@odata.id": "/redfish/v1/Systems/1/MemoryView"
},
"DigitalWarranty": {
"@odata.id": "/redfish/v1/Systems/1/DigitalWarranty"
},
"ProcessorsHistoryUsageRate": {
"@odata.id": "/redfish/v1/Systems/1/ProcessorsHistoryUsageRate"
},
"MemoryHistoryUsageRate": {
"@odata.id": "/redfish/v1/Systems/1/MemoryHistoryUsageRate"
},
"NetworkHistoryUsageRate": {
"@odata.id": "/redfish/v1/Systems/1/NetworkHistoryUsageRate"
}
}
},
"Actions": {
"#ComputerSystem.Reset": {
"target": "/redfish/v1/Systems/1/Actions/ComputerSystem.Reset",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/ResetActionInfo"
},
"Oem": {
"Huawei": {
"#ComputerSystem.FruControl": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.FruControl",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/FruControlActionInfo"
},
"#ComputerSystem.ClearNetworkHistoryUsageRate": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/
ComputerSystem.ClearNetworkHistoryUsageRate",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/ClearNetworkHistoryUsageRateActionInfo"
},
"#ComputerSystem.AddSwiIpv6Addr": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.AddSwiIpv6Addr",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/AddSwiIpv6AddrActionInfo"
},
"#ComputerSystem.DelSwiIpv6Addr": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.DelSwiIpv6Addr",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/DelSwiIpv6AddrActionInfo"
},
"#ComputerSystem.AddSwiIpv6Route": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.AddSwiIpv6Route",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/AddSwiIpv6RouteActionInfo"
},
"#ComputerSystem.DelSwiIpv6Route": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.DelSwiIpv6Route",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/DelSwiIpv6RouteActionInfo"
}
}
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 380

<!-- PDF 第 390 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-159 指定系统资源信息
字段 类型 说明
@odata.context 字符串 指定系统资源模型的
OData描述信息
@odata.id 字符串 指定系统资源的访问路径
@odata.type 字符串 指定系统资源的类型
Id 字符串 指定系统资源的ID
Name 字符串 指定系统资源的名称
AssetTag 字符串 指定系统资源的资产标签
Manufacturer 字符串 指定系统资源的制造商
Model 字符串 指定系统资源的型号
SerialNumber 字符串 指定系统资源的序列号
UUID 字符串 指定系统资源的全球唯一
标识
HostName 字符串 指定系统资源的主机名
PartNumber 字符串 指定系统资源的部件号
HostingRole 对象 指定系统资源的主机角
色，包括：
● ApplicationServer
● Switch
● StorageServer
Status 对象 指定系统资源的状态，包
括：
● Health：系统资源健康
状态
● State：系统资源使能
状态
● Severity：系统资源的
自定义健康状态
PowerState 字符串 指定系统资源的上电状
态，包括：
● On
● Off
Boot 指定系统资源的启动参数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 381

<!-- PDF 第 391 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BootSourceOverrideTarg 字符串 系统的当前启动设备
et
BootSourceOverrideEnab 字符串 系统启动参数的使能状
led 态，包括：
● Disabled：不生效
● Once：仅生效一次，
即下次重启时生效
● Continuous：永久有效
BootSourceOverrideMod 字符串 系统启动模式，包括：
e
● Legacy
● UEFI
BootSourceOverrideTarg 数组 Redfish定义的启动设备，
et@Redfish.AllowableVal 包括：
ues
● None
● Pxe
● Floppy
● Cd
● Hdd
● BiosSetup
TrustedModules 指定系统资源的可信模块
说明
iBMC 3.49以前版本为对象类型
iBMC 3.49及以后版本修正为数组类型
FirmwareVersion 字符串 可信模块的固件版本
InterfaceType 字符串 可信模块的接口类型，包
括：
● TPM1_2
● TPM2_0
● TCM1_0
Status 对象 可信模块的健康状态
Oem.Huawei.ProtocolTyp 字符串 可信模块的协议类型
e
Oem.Huawei.ProtocolVer 字符串 可信模块的协议版本
sion
Oem.Huawei.Manufactur 字符串 可信模块的厂商
er
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 382

<!-- PDF 第 392 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Oem.Huawei.SelfTestRes 字符串 可信模块的自检结果，通
ult 过自检为OK，未通过自检
为Critical
BiosVersion 字符串 指定系统资源的BIOS版本
ProcessorSummary 指定系统资源的CPU信息
Count 数字 CPU个数
Model 字符串 CPU型号
Status 对象 CPU健康状态
MemorySummary 指定系统资源的内存信息
TotalSystemMemoryGiB 数字 系统总内存容量，单位为
GB
Status 对象 内存健康状态
Processors 对象 处理器资源节点的访问路
径
Memory 对象 内存资源节点的访问路径
EthernetInterfaces 对象 主机网卡资源节点的访问
路径
Storage 对象 存储资源节点的访问路径
NetworkInterfaces 对象 网络接口资源节点的访问
路径
LogServices 对象 日志服务资源节点的访问
路径
PCIeDevices 对象 PCIe设备资源节点的访问
路径
PCIeFunctions 对象 PCIe功能资源节点的访问
路径
Bios 对象 Bios资源节点的访问路径
（只有V5服务器存在）
Links 指系统资源的资源链接
Chassis 对象数组 机箱资源节点的访问路径
Managers 对象数组 管理资源资源节点的访问
路径
Oem.Huawei 自定义属性信息
HealthSummary 系统健康状态总览
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 383

<!-- PDF 第 393 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CriticalAlarmCount 数字 当前系统中致命告警的数
量
MajorAlarmCount 数字 当前系统中严重告警的数
量
MinorAlarmCount 数字 当前系统中轻微告警的数
量
OSVersion 字符串 操作系统版本
KernalVersion 字符串 内核版本
HostnameSyncEnabled 布尔 iBMA上报Hostname同步
iBMC使能开关
MajorOSVersion 字符串 操作系统主版本
MinorOSVersion 字符串 操作系统次版本
MajorPatchVersion 字符串 操作系统补丁主版本
MinorPatchVersion 字符串 操作系统补丁次版本
DomainName 字符串 域名称
HostDescription 字符串 计算机描述
iBMAService 字符串 iBMA服务
iBMARunningStatus 字符串 iBMA运行状态
iBMADriver 字符串 iBMA驱动版本
SmsEnabled 布尔 iBMA相关信息显示使能
CPUUsagePercent 数字 CPU占用率
说明
● 服务器OS侧在安装iBMA
2.0并完全启动后，CPU
占用率数据从iBMA 2.0
获取，与OS侧统计的
CPU占用率一致。
● 服务器OS侧未安装iBMA
2.0或iBMA 2.0未完全启
动时，CPU占用率数据从
Intel ME（Management
Engine）获取，是由
CPU内部模块计算出的所
有核的每秒计算利用
率。
SystemMemoryBuffersGi 数字 系统内存缓冲区大小（在
B 服务器OS侧安装iBMA 2.0
并完全启动后有效）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 384

<!-- PDF 第 394 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SystemMemoryCachedGi 数字 系统内存缓存区大小（在
B 服务器OS侧安装iBMA 2.0
并完全启动后有效）
SystemMemoryFreeGiB 数字 系统剩余内存大小（在服
务器OS侧安装iBMA 2.0并
完全启动后有效）
SystemSerialNumber 字符串 指定系统资源的设备序列
号
MemoryUsagePercent 数字 内存占用率
说明
● 服务器OS侧在安装iBMA
2.0并完全启动后，内存
占用率数据从iBMA 2.0
获取，与OS侧统计的内
存占用率一致。
● 服务器OS侧未安装iBMA
2.0或iBMA 2.0未完全启
动时，内存占用率数据
从Intel ME
（Management
Engine）获取，表示内
存带宽占用率，与OS侧
统计的内存容量占用率
不同。
NetBandwidthThresholdP 数字 网络带宽占用率门限
ercent
LocalKvmEnabled 布尔 本地Kvm使能
PartitionLists 磁盘分区列表
PartitionName 字符串 分区名称
UsagePercent 数字 分区使用率
UsedCapacityGB 数字 分区使用容量
TotalCapacityGB 数字 分区总容量
CPUThresholdPercent 数字 CPU使用率告警门限
MemoryThresholdPercen 数字 内存使用率告警门限
t
HardDiskThresholdPerce 数字 磁盘使用率告警门限
nt
CPUPowerAdjustment 对象 CPU节能设置
CPUPLimit 数字 CPU最高工作频率支持的
范围，值为null时不支持
设置CPU的最高工作频率
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 385

<!-- PDF 第 395 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CPUTLimit 数字 CPU空闲工作时间支持的
范围，值为null时不支持
设置CPU的空闲工作时间
CPUPState 数字 CPU的最高工作频率，取
值在0到CPUPLimit之间。
设置为0时，CPU最高频率
为当前支持的最大值，设
置为1,2,3时，CPU最高频
率依次递减，功耗和性能
也随之递减。
CPUTState 数字 CPU的空闲工作时间，取
值在0到CPUTLimit之间。
设置为0时，CPU工作时间
占空比为当前支持的最大
值，设置为1,2,3时，CPU
工作时间占空比依次递
减，功耗和性能也随之递
减
SafePowerOffTimeoutEn 布尔 下电时限使能开关
abled
SafePowerOffTimoutSec 数字 安全下电超时时间
onds
SafePowerOffDefaultTim 数字 默认安全下电超时时间
eoutSeconds
SafePowerOffMaxTimeo 数字 安全下电超时时间上限
utSeconds
SafePowerOffMinTimeou 数字 安全下电超时时间下限
tSeconds
PanelPowerButtonEnable 布尔 面板电源按钮使能
d
PowerOnStrategy 字符串 通电开机策略，包括
● TurnOn：保持上电
● RestorePreviousState
：与之前保持一致
● StayOff：保持下电
● TurnOnRO：保持上电
且不可设置
LeakDetectionSupport 布尔 是否支持漏液检测
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 386

<!-- PDF 第 396 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
LeakStrategy 字符串 液冷服务器漏液后电源控
制策略，包括
● ManualPowerOff：漏
液后需要手动下电
● AutoPowerOff：漏液
后自动下电
PowerRestoreDelayMode 字符串 上电延迟模式，包括
● DefaultDelay：默认延
迟模式
● HalfDelay：二分延迟
模式
● FixedDelay：固定延迟
模式
● RandomDelay：随机
延迟模式
PowerRestoreDelaySecon 数字 延迟上电的时间，单位
ds 秒，保留一位有效小数
WakeOnLANStatus 布尔 网络唤醒功能是否开启
SlotWidth 数字 位宽，只有OSCA前插板
有值，包括：
● 65537：半宽的值
● 16843009：全宽的值
● 50529027：双胞胎的
值
ProductAlias 字符串 产品名称别名，支持的字
符串长度0-64
ProductName 字符串 产品名称，支持的字符串
长度0-48
ProductVersion 字符串 产品版本，包括：
● V2：V2服务器
● V3：V3服务器
● V5：V5服务器
DeviceOwnerID 字符串 设备ownerID
DeviceSlotID 字符串 设备slotID
EnclosureSN 字符串 机框序列号
StorageConfigReady 数字 Raid卡带外可配置：
● 1：是
● 0：否
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 387

<!-- PDF 第 397 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BootupSequence 数组 系统启动顺序，Hdd，
Cd，Pxe，Others四个值
的任意序列
说明
只支持V3产品，V5及后续产
品请使用/Systems/
system_id/Bios/Settings接
口
SwitchIpInfo 交换平面
Base Base平面信息
Address 字符串 Base平面的IP地址，
0.0.0.0表示清空
SubnetMask 字符串 Base平面的子网掩码，
0.0.0.0表示清空
Gateway 字符串 Base平面的网关地址，
0.0.0.0表示清空
IPv6Addresses Base平面IPv6信息
Address 字符串 Base平面的IPv6地址
PrefixLength 数字 Base平面的IPv6前缀
IPv6Routes Base平面IPv6路由信息
Address 字符串 Base平面的IPv6地址
PrefixLength 数字 Base平面的IPv6前缀
Gateway 字符串 Base平面的IPv6网关
Fabric Fabric平面信息
Address 字符串 Fabric平面的IP地址，
0.0.0.0表示清空
SubnetMask 字符串 Fabric平面的子网掩码，
0.0.0.0表示清空
Gateway 字符串 Fabric平面的网关地址，
0.0.0.0表示清空
FC FC平面信息
Address 字符串 FC平面的IP地址，0.0.0.0
表示清空
SubnetMask 字符串 FC平面的子网掩码，
0.0.0.0表示清空
Gateway 字符串 FC平面的网关地址，
0.0.0.0表示清空
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 388

<!-- PDF 第 398 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
IPv6Addresses Base平面IPv6信息
Address 字符串 Base平面的IPv6地址
PrefixLength 数字 Base平面的IPv6前缀
IPv6Routes Base平面IPv6路由信息
Address 字符串 Base平面的IPv6地址
PrefixLength 数字 Base平面的IPv6前缀
Gateway 字符串 Base平面的IPv6网关
SwitchInfo 交换平面信息汇总
Base Base平面信息
Version 字符串 Base平面的版本信息
StackingStatus 字符串 Base平面的堆叠状态
● None：非堆叠
● Master：堆叠主
● Standby：堆叠备
● Slave：堆叠从
Fabric Fabric平面信息
Version 字符串 Fabric平面的版本信息
StackingStatus 字符串 Fabric平面的堆叠状态
● None：非堆叠
● Master：堆叠主
● Standby：堆叠备
● Slave：堆叠从
PresentFrus 在位的Fru信息
FruType 字符串 ● OS
● Base
● Fabric
● FC
PowerState 字符串 ● On
● Off
● PoweringOn
● PoweringOff
PchModel 字符串 PCH型号
StorageSummary 指定系统资源的存储控制器信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 389

<!-- PDF 第 399 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Count 数字 存储控制器的个数
Status 对象 存储控制器的健康状态
LogicalDriveSummary 指定系统资源的逻辑盘信息
Count 数字 逻辑盘个数
Status 对象 逻辑盘的健康状态
StorageSubsystemSumm 指定系统资源的存储子系统信息
ary
Status 对象 存储子系统的健康状态
StorageViewsSummary 存储视图信息总览
RaidControllers Raid控制器列表
Name 字符串 Raid控制器名称
Link 对象 Raid控制器资源的链接
@odata.id 字符串 Raid控制器资源的链接路
径
VolumeSupported 布尔 Raid控制器是否支持组逻
辑盘
Volumes 逻辑盘列表
Name 字符串 逻辑盘名称
Link 对象 逻辑盘资源的链接
@odata.id 字符串 逻辑盘资源的链接路径
Spans Span列表
Name 字符串 Span名称
Link 对象 Span资源的链接
@odata.id 字符串 Span资源的链接路径
Drives 物理盘列表
Name 字符串 物理盘名称
CryptoEraseSupported 布尔 指定驱动器是否支持加密
盘数据擦除
Link 对象 物理盘资源的链接
@odata.id 字符串 物理盘资源的链接路径
HotSpare 热备盘信息
Name 字符串 热备盘名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 390

<!-- PDF 第 400 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Link 对象 热备盘资源的链接
@odata.id 字符串 热备盘资源的链接路径
BootModeIpmiSWDisplay 布尔 Web是否显示IPMI设置启
Enabled 动模式可切换使能开关
BootModeConfigOverIp 布尔 IPMI设置启动模式可切换
miEnabled 使能
BSasCtrlSdkVersion 字符串 B厂商SAS控制器SDK包的
版本号，形如“X.Y.Z”：
● X：大版本号。1表示
V3系列，2表示V5系
列，3表示V6系列
● Y：次版本号，表征版
本兼容性相关变更
● Z：修订号，表征问题
修复/特性增强相关变
更
EnergySavingEnabled 布尔 智能节能功能使能
BiosDynamicParamConfi 对象 BIOS动态参数配置信息
g
DEMTEnabled 布尔 BIOS DEMT模式使能
说明
此属性为实时生效信息，与
Bios资源内PowerSaving属
性值可能不同。
InfiniBandInterfaces 对象 IB资源节点的访问路径
NetworkBondings 对象 Bond资源节点的访问路径
NetworkBridge 对象 网络桥接资源节点的访问
路径
ProcessorView 对象 批量查询CPU资源节点的
访问路径
MemoryView 对象 批量查询内存资源节点的
访问路径
DigitalWarranty 对象 电子保单资源节点的访问
路径
ProcessorsHistoryUsageR 对象 CPU历史占用率资源节点
ate 的访问路径
MemoryHistoryUsageRat 对象 内存历史占用率资源节点
e 的访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 391

<!-- PDF 第 401 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
NetworkHistoryUsageRat 对象 网络带宽历史占用率资源
e 节点的访问路径
Actions Redfish允许的指定系统资源可执行操作
#ComputerSystem.Reset 对象 OS重启操作
target 字符串 重启操作属性的访问路径
ResetType@Redfish.Allo 数组 Redfish允许的OS重启操
wableValues 作，包括：
● On
● ForceOff
● GracefulShutdown
● ForceRestart
● Nmi
● ForcePowerCycle
Oem Huawei 华为定义的指定系统资源可执行操作
ComputerSystem.FruCon 对象 FRU重启操作
trol
target 字符串 重启操作属性的访问路径
FruControlType 数组 华为定义的FRU重启操
作，包括：
● On
● GracefulShutdown
● ForceRestart
● Nmi
● ForcePowerCycle
ComputerSystem.ClearN 对象 清空网卡历史带宽占用率
etworkHistoryUsageRate 操作
target 字符串 清空网卡历史带宽占用率
的访问路径
BWUWaveTitle 字符串 网卡标识
ComputerSystem.AddSwi 对象 增加交换板Base/Fabric平
Ipv6Addr 面的IPv6地址操作
target 字符串 增加交换板Base/Fabric平
面的IPv6地址的访问路径
ComputerSystem.DelSwiI 对象 删除交换板Base/Fabric平
pv6Addr 面的IPv6地址操作
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 392

<!-- PDF 第 402 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
target 字符串 删除交换板Base/Fabric平
面的IPv6地址的访问路径
ComputerSystem.AddSwi 对象 增加交换板Base/Fabric平
Ipv6Route 面的IPv6路由操作
target 字符串 增加交换板Base/Fabric平
面的IPv6路由的访问路径
ComputerSystem.AddSwi 对象 删除交换板Base/Fabric平
Ipv6Route 面的IPv6路由操作
target 字符串 删除交换板Base/Fabric平
面的IPv6路由的访问路径
### 3.3.3 修改指定系统资源属性
命令功能
修改指定系统资源属性。
注：修改BIOS配置信息时，无需系统重启即可实时生效，系统重启后修改失效。BIOS
配置信息修改受License控制。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Systems/system_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"UUID": uuid_value,
"HostName": hostname_value,
"AssetTag": tag ,
"Boot": {
"BootSourceOverrideEnabled": state,
"BootSourceOverrideTarget": target ,
"BootSourceOverrideMode": Legacy
},
"Oem": {
"Huawei": {
"HostnameSyncEnabled": hostname_enabled,
"CPUThresholdPercent": number,
"MemoryThresholdPercent": number,
"WakeOnLANStatus": wol_status,
"HardDiskThresholdPercent": number,
"CPUPowerAdjustment": {
"CPUPState": pstate,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 393

<!-- PDF 第 403 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"CPUTState": tstate
},
"SafePowerOffTimeoutEnabled": enabled_value,
"SafePowerOffTimoutSeconds": Seconds,
"PowerOnStrategy": Strategy,
"LeakStrategy": power_control,
"PowerRestoreDelayMode": Delay_mode，
"PowerRestoreDelaySeconds": Delay_seconds
"BootupSequence": [
"Hdd",
"Pxe",
"Cd",
"Others"
],
"ProductAlias": AliasName，
"SwitchIpInfo": {
"Base": {
"Address": IP,
"SubnetMask": IP,
"Gateway": IP
},
"Fabric": {
"Address": IP,
"SubnetMask": IP,
"Gateway": IP
},
"FC": {
"Address": IP,
"SubnetMask": IP,
"Gateway": IP
}
},
"BootModeConfigOverIpmiEnabled": BootModeConfigOverIpmiEnabled_value；
"EnergySavingEnabled": EnergySavingEnabled_value,
"BiosDynamicParamConfig": {
"DEMTEnabled": DEMTEnabled_value
}
}
}
}
参数说明
表3-160 修改指定系统资源属性参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 394

<!-- PDF 第 404 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
uuid_value UUID ● 格式满足正则表达式：
^[0-9A-F]{8}-[0-9A-F]
{4}-[0-9A-F]{4}-
[0-9A-F]{4}-[0-9A-F]
{12}$
● 00000000-0000-0000-
0000-000000000000
代表恢复UUID为默认
值
● 单板AC掉电后自动恢
复为默认值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 395

<!-- PDF 第 405 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
hostname_value HostName 字符串
tag 自定义的资产标签 null，或1~48个字节的字
符串
number 使用率的百分比值 数字0-100
enabled_value 下电时限使能开关 布尔
wol_status 网络唤醒使能 布尔
enabled_value 下电时限使能开关 布尔
Seconds 安全下电超时时间 数字
Strategy 通电策略 ● TurnOn：保持上电
● RestorePreviousState
：与之前保持一致
● StayOff：保持下电
Delay_mode 上电延迟模式 ● DefaultDelay：默认延
迟模式
● HalfDelay：二分延迟
模式
● FixedDelay：固定延迟
模式
● RandomDelay：随机
延迟模式
Delay_seconds 延迟上电的时间（单位 数字，保留一位小数
秒）
AliasName 产品别名 字符串
IP IP地址 IPv4地址
BootModeConfigOverIp IPMI设置启动模式可切换 ● true
miEnabled_value 使能
● flase
pstate CPU工作频率 数字，必须在0到plimi之
间
说明
只有在OS启动后设置此状
态，才能生效。
tstate CPU空闲时间 数字，必须在0到tlimit之
间
说明
只有在OS启动后设置此状
态，才能生效。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 396

<!-- PDF 第 406 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
hostname_enabled iBMA上报Hostname同步 ● true
iBMC使能开关
● false
EnergySavingEnabled_val 智能节能功能使能 ● true
ue
● false
DEMTEnabled_value BIOS DEMT模式使能 ● true
● false
说明
此属性为实时生效信息，与
Bios资源内PowerSaving属
性值可能不同。
power_control 液冷服务器漏液后电源控 ● ManualPowerOff：漏
制策略 液后需要手动下电
● AutoPowerOff：漏液
后自动下电
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Systems/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"AssetTag": "my test"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/$entity",
"@odata.id": "/redfish/v1/Systems/1",
"@odata.type": "#ComputerSystem.v1_2_0.ComputerSystem",
"Id": "1",
"Name": "Computer System",
"AssetTag": "my test",
"Manufacturer": "Huawei",
"Model": null,
"SerialNumber": null,
"UUID": "421C1E9E-1DD2-11B2-986D-0018AC640A29",
"HostName": null,
"PartNumber": null,
"HostingRole": [
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 397

<!-- PDF 第 407 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"ApplicationServer"
],
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"PowerState": "On",
"Boot": {
"BootSourceOverrideTarget": "None",
"BootSourceOverrideEnabled": "Disabled",
"BootSourceOverrideMode": "Legacy",
"BootSourceOverrideTarget@Redfish.AllowableValues": [
"None",
"Pxe",
"Floppy",
"Cd",
"Hdd",
"BiosSetup"
]
},
"TrustedModules": [
{
"FirmwareVersion": "v1.0",
"InterfaceType": "TPM1_2",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"state": "Absent"
}
],
"Oem": {
"Huawei": {
"ProtocolType": null,
"ProtocolVersion": null,
"Manufacturer": null,
"SelfTestResult": null
}
}
},
"BiosVersion": "3.78",
"ProcessorSummary": {
"Count": 1,
"Model": "Central Processor",
"Status": {
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"HealthRollup": "OK"
}
},
"MemorySummary": {
"TotalSystemMemoryGiB": 8,
"Status": {
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 398

<!-- PDF 第 408 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"HealthRollup": "OK"
}
},
"Processors": {
"@odata.id": "/redfish/v1/Systems/1/Processors"
},
"Memory": {
"@odata.id": "/redfish/v1/Systems/1/Memory"
},
"EthernetInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/EthernetInterfaces"
},
"Storage": {
"@odata.id": "/redfish/v1/Systems/1/Storages"
},
"NetworkInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces"
},
"LogServices": {
"@odata.id": "/redfish/v1/Systems/1/LogServices"
},
"PCIeDevices": [],
"PCIeFunctions": [],
"Bios": null,
"Links": {
"Chassis": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
],
"Managers": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
},
"Oem": {
"Huawei": {
"HealthSummary": {
"CriticalAlarmCount": 0,
"MajorAlarmCount": 0,
"MinorAlarmCount": 0
},
"OSVersion": null,
"KernalVersion": null,
"HostnameSyncEnabled": true,
"MajorOSVersion": null,
"MinorOSVersion": null,
"MajorPatchVersion": null,
"MinorPatchVersion": null,
"DomainName": null,
"HostDescription": null,
"iBMAService": "1.50.085",
"iBMARunningStatus": "Running",
"iBMADriver": "0.2.7",
"SmsEnabled": true,
"NetBandwidthThresholdPercent": 100,
"LocalKvmEnabled": true,
"PartitionLists": [],
"CPUUsagePercent": 0,
"SystemMemoryBuffersGiB": 0.12,
"SystemMemoryCachedGiB": 0.47,
"SystemMemoryFreeGiB": 45.44,
"SystemSerialNumber": null,
"MemoryUsagePercent": 0,
"CPUThresholdPercent": 100,
"MemoryThresholdPercent": 100,
"HardDiskThresholdPercent": 100,
"CPUPowerAdjustment": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 399

<!-- PDF 第 409 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"CPUPLimit": 12,
"CPUTLimit": 14,
"CPUPState": 0,
"CPUTState": 0
},
"SafePowerOffTimeoutEnabled": true,
"SafePowerOffTimoutSeconds": 600,
"SafePowerOffDefaultTimeoutSeconds": 600,
"SafePowerOffMaxTimeoutSeconds": 6000,
"SafePowerOffMinTimeoutSeconds": 10,
"PanelPowerButtonEnabled": false,
"PowerOnStrategy": "TurnOn",
"LeakDetectionSupport": true,
"LeakStrategy": "ManualPowerOff",
"PowerRestoreDelayMode": "DefaultDelay",
"PowerRestoreDelaySeconds": 0.0,
"WakeOnLANStatus": true,
"SlotWidth": null,
"ProductAlias": null,
"ProductName": "2288h v3",
"ProductVersion": "V3",
"DeviceOwnerID": null,
"DeviceSlotID": 0,
"EnclosureSN": null,
"StorageConfigReady": 0,
"BootupSequence": [
"Cd",
"Hdd",
"Pxe",
"Others"
],
"SwitchIpInfo": {
"Base": {
"Address": null,
"SubnetMask": null,
"Gateway": null,
"IPv6Addresses": [
{
"Address": null,
"PrefixLength": 0
}
],
"IPv6Routes": [
{
"Address": null,
"PrefixLength": 0,
"Gateway": null
}
]
},
"Fabric": {
"Address": null,
"SubnetMask": null,
"Gateway": null,
"IPv6Addresses": [
{
"Address": null,
"PrefixLength": 64
}
],
"IPv6Routes": [
"Address": null,
"PrefixLength": 0,
"Gateway": null
]
},
"FC": null
},
"SwitchInfo": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 400

<!-- PDF 第 410 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Base": {
"Version": null,
"StackingStatus": null,
},
"Fabric": {
"Version": null,
"StackingStatus": null,
}
},
"PresentFrus": [
{
"FruType": "OS",
"PowerState": "On"
}
],
"PchModel": null,
"StorageSummary": {
"Count": 0,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"LogicalDriveSummary": {
"Count": 0,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"StorageSubsystemSummary": {
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"StorageViewSummary": {
"RaidControllers": [
{
"Name": "RAID Card0",
"Link": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0"
},
"VolumeSupported": true,
"Volumes": [
{
"Name": "Logical Drive 0",
"Link": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
/LogicalDrive0"
},
"Spans": [
{
"Name": "Span0",
"Link": {
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes
/LogicalDrive0"
},
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
}
],
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 401

<!-- PDF 第 411 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"HotSpare": {
"Name": "HotSpare1",
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
},
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
}
],
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
}
],
"Drives": [
{
"Name": "Disk0",
"CryptoEraseSupported": false,
"Link": {
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
}
}
]
"BootModeIpmiSWDisplayEnabled": false,
"BootModeConfigOverIpmiEnabled": false,
"BSasCtrlSdkVersion": "2.1.0",
"EnergySavingEnabled": false,
"BiosDynamicParamConfig": {
"DEMTEnabled": null
},
"InfiniBandInterfaces": {
"@odata.id": "/redfish/v1/Systems/1/InfiniBandInterfaces"
},
"NetworkBondings": {
"@odata.id": "/redfish/v1/Systems/1/NetworkBondings"
},
"NetworkBridge": {
"@odata.id": "/redfish/v1/Systems/1/NetworkBridge"
},
"ProcessorView": {
"@odata.id": "/redfish/v1/Systems/1/ProcessorView"
},
"MemoryView": {
"@odata.id": "/redfish/v1/Systems/1/MemoryView"
},
"DigitalWarranty": {
"@odata.id": "/redfish/v1/Systems/1/DigitalWarranty"
},
"ProcessorsHistoryUsageRate": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 402

<!-- PDF 第 412 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Systems/1/ProcessorsHistoryUsageRate"
},
"MemoryHistoryUsageRate": {
"@odata.id": "/redfish/v1/Systems/1/MemoryHistoryUsageRate"
},
"NetworkHistoryUsageRate": {
"@odata.id": "/redfish/v1/Systems/1/NetworkHistoryUsageRate"
}
}
},
"Actions": {
"#ComputerSystem.Reset": {
"target": "/redfish/v1/Systems/1/Actions/ComputerSystem.Reset",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/ResetActionInfo"
},
"Oem": {
"Huawei": {
"#ComputerSystem.FruControl": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.FruControl",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/FruControlActionInfo"
},
"#ComputerSystem.ClearNetworkHistoryUsageRate": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/
ComputerSystem.ClearNetworkHistoryUsageRate",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/ClearNetworkHistoryUsageRateActionInfo"
},
"#ComputerSystem.AddSwiIpv6Addr": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.AddSwiIpv6Addr",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/AddSwiIpv6AddrActionInfo"
},
"#ComputerSystem.DelSwiIpv6Addr": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.DelSwiIpv6Addr",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/DelSwiIpv6AddrActionInfo"
},
"#ComputerSystem.AddSwiIpv6Route": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.AddSwiIpv6Route",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/AddSwiIpv6RouteActionInfo"
},
"#ComputerSystem.DelSwiIpv6Route": {
"target": "/redfish/v1/Systems/1/Actions/Oem/Huawei/ComputerSystem.DelSwiIpv6Route",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/DelSwiIpv6RouteActionInfo"
}
}
}
}
}
响应码：200
输出说明
表3-161 指定系统资源信息
字段 类型 说明
@odata.context 字符串 指定系统资源模型的
OData描述信息
@odata.id 字符串 指定系统资源的访问路径
@odata.type 字符串 指定系统资源的类型
Id 字符串 指定系统资源的ID
Name 字符串 指定系统资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 403

<!-- PDF 第 413 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AssetTag 字符串 指定系统资源的资产标签
Manufacturer 字符串 指定系统资源的制造商
Model 字符串 指定系统资源的型号
SerialNumber 字符串 指定系统资源的序列号
UUID 字符串 指定系统资源的全球唯一
标识
HostName 字符串 指定系统资源的主机名
PartNumber 字符串 指定系统资源的部件号
HostingRole 对象 指定系统资源的主机角
色，包括：
● ApplicationServer
● Switch
● StorageServer
Status 对象 指定系统资源的状态，包
括：
● Health：系统资源健康
状态
● State：系统资源使能
状态
● Severity：系统资源的
自定义健康状态
PowerState 字符串 指定系统资源的上电状
态，包括：
● On
● Off
Boot 指定系统资源的启动参数
BootSourceOverrideTarg 字符串 系统的当前启动设备
et
BootSourceOverrideEnab 字符串 系统启动参数的使能状
led 态，包括：
● Disabled：不生效
● Once：仅生效一次，
即下次重启时生效
● Continuous：永久有效
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 404

<!-- PDF 第 414 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BootSourceOverrideMod 字符串 系统启动模式，包括：
e
● Legacy
● UEFI
BootSourceOverrideTarg 数组 Redfish定义的启动设备，
et@Redfish.AllowableVal 包括：
ues
● None
● Pxe
● Floppy
● Cd
● Hdd
● BiosSetup
TrustedModules 指定系统资源的可信模块
说明
iBMC 3.49以前版本为对象类型
iBMC 3.49及以后版本修正为数组类型
FirmwareVersion 字符串 可信模块的固件版本
InterfaceType 字符串 可信模块的接口类型，包
括：
● TPM1_2
● TPM2_0
● TCM1_0
Status 对象 可信模块的健康状态
Oem.Huawei.ProtocolTyp 字符串 可信模块的协议类型
e
Oem.Huawei.ProtocolVer 字符串 可信模块的协议版本
sion
Oem.Huawei.Manufactur 字符串 可信模块的厂商
er
Oem.Huawei.SelfTestRes 字符串 可信模块的自检结果，通
ult 过自检为OK，未通过自检
为Critical
BiosVersion 字符串 指定系统资源的BIOS版本
ProcessorSummary 指定系统资源的CPU信息
Count 数字 CPU个数
Model 字符串 CPU型号
Status 对象 CPU健康状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 405

<!-- PDF 第 415 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MemorySummary 指定系统资源的内存信息
TotalSystemMemoryGiB 数字 系统总内存容量，单位为
GB。
Status 对象 内存健康状态
Processors 对象 处理器资源节点的访问路
径
Memory 对象 内存资源节点的访问路径
EthernetInterfaces 对象 主机网卡资源节点的访问
路径
Storage 对象 存储资源节点的访问路径
NetworkInterfaces 对象 网络接口资源节点的访问
路径
LogServices 对象 日志服务资源节点的访问
路径
PCIeDevices 对象 PCIe设备资源节点的访问
路径
PCIeFunctions 对象 PCIe功能资源节点的访问
路径
Bios 对象 Bios资源节点的访问路径
（只有V5服务器存在）
Links 指系统资源的资源链接
Chassis 对象数组 机箱资源节点的访问路径
Managers 对象数组 管理资源资源节点的访问
路径
Oem.Huawei 自定义属性信息
HealthSummary 系统健康状态总览
CriticalAlarmCount 数字 当前系统中致命告警的数
量
MajorAlarmCount 数字 当前系统中严重告警的数
量
MinorAlarmCount 数字 当前系统中轻微告警的数
量
OSVersion 字符串 操作系统版本
KernalVersion 字符串 内核版本
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 406

<!-- PDF 第 416 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
HostnameSyncEnabled 布尔 iBMA上报Hostname同步
iBMC使能开关
MajorOSVersion 字符串 操作系统主版本
MinorOSVersion 字符串 操作系统次版本
MajorPatchVersion 字符串 操作系统补丁主版本
MinorPatchVersion 字符串 操作系统补丁次版本
DomainName 字符串 域名称
HostDescription 字符串 计算机描述
iBMAService 字符串 iBMA服务
iBMARunningStatus 字符串 iBMA运行状态
iBMADriver 字符串 iBMA驱动版本
SmsEnabled 布尔 iBMA相关信息显示使能
CPUUsagePercent 数字 CPU占用率
说明
● 服务器OS侧在安装iBMA
2.0并完全启动后，CPU
占用率数据从iBMA 2.0
获取，与OS侧统计的
CPU占用率一致。
● 服务器OS侧未安装iBMA
2.0或iBMA 2.0未完全启
动时，CPU占用率数据从
Intel ME（Management
Engine）获取，是由
CPU内部模块计算出的所
有核的每秒计算利用
率。
SystemMemoryBuffersGi 数字 系统内存缓冲区大小（在
B 服务器OS侧安装iBMA 2.0
并完全启动后有效）
SystemMemoryCachedGi 数字 系统内存缓存区大小（在
B 服务器OS侧安装iBMA 2.0
并完全启动后有效）
SystemMemoryFreeGiB 数字 系统剩余内存大小（在服
务器OS侧安装iBMA 2.0并
完全启动后有效）
SystemSerialNumber 字符串 指定系统资源的设备序列
号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 407

<!-- PDF 第 417 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MemoryUsagePercent 数字 内存占用率
说明
● 服务器OS侧在安装iBMA
2.0并完全启动后，内存
占用率数据从iBMA 2.0
获取，与OS侧统计的内
存占用率一致。
● 服务器OS侧未安装iBMA
2.0或iBMA 2.0未完全启
动时，内存占用率数据
从Intel ME
（Management
Engine）获取，表示内
存带宽占用率，与OS侧
统计的内存容量占用率
不同。
LocalKvmEnabled 布尔 本地Kvm使能
PartitionLists 磁盘分区列表
PartitionName 字符串 分区名称
UsagePercent 数字 分区使用率
UsedCapacityGB 数字 分区使用容量
TotalCapacityGB 数字 分区总容量
CPUThresholdPercent 数字 CPU使用率告警门限
MemoryThresholdPercen 数字 内存使用率告警门限
t
HardDiskThresholdPerce 数字 磁盘使用率告警门限
nt
CPUPowerAdjustment 对象 CPU节能设置
CPUPLimit 数字 CPU最高工作频率支持的
范围，值为null时不支持
设置CPU的最高工作频率
CPUTLimit 数字 CPU空闲工作时间支持的
范围，值为null时不支持
设置CPU的空闲工作时间
CPUPState 数字 CPU的最高工作频率，取
值在0到CPUPLimit之间。
设置为0时，CPU最高频率
为当前支持的最大值，设
置为1,2,3时，CPU最高频
率依次递减，功耗和性能
也随之递减。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 408

<!-- PDF 第 418 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CPUTState 数字 CPU的空闲工作时间，取
值在0到CPUTLimit之间。
设置为0时，CPU工作时间
占空比为当前支持的最大
值，设置为1,2,3时，CPU
工作时间占空比依次递
减，功耗和性能也随之递
减
SafePowerOffTimeoutEn 布尔 下电时限使能开关
abled
SafePowerOffTimoutSec 数字 安全下电超时时间
onds
SafePowerOffDefaultTim 数字 默认安全下电超时时间
eoutSeconds
SafePowerOffMaxTimeo 数字 安全下电超时时间上限
utSeconds
SafePowerOffMinTimeou 数字 安全下电超时时间下限
tSeconds
PanelPowerButtonEnable 布尔 面板电源按钮使能
d
PowerOnStrategy 字符串 通电开机策略，包括
● TurnOn：保持上电
● RestorePreviousState
：与之前保持一致
● StayOff：保持下电
说明
查询获取该字段的值为
“TurnOnRO”时不可设
置。
LeakDetectionSupport 布尔 是否支持漏液检测
LeakStrategy 字符串 漏液后电源控制策略，包
括
● ManualPowerOff：漏
液后需要手动下电
● AutoPowerOff：漏液
后自动下电
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 409

<!-- PDF 第 419 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PowerRestoreDelayMode 字符串 上电延迟模式，包括
● DefaultDelay：默认延
迟模式
● HalfDelay：二分延迟
模式
● FixedDelay：固定延迟
模式
● RandomDelay：随机
延迟模式
PowerRestoreDelaySecon 数字 上电延迟的时间，单位
ds 秒，保留一位小数
WakeOnLANStatus 布尔 网络唤醒功能是否开启
SlotWidth 数字 位宽，只有OSCA前插板有
值，包括：
● 65537：半宽的值
● 16843009：全宽的值
● 50529027：双胞胎的
值
ProductAlias 字符串 产品名称别名，支持的字
符串长度0-64
ProductName 字符串 产品名称，支持的字符串
长度0-48
ProductVersion 字符串 产品版本，包括：
● V2：V2服务器
● V3：V3服务器
● V5：V5服务器
DeviceOwnerID 字符串 设备ownerID
DeviceSlotID 字符串 设备slotID
EnclosureSN 字符串 机框序列号
StorageConfigReady 数字 Raid卡带外可配置：
● 1：是
● 0：否
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 410

<!-- PDF 第 420 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BootupSequence 数组 系统启动顺序，Hdd，
Cd，Pxe，Others四个值
的任意序
说明
只支持V3产品，V5及后续产
品请使用/Systems/
system_id/Bios/Settings接
口
SwitchIpInfo 交换平面
Base Base平面信息
Address 字符串 Base平面的IP地址，
0.0.0.0表示清空
SubnetMask 字符串 Base平面的子网掩码，
0.0.0.0表示清空
Gateway 字符串 Base平面的网关地址，
0.0.0.0表示清空
IPv6Addresses Base平面IPv6信息
Address 字符串 Base平面的IPv6地址
PrefixLength 数字 Base平面的IPv6前缀
IPv6Routes Base平面IPv6路由信息
Address 字符串 Base平面的IPv6地址
PrefixLength 数字 Base平面的IPv6前缀
Gateway 字符串 Base平面的IPv6网关
Fabric Fabric平面信息
Address 字符串 Fabric平面的IP地址，
0.0.0.0表示清空
SubnetMask 字符串 Fabric平面的子网掩码，
0.0.0.0表示清空
Gateway 字符串 Fabric平面的网关地址，
0.0.0.0表示清空
IPv6Addresses Fabric平面IPv6信息
Address 字符串 Fabric平面的IPv6地址
PrefixLength 数字 Fabric平面的IPv6前缀
IPv6Routes Fabric平面IPv6路由信息
Address 字符串 Fabric平面的IPv6地址
PrefixLength 数字 Fabric平面的IPv6前缀
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 411

<!-- PDF 第 421 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Gateway 字符串 Fabric平面的IPv6网关
FC FC平面信息
Address 字符串 FC平面的IP地址，0.0.0.0
表示清空
SubnetMask 字符串 FC平面的子网掩码，
0.0.0.0表示清空
Gateway 字符串 FC平面的网关地址，
0.0.0.0表示清空
SwitchInfo 交换平面信息汇总
Base Base平面信息
Version 字符串 Base平面的版本信息
StackingStatus 字符串 Base平面的堆叠状态
● None：非堆叠
● Master：堆叠主
● Standby：堆叠备
● Slave：堆叠从
Fabric Fabric平面信息
Version 字符串 Fabric平面的版本信息
StackingStatus 字符串 Fabric平面的堆叠状态
● None：非堆叠
● Master：堆叠主
● Standby：堆叠备
● Slave：堆叠从
PresentFrus 在位的Fru信息
FruType 字符串 ● OS
● Base
● Fabric
● FC
PowerState 字符串 ● On
● Off
● PoweringOn
● PoweringOff
PchModel 字符串 PCH型号
StorageSummary 指定系统资源的存储控制器信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 412

<!-- PDF 第 422 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Count 数字 存储控制器个数
Status 对象 存储控制器的健康状态
LogicalDriveSummary 指定系统资源的逻辑盘信息
Count 数字 逻辑盘个数
Status 对象 逻辑盘的健康状态
StorageSubsystemSumm 指定系统资源的存储子系统信息
ary
Status 对象 存储子系统的健康状态
StorageViewsSummary 存储视图信息总览
RaidControllers Raid控制器列表
Name 字符串 Raid控制器名称
Link 对象 Raid控制器资源的链接
@odata.id 字符串 Raid控制器资源的链接路
径
VolumeSupported 布尔 Raid控制器是否支持组逻
辑盘
Volumes 逻辑盘列表
Name 字符串 逻辑盘名称
Link 对象 逻辑盘资源的链接
@odata.id 字符串 逻辑盘资源的链接路径
Spans Span列表
Name 字符串 Span名称
Link 对象 Span资源的链接
@odata.id 字符串 Span资源的链接路径
Drives 物理盘列表
Name 字符串 物理盘名称
CryptoEraseSupported 布尔 指定驱动器是否支持加密
盘数据擦除
Link 对象 物理盘资源的链接
@odata.id 字符串 物理盘资源的链接路径
HotSpare 热备盘信息
Name 字符串 热备盘名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 413

<!-- PDF 第 423 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Link 对象 热备盘资源的链接
@odata.id 字符串 热备盘资源的链接路径
BootModeIpmiSWDisplay 布尔 Web是否显示IPMI设置启
Enabled 动模式可切换使能开关
BootModeConfigOverIp 布尔 IPMI设置启动模式可切换
miEnabled 使能
BSasCtrlSdkVersion 字符串 B厂商SAS控制器SDK包的
版本号，形如“X.Y.Z”：
● X：大版本号。1表示
V3系列，2表示V5系
列，3表示V6系列
● Y：次版本号，表征版
本兼容性相关变更
● Z：修订号，表征问题
修复/特性增强相关变
更
EnergySavingEnabled 布尔 智能节能功能使能
BiosDynamicParamConfi 对象 BIOS动态参数配置信息
g
DEMTEnabled 布尔 BIOS DEMT模式使能
说明
此属性为实时生效信息，与
Bios资源内PowerSaving属
性值可能不同。
InfiniBandInterfaces 对象 IB资源节点的访问路径
NetworkBondings 对象 Bond资源节点的访问路径
NetworkBridge 对象 网络桥接资源节点的访问
路径
ProcessorView 对象 批量查询CPU资源节点的
访问路径
MemoryView 对象 批量查询内存资源节点的
访问路径
DigitalWarranty 对象 电子保单资源节点的访问
路径
ProcessorsHistoryUsageR 对象 CPU历史占用率资源节点
ate 的访问路径
MemoryHistoryUsageRat 对象 内存历史占用率资源节点
e 的访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 414

<!-- PDF 第 424 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
NetworkHistoryUsageRat 对象 网络带宽历史占用率资源
e 节点的访问路径
Actions 指定系统资源可执行的操作
#ComputerSystem.Reset 对象 OS重启操作
target 字符串 重启操作属性的访问路径
ResetType@Redfish.Allo 数组 Redfish允许的OS重启操
wableValues 作，包括：
● On
● ForceOff
● GracefulShutdown
● ForceRestart
● Nmi
● ForcePowerCycle
Oem Huawei 华为定义的指定系统资源可执行操作
ComputerSystem.FruCon 对象 FRU重启操作
trol
target 字符串 重启操作属性的访问路径
FruControlType 数组 华为定义的FRU重启操
作，包括：
● On
● GracefulShutdown
● ForceRestart
● Nmi
● ForcePowerCycle
ComputerSystem.ClearN 对象 清空网卡历史带宽占用率
etworkHistoryUsageRate 操作
target 字符串 清空网卡历史带宽占用率
的访问路径
BWUWaveTitle 字符串 网卡标识
ComputerSystem.AddSwi 对象 增加交换板Base/Fabric平
Ipv6Addr 面的IPv6地址操作
target 字符串 增加交换板Base/Fabric平
面的IPv6地址的访问路径
ComputerSystem.DelSwiI 对象 删除交换板Base/Fabric平
pv6Addr 面的IPv6地址操作
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 415

<!-- PDF 第 425 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
target 字符串 删除交换板Base/Fabric平
面的IPv6地址的访问路径
ComputerSystem.AddSwi 对象 增加交换板Base/Fabric平
Ipv6Route 面的IPv6路由操作
target 字符串 增加交换板Base/Fabric平
面的IPv6路由的访问路径
ComputerSystem.AddSwi 对象 删除交换板Base/Fabric平
Ipv6Route 面的IPv6路由操作
target 字符串 删除交换板Base/Fabric平
面的IPv6路由的访问路径
### 3.3.4 清空网卡历史带宽占用率
命令功能
清空网卡历史带宽占用率。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Systems/1/Actions/Oem/Huawei/
ComputerSystem.ClearNetworkHistoryUsageRate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"BWUWaveTitle": cardtag
}
参数说明
表3-162 清空网卡历史带宽占用率参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 416

<!-- PDF 第 426 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
cardtag 网卡标识 可通过/redfish/v1/
Systems/1/
NetworkHistoryUsageRat
e获取待清空的网卡标识
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Systems/1/Actions/Oem/Huawei/
ComputerSystem.ClearNetworkHistoryUsageRate
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 417

<!-- PDF 第 427 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"BWUWaveTitle": "LOM – LOM(2*10GE+2*GE)"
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
响应码：200
输出说明
表3-163 清空网卡历史带宽占用率信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 418

<!-- PDF 第 428 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.3.5 查询网络接口集合资源信息
命令功能
查询服务器当前网络接口集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/NetworkInterfaces
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-164 查询网络接口集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 419

<!-- PDF 第 429 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/NetworkInterfaces
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/NetworkInterfaces/$entity",
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces",
"@odata.type": "#NetworkInterfaceCollection.NetworkInterfaceCollection",
"Name": "Network Interface Collection",
"Members@odata.count": 3,
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces/mainboardNIC1"
},
{
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces/mainboardPCIeCard4"
},
{
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces/mainboardPCIeCard5"
}
]
}
响应码：200
输出说明
表3-165 网络接口集合资源信息
字段 类型 说明
@odata.context 字符串 网络接口集合资源模型的
OData描述信息
@odata.id 字符串 网络接口集合资源的访问
路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 420

<!-- PDF 第 430 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.type 字符串 网络接口集合资源的类型
Name 字符串 网络接口集合资源的名称
Members@odata.count 数字 当前网络接口资源数量
Members 网络接口资源列表
@odata.id 字符串 单个网络接口资源节点的
访问路径
### 3.3.6 查询网络接口资源信息
命令功能
查询服务器指定网络接口资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/NetworkInterfaces/
networkinterface_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-166 查询网络接口资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 421

<!-- PDF 第 431 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
networkinterface _id 网络接口资源的ID 属性Position和属性
DeviceLocator合并而成
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/NetworkInterfaces/mainboardNIC1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/NetworkInterfaces/Members/$entity",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 422

<!-- PDF 第 432 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces/mainboardNIC1",
"@odata.type": "#NetworkInterface.v1_0_0.NetworkInterface",
"Name": "mainboardNIC1",
"Id": "mainboardNIC1",
"NetworkPorts": {
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces/mainboardNIC1/NetworkPorts"
},
"Links": {
"NetworkAdapter": {
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mainboardNIC1"
}
}
}
响应码：200
输出说明
表3-167 网络接口资源信息
字段 类型 说明
@odata.context 字符串 网络接口资源模型的
OData描述信息
@odata.id 字符串 网络接口资源的访问路径
@odata.type 字符串 网络接口资源的类型
Name 字符串 网络接口资源的名称
NetworkPorts 对象 网络端口资源节点的访问
路径
Links 网络接口相关资源访问路径
NetworkAdapter 对象 网络适配器资源节点的访
问路径
### 3.3.7 查询网络端口集合资源信息
命令功能
查询服务器当前网络端口集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/NetworkInterfaces/
networkinterface_id/NetworkPorts
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 423

<!-- PDF 第 433 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-168 查询网络端口集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
networkinterface _id 网络接口资源的ID 属性Position和属性
DeviceLocator合并而成
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/NetworkInterfaces/mainboardNIC1/NetworkPorts
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 424

<!-- PDF 第 434 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/NetworkInterfaces/Members/
mainboardNIC1/NetworkPorts/$entity",
"@odata.id": "/redfish/v1/Systems/1/NetworkInterfaces/mainboardNIC1/NetworkPorts",
"@odata.type": "#NetworkPortCollection.NetworkPortCollection",
"Name": "Network Port Collection",
"Members@odata.count": 2,
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mainboardNIC1/NetworkPorts/1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters/mainboardNIC1/NetworkPorts/2"
}
]
}
响应码：200
输出说明
表3-169 网络端口资源信息
字段 类型 说明
@odata.context 字符串 网络端口资源模型的
OData描述信息
@odata.id 字符串 网络端口资源的访问路径
@odata.type 字符串 网络端口资源的类型
Name 字符串 网络端口资源的名称
Members@odata.count 数字 当前网络端口资源数量
Members 网络端口资源列表
@odata.id 字符串 单个网络端口资源节点的
访问路径
### 3.3.8 查询日志服务集合资源信息
命令功能
查询服务器当前日志服务集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 425

<!-- PDF 第 435 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-170 查询日志服务集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/LogServices
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 426

<!-- PDF 第 436 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/LogServices/$entity",
"@odata.id": "/redfish/v1/Systems/1/LogServices",
"@odata.type": "#LogServiceCollection.LogServiceCollection",
"Name": "LogService Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1"
}
]
}
响应码：200
输出说明
表3-171 日志服务集合资源信息
字段 类型 说明
@odata.context 字符串 日志服务集合资源模型的
OData描述信息
@odata.id 字符串 日志服务集合资源的访问
路径
@odata.type 字符串 日志服务集合资源的类型
Name 字符串 日志服务集合资源的名称
Members@odata.count 数字 当前日志服务资源数量
Members 日志服务资源列表
@odata.id 字符串 单个日志服务资源节点的
访问路径
### 3.3.9 查询指定日志服务资源信息
命令功能
查询服务器当前日志服务资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/logservices_id
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 427

<!-- PDF 第 437 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-172 查询指定日志服务资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
logservices_id 日志服务资源的ID 样例：Log1
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/LogServices/Log1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 428

<!-- PDF 第 438 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/LogServices/Members/$entity",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1",
"@odata.type": "#LogService.v1_0_3.LogService",
"Id": "Log1",
"Name": "System Service Log",
"MaxNumberOfRecords": 2000,
"OverWritePolicy": "WrapsWhenFull",
"DateTime": "2017-05-09T07:56:34+00:00",
"DateTimeLocalOffset": "GMT",
"ServiceEnabled": true,
"Oem": {
"Huawei": {
"HealthEvent": [
{
"EventType": "Alert",
"EntryType": "Event",
"EventSubject": "Disk5",
"Created": "2017-05-08T05:00:41+00:00",
"Severity": "Warning",
"Level": "Minor",
"Message": "The disk (Disk5) failure.",
"HandlingSuggestion": null,
"EventId": "0x02000007",
"MessageId": "iBMCEvents.2.0.DiskExpInfo",
"MessageArgs": [
"Disk5"
]
},
{
"EventType": "Alert",
"EntryType": "Event",
"EventSubject": "Disk7",
"Created": "2017-05-09T04:54:01+00:00",
"Severity": "Warning",
"Level": "Minor",
"Message": "The disk (Disk7) failure.",
"HandlingSuggestion": null,
"EventId": "0x02000007",
"MessageId": "iBMCEvents.2.0.DiskExpInfo",
"MessageArgs": [
"Disk7"
]
},
{
"EventType": "Alert",
"EntryType": "Event",
"EventSubject": "cable",
"Created": "2017-04-24T02:19:52+00:00",
"Severity": "Warning",
"Level": "Minor",
"Message": "The SAS or PCIe cable to disk backplane is incorrectly connected.",
"HandlingSuggestion": null,
"EventId": "0x28000001",
"MessageId": "iBMCEvents.2.0.SasConnectErrInfo",
"MessageArgs": []
}
],
"ObjectTypeList": [
{
"ObjectTypeId": 39,
"ObjectTypeLabel": "PCH"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 429

<!-- PDF 第 439 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
{
"ObjectTypeId": 16,
"ObjectTypeLabel": "Mainboard"
},
{
"ObjectTypeId": 3,
"ObjectTypeLabel": "PSU"
},
{
"ObjectTypeId": 0,
"ObjectTypeLabel": "CPU"
},
{
"ObjectTypeId": 1,
"ObjectTypeLabel": "Memory"
},
{
"ObjectTypeId": 4,
"ObjectTypeLabel": "Fan"
},
{
"ObjectTypeId": 18,
"ObjectTypeLabel": "Chassis"
},
{
"ObjectTypeId": 44,
"ObjectTypeLabel": "System"
},
{
"ObjectTypeId": 26,
"ObjectTypeLabel": "BMC"
},
{
"ObjectTypeId": 49,
"ObjectTypeLabel": "Button"
},
{
"ObjectTypeId": 17,
"ObjectTypeLabel": "LCD"
},
{
"ObjectTypeId": 40,
"ObjectTypeLabel": "Cable"
},
{
"ObjectTypeId": 5,
"ObjectTypeLabel": "Disk Backplane"
},
{
"ObjectTypeId": 6,
"ObjectTypeLabel": "RAID Card"
},
{
"ObjectTypeId": 15,
"ObjectTypeLabel": "PCIe Riser"
},
{
"ObjectTypeId": 2,
"ObjectTypeLabel": "Disk"
},
{
"ObjectTypeId": 73,
"ObjectTypeLabel": "BMA"
},
{
"ObjectTypeId": 13,
"ObjectTypeLabel": "NIC"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 430

<!-- PDF 第 440 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"ObjectTypeId": 41,
"ObjectTypeLabel": "Port"
}
]
}
},
"Actions": {
"#LogService.ClearLog": {
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/LogService.ClearLog",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/LogServices/Log1/ClearLogActionInfo"
}
},
"Oem": {
"Huawei": {
"#LogService.CollectSel": {
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/Oem/Huawei/LogService.CollectSel",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/LogServices/Log1/CollectSelActionInfo"
},
"#LogService.QuerySelLogEntries": {
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/Oem/Huawei/
LogService.QuerySelLogEntries",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/LogServices/Log1/QuerySelLogEntriesActionInfo"
}
}
},
"Entries": {
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries"
}
}
响应码：200
输出说明
表3-173 指定日志服务资源信息
字段 类型 说明
@odata.context 字符串 指定日志服务资源模型的
OData描述信息
@odata.id 字符串 指定日志服务资源的访问
路径
@odata.type 字符串 指定日志服务资源的类型
Id 字符串 指定日志服务资源的ID
Name 字符串 指定日志服务资源的名称
MaxNumberOfRecords 数字 指定日志服务资源的最大
可记录日志条数
OverWritePolicy 字符串 指定日志服务资源的覆盖
策略
● Unknown
● WrapsWhenFull
● NeverOverWrites
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 431

<!-- PDF 第 441 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
DateTime 字符串 指定日志服务资源的系统
时间
DateTimeLocalOffset 字符串 指定日志服务资源的时区
ServiceEnabled 布尔 指定日志服务资源的启用
状态
● true
● false
Oem.Huawei 对象
HealthEvent 数组
EventType 字符串 事件类型
● StatusChange
● ResourceUpdated
● ResourceAdded
● ResourceRemoved
● Alert
EntryType 字符串 日志类型
● Event
● SEL
● Oem
EventSubject 字符串 事件源标识
Created 字符串 创建时间
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Level 字符串 自定义严重性级别
● Informational
● Minor
● Major
● Critical
Message 字符串 日志描述
HandlingSuggestion 字符串 告警处理建议，@#AB;符
号用于标示换行符
EventId 字符串 事件码
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 432

<!-- PDF 第 442 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageId 字符串 消息ID
MessageArgs 数组 消息参数
ObjectTypeList 数组 主体类型列表
ObjectTypeId 数字 主体类型id
ObjectTypeLabel 字符串 主体类型名称
Actions Redfish允许的指定服务资源可执行操作
#LogService.ClearLog 对象 清空日志操作
target 字符串 Action操作路径
@Redfish.ActionInfo 字符串 Action操作信息查询路径
Oem Huawei 华为定义的指定日志资源可执行操作
#LogService.CollectSel 对象 SEL日志收集
#LogService.QuerySelLog 对象 查询SEL日志操作
Entries
Entries 对象 日志集合资源的访问路径
### 3.3.10 修改指定日志服务资源属性
命令功能
修改服务器指定日志服务资源的属性。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/LogService_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"DateTimeLocalOffset": offset
}
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 433

<!-- PDF 第 443 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-174 修改指定日志服务资源属性参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
logService_id 日志服务资源的ID 示例：Log1
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 434

<!-- PDF 第 444 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
offset 日志服务资源的时区 ● 时间偏移
格式：+hh:mm或-hh:mm
取值范围：-12:00～
+14:00
示例：+08:59
● 时区名称
示例：Asia/
Shanghai，America/
New_York
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Systems/1/LogServices/Log1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"DateTimeLocalOffset": "+01:00"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/LogServices/Members/$entity",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1",
"@odata.type": "#LogService.v1_0_3.LogService",
"Id": "Log1",
"Name": "System Service Log",
"MaxNumberOfRecords": 2000,
"OverWritePolicy": "WrapsWhenFull",
"DateTime": "2017-05-11T10:14:35+01:00",
"DateTimeLocalOffset": "GMT+01:00",
"ServiceEnabled": true,
"Oem": {
"Huawei": {
"HealthEvent": [
{
"EventType": "Alert",
"EntryType": "Event",
"EventSubject": "Disk5",
"Created": "2017-05-11T10:13:19+01:00",
"Severity": "Warning",
"Level": "Minor",
"Message": "The disk (Disk5) failure.",
"HandlingSuggestion": null,
"EventId": "0x02000007",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 435

<!-- PDF 第 445 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MessageId": "iBMCEvents.2.0.DiskExpInfo",
"MessageArgs": [
"Disk5"
]
},
{
"EventType": "Alert",
"EntryType": "Event",
"EventSubject": "cable",
"Created": "2017-05-11T08:26:44+01:00",
"Severity": "Warning",
"Level": "Minor",
"Message": "The SAS or PCIe cable to disk backplane is incorrectly connected.",
"HandlingSuggestion": null,
"EventId": "0x28000001",
"MessageId": "iBMCEvents.2.0.SasConnectErrInfo",
"MessageArgs": []
}
],
"ObjectTypeList": [
{
"ObjectTypeId": 39,
"ObjectTypeLabel": "PCH"
},
{
"ObjectTypeId": 16,
"ObjectTypeLabel": "Mainboard"
},
{
"ObjectTypeId": 3,
"ObjectTypeLabel": "PSU"
},
{
"ObjectTypeId": 0,
"ObjectTypeLabel": "CPU"
},
{
"ObjectTypeId": 1,
"ObjectTypeLabel": "Memory"
},
{
"ObjectTypeId": 4,
"ObjectTypeLabel": "Fan"
},
{
"ObjectTypeId": 18,
"ObjectTypeLabel": "Chassis"
},
{
"ObjectTypeId": 44,
"ObjectTypeLabel": "System"
},
{
"ObjectTypeId": 26,
"ObjectTypeLabel": "BMC"
},
{
"ObjectTypeId": 49,
"ObjectTypeLabel": "Button"
},
{
"ObjectTypeId": 17,
"ObjectTypeLabel": "LCD"
},
{
"ObjectTypeId": 40,
"ObjectTypeLabel": "Cable"
},
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 436

<!-- PDF 第 446 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"ObjectTypeId": 5,
"ObjectTypeLabel": "Disk Backplane"
},
{
"ObjectTypeId": 6,
"ObjectTypeLabel": "RAID Card"
},
{
"ObjectTypeId": 15,
"ObjectTypeLabel": "PCIe Riser"
},
{
"ObjectTypeId": 2,
"ObjectTypeLabel": "Disk"
},
{
"ObjectTypeId": 73,
"ObjectTypeLabel": "BMA"
},
{
"ObjectTypeId": 13,
"ObjectTypeLabel": "NIC"
},
{
"ObjectTypeId": 41,
"ObjectTypeLabel": "Port"
}
]
}
},
"Actions": {
"#LogService.ClearLog": {
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/LogService.ClearLog",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/LogServices/Log1/ClearLogActionInfo"
}
},
"Oem": {
"Huawei": {
"#LogService.CollectSel": {
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/Oem/Huawei/LogService.CollectSel",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/LogServices/Log1/CollectSelActionInfo"
},
"#LogService.QuerySelLogEntries": {
"target": "/redfish/v1/Systems/1/LogServices/Log1/Actions/Oem/Huawei/
LogService.QuerySelLogEntries",
"@Redfish.ActionInfo": "/redfish/v1/Systems/1/LogServices/Log1/QuerySelLogEntriesActionInfo"
}
}
},
"Entries": {
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries"
}
}
响应码：200
输出说明
表3-175 指定日志服务资源信息
字段 类型 说明
@odata.context 字符串 指定日志服务资源模型的
OData描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 437

<!-- PDF 第 447 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 指定日志服务资源的访问
路径
@odata.type 字符串 指定日志服务资源的类型
Id 字符串 指定日志服务资源的ID
Name 字符串 指定日志服务资源的名称
MaxNumberOfRecords 数字 指定日志服务资源的最大
可记录日志条数
OverWritePolicy 字符串 指定日志服务资源的覆盖
策略
● Unknown
● WrapsWhenFull
● NeverOverWrites
DateTime 字符串 指定日志服务资源的系统
时间
DateTimeLocalOffset 字符串 指定日志服务资源的时区
ServiceEnabled 布尔 指定日志服务资源的启用
状态
● true
● false
Oem.Huawei 对象
HealthEvent 数组
EventType 字符串 事件类型
● StatusChange
● ResourceUpdated
● ResourceAdded
● ResourceRemoved
● Alert
EntryType 字符串 日志类型
● Event
● SEL
● Oem
EventSubject 字符串 事件源标识
Created 字符串 创建时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 438

<!-- PDF 第 448 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Level 字符串 自定义严重性级别
● Informational
● Minor
● Major
● Critical
Message 字符串 日志描述
HandlingSuggestion 字符串 告警处理建议，@#AB;符
号用于标示换行符
EventId 字符串 事件码
MessageId 字符串 消息ID
MessageArgs 数组 消息参数
ObjectTypeList 数组 主体类型列表
ObjectTypeId 数字 主体类型id
ObjectTypeLabel 字符串 主体类型名称
Actions Redfish允许的指定服务资源可执行操作
#LogService.ClearLog 对象 清空日志操作
target 字符串 Action操作路径
@Redfish.ActionInfo 字符串 Action操作信息查询路径
Oem Huawei 华为定义的指定日志服务资源可执行操作
#LogService.CollectSel 对象 SEL日志收集
#LogService.QuerySelLog 对象 查询SEL日志操作
Entries
Entries 对象 日志集合资源的访问路径
### 3.3.11 清空日志信息
命令功能
清空日志信息。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 439

<!-- PDF 第 449 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/
LogService_id/Actions/LogService.ClearLog
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-176 清空日志信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
LogService_id 日志服务资源的ID 当前仅可为Log1
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 440

<!-- PDF 第 450 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Systems/1/LogServices/Log1/Actions/LogService.ClearLog
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
{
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
响应码：200
输出说明
表3-177 清空日志信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 441

<!-- PDF 第 451 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Resolution 字符串 解决建议
3.3.12 查询 SEL 日志
命令功能
查询SEL日志。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/
LogService_id/Actions/Oem/Huawei/LogService.QuerySelLogEntries
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
请求消息体：
{
"StartEntryId": StartEntryId_value,
"EntriesCount":EntriesCount_value,
"SelLevel":SelLevelvalue,
"SelObjectType":SelObjectTypevalue,
"SelBeginTime": SelBeginTime_value,
"SelEndTime": SelEndTimevalue,
"SelSearchString": SelSearchStringvalue
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 442

<!-- PDF 第 452 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-178 查询日志信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
LogService_id 日志服务资源的ID 当前仅可为Log1
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
StartEntryId_value 查询SEL日志起始条数， 大于0且不大于Sel日志总
必选参数 数的整数
EntriesCount_value 日志数目，查询该数目的 大于等于0且小于等于50
SEL日志，必选参数 的整数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 443

<!-- PDF 第 453 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
SelLevelvalue 日志级别，查询符合日志 支持的日志级别：
级别条件的SEL日志，非
● Informational
必选参数
● Minor
● Major
● Critical
SelObjectTypevalue 主体类型，查询符合主体 可通过查询redfish/v1/
类型条件的SEL日志，非 Systems/system_id/
必选参数 LogServices/
LogServices_id资源获得主
体类型列表
SelBeginTime_value 起始时间，查询在起始时 支持的日期格式：
间到结束时间范围内产生
yyyy-MM-dd HH:mm:ss
的SEL日志，非必选参数
SelEndTimevalue 结束时间，查询在起始时 支持的日期格式：
间到结束时间范围内产生
yyyy-MM-dd HH:mm:ss
的SEL日志，非必选参数
SelSearchStringvalue 关键字，查询事件描述或 ASCII码在0x20~0x7E范围
事件码包含该关键字的 内的字符组成的字符串，
SEL日志，非必选参数 长度为0~20个字符
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Systems/1/LogServices/Log1/Actions/Oem/Huawei/
LogService.QuerySelLogEntries
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
{
"StartEntryId" : 21,
"EntriesCount": 20,
"SelLevel": "Informational",
"SelObjectType": "BMC",
"SelBeginTime": "2018-08-01 00:00:00",
"SelEndTime": "2018-08-31 00:00:00",
"SelSearchString": "started"
}
响应样例：
{
"error": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 444

<!-- PDF 第 454 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
"Resolution": "None",
"Oem": {
"Huawei": {
"SelLogEntries": [
{
"level": "0",
"eventid": "120",
"subjecttype": "26",
"eventdesc": "iBMC is reset and started.",
"trigmode": "1",
"alerttime": "2018-08-08 11:26:07",
"status": "Asserted",
"eventcode": "0x1A000021",
"oldeventcode": "0x0941FFFF",
"eventsubject": "BMC Boot Up",
"eventsugg": "N/A."
},
{
"level": "0",
"eventid": "114",
"subjecttype": "26",
"eventdesc": "iBMC is reset and started.",
"trigmode": "1",
"alerttime": "2018-08-08 09:11:02",
"status": "Asserted",
"eventcode": "0x1A000021",
"oldeventcode": "0x0941FFFF",
"eventsubject": "BMC Boot Up",
"eventsugg": "N/A."
},
{
"level": "0",
"eventid": "95",
"subjecttype": "26",
"eventdesc": "iBMC is reset and started.",
"trigmode": "1",
"alerttime": "2018-08-08 08:37:05",
"status": "Asserted",
"eventcode": "0x1A000021",
"oldeventcode": "0x0941FFFF",
"eventsubject": "BMC Boot Up",
"eventsugg": "N/A."
},
{
"number": 23
}
]
}
}
}
]
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 445

<!-- PDF 第 455 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-179 日志集合资源信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Resolution 字符串 解决建议
Oem.Huawei 自定义属性
SelLogEntries 数组 Sel日志列表
level 字符串 日志级别
● 0：正常
● 1：轻微
● 2：严重
● 3：紧急
eventid 字符串 事件id
subjecttype 字符串 事件的主体类型的id
eventdesc 字符串 事件描述
trigmode 字符串 事件触发模式
alerttime 字符串 事件产生时间
status 字符串 事件状态
eventcode 字符串 事件码
oldeventcode 字符串 旧事件码
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 446

<!-- PDF 第 456 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
eventsubject 字符串 事件主体
eventsugg 字符串 事件处理建议
number 数字 符合查询条件的所有SEL
日志的数目
3.3.13 收集 SEL 日志
命令功能
收集SEL日志
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Systems/systems_id/LogServices/
LogService_id/Actions/Oem/Huawei/LogService.CollectSel
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content":content_value
}
参数说明
表3-180 收集SEL日志参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 447

<!-- PDF 第 457 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
systems_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
LogService_id 日志服务资源的ID 示例：Log1
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 收集SEL日志文件方法 ● URI
content_value 收集SEL日志文件的路径 ● 操作路径
● 1、本地导出：“/tmp/
文件路径”
● 2、远程导出：“文件传
输协议://用户名:密码
@ip地址/目录/文件名”
● 文件传输协议包括五
种：sftp、https、nfs、
cifs、scp
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 448

<!-- PDF 第 458 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Systems/1/LogServices/log1/Actions/Oem/Huawei/LogService.CollectSel
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Content":"/tmp/aaa.tar.gz"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "1",
"TaskState": "Running",
"StartTime": "2017-05-09T16:57:14+00:00",
"Messages": [],
"Oem": {
"Huawei":
{
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-181 收集SEL日志信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 449

<!-- PDF 第 459 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的百分比
### 3.3.14 查询日志集合资源信息
命令功能
查询服务器当前日志集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/Log_id/
Entries
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-182 查询日志集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 450

<!-- PDF 第 460 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
Log_id 日志服务资源ID 示例：Log1
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/LogServices/Log1/Entries
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/LogServices/Log1/Entries/$entity",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 451

<!-- PDF 第 461 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.type": "#LogEntryCollection.LogEntryCollection",
"Name": "Log Service Collection",
"Description": "Collection of Logs for this System",
"Members@odata.count": 1270,
"Members": [
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1270"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1269"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1268"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1267"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1266"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1265"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1264"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1263"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1262"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1261"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1260"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1259"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1258"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1257"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1256"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1255"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1254"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1253"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1252"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1251"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1250"
},
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 452

<!-- PDF 第 462 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1249"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1248"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1247"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1246"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1245"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1244"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1243"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1242"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1241"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1240"
},
{
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/1239"
}
],
"Members@odata.nextLink": "/redfish/v1/Systems/1/LogServices/Log1/Entries?$skip=32&$top=32"
}
响应码：200
输出说明
表3-183 日志集合资源信息
字段 类型 说明
@odata.context 字符串 日志集合资源模型的
OData描述信息
@odata.id 字符串 日志集合资源的访问路径
@odata.type 字符串 日志集合资源的类型
Name 字符串 日志集合资源的名称
Members@odata.count 数字 当前日志资源数量
Members 日志资源列表
@odata.id 字符串 单个日志资源节点的访问
路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 453

<!-- PDF 第 463 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Members@odata.nextLin 字符串 下一分页的链接。
k
说明
由于分页限制，每页最多显
示32个成员。
### 3.3.15 查询日志资源信息
命令功能
查询服务器当前日志资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/
LogService_id/Entries/Entries_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-184 查询日志资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 454

<!-- PDF 第 464 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
LogService_id 日志服务资源ID 示例：Log1
Entries_id 日志服务资源列表ID
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/LogServices/Log1/Entries/748
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/LogServices/Log1/Entries/Members/
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 455

<!-- PDF 第 465 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
$entity",
"@odata.id": "/redfish/v1/Systems/1/LogServices/Log1/Entries/748",
"@odata.type": "#LogEntry.v1_1_1.LogEntry",
"Id": "748",
"Name": "Log Entry 748",
"Description": "System Event Log",
"Severity": "OK",
"Created": "2020-08-19T05:25:26+08:00",
"EventTimestamp": "2020-08-19T05:25:26+08:00",
"EntryType": "Event",
"EventId": "0x1A00000D",
"EventType": "Alert",
"Message": "iBMC is restarted after AC power supply is restored.",
"MessageId": null,
"MessageArgs": [],
"Oem": {
"Huawei": {
"Level": "Informational"
}
}
}
响应码：200
输出说明
表3-185 日志资源信息
字段 类型 说明
@odata.context 字符串 日志资源模型的OData描
述信息
@odata.id 字符串 日志资源的访问路径
@odata.type 字符串 日志资源的类型
Name 字符串 日志资源的名称
Description 字符串 日志资源描述信息
Severity 字符串 安全级别
● OK
● Warning
● Critical
Oem.Huawei 自定义属性信息
Level 字符串 自定义安全级别
● Informational
● Minor
● Major
● Critical
Created 字符串 日志创建时间
EventTimestamp 字符串 事件发生时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 456

<!-- PDF 第 466 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
EntryType 字符串 日志类型
● Event
● SEL
● Oem
Message 字符串 日志描述信息
EventId 字符串 事件码
EventType 字符串 事件类型
MessageId 字符串 消息id
MessageArgs 数组 消息参数
### 3.3.16 查询带内日志服务资源
命令功能
查询带内日志服务资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/LogServices/Hostlog
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-186 查询带内日志服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 457

<!-- PDF 第 467 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过ipmi命令创建带内
专属会话
使用指南
内部接口，仅带内工具iBMA可以调用，其他用户使用均会返回404。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/LogServices/Hostlog
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#LogService.LogService",
"@odata.id": "/redfish/v1/Systems/slot/LogServices/HostLog",
"@odata.type": "#LogService.v1_0_3.LogService",
"Id": "HostLog",
"Name": "Host log service",
"MaxNumberOfRecords": null,
"OverWritePolicy": "WrapsWhenFull",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 458

<!-- PDF 第 468 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"DateTime": "2015-03-13T04:14:33+06:00",
"DateTimeLocalOffset": "+06:00",
"ServiceEnabled": true,
"Oem":null,
"Actions": {
"Oem": {
"Huawei": {
"#LogService.Push":{ "target":"/redfish/v1/Systems/slot/LogServices/HostLog/
Actions/Oem/Huawei/LogService.Push",
"@Redfish.ActionInfo": "/redfish/v1/Systems/Slot/LogServices/HostLog/PushActionInfo"
}
}
}
},
"Entries": null
}
响应码：200
输出说明
表3-187 查询带内日志服务资源信息
字段 类型 说明
@odata.context 字符串 指定日志服务资源模型的
OData描述信息
@odata.id 字符串 指定日志服务资源的访问
路径
@odata.type 字符串 指定日志服务资源的类型
Id 字符串 指定日志服务资源的ID
Name 字符串 指定日志服务资源的名称
MaxNumberOfRecords 数字 指定日志服务资源的最大
可记录日志条数
OverWritePolicy 字符串 指定日志服务资源的覆盖
策略
● WrapsWhenFull
DateTime 字符串 指定日志服务资源的系统
时间
DateTimeLocalOffset 字符串 指定日志服务资源的时区
ServiceEnabled 布尔 指定日志服务资源的启用
状态
● true
● false
Oem 字符串 默认为null
Oem.Huawei 对象
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 459

<!-- PDF 第 469 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Actions Redfish允许的指定服务资源可执行操作
#LogService.Push 对象 带内推送日志操作
target 字符串 Action操作路径
@Redfish.ActionInfo 字符串 Action操作信息查询路径
Entries 字符串 日志资源节点访问路径
### 3.3.17 推送带内日志
命令功能
推送带内日志。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Systems/systems_id/LogServices/HostLog/
Actions/Oem/Huawei/LogService.Push
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"LogSizeInByte": LogSizeInByte_value,
"FileSuffix": FileSuffix_value,
"LogData": LogData_value
}
参数说明
表3-188 推送带内日志参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 460

<!-- PDF 第 470 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
systems_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过ipmi命令创建带内专
属会话
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 推送日志类型 ● SMART
LogSizeInByte_value 推送日志文件大小 示例：1024
FileSuffix_value 推送文件后缀 示例：log
LogData_value 推送的日志数据 推送的日志具体数据
使用指南
内部接口，仅带内工具iBMA可以调用，其他用户使用均会返回404。
使用实例
请求样例：
POST https://device_ip/redfish/v1/Systems/1/LogServices/Hostlog/Actions/Oem/Huawei/LogService.Push
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 461

<!-- PDF 第 471 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":”SMART”,
"LogSizeInByte": 1024,
"FileSuffix": "log",
"LogData": " 2020-08-28 13:52:41 KVM,Administrator@172.23.132.29,KVM,KVM authentication is successful"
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
响应码：200
输出说明
表3-189 推送带内日志信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 462

<!-- PDF 第 472 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Resolution 字符串 解决建议
### 3.3.18 查询电子保单信息
命令功能
查询电子保单信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/system_id/DigitalWarranty
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-190 查询电子保单资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 463

<!-- PDF 第 473 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/DigitalWarranty
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Hw DigitalWarranty.HwDigitalWarranty ",
"@odata.id": "/redfish/v1/Systems/1/DigitalWarranty",
"@odata.type": "#HwDigitalWarranty.v1_0_0.HwDigitalWarranty ",
"Description": "Digital Warranty",
"Name": "DigitalWarranty",
"Id": "DigitalWarranty",
"ProductName": "2288hv5",
"SerialNumber": "123456",
"ManufactureDate": "2020-01-15T21:29:40+02:00",
"UUID":"AC640AE7-0018-8549-B211-D21D2489633C",
"UnitType": "Device",
"StartPoint": "2020-04-15",
"Lifespan": 10,
}
响应码：200
输出说明
表3-191 电子保单资源信息
字段 类型 说明
@odata.context 字符串 指定存储资源模型的
OData描述信息
@odata.id 字符串 指定存储资源的访问路径
@odata.type 字符串 指定存储资源的类型
Id 字符串 资源ID
Name 字符串 资源名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 464

<!-- PDF 第 474 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Description 字符串 资源描述
ProductName 字符串 产品名称，如2288H V5
SerialNumber 字符串 序列号
ManufactureDate 字符串 生产日期
UUID 字符串 设备对应的全局唯一标识
符
UnitType 字符串 固定为”Device”
StartPoint 字符串 服务起始时间
Lifespan 数字 服务年限
取值：1~255
单位：月
### 3.3.19 修改电子保单信息
命令功能
修改电子保单信息。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Systems/system_id/DigitalWarranty
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"StartPoint": SP_value,
"Lifespan": Lifespan_value
}
参数说明
表3-192 修改指定控制器属性参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 465

<!-- PDF 第 475 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
SP_value 服务起始时间 字符串
格式要求xxxx-xx-xx
Lifespan_value 服务年限 0：表示清除当前维保信
息，该属性值响应为null
1~255：服务年限，单位
月
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Systems/1/DigitalWarranty
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"StartPoint": "2020-04-15",
"Lifespan": 10
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Hw DigitalWarranty.HwDigitalWarranty ",
"@odata.id": "/redfish/v1/Systems/1/DigitalWarranty",
"@odata.type": "#HwDigitalWarranty.v1_0_0.HwDigitalWarranty ",
"Description": "Digital Warranty",
"Name": "DigitalWarranty",
"Id": "DigitalWarranty",
"ProductName": "2288hv5",
"SerialNumber": "123456",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 466

<!-- PDF 第 476 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"ManufactureDate": "2020-01-15T21:29:40+02:00",
"UUID":"AC640AE7-0018-8549-B211-D21D2489633C",
"StartPoint": "2020-04-15",
"Lifespan": 10,
}
响应码：200
输出说明
表3-193 电子保单资源信息
字段 类型 说明
@odata.context 字符串 指定存储资源模型的
OData描述信息
@odata.id 字符串 指定存储资源的访问路径
@odata.type 字符串 指定存储资源的类型
Id 字符串 资源ID
Name 字符串 资源名称
Description 字符串 资源描述
ProductName 字符串 产品名称，如2288H V5
SerialNumber 字符串 序列号
ManufactureDate 字符串 生产日期
UUID 字符串 设备对应的全局唯一标识
符
UnitType 字符串 固定为”Device”
StartPoint 字符串 服务起始时间
Lifespan 数字 服务年限
取值：1~255
单位：月
3.4 Chassis 资源的操作
Chassis资源的属性及各属性支持的操作如表3-194所示。
表3-194 Chassis资源属性
URL 属性 说明 操作
/redfish/v1/ Namen 机箱集合资源的名称 GET
Chassis
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 467

<!-- PDF 第 477 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Members@od 机箱资源数量 GET
ata.count
Members 指定机箱资源节点的访问路径 GET
/redfish/v1/ Id 指定机箱资源的ID，为机箱在机 GET
Chassis/chassis_id 箱集合中的唯一标识
Name 指定机箱资源的名称 GET
ChassisType 机箱类型 GET
IndicatorLED 机箱定位指示灯的状态 GET/
PATCH
Status 机箱的状态 GET
Oem 机箱的自定义信息 GET
Thermal 指定机箱散热资源节点访问路径 GET
Power 指定机箱电源资源节点访问路径 GET
NetworkAdapt 指定机箱的网络适配器资源访问 GET
ers 路径
Links 资源链接 GET
/redfish/v1/ Id 散热资源ID GET
Chassis/
Name 散热资源名称 GET
chassis_id/
Thermal
Temperatures 温度传感器列表 GET
Fans 风扇传感器列表 GET
Oem 风扇传感器的自定义信息 GET/
PATCH
/redfish/v1/ Id 电源资源ID GET
Chassis/
Name 电源资源名称 GET
chassis_id/Power
PowerControl 电源控制信息 GET/
PATCH
Voltages 电压传感器列表 GET
PowerSupplies 电源模块列表 GET
Redundancy 电源冗余组列表 GET
Oem 电源资源自定义信息 GET/
POST
/redfish/v1/ Name 网络适配器资源名称 GET
Chassis/
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 468

<!-- PDF 第 478 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
chassis_id/ Members@od 网络适配器资源数量 GET
NetworkAdapters ata.count
Members 单个网络适配器资源节点的访问 GET
路径
/redfish/v1/ Id 指定网络适配器资源ID GET
Chassis/
Name 指定网络适配器资源名称 GET
chassis_id/
NetworkAdapters
Manufacturer 指定网络适配器的芯片制造商 GET
/
NetworkAdapters Model 指定网络适配器的型号 GET
_id
Oem 指定网络适配器的自定义信息 GET
Controllers 指定网络适配器的控制器 GET
NetworkPorts 指定网络适配器的相关网络端口 GET
对象集合
/redfish/v1/ Name 网络端口集合资源名称 GET
Chassis/
Members@od 网络端口资源数量 GET
chassis_id/
ata.count
NetworkAdapters
/
Members 指定网络端口资源节点的访问路 GET
NetworkAdapters
径
_id/NetworkPorts
/redfish/v1/ Id 网络端口资源ID GET
Chassis/
Name 网络端口资源名称 GET
chassis_id/
NetworkAdapters
PhysicalPortN 指定网络端口的物理丝印 GET
/
umber
NetworkAdapters
_id/ LinkStatus 指定网络端口的状态 GET
NetworkPorts/
NetworkPorts_id AssociatedNet 指定网络端口的网络地址，其中 GET
workAddresse fc卡分为wwpn和wwnn，顺序为
s 第一个为wwpn，第二个为
wwnn
/redfish/v1/ Name 扩展板卡资源名称 GET
Chassis/
Members@od 扩展板卡资源数量 GET
chassis_id/Boards
ata.count
Members 单个扩展板卡资源节点的访问路 GET
径
/redfish/v1/ Id 指定扩展板卡资源ID GET
Chassis/
Name 指定扩展板卡资源名称 GET
chassis_id/
Boards/Board_id
CardNo 指定扩展板卡编号 GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 469

<!-- PDF 第 479 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Status 指定扩展板卡的状态 GET
DeviceLocator 指定扩展板卡的丝印 GET
DeviceType 指定扩展板卡的类型 GET
Location 指定扩展板卡的容器 GET
Manufacturer 指定扩展板卡生成厂商 GET
ProductName 指定扩展板卡产品名称 GET
SerialNumber 指定扩展板卡序列号 GET
PartNumber 指定扩展板卡部件号 GET
AssetTag 指定扩展板卡资产标签 GET
CPLDVersion 指定扩展板卡CPLD版本 GET
PCBVersion 指定扩展板卡PCB版本 GET
BoardName 指定扩展板卡单板名称 GET
BoardId 指定扩展板卡单板Id GET
ManufactureD 指定扩展板卡制造日期 GET
ate
/redfish/v1/ Id 指定驱动器资源ID GET
Chassis/
Name 指定驱动器资源名称 GET
chassis_id/Drives/
Drives_id
Model 指定驱动器型号 GET
Revision 指定驱动器的版本信息 GET
Status 指定驱动器的状态 GET
CapacityBytes 指定驱动器容量，单位为字节 GET
FailurePredicte 指定驱动器是否检测到预故障 GET
d
Protocol 指定驱动器遵从的协议 GET
MediaType 指定驱动器的介质类型 GET
Manufacturer 指定驱动器的制造商 GET
SerialNumber 指定驱动器的序列号 GET
CapableSpeed 指定驱动器接口的最大速率 GET
Gbs
NegotiatedSp 指定驱动器接口的协商速率 GET
eedGbs
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 470

<!-- PDF 第 480 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
PredictedMedi 指定驱动器的剩余寿命百分比 GET
aLifeLeftPerce
nt
IndicatorLED 指定驱动器的定位指示灯状态 GET/
PATCH
HotspareType 指定驱动器的热备状态 GET/
PATCH
StatusIndicato 指定驱动器的指示灯状态 GET
r
Location 指定驱动器丝印 GET
Oem 指定驱动器自定义信息 GET/
PATCH
/redfish/v1/ Id 指定PCIe设备资源ID GET
Chassis/
Name 指定PCIe设备资源名称 GET
chassis_id/
PCIeDevices/
Description 指定PCIe设备的描述 GET
PCIeDevices_id
Manufacturer 指定PCIe设备的生成厂商 GET
Model 指定PCIe设备的型号 GET
SerialNumber 指定PCIe设备的序列号 GET
FirmwareVersi 指定PCIe设备的固件版本 GET
on
Status 指定PCIe设备的状态 GET
Oem 指定PCIe设备的自定义信息 GET
redfish/v1/ Id 指定PCIe功能资源ID GET
Chassis/
Name 指定PCIe功能资源名称 GET
chassis_id/
PCIeDevices/
DeviceId 指定PCIe设备的DID GET
pciedevices_id/
Functions/ VendorId 指定PCIe设备的VID GET
functions_id
SubsystemId 指定PCIe设备的SDID GET
SubsystemVen 指定PCIe设备的SVID GET
dorId
DeviceClass 指定PCIe设备分类 GET
Oem 指定PCIe功能资源的自定义信息 GET
/redfish/v1/ Id 进风口历史温度资源的ID GET
Chassis/
Name 进风口历史温度资源的名称 GET
chassis_id/
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 471

<!-- PDF 第 481 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Thermal/ Description 进风口历史温度资源的描述 GET
InletHistoryTemp
Data 进风口历史温度数据列表 GET
erature
/redfish/v1/ Id 历史功率资源的ID GET
Chassis/
Name 历史功率资源的名称 GET
chassis_id/Power/
PowerHistoryDat
Description 历史功率资源的描述 GET
a
Data 历史功率数据列表 GET
### 3.4.1 查询机箱集合资源信息
命令功能
查询服务器系统内的机箱集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-195 查询机箱集合资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions创
“X-Auth-Token”值用于 建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 472

<!-- PDF 第 482 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
GET https://device_ip/redfish/v1/Chassis
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#ChassisCollection",
"@odata.id": "/redfish/v1/Chassis",
"@odata.type": "#ChassisCollection.ChassisCollection",
"Name": "Chassis Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1"
}
]
}
响应码：200
输出说明
表3-196 机箱集合资源信息
字段 类型 说明
@odata.context 字符串 机箱集合资源模型的
OData描述信息
@odata.id 字符串 机箱集合资源的访问路径
@odata.type 字符串 机箱集合资源的类型
Name 字符串 机箱集合资源的名称
Members@odata.count 数字 机箱资源数量
Members 机箱资源列表
@odata.id 字符串 单个机箱资源节点的访问
路径
### 3.4.2 查询指定机箱资源信息
命令功能
查询指定的服务器机箱资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 473

<!-- PDF 第 483 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-197 查询指定机箱资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X- SessionService/Sessions创
Auth-Token”值用于鉴权 建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 474

<!-- PDF 第 484 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/$entity",
"@odata.id": "/redfish/v1/Chassis/1",
"@odata.type": "#Chassis.v1_4_0.Chassis",
"Id": "1",
"Name": "Computer System Chassis",
"ChassisType": "Rack",
"Manufacturer": "Huawei",
"Model": "RH2288H V3",
"SerialNumber": "12345678",
"PartNumber": null,
"AssetTag": null,
"IndicatorLED": "Off",
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"Oem": {
"Huawei": {
"ChassisID": null,
"InletTemperatureCelsius": 30,
"BoardManufacturer": "BMCsoftware",
"DriveSummary": {
"Count": 1,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"ThresholdSensors": {
"@odata.id": "/redfish/v1/Chassis/1/ThresholdSensors"
},
"DiscreteSensors": {
"@odata.id": "/redfish/v1/Chassis/1/DiscreteSensors"
},
"BackupBatteryUnits": {
"@odata.id": "/redfish/v1/Chassis/1/BackupBatteryUnits"
},
"NetworkAdaptersSummary": {
"Count": 3,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"PowerSupplySummary": {
"Count": 2,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"Boards": {
"@odata.id": "/redfish/v1/Chassis/1/Boards"
},
"DeviceMaxNum": {
"MemoryNum": 32,
"PCIeNum": 5,
"CPUNum": 4,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 475

<!-- PDF 第 485 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"DiskNum": 8,
"PowerSupplyNum": 5,
"FanNum": 5,
"MezzCardNum": 5,
"SDCardNum": 0,
"SDContollerNum": 0,
"SecurityModuleNum": 0,
"BackupBatteryUnitNum": 1
},
"EnergyEfficiency": {
"EnergySavingsPercent": 5,
"PowerSavingsKwh": 2.545,
"CarbonFootprintReductionKg": 2.538
},
"Mainboard": {
"BoardName": BC62MBHA,
"SerialNumber ": 024LKECNJ7001262
},
"Actions": {
"#Chassis.SetDeviceInstalledStatus": {
"target": "/redfish/v1/Chassis/1/Oem/Huawei/Actions/Chassis.SetDeviceInstalledStatus",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/SetDeviceInstalledStatusActionInfo"
},
"#Chassis.ControlIndicatorLED": {
"target": "/redfish/v1/Chassis/1/Oem/Huawei/Actions/Chassis.ControlIndicatorLED",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/ControlIndicatorLEDActionInfo"
}
}
}
},
"Thermal": {
"@odata.id": "/redfish/v1/Chassis/1/Thermal"
},
"Power": {
"@odata.id": "/redfish/v1/Chassis/1/Power"
},
"NetworkAdapters": {
"@odata.id": "/redfish/v1/Chassis/1/NetworkAdapters"
},
"PCIeDevices": {
"@odata.id": "/redfish/v1/Chassis/1/PCIeDevices"
},
"Drives": {
"@odata.id": "/redfish/v1/Chassis/1/Drives"
},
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
],
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk2"
}
],
"PCIeDevices": []
}
}
响应码：200
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 476

<!-- PDF 第 486 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
GET https://device_ip/redfish/v1/Chassis/Enc
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/$entity",
"@odata.id": "/redfish/v1/Chassis/Enc",
"@odata.type": "#Chassis.v1_7_0.Chassis",
"Id": "Enc",
"Name": "Enclosure With Multiple Modules",
"ChassisType": "Enclosure",
"Manufacturer": "Huawei",
"Model": "test_02",
"SerialNumber": null,
"PartNumber": null,
"AssetTag": null,
"Oem": {
"Huawei": {
"ChassisID": "0",
"PowerSupplySummary": {
"Count": 4,
"Status": {
"Severity": "Critical",
"HealthRollup": "Critical"
}
},
"Mainboard": {
"BoardName": "BC62MBHA",
"SerialNumber ": "024LKECNJ7001262"
},
"Boards": {
"@odata.id": "/redfish/v1/Chassis/Enc/Boards"
}
}
},
"Thermal": {
"@odata.id": "/redfish/v1/Chassis/Enc/Thermal"
},
"Power": {
"@odata.id": "/redfish/v1/Chassis/Enc/Power"
},
"Links": {
"ManagedBy": [],
"Contains": [
{
"@odata.id": "/redfish/v1/Chassis/Blade2"
}
]
},
"Location": {
"Info": null
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 477

<!-- PDF 第 487 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-198 指定机箱资源信息
字段 类型 说明
@odata.context 字符串 指定机箱资源模型的
OData描述信息
@odata.id 字符串 指定机箱资源的访问路径
@odata.type 字符串 指定机箱资源的类型
Id 字符串 指定机箱资源的ID，为机
箱在机箱集合中的唯一标
识
Name 字符串 指定机箱资源的名称
ChassisType 字符串 机箱类型，包括：
● Rack
● Blade
● Enclosure
● StandAlone
● RackMount
● Card
● Cartridge
● Row
● Pod
● Expansion
● Sidecar
● Zone
● Sled
● Shelf
● Drawer
● Module
● Component
● Other
Manufacturer 字符串 机箱厂商信息
Model 字符串 机箱型号信息
SerialNumber 字符串 机箱序列号
PartNumber 字符串 机箱部件号
AssetTag 字符串 机箱资产标签
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 478

<!-- PDF 第 488 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
IndicatorLED 字符串 指定机箱资源的定位指示
灯的状态，包括：
● Lit
● Off
● Blinking
● Unknown
Status 对象 指定机箱资源的状态，包
括：
● State：机箱是否使能
● Health：机箱健康状态
● Severity：机箱的自定
义健康状态
Oem.Huawei 机箱自定义信息
ChassisID 字符串 指定机箱资源的机框号
InletTemperatureCelsius 数字 指定机箱资源的进风口温
度
BoardManufacturer 字符串 单板厂商信息
DriveSummary 指定机箱资源的硬盘状态聚合值
Count 数字 硬盘个数
Status 对象 硬盘健康状态
ThresholdSensors 对象 连续型传感器资源列表导
航
DiscreteSensors 对象 离散型传感器资源列表导
航
BackupBatteryUnits 对象 备电集合资源导航
NetworkAdaptersSumma 指定机箱资源的网卡状态聚合值
ry
Count 数字 网卡个数
Status 对象 网卡健康状态
PowerSupplySummary 指定机箱资源的电源状态聚合值
Count 数字 电源个数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 479

<!-- PDF 第 489 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 电源健康状态
● On
● Off
● PoweringOn
● PoweringOff
Boards 对象 扩展板卡资源导航：包
括：
● @odata.id：扩展板卡
资源的访问路径
DeviceMaxNum 单板部件最大个数
MemoryNum 数字 内存最大个数
PCIeNum 数字 PCIe卡最大个数
CPUNum 数字 CPU最大个数
DiskNum 数字 硬盘最大个数
PowerSupplyNum 数字 电源最大个数
FanNum 数字 风扇最大个数
MezzCardNum 数字 Mezz卡最大个数
SDCardNum 数字 SD卡最大个数
SDContollerNum 数字 SD控制器最大个数
SecurityModuleNum 数字 安全模块最大个数
BackupBatteryUnitNum 数字 备电单元最大个数
EnergyEfficiency 显示服务器的节能信息
EnergySavingsPercent 数字 本服务器相比于其他厂商
同类设备节省能源的比例
PowerSavingsKwh 数字 本服务器节省的电量
CarbonFootprintReductio 数字 本服务器减少的碳排放量
nKg
Mainboard 服务器主板信息
BoardName 字符串 主板名称
SerialNumber 字符串 主板序列号
RatedPowerWatts 整型 设备或机柜的额定功率，
单位:Watts
RackModel 字符串 机柜的型号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 480

<!-- PDF 第 490 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TypicalConfigurationRack 字符串 机柜的典配序列号
SN
EmptyRackSN 字符串 机柜的空机柜序列号
RWCapability 字符串 该U位信息的读写能力
（不影响上下架能力）
● ReadWrite – 用户可读
写
● ReadOnly – 用户只读
TotalUCount 数字 机柜总U位数
UcountUsed 数字 机柜已使用U位数
Direction 字符串 机柜U位丝印增长方向
● FromTopDown：从上
往下增长
● FromBottomUp：从下
往上增长
LoadCapacityKg 数字 机柜额定承重，单位:KG
DirectionType 字符串 U位方向类型
包括：
● Changeable （方向可
变）
● Fixed （方向固定）
UnitOccupyDirection 字符串 U位占用方向
包括：
● Downward （占用方
向向下）
● Upward （占用方向向
上）
Actions Redfish允许的指定机箱资源可执行操作
#Chassis.SetDeviceInstall 对象 控制U位设备上下架
edStatus
target 字符串 控制U位设备上下架访问
路径
@Redfish.ActionInfo 字符串 控制U位设备上下架查询
路径
#Chassis.ControlIndicator 对象 控制定位灯状态
LED
@Redfish.ActionInfo 字符串 控制定位灯的查询路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 481

<!-- PDF 第 491 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
target 字符串 控制定位灯的访问路径
#Chassis.SetDimensions 对象 设置机柜的三维尺寸，仅
在Chassis类型为Rack信息
时支持
@Redfish.ActionInfo 字符串 设置机柜尺寸信息动作参
数的查询路径
target 字符串 设置U位标签信息动作的
访问路径
#Chassis.ImportConfigFil 对象 导入U位标签批量配置文
e 件，仅在Chassis类型为机
柜时支持
@Redfish.ActionInfo 字符串 导入U位标签批量配置文
件动作参数的查询路径
target 字符串 导入U位标签批量配置文
件动作的访问路径
Location 设备位置
Info 字符串 设备位置信息
InfoFormat 字符串 设备位置信息格式
PostalAddress 对象 设备可投递地址
Country 字符串 国家
Territory 字符串 州、省
City 字符串 城市
Street 字符串 街道
HouseNumber 字符串 房间号
Name 字符串 位置名称
PostalCode 字符串 邮政编码
Building 字符串 楼号
Floor 字符串 楼层
Room 字符串 房间号
Location 字符串 其它补充位置信息
Placement 对象 放置信息
Row 字符串 行
Rack 字符串 列
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 482

<!-- PDF 第 492 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Thermal/Power/ 机箱散热/电源/网络适配器/PCIe设备/硬盘驱动器的相
NetworkAdapters/ 关信息
PCIeDevices/Drives
@odata.id 字符串 各属性的访问路径
Links 机箱资源的相关链接
ComputerSystems/ 数组 相关对象的链接
ManagedBy/
PCIeDevices 数组 PCIe设备资源的导航
Drives 数组 驱动器资源的导航
Location 机箱的位置信息（仅机框中出现该属性）
Info 字符串 机箱位置
3.4.3 更改 U 位标签信息
命令功能
更改U位标签信息。
命令格式
操作类型：POST
https://device_ip/redfish/v1/Chassis/Chassis_id/Oem/Huawei/Actions/
Chassis.SetUnitRFIDInfo
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Model": model,
"SerialNumber": serial_number,
"Manufacturer": manufacturer,
"DeviceType": device_type,
"UHeight": u_height,
"WeightKg": weight,
"RatedPowerWatts": rated_power,
"CheckInTime": check_in_time,
"AssetOwner": asset_owner,
"LifeCycleYear": life_cycle,
"ExtendField": {
"extend_key": "extend_val"
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 483

<!-- PDF 第 493 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-199 更改U位标签信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
Chassis _id 系统资源的ID 针对设备U位信息，取值可
以为UN(N表示设备U位
号)，例如"U1"
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
model 设备型号 设备型号信息，如1288H
V5
serial_number 设备序列号 设备产品序列号
manufacturer 厂商 设备厂商
device_type 设备类型 设备类型信息，可取的值
为：
● Server：服务器设备
● Storage：存储设备
● Network：网络设备
● 自定义
u_height 设备U位高度 设备占用的U位高度
weight 设备重量 设备重量，单位:KG
rated_power 设备额定功率 设备额定功率，单位:Watts
check_in_time 设备开始使用时间 设备开始使用时间，格式为
"YYYY/MM/DD"
asset_owner 资产所有人 设备资产所有人
life_cycle 生命周期 设备生命周期，单位:年
extend_key 扩展字段键名 扩展字段键名，最多允许5
个键名和键值
extend_val 扩展字段键值 扩展字段键值，最多允许5
个键名和键值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 484

<!-- PDF 第 494 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/1/Actions/Oem/Huawei/Actions/Chassis.SetUnitRFIDInfo
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Model": "2288V3",
"SerialNumber": "8101250GTU6TJ9022890",
"Manufacturer": "Huawei",
"DeviceType": "Server",
"UHeight": 3,
"WeightKg": 12,
"RatedPowerWatts": 33,
"CheckInTime": "2018/11/13",
"AssetOwner": "Huawei",
"LifeCycleYear": 4,
"ExtendField": {
"test": "test"
}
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
响应码：200
输出说明
表3-200 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 485

<!-- PDF 第 495 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
### 3.4.4 修改机箱的三维尺寸
命令功能
修改机箱的三维尺寸，包括深度、宽度、高度，单位为mm。目前仅Chassis的ID为
Rack时支持，表示机柜的尺寸。
命令格式
操作类型：POST
https://device_ip/redfish/v1/Chassis/Chassis_id/Oem/Huawei/Actions/
Chassis.SetDimensions
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"DepthMm": depth_value,
"WidthMm": width_value,
"HeightMm": height_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 486

<!-- PDF 第 496 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-201 修改机柜三维尺寸的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
Chassis _id 系统资源的ID
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
depth_value 机箱的深度 Chassis的ID为Rack时，表
示机柜的深度，单位mm，
取值范围0~65535
width_value 机箱的宽度 Chassis的ID为Rack时，表
示机柜的宽度，单位mm，
取值范围0~65535
height_value 机箱的高度 Chassis的ID为Rack时，表
示机柜的高度，单位mm，
取值范围0~65535
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/Rack/Oem/Huawei/Actions/Chassis.SetDimensions
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"DepthMm": 800,
"WidthMm": 600,
"HeightMm": 2200
}
响应样例：
{
"error": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 487

<!-- PDF 第 497 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-202 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
3.4.5 导出 U 位标签批量配置模板
命令功能
导出U位标签批量配置模板。
命令格式
操作类型：POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 488

<!-- PDF 第 498 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
https://device_ip/redfish/v1/Chassis/Chassis_id/Oem/Huawei/Actions/
Chassis.ExportUMarkLabelTemplate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-203 导出U位标签批量配置模板参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
Chassis _id 系统资源的ID 针对机柜资源，取值为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
使用本操作导出的文件会在/tmp/web目录生成RFIDImportTempFile.csv文件，后续可
参考"2.2.10 下载BMC文件"章节进行结果下载。
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/Rack/Oem/Huawei/Actions/Chassis.ExportUMarkLabelTemplate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 489

<!-- PDF 第 499 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-204 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
3.4.6 导入 U 位标签批量配置文件
命令功能
导入U位标签批量配置文件。
命令格式
操作类型：POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 490

<!-- PDF 第 500 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
https://device_ip/redfish/v1/Chassis/Chassis_id/Oem/Huawei/Actions/
Chassis.ImportConfigFile
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"FilePath": file_path
}
参数说明
表3-205 导入U位标签批量配置文件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
Chassis _id 系统资源的ID 针对机柜资源，取值为Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
file_path 批量标签配置文件的路径 文件路径需要在/tmp目录
下，拓展名为.csv文件，文
件大小不能超过36KB。
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/Rack/Oem/Huawei/Actions/Chassis.ImportConfigFile
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"FilePath":"/tmp/web/RFIDImportTempFile.csv"
}
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 491

<!-- PDF 第 501 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Import ConfigFile Task",
"TaskState": "Running",
"StartTime": "2018-11-14T22:51:21+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-206 导入标签批量配置文件信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的进度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 492

<!-- PDF 第 502 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.4.7 修改机柜信息
命令功能
修改机柜信息。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Chassis/chassis_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"Oem": {
"Huawei": {
"Direction": direction,
"LoadCapacityKg": capacity,
"RatedPowerWatts": rated_power
}
},
"Location": {
"PostalAddress": {
"Country": country,
"Territory": territory,
"City": city,
"Street": street,
"HouseNumber": house_number,
"Name": name,
"PostalCode": postal_code,
"Building": building,
"Floor": floor,
"Room": room,
"Location": location
},
"Placement": {
"Row": row,
"Rack": rack
}
}
}
参数说明
表3-207 修改机箱定位指示灯参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 493

<!-- PDF 第 503 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
direction U位丝印增长方向 ● FromTopDown：从上
往下增长
● FromBottomUp：从下
往上增长
capacity 机柜额定承重 机柜额定承重，单位:KG
rated_power 机柜额定功率 机柜额定功率，单
位:Watts
country 国家 国家
territory 州、省 州、省
city 城市 城市
street 街道 街道
house_number 房间号 房间号
name 位置名称 位置名称
postal_code 邮政编码 邮政编码
building 楼号 楼号
floor 楼层 楼层
room 房间号 房间号
location 其它补充位置信息 其它补充位置信息
row 行 行
rack 列 列
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 494

<!-- PDF 第 504 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Chassis/Rack
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"Oem": {
"Huawei": {
"Direction": "FromBottomUp",
"LoadCapacityKg": 123,
"RatedPowerWatts": 456
}
},
"Location": {
"PostalAddress": {
"Country": "US",
"Territory": "OR",
"City": "Portland",
"Street": "1001 SW 5th Avenue",
"Name": "Test",
"Building": "F5",
"Floor": "5",
"Room": "A15"
},
"Placement": {
"Row": "A17",
"Rack": "C29"
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/$entity",
"@odata.id": "/redfish/v1/Chassis/",
"@odata.type": "#Chassis.v1_7_0.Chassis",
"Id": "Rack",
"Name": "Enclosure With Multiple Modules",
"ChassisType": "Other",
"Manufacturer": "Huawei",
"Model": "RM110",
"SerialNumber": "03025MGP0000100012",
"PartNumber": "PART110",
"AssetTag": "AssetTag",
"Oem": {
"Huawei": {
"TotalUCount": 12,
"UcountUsed": 0,
"Direction": "FromBottomUp",
"LoadCapacityKg": 123,
"RatedPowerWatts": 456,
"Boards": {
"@odata.id": "/redfish/v1/Chassis/Rack/Boards"
},
"Actions": {
"#Chassis.CopyTemplateFile": {
"target": "/redfish/v1/Chassis/Rack/Oem/Huawei/Actions/Chassis.CopyTemplateFile",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/Rack/CopyTemplateFileActionInfo"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 495

<!-- PDF 第 505 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"#Chassis.ImportConfigFile": {
"target": "/redfish/v1/Chassis/Rack/Oem/Huawei/Actions/Chassis.ImportConfigFile",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/Rack/ImportConfigFileActionInfo"
}
}
}
},
"Location": {
"Info": null,
"InfoFormat": null,
"PostalAddress": {
"Country": "US",
"Territory": "OR",
"City": "Portland",
"Street": "1001 SW 5th Avenue",
"HouseNumber": null,
"Name": "Test",
"PostalCode": null,
"Building": "F5",
"Floor": "5",
"Room": "A15",
"Location": null
},
"Placement": {
"Row": "A17",
"Rack": "C29"
}
},
"Thermal": null,
"Power": null,
"Links": {},
"Status": {
"State": "Enabled",
"Health": "OK"
}
}
响应码：200
输出说明
表3-208 指定机箱资源信息
字段 类型 说明
@odata.context 字符串 指定机箱资源模型的
OData描述信息
@odata.id 字符串 指定机箱资源的访问路径
@odata.type 字符串 指定机箱资源的类型
Id 字符串 指定机箱资源的ID，为机
箱在机箱集合中的唯一标
识
Name 字符串 指定机箱资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 496

<!-- PDF 第 506 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ChassisType 字符串 机箱类型，包括：
● Rack
● Blade
● Enclosure
● StandAlone
● RackMount
● Card
● Cartridge
● Row
● Pod
● Expansion
● Sidecar
● Zone
● Sled
● Shelf
● Drawer
● Module
● Component
● Other
Manufacturer 字符串 机箱厂商信息
Model 字符串 机箱型号信息
SerialNumber 字符串 机箱序列号
PartNumber 字符串 机箱部件号
AssetTag 字符串 机箱资产标签
WeightKg 整型 设备重量，单位:KG
IndicatorLED 字符串 指定机箱资源的定位指示
灯的状态，包括：
● Lit
● Off
● Blinking
● Unknown
Status 对象 指定机箱资源的状态，包
括：
● State：机箱是否使能
● Health：机箱健康状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 497

<!-- PDF 第 507 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Oem.Huawei 机箱自定义信息
ChassisID 字符串 指定机箱资源的机框号
InletTemperatureCelsius 数字 指定机箱资源的进风口温
度
DriveSummary 指定机箱资源的硬盘状态聚合值
Count 数字 硬盘个数
Status 对象 硬盘健康状态
ThresholdSensors 对象 连续型传感器资源列表导
航
DiscreteSensors 对象 离散型传感器资源列表导
航
NetworkAdaptersSumma 指定机箱资源的网卡状态聚合值
ry
Count 数字 网卡个数
Status 对象 网卡健康状态
PowerSupplySummary 指定机箱资源的电源状态聚合值
Count 数字 电源个数
Status 对象 电源健康状态
● On
● Off
● PoweringOn
● PoweringOff
PackageCode 字符串 服务器套餐编码
Boards 对象 扩展板卡资源导航：包
括：
● @odata.id：扩展板卡
资源的访问路径
DeviceMaxNum 单板部件最大个数
MemoryNum 数字 内存最大个数
PCIeNum 数字 PCIe卡最大个数
CPUNum 数字 CPU最大个数
DiskNum 数字 硬盘最大个数
PowerSupplyNum 数字 电源最大个数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 498

<!-- PDF 第 508 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
FanNum 数字 风扇最大个数
MezzCardNum 数字 Mezz卡最大个数
EnergyEfficiency 显示服务器的节能信息
EnergySavingsPercent 数字 本服务器相比于其他厂商
同类设备节省能源的比例
PowerSavingsKwh 数字 本服务器节省的电量
CarbonFootprintReductio 数字 本服务器减少的碳排放量
nKg
TopUSlot 数字 设备的顶部U位号
IndicatorColor 字符串 U位识别灯颜色
● Green
● Yellow
● Red
DiscoveredTime 字符串 扫描到设备的时间
UHeight 整型 设备占用U位高度
DeviceType 字符串 设备类型
● Server
● Storage
● Network
● Switch
● Firewall
● Router
● UPS
RatedPowerWatts 整型 设备额定功率
CheckInTime 字符串 设备开始使用时间
AssetOwner 字符串 设备所有人
LifeCycleYear 整型 设备生命周期(年)
RFIDTagUID 字符串 设备U位标签唯一识别ID
ExtendField 对象 设备U位标签扩展字段
TotalUCount 数字 机柜总U位数
UcountUsed 数字 机柜已使用U位数
Direction 字符串 机柜U位丝印增长方向
LoadCapacityKg 数字 机柜额定承重，单位:KG
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 499

<!-- PDF 第 509 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
RatedPowerWatts 数字 机柜额定功率，单
位:Watts
Actions Redfish允许的指定机箱资源可执行操作
#Chassis.ControlIndicator 对象 控制定位灯状态
LED
@Redfish.ActionInfo 字符串 控制定位灯的查询路径
target 字符串 控制定位灯的访问路径
#Chassis.SetUnitRFIDInfo 对象 设置U位标签信息
@Redfish.ActionInfo 字符串 设置U位标签信息动作参
数的查询路径
target 字符串 设置U位标签信息动作的
访问路径
#Chassis.CopyTemplateFi 对象 导出U位标签批量配置模
le 板文件
@Redfish.ActionInfo 字符串 导出U位标签批量配置模
板文件动作参数的查询路
径
target 字符串 导出U位标签批量配置模
板文件动作的访问路径
#Chassis.ImportConfigFil 对象 导入U位标签批量配置文
e 件
@Redfish.ActionInfo 字符串 导入U位标签批量配置文
件动作参数的查询路径
target 字符串 导入U位标签批量配置文
件动作的访问路径
Location 设备位置
Info 字符串 设备位置信息
InfoFormat 字符串 设备位置信息格式
PostalAddress 对象 设备可投递地址
Country 字符串 国家
Territory 字符串 州、省
City 字符串 城市
Street 字符串 街道
HouseNumber 字符串 房间号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 500

<!-- PDF 第 510 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 位置名称
PostalCode 字符串 邮政编码
Building 字符串 楼号
Floor 字符串 楼层
Room 字符串 房间号
Location 字符串 其它补充位置信息
Placement 对象 放置信息
Row 字符串 行
Rack 字符串 列
Thermal/Power/ 机箱散热/电源/网络适配器的相关信息
NetworkAdapters
@odata.id 字符串 各属性的访问路径
Links 机箱资源的相关链接
ComputerSystems/ 数组 相关对象的链接
ManagedBy/
PCIeDevices 数组 PCIe设备资源的导航
Drives 数组 驱动器资源的导航
ContainedBy 对象 被包含物理设备资源导
航：包括：
● @odata.id：被包含物
理设备资源的访问路径
### 3.4.8 查询指定机箱散热资源信息
命令功能
查询指定服务器机箱的温度和风扇传感器信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Thermal
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 501

<!-- PDF 第 511 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-209 查询指定机箱散热资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
使用指南
OSCA产品风扇信息由HMM软件管理，刀片服务器和交换板BMC不支持该信息的查
询。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Thermal
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 502

<!-- PDF 第 512 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Thermal/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Thermal",
"@odata.type": "#Thermal.v1_2_0.Thermal",
"Id": "Thermal",
"Name": "Thermal",
"Status": {
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"HealthRollup": "OK"
},
"Oem": {
"Huawei": {
"FanSpeedAdjustmentMode": "Automatic",
"FanSpeedLevelPercents": 20,
"FanManualModeTimeoutSeconds": 100,
"FanSpeedMinimalLevelPercents": 10,
"FanSpeedMaximumLevelPercents": 100,
"FanTotalPowerWatts": null,
"TemperatureSummary": {
"Count": 12,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"FanSummary": {
"Count": 10,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"CoolingMedium": "AirCooled",
"FanSmartCoolingMode": "Custom",
"FanSpeedCustom": {
"CPUTargetTemperatureCelsius": 51,
"MinCPUTargetTemperatureCelsius": 50,
"MaxCPUTargetTemperatureCelsius": 89,
"OutletTargetTemperatureCelsius": 50,
"MinOutletTargetTemperatureCelsius": 40,
"MaxOutletTargetTemperatureCelsius": 60,
"DiskTargetTemperatureCelsius": 41,
"DiskMinTargetTemperatureCelsius": 40,
"DiskMaxTargetTemperatureCelsius": 52,
"MemoryTargetTemperatureCelsius": 78,
"MemoryMinTargetTemperatureCelsius": 50,
"MemoryMaxTargetTemperatureCelsius": 80,
"PCHTargetTemperatureCelsius": 75,
"PCHMinTargetTemperatureCelsius": 50,
"PCHMaxTargetTemperatureCelsius": 76,
"VRDTargetTemperatureCelsius": 72,
"VRDMinTargetTemperatureCelsius": 60,
"VRDMaxTargetTemperatureCelsius": 100,
"VDDQTargetTemperatureCelsius": 87,
"VDDQMinTargetTemperatureCelsius": 60,
"VDDQMaxTargetTemperatureCelsius": 100,
"InletTemperature": {
"TemperatureRangeCelsius": [
20,
30,
40,
50
],
"FanSpeedPercents": [
20,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 503

<!-- PDF 第 513 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
30,
40,
50,
90
],
"MinTemperatureRangeCelsius": 0,
"MaxTemperatureRangeCelsius": 60,
"MinFanSpeedPercents": 20,
"MaxFanSpeedPercents": 100
},
"DiskTemperature": {
"TemperatureRangeCelsius": [
10,
20,
30,
40,
49
],
"FanSpeedPercents": [
30,
35,
40,
45,
50,
54
],
"MinTemperatureRangeCelsius": 0,
"MaxTemperatureRangeCelsius": 60,
"MinFanSpeedPercents": 30,
"MaxFanSpeedPercents": 100
}
},
"Actions": {
"#Thermal.ClearInletHistoryTemperature": {
"target": "/redfish/v1/Chassis/1/Thermal/Oem/Huawei/Actions/
Thermal.ClearInletHistoryTemperature",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Thermal/ClearInletHistoryTemperatureActionInfo"
}
},
"InletHistoryTemperature": {
"@odata.id": "/redfish/v1/Chassis/1/Thermal/InletHistoryTemperature"
}
}
},
"Temperatures": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Temperatures/0",
"MemberId": "0",
"SensorNumber": 1,
"Name": "Inlet Temp",
"ReadingCelsius": 29,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"UpperThresholdNonCritical": 46,
"UpperThresholdCritical": 48,
"UpperThresholdFatal": null,
"MinReadingRangeTemp": null,
"MaxReadingRangeTemp": null,
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
}
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 504

<!-- PDF 第 514 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
......
],
"Fans": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Fans/0",
"MemberId": "0",
"Name": "Fan1 Front",
"Model": "03032TBF 8080",
"Reading": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": null,
"UpperThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null,
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "StandbyOffline"
},
"ReadingUnits": "RPM",
"PartNumber": "02311AFU",
"Oem": {
"Huawei": {
"Position": "chassis",
"SpeedRatio": 44,
"SlotId": 1
}
}
},
......
]
}
响应码：200
输出说明
表3-210 散热资源信息
字段 类型 说明
@odata.context 字符串 散热资源模型的OData描
述信息
@odata.id 字符串 散热资源的访问路径
@odata.type 字符串 散热资源的类型
Id 字符串 散热资源ID
Name 字符串 散热资源名称
Status 对象 散热资源的健康状态
Oem.Huawei 散热资源自定义信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 505

<!-- PDF 第 515 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
FanSpeedAdjustmentMo 字符串 风扇调速模式，包括：
de
● Automatic
● Manual
FanSpeedLevelPercents 数字 风扇转速百分比
说明
本资源内
FanSpeedMinimalLevelPerc
ents为可设置下限值，
FanSpeedMaximumLevelPe
rcents为可设置上限值
FanManualModeTimeout 数字 手动模式持续时间
Seconds
FanSpeedMinimalLevelPe 数字 最小的风扇转速百分比
rcents
FanSpeedMaximumLevel 数字 最大的风扇转速百分比
Percents
FanTotalPowerWatts 数字 风扇总功耗
TemperatureSummary 指定温度传感器的信息
Count 数字 温度传感器的个数
Status 对象 温度传感器的健康状态
FanSummary 指定风扇传感器的信息（默认在/Oem/huawei自定义
属性下显示，只有redfish事件上报显示详细信息定制化
打开才在标准属性下显示）
Count 数字 风扇感器的个数
Status 对象 风扇传感器的健康状态
CoolingMedium 字符串 散热介质，包括：
● AirCooled
● LiquidCooled
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 506

<!-- PDF 第 516 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
FanSmartCoolingMode 字符串 风扇智能调速模式，包
括：
● EnergySaving：节能模
式
● LowNoise：低噪音模
式
● HighPerformance：高
性能模式
● Custom：用户自定义
模式
● LiquidCooling：液冷模
式
FanSpeedCustom 风扇调速自定义
CPUTargetTemperatureC 数字 指定CPU目标调速温度值
elsius
MinCPUTargetTemperatu 数字 指定CPU目标调速温度值
reCelsius 的最小值
MaxCPUTargetTemperat 数字 指定CPU目标调速温度值
ureCelsius 的最大值
OutletTargetTemperature 数字 指定出风口目标调速温度
Celsius 值
MinOutletTargetTempera 数字 指定出风口目标调速温度
tureCelsius 值的最小值
MaxOutletTargetTemper 数字 指定出风口目标调速温度
atureCelsius 值的最大值
DiskTargetTemperatureC 数字 指定硬盘目标调速温度值
elsius
DiskMinTargetTemperatu 数字 指定硬盘目标调速温度值
reCelsius 的最小值
DiskMaxTargetTemperat 数字 指定硬盘目标调速温度值
ureCelsius 的最大值
MemoryTargetTemperatu 数字 指定内存目标调速温度值
reCelsius
MemoryMinTargetTempe 数字 指定内存目标调速温度值
ratureCelsius 的最小值
MemoryMaxTargetTemp 数字 指定内存目标调速温度值
eratureCelsius 的最大值
PCHTargetTemperatureC 数字 指定PCH目标调速温度值
elsius
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 507

<!-- PDF 第 517 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PCHMinTargetTemperatu 数字 指定PCH目标调速温度值
reCelsius 的最小值
PCHMaxTargetTemperat 数字 指定PCH目标调速温度值
ureCelsius 的最大值
VRDTargetTemperatureC 数字 指定VRD目标调速温度值
elsius
VRDMinTargetTemperatu 数字 指定VRD目标调速温度值
reCelsius 的最小值
VRDMaxTargetTemperat 数字 指定VRD目标调速温度值
ureCelsius 的最大值
VDDQTargetTemperature 数字 指定VDDQ目标调速温度
Celsius 值
VDDQMinTargetTempera 数字 指定VDDQ目标调速温度
tureCelsius 值的最小值
VDDQMaxTargetTemper 数字 指定VDDQ目标调速温度
atureCelsius 值的最大值
InletTemperature 进风口温度区间调速
DiskTemperature 硬盘温度区间调速
TemperatureRangeCelsiu 数组 指定散热部件的温度区间
s
FanSpeedPercents 数组 指定散热部件的温度区间
对应的风扇转速
说明
本散热部件对象内
MinFanSpeedPercents为可
设置下限值，
MaxFanSpeedPercents为可
设置上限值
MinTemperatureRangeCe 数字 指定散热部件的温度区间
lsius 最小值
MaxTemperatureRangeC 数字 指定散热部件的温度区间
elsius 最大值
MinFanSpeedPercents 数字 指定散热部件的温度区间
对应的风扇转速最小值
MaxFanSpeedPercents 数字 指定散热部件的温度区间
对应的风扇转速最大值
InletHistoryTemperature 对象 进风口历史温度资源节点
的访问路径
Actions 可执行的操作
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 508

<!-- PDF 第 518 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Thermal.ClearInletHistor 对象 清空进风口历史温度
yTemperature
target 字符串 清空进风口历史温度访问
路径
@Redfish.ActionInfo 字符串 清空进风口历史温度操作
信息的查询路径
@odata.id 字符串 指定温度传感器的访问路
径
MemberId 字符串 指定温度传感器的ID，为
其在温度传感器列表中的
唯一标识。
SensorNumber 数字 指定温度传感器的序号
Name 字符串 指定温度传感器的名称
ReadingCelsius 数字 指定温度传感器的当前读
数
LowerThresholdNonCritic 数字 指定温度传感器的低温轻
al 微告警阈值
LowerThresholdCritical 数字 指定温度传感器的低温严
重告警阈值
LowerThresholdFatal 数字 指定温度传感器的低温紧
急告警阈值
UpperThresholdNonCritic 数字 指定温度传感器的高温轻
al 微告警阈值
UpperThresholdCritical 数字 指定温度传感器的高温严
重告警阈值
UpperThresholdFatal 数字 指定温度传感器的高温紧
急告警阈值
MinReadingRangeTemp 数字 指定温度传感器可读取的
最低温度
MaxReadingRangeTemp 数字 指定温度传感器可读取的
最高温度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 509

<!-- PDF 第 519 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 指定温度传感器的状态，
包括：
● State：温度传感器是
否使能
● Health：温度传感器健
康状态
● Severity：温度传感器
的自定义健康状态
Fans 风扇传感器列表
@odata.id 字符串 指定风扇传感器的访问路
径
MemberId 字符串 指定风扇传感器的ID。
Name 字符串 指定风扇传感器的名称
Model 字符串 指定风扇的型号
Reading 数字 指定风扇传感器的当前读
数
UpperThresholdNonCritic 数字 指定风扇传感器的高转速
al 轻微告警阈值
UpperThresholdCritical 数字 指定风扇传感器的高转速
严重告警阈值
UpperThresholdFatal 数字 指定风扇传感器的高转速
紧急告警阈值
LowerThresholdNonCritic 数字 指定风扇传感器的低转速
al 轻微告警阈值
LowerThresholdCritical 数字 指定风扇传感器的低转速
严重告警阈值
LowerThresholdFatal 数字 指定风扇传感器的低转速
紧急告警阈值
MinReadingRange 数字 指定风扇传感器可读取的
最低转速
MaxReadingRange 数字 指定风扇传感器可读取的
最高转速
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 510

<!-- PDF 第 520 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 指定风扇传感器的状态，
包括：
● State：风扇传感器是
否使能
● Health：风扇传感器健
康状态
● Severity：风扇传感器
的自定义健康状态
ReadingUnits 字符串 指定风扇传感器读取到的
风扇转速的单位
包括：
● RPM
● Percent
PartNumber 字符串 指定风扇传感器的部件号
Oem.Huawei 指定风扇传感器自定义信息
Position 字符串 指定风扇传感器的容器
SpeedRatio 数字 指定风扇传感器的当前读
数，单位是：
● Percent
SlotId 数字 风扇槽位号
### 3.4.9 修改指定机箱散热资源信息
命令功能
修改指定机箱散热资源信息。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Thermal
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"Oem": {
"Huawei": {
"FanSpeedAdjustmentMode": model_value,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 511

<!-- PDF 第 521 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"FanSpeedLevelPercents": percent_value,
"FanManualModeTimeoutSeconds": manual_sencond,
"FanSmartCoolingMode": smart_cool_mode_value,
"FanSpeedCustom": {
"CPUTargetTemperatureCelsius":cpu_arget_temperatureture_value,
"OutletTargetTemperatureCelsius":outlet_target_temperatureture_value,
"DiskTargetTemperatureCelsius":disk_target_temperatureture_value,
"MemoryTargetTemperatureCelsius":memory_target_temperatureture_value,
"PCHTargetTemperatureCelsius":pch_target_temperatureture_value,
"VRDTargetTemperatureCelsius":vrd_target_temperatureture_value,
"VDDQTargetTemperatureCelsius":vddq_target_temperatureture_value,
"InletTemperature":{
"TemperatureRangeCelsius"：[
inlet_temperature_value
],
"FanSpeedPercents"：[
fan_speed_value
]
},
"DiskTemperature":{
"TemperatureRangeCelsius"：[
disk_temperature_value
],
"FanSpeedPercents"：[
disk_fan_speed_value
]
}
}
}
}
}
参数说明
表3-211 修改指定机箱散热资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 512

<!-- PDF 第 522 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
chassis_id 机箱资源的ID ● 针对机架服务器，取
值为1
● 针对高密服务器，取
值为BladeN（N表示
节点槽位号），例如
“Blade1”
● 针对刀片服务器，取
值可以为EBladeN（N
表示计算节点槽位
号）或SwiN（N表示
交换模块槽位号），
例如“Swi1”
● 针对X6800 V5，
X6000 V5，G5500，
XA320 V2服务器，取
值还可以为Enc，表示
计算节点所在的机框
资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值
为Rack
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X- SessionService/
Auth-Token”值用于鉴权 Sessions创建会话时获得
model_value 风扇调速模式 风扇调速模式，包括：
● Automatic
● Manual
percent_value 风扇转速百分比 不支持小数，本资源内
FanSpeedMinimalLevelP
ercents为可设置下限
值，
FanSpeedMaximumLeve
lPercents为可设置上限值
manual_sencond 手动模式持续时间 支持设置范围：0 ~
100000000（不支持小
数）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 513

<!-- PDF 第 523 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
smart_cool_mode_value 风扇智能调速模式 风扇智能调速模式，包
括：
● EnergySaving：节能
模式
● LowNoise：低噪音模
式
● HighPerformance：
高性能模式
● Custom：用户自定义
模式
● LiquidCooling：液冷
模式
cpu_target_temperaturet CPU目标调速温度值 本资源内
ure_value
MinCPUTargetTemperat
ureCelsius为可设置下限
值，
MaxCPUTargetTemperat
ureCelsius为可设置上限
值 （不支持小数）
outlet_target_temperatur 出风口目标调速温度值 本资源内
eture_value
MinOutletTargetTemper
atureCelsius为可设置下
限值，
MaxOutletTargetTemper
atureCelsius为可设置上
限值（不支持小数）
disk_target_temperaturet 硬盘目标调速温度值 本资源内
ure_value
DiskMinTargetTemperat
ureCelsius为可设置下限
值，
DiskMaxTargetTemperat
ureCelsius为可设置上限
值（不支持小数）
memory_target_tempera 内存目标调速温度值 本资源内
tureture_value
MemoryMinTargetTemp
eratureCelsius为可设置
下限值，
MemoryMaxTargetTemp
eratureCelsius为可设置
上限值（不支持小数）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 514

<!-- PDF 第 524 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
pch_target_temperaturet PCH目标调速温度值 本资源内
ure_value
PCHMinTargetTemperat
ureCelsius为可设置下限
值，
PCHMaxTargetTemperat
ureCelsius为可设置上限
值（不支持小数）
vrd_target_temperaturet VRD目标调速温度值 本资源内
ure_value
VRDMinTargetTemperat
ureCelsius为可设置下限
值，
VRDMaxTargetTemperat
ureCelsius为可设置上限
值（不支持小数）
vddq_target_temperature VDDQ目标调速温度值 本资源内
ture_value
VDDQMinTargetTemper
atureCelsius为可设置下
限值，
VDDQMaxTargetTemper
atureCelsius为可设置上
限值（不支持小数）
inlet_temperature_value 温度区间 InletTemperature对象内
MinTemperatureRangeC
elsius为可设置下限值，
MaxTemperatureRangeC
elsius为可设置上限值
（温度区间数组里最少有
三个有效值且不支持小
数）
fan_speed_value 温度区间对应风扇转速 InletTemperature对象内
MinFanSpeedPercents为
可设置下限值，
MaxFanSpeedPercents为
可设置上限值（风扇转速
数组里最少有四个有效值
且不支持小数）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 515

<!-- PDF 第 525 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
disk_temperature_value 硬盘温度区间 DiskTemperature对象内
MinTemperatureRangeC
elsius为可设置下限值，
MaxTemperatureRangeC
elsius为可设置上限值
（温度区间数组里最少有
三个有效值且不支持小
数）
disk_fan_speed_value 硬盘温度区间对应风扇转 DiskTemperature对象内
速
MinFanSpeedPercents为
可设置下限值，
MaxFanSpeedPercents为
可设置上限值（风扇转速
数组里最少有四个有效值
且不支持小数）
使用指南
OSCA产品风扇信息由HMM软件管理，刀片服务器和交换板BMC不支持该信息的修
改。
表3-212 支持自定义调速的单板列表
单板名称 区间调速 目标调速
进风 硬盘 CPU 出风 硬盘 内存 PCH VRD VDD
口 口 Q
TS200-2280 支持 – 支持 – – – – – –
TS200-1280 支持 – 支持 – – – – – –
TS200-2480 支持 – 支持 – – – – – –
CH121 V5 – – 支持 支持 – – – – –
CH121L V5 支持 – – 支持 – – – – –
1288H V5 支持 支持 支持 支持 支持 支持 支持 支持 支持
2288 V5 支持 – 支持 支持 – – – – –
2288H V5 支持 支持 支持 支持 支持 支持 支持 支持 支持
2288C V5 支持 – – – – – – – –
2488 V5 支持 – 支持 – – – – – –
2488H V5 支持 – 支持 – – – – – –
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 516

<!-- PDF 第 526 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
5885H V5 支持 – 支持 – – – – – –
XH321 V5 支持 – 支持 支持 – – – – –
XH321L V5 支持 – – 支持 – – – – –
X6800 V5 支持 – 支持 支持 – – – – –
RH1288 V3 支持 – 支持 – – – – – –
RH2288H V3 支持 支持 支持 – – 支持 支持 支持 支持
X6800 支持 – 支持 – – – – – –
1288X V5 支持 支持 支持 支持 支持 支持 支持 支持 支持
2288X V5 支持 支持 支持 支持 支持 支持 支持 支持 支持
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Chassis/1/Thermal
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"Oem": {
"Huawei": {
"FanSpeedAdjustmentMode": "Automatic",
"FanSmartCoolingMode":"Custom",
"FanSpeedCustom": {
"CPUTargetTemperatureCelsius": 51,
"OutletTargetTemperatureCelsius": 50,
"InletTemperature": {
"TemperatureRangeCelsius": [
20,
30,
40,
50
],
"FanSpeedPercents": [
20,
30,
40,
50,
90
]
}
}
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Thermal/$entity",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 517

<!-- PDF 第 527 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/Chassis/1/Thermal",
"@odata.type": "#Thermal.v1_1_0.Thermal",
"Id": "Thermal",
"Name": "Thermal",
"Status": {
"HealthRollup": "OK"
},
"Oem": {
"Huawei": {
"FanSpeedAdjustmentMode": "Automatic",
"FanSpeedLevelPercents": 20,
"FanManualModeTimeoutSeconds": 100,
"FanSpeedMinimalLevelPercents": 10,
"FanSpeedMaximumLevelPercents": 100,
"FanTotalPowerWatts": null,
"TemperatureSummary": {
"Count": 12,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"FanSummary": {
"Count": 10,
"Status": {
"Severity": "Informational",
"HealthRollup": "OK"
}
},
"CoolingMedium": "AirCooled",
"FanSmartCoolingMode": "Custom",
"FanSpeedCustom": {
"CPUTargetTemperatureCelsius": 51,
"MinCPUTargetTemperatureCelsius": 50,
"MaxCPUTargetTemperatureCelsius": 89,
"OutletTargetTemperatureCelsius": 50,
"MinOutletTargetTemperatureCelsius": 40,
"MaxOutletTargetTemperatureCelsius": 60,
"DiskTargetTemperatureCelsius": 41,
"DiskMinTargetTemperatureCelsius": 40,
"DiskMaxTargetTemperatureCelsius": 52,
"MemoryTargetTemperatureCelsius": 78,
"MemoryMinTargetTemperatureCelsius": 50,
"MemoryMaxTargetTemperatureCelsius": 80,
"PCHTargetTemperatureCelsius": 75,
"PCHMinTargetTemperatureCelsius": 50,
"PCHMaxTargetTemperatureCelsius": 76,
"VRDTargetTemperatureCelsius": 72,
"VRDMinTargetTemperatureCelsius": 60,
"VRDMaxTargetTemperatureCelsius": 100,
"VDDQTargetTemperatureCelsius": 87,
"VDDQMinTargetTemperatureCelsius": 60,
"VDDQMaxTargetTemperatureCelsius": 100,
"InletTemperature": {
"TemperatureRangeCelsius": [
20,
30,
40,
50
],
"FanSpeedPercents": [
20,
30,
40,
50,
90
],
"MinTemperatureRangeCelsius": 0,
"MaxTemperatureRangeCelsius": 60,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 518

<!-- PDF 第 528 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MinFanSpeedPercents": 20,
"MaxFanSpeedPercents": 100
},
"DiskTemperature": {
"TemperatureRangeCelsius": [
10,
20,
30,
40,
49
],
"FanSpeedPercents": [
30,
35,
40,
45,
50,
54
],
"MinTemperatureRangeCelsius": 0,
"MaxTemperatureRangeCelsius": 60,
"MinFanSpeedPercents": 30,
"MaxFanSpeedPercents": 100
}
},
"Actions": {
"#Thermal.ClearInletHistoryTemperature": {
"target": "/redfish/v1/Chassis/1/Thermal/Oem/Huawei/Actions/
Thermal.ClearInletHistoryTemperature",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Thermal/ClearInletHistoryTemperatureActionInfo"
}
},
"InletHistoryTemperature": {
"@odata.id": "/redfish/v1/Chassis/1/Thermal/InletHistoryTemperature"
}
}
},
"Temperatures": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Temperatures/0",
"MemberId": "0",
"SensorNumber": 1,
"Name": "Inlet Temp",
"ReadingCelsius": 29,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"UpperThresholdNonCritical": 46,
"UpperThresholdCritical": 48,
"UpperThresholdFatal": null,
"MinReadingRangeTemp": null,
"MaxReadingRangeTemp": null,
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
}
},
......
],
"Fans": [
{
"@odata.id": "/redfish/v1/Chassis/1/Thermal#/Fans/0",
"MemberId": "0",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 519

<!-- PDF 第 529 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "Fan1 Front",
"Model": "03032TBF 8080",
"Reading": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": null,
"UpperThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null,
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "StandbyOffline"
},
"ReadingUnits": "RPM",
"PartNumber": "02311AFU",
"Oem": {
"Huawei": {
"Position": "chassis",
"SpeedRatio": 44,
"SlotId": 1
}
}
},
......
]
}
响应码：200
输出说明
表3-213 散热资源信息
字段 类型 说明
@odata.context 字符串 散热资源模型的OData描
述信息
@odata.id 字符串 散热资源的访问路径
@odata.type 字符串 散热资源的类型
Id 字符串 散热资源ID
Name 字符串 散热资源名称
Status 对象 散热资源的健康状态
Oem.Huawei 散热资源自定义信息
FanSpeedAdjustmentMo 字符串 风扇调速模式，包括：
de
● Automatic
● Manual
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 520

<!-- PDF 第 530 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
FanSpeedLevelPercents 数字 风扇转速百分比
说明
本资源内
FanSpeedMinimalLevelPerc
ents为可设置下限值，
FanSpeedMaximumLevelPe
rcents为可设置上限值
FanManualModeTimeout 数字 手动模式持续时间
Seconds
FanSpeedMinimalLevelPe 数字 最小的风扇转速百分比
rcents
FanSpeedMaximumLevel 数字 最大的风扇转速百分比
Percents
FanTotalPowerWatts 数字 风扇总功耗
TemperatureSummary 指定温度传感器的信息
Count 数字 温度传感器的个数
Status 对象 温度传感器的健康状态
FanSummary 指定风扇传感器的信息（默认在/Oem/huawei自定义
属性下显示，只有redfish事件上报显示详细信息定制化
打开才在标准属性下显示）
Count 数字 风扇感器的个数
Status 对象 风扇传感器的健康状态
CoolingMedium 字符串 散热介质，包括：
● AirCooled
● LiquidCooled
FanSmartCoolingMode 字符串 风扇智能调速模式，包
括：
● EnergySaving：节能模
式
● LowNoise：低噪音模
式
● HighPerformance：高
性能模式
● Custom：用户自定义
模式
● LiquidCooling： 液冷
模式
FanSpeedCustom 风扇调速自定义
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 521

<!-- PDF 第 531 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CPUTargetTemperatureC 数字 指定CPU目标调速温度值
elsius
MinCPUTargetTemperatu 数字 指定CPU目标调速温度值
reCelsius 的最小值
MaxCPUTargetTemperat 数字 指定CPU目标调速温度值
ureCelsius 的最大值
OutletTargetTemperature 数字 指定出风口目标调速温度
Celsius 值
MinOutletTargetTempera 数字 指定出风口目标调速温度
tureCelsius 值的最小值
MaxOutletTargetTemper 数字 指定出风口目标调速温度
atureCelsius 值的最大值
DiskTargetTemperatureC 数字 指定硬盘目标调速温度值
elsius
DiskMinTargetTemperatu 数字 指定硬盘目标调速温度值
reCelsius 的最小值
DiskMaxTargetTemperat 数字 指定硬盘目标调速温度值
ureCelsius 的最大值
MemoryTargetTemperatu 数字 指定内存目标调速温度值
reCelsius
MemoryMinTargetTempe 数字 指定内存目标调速温度值
ratureCelsius 的最小值
MemoryMaxTargetTemp 数字 指定内存目标调速温度值
eratureCelsius 的最大值
PCHTargetTemperatureC 数字 指定PCH目标调速温度值
elsius
PCHMinTargetTemperatu 数字 指定PCH目标调速温度值
reCelsius 的最小值
PCHMaxTargetTemperat 数字 指定PCH目标调速温度值
ureCelsius 的最大值
VRDTargetTemperatureC 数字 指定VRD目标调速温度值
elsius
VRDMinTargetTemperatu 数字 指定VRD目标调速温度值
reCelsius 的最小值
VRDMaxTargetTemperat 数字 指定VRD目标调速温度值
ureCelsius 的最大值
VDDQTargetTemperature 数字 指定VDDQ目标调速温度
Celsius 值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 522

<!-- PDF 第 532 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
VDDQMinTargetTempera 数字 指定VDDQ目标调速温度
tureCelsius 值的最小值
VDDQMaxTargetTemper 数字 指定VDDQ目标调速温度
atureCelsius 值的最大值
InletTemperature 进风口温度区间调速
DiskTemperature 硬盘温度区间调速
TemperatureRangeCelsiu 数组 指定散热部件的温度区间
s
FanSpeedPercents 数组 指定散热部件的温度区间
对应的风扇转速
说明
本散热部件对象内的
MinFanSpeedPercents为可
设置下限值，
MaxFanSpeedPercents为可
设置上限值
MinTemperatureRangeCe 数字 指定散热部件的温度区间
lsius 最小值
MaxTemperatureRangeC 数字 指定散热部件的温度区间
elsius 最大值
MinFanSpeedPercents 数字 指定散热部件的温度区间
对应的风扇转速最小值
MaxFanSpeedPercents 数字 指定散热部件的温度区间
对应的风扇转速最大值
InletHistoryTemperature 对象 进风口历史温度资源节点
的访问路径
Actions 可执行的操作
Thermal.ClearInletHistor 对象 清空进风口历史温度
yTemperature
target 字符串 清空进风口历史温度的访
问路径
@Redfish.ActionInfo 字符串 清空进风口历史温度的查
询路径
Temperatures 温度传感器列表
@odata.id 字符串 指定温度传感器的访问路
径
MemberId 字符串 指定温度传感器的ID，为
其在温度传感器列表中的
唯一标识。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 523

<!-- PDF 第 533 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SensorNumber 数字 指定温度传感器的序号
Name 字符串 指定温度传感器的名称
ReadingCelsius 数字 指定温度传感器的当前读
数
LowerThresholdNonCritic 数字 指定温度传感器的低温轻
al 微告警阈值
LowerThresholdCritical 数字 指定温度传感器的低温严
重告警阈值
LowerThresholdFatal 数字 指定温度传感器的低温紧
急告警阈值
UpperThresholdNonCritic 数字 指定温度传感器的高温轻
al 微告警阈值
UpperThresholdCritical 数字 指定温度传感器的高温严
重告警阈值
UpperThresholdFatal 数字 指定温度传感器的高温紧
急告警阈值
MinReadingRangeTemp 数字 指定温度传感器可读取的
最低温度
MaxReadingRangeTemp 数字 指定温度传感器可读取的
最高温度
Status 对象 指定温度传感器的状态，
包括：
● State：温度传感器是
否使能
● Health：温度传感器健
康状态
● Severity：温度传感器
的自定义健康状态
Fans 风扇传感器列表
@odata.id 字符串 指定风扇传感器的访问路
径
MemberId 字符串 指定风扇传感器的ID
Name 字符串 指定风扇传感器的名称
Model 字符串 指定风扇的型号
Reading 数字 指定风扇传感器的当前读
数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 524

<!-- PDF 第 534 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
UpperThresholdNonCritic 数字 指定风扇传感器的高转速
al 轻微告警阈值
UpperThresholdCritical 数字 指定风扇传感器的高转速
严重告警阈值
UpperThresholdFatal 数字 指定风扇传感器的高转速
紧急告警阈值
LowerThresholdNonCritic 数字 指定风扇传感器的低转速
al 轻微告警阈值
LowerThresholdCritical 数字 指定风扇传感器的低转速
严重告警阈值
LowerThresholdFatal 数字 指定风扇传感器的低转速
紧急告警阈值
MinReadingRange 数字 指定风扇传感器可读取的
最低转速
MaxReadingRange 数字 指定风扇传感器可读取的
最高转速
Status 对象 指定风扇传感器的状态，
包括：
● State：风扇传感器是
否使能
● Health：风扇传感器健
康状态
● Severity：风扇传感器
的自定义健康状态
ReadingUnits 字符串 指定风扇传感器读取到的
风扇转速的单位
包括：
● RPM
● Percent
PartNumber 字符串 指定风扇传感器的部件号
Oem.Huawei 指定风扇传感器自定义信息
Position 字符串 指定风扇传感器的容器
SpeedRatio 数字 指定风扇传感器的当前读
数，单位是：
● Percent
SlotId 数字 风扇槽位号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 525

<!-- PDF 第 535 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.4.10 清空进风口历史温度数据
命令功能
清空进风口历史温度的数据
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Chassis/system_id/Thermal/Oem/Huawei/
Actions/Thermal.ClearInletHistoryTemperature
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-214 清空历史进风口温度数据参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 526

<!-- PDF 第 536 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST
https://device_ip/redfish/v1/Chassis/1/Thermal/Oem/Huawei/Actions/
Thermal.ClearInletHistoryTemperature
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 527

<!-- PDF 第 537 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-215 清空进风口历史温度数据信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
### 3.4.11 查询指定机箱电源信息
命令功能
查询指定服务器机箱的电压、功率和电源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Power
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 528

<!-- PDF 第 538 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-216 查询指定机箱电源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
OSCA产品电源信息由HMM软件管理，刀片服务器和交换板BMC不支持该信息的查
询。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Power
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 529

<!-- PDF 第 539 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Power/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Power",
"@odata.type": "#Power.v1_1_0.Power",
"Id": "Power",
"Name": "Power",
"PowerControl": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerControl/0",
"MemberId": "0",
"Name": "System Power Control 1",
"PowerConsPowerMetricsumedWatts": 192,
"PowerMetrics": {
"MinConsumedWatts": 42,
"MaxConsumedWatts": 306,
"AverageConsumedWatts": 189
},
"PowerLimit": {
"LimitInWatts": null,
"LimitException": "NoAction"
},
"BatteryMetricsExtended": {
"RatedCapacityWattHour": 30000,
"RemainCapacityWattHour": 15000
},
"Oem": {
"Huawei": {
"PowerMetricsExtended": {
"StatisticsCollected": "2018-08-27T02:40:09+00:00",
"MaxConsumedOccurred": "2019-02-23T11:50:26+00:00",
"CurrentCPUPowerWatts": 94,
"CurrentMemoryPowerWatts": 3,
"TotalConsumedPowerkWh": 7.1813402777778,
"MinPowerLimitInWatts": 190,
"MaxPowerLimitInWatts": 750,
"PowerLimitActivated": false,
"PowerLimitFailed": false
},
"HeatKcal": 6178,
"ExpectedRedundancy": {
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0"
},
"ExpectedActivePSU": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
}
],
"WorkModeConfigurable": true,
"DeepSleep": "Disabled",
"NormalAndRedundancy": "Enabled"，
"MSPPEnabled": false,
"HighPowerThresholdWatts": 300,
"PresetLimitInWatts": 9999,
"PowerLimitExceptionSupported": false
}
}
}
],
"Voltages": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/0",
"MemberId": "0",
"Name": "SYS 3.3V",
"SensorNumber": 11,
"Status": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 530

<!-- PDF 第 540 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 3.28,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 3.62,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 2.98,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/1",
"MemberId": "1",
"Name": "SYS 5V",
"SensorNumber": 12,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 5.19,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 5.49,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 4.5,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/2",
"MemberId": "2",
"Name": "SYS 12V_1",
"SensorNumber": 18,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 12.18,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 13.2,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 10.8,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/3",
"MemberId": "3",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 531

<!-- PDF 第 541 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "SYS 12V_2",
"SensorNumber": 13,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 12.24,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 13.2,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 10.8,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/4",
"MemberId": "4",
"Name": "CPU1 DDR VPP1",
"SensorNumber": 16,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 2.56,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 2.74,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 2.24,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/5",
"MemberId": "5",
"Name": "CPU1 DDR VPP2",
"SensorNumber": 17,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 2.56,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 2.74,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 2.24,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 532

<!-- PDF 第 542 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/6",
"MemberId": "6",
"Name": "CPU2 DDR VPP1",
"SensorNumber": 19,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 2.56,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 2.74,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 2.24,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/7",
"MemberId": "7",
"Name": "CPU2 DDR VPP2",
"SensorNumber": 20,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 2.56,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 2.74,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 2.24,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/8",
"MemberId": "8",
"Name": "PS1 VIN",
"SensorNumber": 39,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 52,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": null,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 533

<!-- PDF 第 543 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/9",
"MemberId": "9",
"Name": "PS2 VIN",
"SensorNumber": 41,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 52,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": null,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/10",
"MemberId": "10",
"Name": "CPU1 VCore",
"SensorNumber": 43,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.78,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 2.04,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 1.23,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/11",
"MemberId": "11",
"Name": "CPU2 VCore",
"SensorNumber": 44,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.78,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 2.04,
"UpperThresholdFatal": null,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 534

<!-- PDF 第 544 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 1.23,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/12",
"MemberId": "12",
"Name": "CPU1 DDR VDDQ",
"SensorNumber": 45,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.22,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.26,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 1.14,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/13",
"MemberId": "13",
"Name": "CPU1 DDR VDDQ2",
"SensorNumber": 46,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.22,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.26,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 1.14,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/14",
"MemberId": "14",
"Name": "CPU2 DDR VDDQ",
"SensorNumber": 47,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.22,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 535

<!-- PDF 第 545 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.26,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 1.14,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/15",
"MemberId": "15",
"Name": "CPU2 DDR VDDQ2",
"SensorNumber": 48,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.22,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.26,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 1.14,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/16",
"MemberId": "16",
"Name": "CPU1 VSA",
"SensorNumber": 53,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 0.88,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.21,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 0.45,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/17",
"MemberId": "17",
"Name": "CPU2 VSA",
"SensorNumber": 54,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 536

<!-- PDF 第 546 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Health": "OK"
},
"ReadingVolts": 0.86,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.21,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 0.45,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/18",
"MemberId": "18",
"Name": "CPU1 VCCIO",
"SensorNumber": 55,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 0.99,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.16,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 0.84,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/19",
"MemberId": "19",
"Name": "CPU2 VCCIO",
"SensorNumber": 56,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 0.99,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.16,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 0.84,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/20",
"MemberId": "20",
"Name": "PCH VPVNN",
"SensorNumber": 57,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 537

<!-- PDF 第 547 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 0.99,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.15,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 0.73,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/21",
"MemberId": "21",
"Name": "PCH PRIM 1V05",
"SensorNumber": 58,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ReadingVolts": 1.04,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 1.19,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 0.91,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
}
],
"PowerSupplies": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0",
"MemberId": "0",
"Name": "PSU1",
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"PowerSupplyType": "DC",
"LineInputVoltage": 53,
"PowerCapacityWatts": 1200,
"Model": "PDC1200S12-CE",
"FirmwareVersion": "DC:108 PFC(QB):108 PFC(QB):108",
"SerialNumber": "2102312BLL10J5000045",
"Redundancy": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0"
}
],
"Manufacturer": "HUAWEI",
"PartNumber": "02312BLL",
"Oem": {
"Huawei": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 538

<!-- PDF 第 548 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Protocol": "PMBUS",
"ActiveStandby": "Active",
"PowerInputWatts": 120,
"InputAmperage": 0.03125,
"PowerOutputWatts": 103,
"OutputAmperage": 0.125,
"InletTemperatureCelsius": 37.500,
"InnerTemperatureCelsius": 54.000,
"OutputVoltage": 0.046875,
"DeviceLocator": "PSU1",
"ManufactureDate": "2020-04-23",
"CurrentCapacityAmperage": 20.25,
"TotalRunningHours": 1500,
"InputFrequencyHz": 60,
"PowerSupplyChannel": "MainCircuit",
"VinChannelAVoltage": 54.156,
"VinChannelBVoltage": 51.078,
"PSUInputAStatus": "Normal",
"PSUInputBStatus": "Normal",
"BatteryPresenceState": "Absent",
"EODAlarmState": true,
"Position": "chassis"
}
}
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1",
"MemberId": "1",
"Name": "PSU2",
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"PowerSupplyType": "DC",
"LineInputVoltage": 53,
"PowerCapacityWatts": 1200,
"Model": "PDC1200S12-CE",
"FirmwareVersion": "DC:108 PFC(QB):108 PFC(QB):108",
"SerialNumber": "2102312BLL10J5000027",
"Redundancy": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0"
}
],
"Manufacturer": "HUAWEI",
"PartNumber": "02312BLL",
"Oem": {
"Huawei": {
"Protocol": "PMBUS",
"ActiveStandby": "Active",
"PowerInputWatts": 72,
"InputAmperage": 0.015625,
"PowerOutputWatts": 52,
"OutputAmperage": 0.0625,
"InletTemperatureCelsius": 37.500,
"InnerTemperatureCelsius": 54.000,
"OutputVoltage": 0.046875,
"DeviceLocator": "PSU2",
"ManufactureDate": "2020-04-23",
"CurrentCapacityAmperage": 20.25,
"TotalRunningHours": 1500,
"InputFrequencyHz": 60,
"PowerSupplyChannel": "MainCircuit",
"VinChannelAVoltage": 54.156,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 539

<!-- PDF 第 549 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"VinChannelBVoltage": 51.078,
"PSUInputAStatus": "Normal",
"PSUInputBStatus": "Normal",
"BatteryPresenceState": "Absent",
"EODAlarmState": true,
"Position": "chassis"
}
}
}
],
"Redundancy": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0",
"@odata.type": "#Redundancy.v1_2_1.Redundancy",
"MemberId": "0",
"Name": "PowerSupply Redundancy Group 1",
"Mode": "Sharing",
"MaxNumSupported": 2,
"MinNumNeeded": 2,
"RedundancySet": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
}
],
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
}
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/1",
"@odata.type": "#Redundancy.v1_2_1.Redundancy",
"MemberId": "1",
"Name": "PowerSupply Redundancy Group 2",
"Mode": "Failover",
"MaxNumSupported": 2,
"MinNumNeeded": 2,
"RedundancySet": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
}
],
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": null
}
}
],
"Oem": {
"Huawei": {
"Actions": {
"#Power.ResetHistoryData": {
"target": "/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetHistoryData",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 540

<!-- PDF 第 550 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Power/ResetHistoryDataActionInfo"
},
"#Power.ResetStatistics": {
"target": "/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetStatistics",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Power/ResetStatisticsActionInfo"
},
"#Power.CollectHistoryData": {
"target": "/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.CollectHistoryData",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Power/CollectHistoryDataActionInfo"
}
},
"PowerHistoryData": {
"@odata.id": "/redfish/v1/Chassis/1/Power/PowerHistoryData"
}
}
}
}
响应码：200
输出说明
表3-217 电源资源信息
字段 类型 说明
@odata.context 字符串 电源资源模型的OData描
述信息
@odata.id 字符串 电源资源的访问路径
@odata.type 字符串 电源资源的类型
Id 字符串 电源资源ID
Name 字符串 电源资源名称
PowerControl 电源控制信息
@odata.id 字符串 电源控制属性的访问路径
MemberId 字符串 电源控制属性的ID，为其
在电源资源中的唯一标
识。
Name 字符串 电源控制属性的名称
PowerConsumedWatts 数字 设备的当前功率
PowerMetrics 对象 设备功率参数，包括：
● MinConsumedWatts：
最小功率
● MaxConsumedWatts
：最大功率
● AverageConsumedWa
tts：平均功率
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 541

<!-- PDF 第 551 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PowerLimit 对象 功率封顶参数，包括：
● LimitInWatts：封顶功
率
● LimitException：功率
封顶失效后的动作，可
以是
"HardPowerOff"或
"NoAction"
Oem.Huawei 电源控制资源自定义信息
PowerMetricsExtended 对象 设备功率参数扩展信息
StatisticsCollected 字符串 开始统计时间
MaxConsumedOccurred 字符串 最大功率产生时间
CurrentCPUPowerWatts 数字 当前CPU功率
CurrentMemoryPowerWa 数字 当前内存功率
tts
TotalConsumedPowerkW 字符串 总使用功率
h
MinPowerLimitInWatts 数字 功率封顶下限
MaxPowerLimitInWatts 数字 功率封顶上限
PowerLimitActivated 布尔 功率封顶状态，包括：
● true：封顶策略已触发
● false：封顶策略未触发
PowerLimitFailed 布尔 功率封顶失败状态，包
括：
● true：功率封顶状态失
败
● false：功率封顶状态成
功
● null：功率封顶未开启
BatteryMetricsExtended 对象 设备备电资源参数扩展信
息
RatedCapacityWattHour 数字 设备备电资源额定容量
RemainCapacityWattHou 数字 设备备电资源剩余容量
r
HeatKcal 数字 电源热量
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 542

<!-- PDF 第 552 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ExpectedRedundancy 对象 期望的电源冗余模式，包
括：
● @odata.id：指定电源
冗余组的访问路径
@odata.type 字符串 指定电源冗余组的资源类
型
ExpectedActivePSU 对象 期望的主用电源列表，包
括：
● @odata.id：指定电源
模块的访问路径
WorkModeConfigurable 布尔 是否支持设置电源工作模
式
DeepSleep 字符串 电源深度休眠使能状态
包括：
● Enabled
● Disabled
NormalAndRedundancy 字符串 电源的N+R使能状态
包括：
● Enabled
● Disabled
● null(不支持)
MSPPEnabled 布尔 紧急功率封顶模式
包括：
● true(多节点服务器电
源保护模式)
● false(用户配置模式)
● null(不支持)
HighPowerThresholdWat 数字 功耗过高告警阈值
ts
PowerLimitExceptionSup 布尔 是否支持设置功率封顶失
ported 败下电动作
PresetLimitInWatts 数字 封顶功率预设值，iRM和
iBMC通讯丢失后在iBMC
上生效.
说明
此参数仅FusionPoD节点服
务器支持设置
Voltages 电压传感器列表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 543

<!-- PDF 第 553 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 指定电压传感器的访问路
径
MemberId 数字 指定电压传感器的ID，为
其在电压传感器列表中的
唯一标识。
Name 字符串 指定电压传感器的名称
SensorNumber 数字 指定电压传感器的序号
Status 对象 指定电压传感器的状态，
包括：
● Health：电压传感器健
康状态
● State：电压传感器使
能状态
● Severity：电压传感器
的自定义健康状态
ReadingVolts 数字 指定电压传感器的当前读
数
UpperThresholdNonCritic 数字 指定电压传感器的高压轻
al 微告警阈值
UpperThresholdCritical 数字 指定电压传感器的高压严
重告警阈值
UpperThresholdFatal 数字 指定电压传感器的高压紧
急告警阈值
LowerThresholdNonCritic 数字 指定电压传感器的低压轻
al 微告警阈值
LowerThresholdCritical 数字 指定电压传感器的低压严
重告警阈值
LowerThresholdFatal 数字 指定电压传感器的低压紧
急告警阈值
MinReadingRange 数字 指定电压传感器可读取的
最低电压
MaxReadingRange 数字 指定电压传感器可读取的
最高电压
PowerSupplies 电源模块列表
@odata.id 字符串 指定电源模块的访问路径
MemberId 字符串 指定电源模块的ID，为其
在电源模块列表中的唯一
标识。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 544

<!-- PDF 第 554 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 指定电源模块的名称
Status 对象 指定电源模块的状态，包
括：
● State：电源模块是否
使能
● Health：电源模块健康
状态
● Severity：电源模块的
自定义健康状态
PowerSupplyType 字符串 指定电源模块的供电类型
● Unknown
● AC
● DC
● ACorDC
LineInputVoltage 数字 指定电源模块的输入电压
PowerCapacityWatts 数字 指定电源模块的额定功率
Model 字符串 指定电源模块的型号
FirmwareVersion 字符串 指定电源模块的固件版本
SerialNumber 字符串 指定电源模块的序列号
Redundancy 对象 指定电源模块实际所属的
电源冗余组列表，包括：
● @odata.id：指定电源
冗余组的访问路径
Manufacturer 字符串 指定电源模块制造商
PartNumber 字符串 指定电源模块的部件号
Oem.Huawei 电源模块自定义信息
Protocol 字符串 指定电源模块所使用的协
议
包括：
● PSMI
● PMBUS
● CANBUS
ActiveStandby 字符串 指定电源模块的主备模式
包括：
● Active
● Standby
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 545

<!-- PDF 第 555 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PowerInputWatts 数字 指定电源模块的输入功率
InputAmperage 数字 指定电源模块的输入电流
PowerOutputWatts 数字 指定电源模块的输出功率
OutputAmperage 数字 指定电源模块的输出电流
InletTemperatureCelsius 数字 指定电源模块的进风口温
度
InnerTemperatureCelsius 数字 指定电源模块的出风口温
度
OutputVoltage 数字 指定电源模块的输出电压
DeviceLocator 字符串 指定电源模块的丝印
ManufactureDate 字符串 指定电源模块的制造日期
CurrentCapacityAmperag 数字 指定电源模块的额定电流
e
TotalRunningHours 数字 指定电源模块的运行时间
InputFrequencyHz 数字 指定电源模块的输入频率
PowerSupplyChannel 字符串 指定电源模块的供电电路
包括：
● MainCircuit
● BackupCircuit
VinChannelAVoltage 数字 指定电源模块的A路输入
电压
VinChannelBVoltage 数字 指定电源模块的B路输入
电压
PSUInputAStatus 字符串 指定电源模块的A路输入
电压过欠压、掉电状态
包括：
● Normal
● Overvoltage
● Undervoltage
● Poweroff
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 546

<!-- PDF 第 556 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PSUInputBStatus 字符串 指定电源模块的B路输入
电压过欠压、掉电状态
包括：
● Normal
● Overvoltage
● Undervoltage
● Poweroff
BatteryPresenceState 字符串 指定电源模块的电池在位
信号
包括：
● Present
● Absent
EODAlarmState 布尔 指定电源模块的锂电池
EOD告警信号
Position 字符串 指定电源模块的容器
Redundancy 电源冗余组列表
@odata.id 字符串 指定电源冗余组的访问路
径
@odata.type 字符串 指定电源冗余组的资源类
型
MemberId 数字 指定电源冗余组的ID，为
其在电源冗余模式组中的
唯一标识
Name 字符串 指定电源冗余组的名称
Mode 字符串 指定电源冗余组的冗余模
式，可以是" Sharing"，
表示负载均衡；或
"Failover"，表示主备模式
MaxNumSupported 数字 指定电源冗余组所支持的
最大电源模块个数
MinNumNeeded 数字 指定电源冗余组所支持的
最小电源模块个数
RedundancySet 对象 指定电源冗余组所包含的
电源模块的列表，包括：
● @odata.id：指定电源
模块的访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 547

<!-- PDF 第 557 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 指定电源冗余组的状态，
包括：
● State：电源冗余组是
否使能
● Health：电源冗余组健
康状态
● Severity：电源冗余组
的自定义健康状态
Oem.Huawei 电源资源自定义信息
Actions 可执行的操作
Power.ResetHistoryData 对象 清空历史功率数据
target 字符串 清空历史功率数据的访问
路径
@Redfish.ActionInfo 字符串 清空历史功率数据的查询
路径
Power.ResetStatistics 对象 重新统计功率数据
target 字符串 重新统计功率数据的访问
路径
@Redfish.ActionInfo 字符串 重新统计功率数据的查询
路径
Power.CollectHistoryData 对象 收集历史功率数据
target 字符串 收集历史功率数据的访问
路径
@Redfish.ActionInfo 字符串 收集历史功率数据的查询
路径
PowerHistoryData 对象 历史功率资源节点的访问
路径
### 3.4.12 修改指定电源属性
命令功能
修改服务器指定电源属性。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Power
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 548

<!-- PDF 第 558 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
● 设置功率封顶参数：
{
"PowerControl":[
{
"PowerLimit":{
"LimitInWatts":limit_value,
"LimitException":limit_exception
}
}
]
}
● 设置期望电源冗余模式：
{
"PowerControl":[
{
"Oem": {
"Huawei": {
"ExpectedRedundancy": {
"@odata.id": redundancy
},
"ExpectedActivePSU": [
{
"@odata.id": powersupply
}
]
}
}
}
]
}
● 设置深度休眠使能状态只有V5非OSCA环境支持：
{
"PowerControl":[
{
"Oem": {
"Huawei": {
"DeepSleep":sleep_value
}
}
}
]
}
● 设置功耗过高告警阈值，只有V5支持：
{
"PowerControl":[
{
"Oem": {
"Huawei": {
"HighPowerThresholdWatts":threshold_value
}
}
}
]
}
● 设置封顶功率预设值，只有FusionPoD节点服务器支持，且只能通过机柜内部管
理网络设置：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 549

<!-- PDF 第 559 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"PowerControl":[
{
"Oem": {
"Huawei": {
"PresetLimitInWatts": limit_value
}
}
}
]
}
● 设置电源N+R模式：
{
"PowerControl":[
{
"Oem": {
"Huawei": {
"ExpectedRedundancy": {
"@odata.id": redundancy
},
"ExpectedActivePSU": [
{
"@odata.id": powersupply
}
]，
"NormalAndRedundancy": normalandredundancy_value
}
}
}
]
}
参数说明
表3-218 修改指定电源属性参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 550

<!-- PDF 第 560 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
limit_value 服务器封顶功率值 整型数字，单位为W
说明
本资源内
MinPowerLimitInWatts为建
议下限值，
MaxPowerLimitInWatts为
建议上限值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 551

<!-- PDF 第 561 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
limit_exception 功率封顶失效动作 字符串
● NoAction，无动作
● HardPowerOff，下电
说明
此参数TaiShan服务器不支
持设置
redundancy 冗余模式所在冗余组的路 mailto:Redundancy列表
径 中冗余组的@odata.id属
性值
powersupply 指定的主用电源模块的路 mailto:PowerSupplies列
径 表中电源模块的
@odata.id属性值
说明：
如果设置冗余模式为
"Sharing"，即上面
redundancy参数所指定的
冗余组中，"Mode"属性的
值为"Sharing"时，这里
powersupply参数不需要
取值，且其外层属性
"ExpectedActivePSU"也不
需要在请求体中指定
sleep_value 深度休眠是否使能 支持的取值包括：
● "Enabled"
● "Disabled"
normalandredundancy_v N+R电源是否使能 支持的取值包括：
alue
● "Enabled"
● "Disabled"
threshold_value 功耗过高告警阈值 整数，单位为W
说明
1为建议下限值，
MaxPowerLimitInWatts为
建议上限值
使用指南
OSCA产品电源信息由HMM软件管理，刀片服务器和交换板BMC不支持该信息的修
改。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/Chassis/1/Power
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 552

<!-- PDF 第 562 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"PowerControl":[
{
"PowerLimit":{
"LimitInWatts":700,
"LimitException":"NoAction"
}
}
]
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Power/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Power",
"@odata.type": "#Power.v1_1_0.Power",
"Id": "Power",
"Name": "Power",
"PowerControl": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerControl/0",
"MemberId": "0",
"Name": "System Power Control 1",
"PowerConsumedWatts": 36,
"PowerMetrics": {
"MinConsumedWatts": 6,
"MaxConsumedWatts": 246,
"AverageConsumedWatts": 37
},
"PowerLimit": {
"LimitInWatts": 700,
"LimitException": "NoAction"
},
"Oem": {
"Huawei": {
"PowerMetricsExtended": {
"StatisticsCollected": "1970-01-01T00:10:00+00:00",
"MaxConsumedOccurred": "2016-01-15T06:36:51+00:00",
"CurrentCPUPowerWatts": 0,
"CurrentMemoryPowerWatts": 0,
"TotalConsumedPowerkWh": 6736.9780661111,
"MinPowerLimitInWatts": 190,
"MaxPowerLimitInWatts ": 750,
"PowerLimitActivated": false,
"PowerLimitFailed": false
},
"HeatKcal": 29328,
"ExpectedRedundancy": {
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0"
},
"ExpectedActivePSU": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
}
],
"WorkModeConfigurable": true,
"DeepSleep": null,
"NormalAndRedundancy": "Enabled";
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 553

<!-- PDF 第 563 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MSPPEnabled": false,
"HighPowerThresholdWatts": 300,
"PresetLimitInWatts": 9999
}
}
}
],
"Voltages": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Voltages/0",
"MemberId": "0",
"Name": "SYS 3.3V",
"SensorNumber": 12,
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Disabled"
},
"ReadingVolts": null,
"UpperThresholdNonCritical": null,
"UpperThresholdCritical": 3.62,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": 2.98,
"LowerThresholdFatal": null,
"MinReadingRange": null,
"MaxReadingRange": null
},
......
],
"PowerSupplies": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0",
"MemberId": "0",
"Name": "PSU1",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"PowerSupplyType": "ACorDC",
"LineInputVoltage": 218,
"PowerCapacityWatts": 750,
"Model": "HUAWE 750W PLATINUM PS",
"FirmwareVersion": "07",
"SerialNumber": null,
"Redundancy": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0"
}
],
"Manufacturer": "HUAWE",
"PartNumber": "02131042",
"Oem": {
"Huawei": {
"Protocol": "PSMI",
"ActiveStandby": "Active",
"PowerInputWatts": 18,
"InputAmperage": 0,
"PowerOutputWatts": 0,
"OutputAmperage": 0,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 554

<!-- PDF 第 564 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"OutputVoltage": 0,
"DeviceLocator": "PSU1",
"Position": "chassis"
}
}
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1",
"MemberId": "1",
"Name": "PSU2",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"PowerSupplyType": "ACorDC",
"LineInputVoltage": 218,
"PowerCapacityWatts": 750,
"Model": "HUAWE 750W PLATINUM PS",
"FirmwareVersion": "07",
"SerialNumber": null,
"Redundancy": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0"
}
],
"Manufacturer": "HUAWE",
"PartNumber": "02131042",
"Oem": {
"Huawei": {
"Protocol": "PSMI",
"ActiveStandby": "Active",
"PowerInputWatts": 18,
"InputAmperage": 0,
"PowerOutputWatts": 0,
"OutputAmperage": 0,
"OutputVoltage": 0,
"DeviceLocator": "PSU2",
"Position": "chassis"
}
}
}
],
"Redundancy": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/0",
"@odata.type": "#Redundancy.v1_2_1.Redundancy",
"MemberId": "0",
"Name": "PowerSupply Redundancy Group 1",
"Mode": "Sharing",
"MaxNumSupported": 2,
"MinNumNeeded": 2,
"RedundancySet": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
}
],
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 555

<!-- PDF 第 565 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
},
"State": "Enabled"
}
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/Redundancy/1",
"@odata.type": "#Redundancy.v1_2_1.Redundancy",
"MemberId": "1",
"Name": "PowerSupply Redundancy Group 2",
"Mode": "Failover",
"MaxNumSupported": 2,
"MinNumNeeded": 2,
"RedundancySet": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/1"
}
],
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
}
}
],
"Oem": {
"Huawei": {
"Actions": {
"#Power.ResetHistoryData": {
"target": "/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetHistoryData",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Power/ResetHistoryDataActionInfo"
},
"#Power.ResetStatistics": {
"target": "/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetStatistics",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Power/ResetStatisticsActionInfo"
},
"#Power.CollectHistoryData": {
"target": "/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.CollectHistoryData",
"@Redfish.ActionInfo": "/redfish/v1/Chassis/1/Power/CollectHistoryDataActionInfo"
}
},
"PowerHistoryData": {
"@odata.id": "/redfish/v1/Chassis/1/Power/PowerHistoryData"
}
}
}
}
响应码：200
输出说明
表3-219 电源资源信息
字段 类型 说明
@odata.context 字符串 电源资源模型的OData描
述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 556

<!-- PDF 第 566 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 电源资源的访问路径
@odata.type 字符串 电源资源的类型
Id 字符串 电源资源ID
Name 字符串 电源资源名称
PowerControl 电源控制信息
@odata.id 字符串 电源控制属性的访问路径
MemberId 字符串 电源控制属性的ID，为其
在电源资源中的唯一标
识。
Name 字符串 电源控制属性的名称
PowerConsumedWatts 数字 设备的当前功率
PowerMetrics 对象 设备功率参数，包括：
● MinConsumedWatts：
最小功率
● MaxConsumedWatts
：最大功率
● AverageConsumedWa
tts：平均功率
PowerLimit 对象 功率封顶参数，包括：
● LimitInWatts：封顶功
率
● LimitException：功率
封顶失效后的动作，可
以是
"HardPowerOff"或
"NoAction"
Oem.Huawei 电源控制资源自定义信息
HeatKcal 数字 电源热量
ExpectedRedundancy 对象 期望的电源冗余模式，包
括：
● @odata.id：指定电源
冗余组的访问路径
ExpectedActivePSU 对象 期望的主用电源列表，包
括：
● @odata.id：指定电源
模块的访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 557

<!-- PDF 第 567 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
WorkModeConfigurable 布尔 是否支持设置电源工作模
式
DeepSleep 字符串 电源深度休眠使能状态
包括：
● Enabled
● Disabled
NormalAndRedundancy 字符串 电源的N+R使能状态
包括：
● Enabled
● Disabled
● null(不支持)
MSPPEnabled 布尔 支持的取值包括：
● true(多节点服务器电
源保护模式)
● false(用户配置模式)
● null(不支持)
HighPowerThresholdWat 数字 功耗过高告警阈值
ts
PresetLimitInWatts 数字 封顶功率预设值，iRM和
iBMC通讯丢失后在iBMC
上生效
说明
此参数仅FusionPoD节点服
务器支持设置
Voltages 电压传感器列表
@odata.id 字符串 指定电压传感器的访问路
径
MemberId 数字 指定电压传感器的ID，为
其在电压传感器列表中的
唯一标识。
Name 字符串 指定电压传感器的名称
SensorNumber 数字 指定电压传感器的序号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 558

<!-- PDF 第 568 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 指定电压传感器的状态，
包括：
● Health：电压传感器健
康状态
● State：电压传感器使
能状态
● Severity：电压传感器
的自定义健康状态
ReadingVolts 数字 指定电压传感器的当前读
数
UpperThresholdNonCritic 数字 指定电压传感器的高压轻
al 微告警阈值
UpperThresholdCritical 数字 指定电压传感器的高压严
重告警阈值
UpperThresholdFatal 数字 指定电压传感器的高压紧
急告警阈值
LowerThresholdNonCritic 数字 指定电压传感器的低压轻
al 微告警阈值
LowerThresholdCritical 数字 指定电压传感器的低压严
重告警阈值
LowerThresholdFatal 数字 指定电压传感器的低压紧
急告警阈值
MinReadingRange 数字 指定电压传感器可读取的
最低电压
MaxReadingRange 数字 指定电压传感器可读取的
最高电压
PowerSupplies 电源模块列表
@odata.id 字符串 指定电源模块的访问路径
MemberId 字符串 指定电源模块的ID，为其
在电源模块列表中的唯一
标识。
Name 字符串 指定电源模块的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 559

<!-- PDF 第 569 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Status 对象 指定电源模块的状态，包
括：
● State：电源模块是否
使能
● Health：电源模块健康
状态
● Severity：电源模块的
自定义健康状态
PowerSupplyType 字符串 指定电源模块的供电类型
● Unknown
● AC
● DC
● ACorDC
LineInputVoltage 数字 指定电源模块的输入电压
PowerCapacityWatts 数字 指定电源模块的额定功率
Model 字符串 指定电源模块的型号
FirmwareVersion 字符串 指定电源模块的固件版本
SerialNumber 字符串 指定电源模块的序列号
Redundancy 对象 指定电源模块实际所属的
电源冗余组列表，包括：
● @odata.id：指定电源
冗余组的访问路径
Manufacturer 字符串 指定电源模块制造商
PartNumber 字符串 指定电源模块的部件号
Oem.Huawei 电源模块自定义信息
PowerMetricsExtended 对象 设备功率参数扩展信息
StatisticsCollected 字符串 开始统计时间
MaxConsumedOccurred 字符串 最大功率产生时间
CurrentCPUPowerWatts 数字 当前CPU功率
CurrentMemoryPowerWa 数字 当前内存功率
tts
TotalConsumedPowerkW 字符串 总使用功率
h
MinPowerLimitInWatts 数字 功率封顶下限
MaxPowerLimitInWatts 数字 功率封顶上限
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 560

<!-- PDF 第 570 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PowerLimitActivated 布尔 功率封顶状态，包括：
● true：封顶策略已触发
● false：封顶策略未触发
PowerLimitFailed 布尔 功率封顶失败状态，包
括：
● true：功率封顶状态失
败
● false：功率封顶状态成
功
● null：功率封顶未开启
Protocol 字符串 指定电源模块所使用的协
议
● PSMI
● PMBUS
ActiveStandby 字符串 指定电源模块的主备模式
包括：
● Active
● Standby
PowerInputWatts 数字 指定电源模块的输入功率
InputAmperage 数字 指定电源模块的输入电流
PowerOutputWatts 数字 指定电源模块的输出功率
OutputAmperage 数字 指定电源模块的输出电流
OutputVoltage 数字 指定电源模块的输出电压
DeviceLocator 字符串 指定电源模块的丝印
Position 字符串 指定电源模块的容器
Redundancy 电源冗余组列表
@odata.id 字符串 指定电源冗余组的访问路
径
@odata.type 字符串 指定电源冗余组的资源类
型
MemberId 数字 指定电源冗余组的ID，为
其在电源冗余模式组中的
唯一标识
Name 字符串 指定电源冗余组的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 561

<!-- PDF 第 571 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Mode 字符串 指定电源冗余组的冗余模
式，可以是" Sharing"，
表示负载均衡；或
"Failover"，表示主备模式
MaxNumSupported 数字 指定电源冗余组所支持的
最大电源模块个数
MinNumNeeded 数字 指定电源冗余组所支持的
最小电源模块个数
RedundancySet 对象 指定电源冗余组所包含的
电源模块的列表，包括：
● @odata.id：指定电源
模块的访问路径
Status 对象 指定电源冗余组的状态，
包括：
● State：电源冗余组是
否使能
● Health：电源冗余组健
康状态
● Severity：电源冗余组
的自定义健康状态
Oem.Huawei 电源资源自定义信息
Actions 可执行的操作
Power.ResetHistoryData 对象 清空历史功率数据
target 字符串 清空历史功率数据的访问
路径
@Redfish.ActionInfo 字符串 清空历史功率数据的查询
路径
Power.ResetStatistics 对象 重新统计功率数据
target 字符串 重新统计功率数据的访问
路径
@Redfish.ActionInfo 字符串 重新统计功率数据的查询
路径
Power.CollectHistoryData 对象 收集历史功率数据
target 字符串 收集历史功率数据的访问
路径
@Redfish.ActionInfo 字符串 收集历史功率数据的查询
路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 562

<!-- PDF 第 572 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PowerHistoryData 对象 历史功率资源节点的访问
路径
### 3.4.13 清空历史功率数据
命令功能
清空历史功率数据。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Chassis/system_id/Power/Oem/Huawei/
Actions/Power.ResetHistoryData
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-220 清空历史功率数据参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 563

<!-- PDF 第 573 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetHistoryData
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 564

<!-- PDF 第 574 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-221 清空历史功率信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 565

<!-- PDF 第 575 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.4.14 重新统计功率数据
命令功能
重新统计功率数据。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Chassis/system_id/Power/Oem/Huawei/
Actions/Power.ResetStatistics
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-222 重新统计功率数据参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 566

<!-- PDF 第 576 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetStatistics
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 567

<!-- PDF 第 577 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-223 重新统计功率数据信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
### 3.4.15 收集功率统计数据
命令功能
收集功率统计数据
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Power/Oem/Huawei/
Actions/Power.CollectHistoryData
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content":content_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 568

<!-- PDF 第 578 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-224 收集功率统计数据参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
manager_id 管理资源ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade0”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value 收集SEL日志文件方法 ● URI
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 569

<!-- PDF 第 579 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
content_value 收集SEL日志文件的路径 ● 操作路径
● 1、本地导出：“/tmp/
文件路径”
● 2、远程导出：“文件传
输协议://用户名:密码
@ip地址/目录/文件名”
● 文件传输协议包括五
种：sftp、https、nfs、
cifs、scp
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.CollectHistoryData
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"URI",
"Content":"/tmp/bbb.tar.gz"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity", "@odata.type":
"#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "1",
"TaskState": "Running",
"StartTime": "2017-05-09T16:57:14+00:00",
"Messages": [],
"Oem": {
"Huawei":
{
"TaskPercentage": null
}
}
}
响应码：202
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 570

<!-- PDF 第 580 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-225 收集功率统计数据信息
字段 类型 说明
@odata.context 字符串 当前任务资源的OData描
述信息
@odata.type 字符串 当前任务资源的类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务执行状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务的起始时间
TaskPercentage 字符串 任务执行的百分比
### 3.4.16 查询扩展板卡集合资源信息
命令功能
查询服务器扩展板卡集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Boards
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 571

<!-- PDF 第 581 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-226 查询服务器扩展板卡集合资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X- SessionService/Sessions创
Auth-Token”值用于鉴权 建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Boards
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 572

<!-- PDF 第 582 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Boards/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Boards",
"@odata.type": "#HwBoardCollection.HwBoardCollection",
"Name": "Board Collection",
"Members@odata.count": 5,
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/chassisMainBoard"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardRAIDCard1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/chassisBC11THBI"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardNIC1"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardConvergedInterfaceCard1"
}
],
"Oem": {
"Huawei": {
"Boards": {
"DiskBackplane": {
"MaxNumberSupported": 4,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/chassisDiskBP1"
}
]
},
"PCIeRiserCard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/chassisPCIeRiser1"
}
]
},
"RAIDCard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/mainboardRAIDCard1"
}
]
},
"M2TransformCard": {
"MaxNumberSupported": null,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade3/Boards/mainboardM2TransferCard1"
}
]
},
"ChassisBackplane": {
"MaxNumberSupported": null,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/chassisEnclosure"
}
]
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 573

<!-- PDF 第 583 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"PassThroughCard": {
"MaxNumberSupported": null,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade10/Boards/mainboardPass-throughCard1"
}
]
},
"MezzCard": {
"MaxNumberSupported": 2,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/mainboardMezzCard2"
}
]
},
"PCIeTransformCard": {
"MaxNumberSupported": null,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardBC11SSDA"
}
]
},
"GPUBoard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/chassisGpuBoard1"
}
]
},
"FanBackplane": {
"MaxNumberSupported": null,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Boards/chassisFanBackplane1"
}
]
},
"PowerBackplane": {
"MaxNumberSupported": null,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/chassisPowerBoard"
}
]
},
"HorizontalConnectionBoard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Boards/chassisHorizontalConnectionBoard"
}
]
},
"MemoryBoard": {
"MaxNumberSupported": 8,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardMemBoard1"
}
]
},
"CPUBoard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/MainBoardCpuBoard"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 574

<!-- PDF 第 584 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
]
},
"IOBoard": {
"MaxNumberSupported": 2,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardIOBoard1"
}
]
},
"LeakDetectionCard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardLeakDetectionCard"
}
]
},
"CICCard": {
"MaxNumberSupported": 1,
"Links": [
{
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardConvergedInterfaceCard1"
}
]
}
}
}
}
}
响应码：200
输出说明
表3-227 扩展板卡集合资源信息
字段 类型 说明
@odata.context 字符串 扩展板卡集合资源模型的
OData描述信息
@odata.id 字符串 扩展板卡集合资源的访问
路径
@odata.type 字符串 扩展板卡集合资源的类型
Name 字符串 扩展板卡集合资源名称
Members 扩展板卡资源列表
@odata.id 字符串 单个扩展板卡资源节点的
访问路径
Oem.Huawei 机箱自定义信息
Boards 对象 扩展板卡信息
DiskBackplane 对象 硬盘背板信息
MaxNumberSupported 数字 单个类型扩展板卡的最大
支持个数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 575

<!-- PDF 第 585 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Links 数组 单个类型扩展板卡的所有
资源节点集合
@odata.id 字符串 单个扩展板卡资源节点的
访问路径
PCIeRiserCard 对象 Riser卡信息
RAIDCard 对象 RAID卡信息
M2TransformCard 对象 M.2转接卡信息
ChassisBackplane 对象 机框背板信息
PassThroughCard 对象 直通卡信息
MezzCard 对象 Mezz卡信息
PCIeTransformCard 对象 PCIe转接卡信息
GPUBoard 对象 GPU板信息
FanBackplane 对象 风扇背板信息
PowerBackplane 对象 电源背板信息
HorizontalConnectionBo 对象 水平转接板信息
ard
MemoryBoard 对象 内存板信息
CPUBoard 对象 处理器板信息
IOBoard 对象 IO板信息
LeakDetectionCard 对象 漏液检测卡信息
CICCard 对象 CIC卡信息
### 3.4.17 查询指定扩展板卡资源信息
命令功能
查询服务器指定扩展板卡资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Boards/board_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 576

<!-- PDF 第 586 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-228 查询指定扩展板资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
board_id 扩展板资源的ID 可通过扩展板卡集合资源获
取。
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X- SessionService/Sessions创
Auth-Token”值用于鉴权 建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Boards/chassisMainBoard
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 577

<!-- PDF 第 587 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Boards/Members/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Boards/chassisMainBoard",
"@odata.type": "#HwBoard.v1_0_0.HwBoard",
"Id": "chassisMainBoard",
"Description": "MainBoard",
"Name": "chassisMainBoard",
"CardNo": 0,
"Status": {
"Health": "OK",
"Severity": "Informational",
"State": "Enabled"
},
"DeviceLocator": "MainBoard",
"DeviceType": "MainBoard",
"Location": "chassis",
"Manufacturer": "Huawei",
"ProductName": null,
"SerialNumber": "022JRVCNGB004253",
"PartNumber": "03022JRV",
"AssetTag": "%22",
"CPLDVersion": "1.11(U46)",
"PCBVersion": ".E",
"BoardName": "BC11HGSB",
"BoardId": "0x000e",
"ManufactureDate": "2016/11/16 Wed 20:23:00",
"AssociatedResource": null,
"PositionId": null,
"PowerWatts": null,
"FirmwareVersion": null,
"LinkWidthAbility": null,
"LinkSpeedAbility": null,
"LinkWidth": null,
"LinkSpeed": null,
"PchModel": null,
"SupportedRAIDLevels": null,
"FirmwareVersion": "0.05",
"WorkMode": null,
"M2Device1Presence": null,
"M2Device2Presence": null
}
响应码：200
输出说明
表3-229 指定扩展板卡资源信息
字段 类型 说明
@odata.context 字符串 指定扩展板卡资源模型的
OData描述信息
@odata.id 字符串 指定扩展板卡资源的访问
路径
@odata.type 字符串 指定扩展板卡资源的类型
Id 字符串 指定扩展板卡资源ID
Description 字符串 指定扩展板卡描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 578

<!-- PDF 第 588 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 指定扩展板卡资源名称
CardNo 数字 指定扩展板卡编号
Status 对象 指定扩展板卡的状态包
括：
● State：扩展板卡使能
状态
● Health：扩展板卡健康
状态
● Severity：扩展板卡的
自定义健康状态
DeviceLocator 字符串 指定扩展板卡的丝印
DeviceType 字符串 指定扩展板卡的类型
Location 字符串 指定扩展板卡的容器
Manufacturer 字符串 指定扩展板卡生产厂商
ProductName 字符串 指定扩展板卡产品名称
SerialNumber 字符串 指定扩展板卡序列号
PartNumber 字符串 指定扩展板卡部件号
AssetTag 字符串 指定扩展板卡资产标签
CPLDVersion 字符串 指定扩展板卡CPLD版本
PCBVersion 字符串 指定扩展板卡PCB版本
BoardName 字符串 指定扩展板卡单板名称
BoardId 字符串 指定扩展板卡单板Id
ManufactureDate 字符串 指定扩展板卡制造日期
AssociatedResource 字符串 指定扩展板卡的归属资源
PositionId 字符串 指定扩展板卡的位号
PowerWatts 字符串 指定扩展板卡的功率
FirmwareVersion 字符串 指定扩展板卡固件版本
LinkWidthAbility 字符串 指定扩展板卡的带宽规格
LinkSpeedAbility 字符串 指定扩展板卡的连接速率
规格
LinkWidth 字符串 指定扩展板卡的当前带宽
LinkSpeed 字符串 指定扩展板卡的当前速率
PchModel 字符串 当前主板PCH型号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 579

<!-- PDF 第 589 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SupportedRAIDLevels 字符串 Raid卡支持的raid级别
FirmwareVersion 字符串 指定扩展板卡的固件版本
说明
目前只有TaiShan200 IOB卡
支持
WorkMode 字符串 指定拓展板卡的工作模
式，取值如下：
● AMP：独立模式
● SMP：集成模式
说明
目前只有Atlas 800 (Model
9000)，Atlas 800 (Model
9010)及及Atlas 300
(Model 9000)的NPU卡支持
M2Device1Presence 布尔值 CIC卡的M.2卡槽位1在位
情况
说明
目前只有S920X05的 CIC卡
支持
M2Device2Presence 布尔值 CIC卡的M.2卡槽位2在位
情况
说明
目前只有S920X05的 CIC卡
支持
### 3.4.18 修改指定拓展板卡资源属性
命令功能
修改服务器指定扩展板卡资源属性。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Boards/board_id
请求头：
X-Auth-Token: auth_value
请求消息体：
{
"WorkMode": mode
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 580

<!-- PDF 第 590 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-230 修改指定扩展板资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
board_id 扩展板资源的ID 可通过扩展板卡集合资源获
取。
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X- SessionService/Sessions创
Auth-Token”值用于鉴权 建会话时获得
mode 指定拓展板卡的工作模式 AMP：独立模式
SMP：集成模式
说明
目前只有Atlas 800(Model
9000)，Atlas 800(Model
9010)及Atlas 300(Model
9000)的NPU卡支持
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 581

<!-- PDF 第 591 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
PATHC https://device_ip/redfish/v1/Chassis/1/Boards/mainboardNPUBoard1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
{
"WorkMode": “AMP”
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Boards/Members/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Boards/mainboardNPUBoard1",
"@odata.type": "#HwBoard.v1_0_0.HwBoard",
"Id": "mainboardNPUBoard1",
"Description": "GPUBoard",
"Name": "mainboardNPUBoard1",
"CardNo": 1,
"Status": {
"State": "Enabled",
"Severity": "Informational",
"Health": "OK"
},
"DeviceLocator": "NPUBoard1",
"DeviceType": "PCIeCardCarrierBoard",
"Location": "mainboard",
"Manufacturer": "Huawei",
"ProductName": null,
"SerialNumber": null,
"PartNumber": null,
"AssetTag": null,
"CPLDVersion": "1.00",
"PCBVersion": ".C",
"BoardName": "IT21SD4A",
"BoardId": "0x0093",
"ManufactureDate": "1996/01/01 Mon 00:00:00",
"AssociatedResource": null,
"PositionId": "U1152",
"PowerWatts": null,
"SupportedRAIDLevels": null,
"PchModel": null,
"LinkWidthAbility": null,
"LinkSpeedAbility": null,
"LinkWidth": null,
"LinkSpeed": null,
"WorkMode": "AMP",
"M2Device1Presence": null,
"M2Device2Presence": null
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 582

<!-- PDF 第 592 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-231 指定扩展板卡资源信息
字段 类型 说明
@odata.context 字符串 指定扩展板卡资源模型的
OData描述信息
@odata.id 字符串 指定扩展板卡资源的访问
路径
@odata.type 字符串 指定扩展板卡资源的类型
Id 字符串 指定扩展板卡资源ID
Description 字符串 指定扩展板卡描述信息
Name 字符串 指定扩展板卡资源名称
CardNo 数字 指定扩展板卡编号
Status 对象 指定扩展板卡的状态包
括：
● State：扩展板卡使能
状态
● Health：扩展板卡健康
状态
● Severity：扩展板卡的
自定义健康状态
DeviceLocator 字符串 指定扩展板卡的丝印
DeviceType 字符串 指定扩展板卡的类型
Location 字符串 指定扩展板卡的容器
Manufacturer 字符串 指定扩展板卡生产厂商
ProductName 字符串 指定扩展板卡产品名称
SerialNumber 字符串 指定扩展板卡序列号
PartNumber 字符串 指定扩展板卡部件号
AssetTag 字符串 指定扩展板卡资产标签
CPLDVersion 字符串 指定扩展板卡CPLD版本
PCBVersion 字符串 指定扩展板卡PCB版本
BoardName 字符串 指定扩展板卡单板名称
BoardId 字符串 指定扩展板卡单板Id
ManufactureDate 字符串 指定扩展板卡制造日期
AssociatedResource 字符串 指定扩展板卡的归属资源
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 583

<!-- PDF 第 593 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PositionId 字符串 指定扩展板卡的位号
PowerWatts 字符串 指定扩展板卡的功率
LinkWidthAbility 字符串 指定扩展板卡的带宽规格
LinkSpeedAbility 字符串 指定扩展板卡的连接速率
规格
LinkWidth 字符串 指定扩展板卡的当前带宽
LinkSpeed 字符串 指定扩展板卡的当前速率
PchModel 字符串 当前主板PCH型号
SupportedRAIDLevels 字符串 Raid卡支持的raid级别
FirmwareVersion 字符串 指定扩展板卡的固件版本
说明
目前只有TaiShan200 IOB卡
支持
WorkMode 字符串 指定拓展板卡的工作模
式，取值如下：
● AMP：独立模式
● SMP：集成模式
说明
目前只有Atlas 800 (Model
9000)，Atlas 800 (Model
9010)及Atlas 300 (Model
9000)的NPU卡支持
M2Device1Presence 布尔值 CIC卡的M.2卡槽位1在位
情况
说明
目前只有S920X05的 CIC卡
支持
M2Device2Presence 布尔值 CIC卡的M.2卡槽位2在位
情况
说明
目前只有S920X05的 CIC卡
支持
### 3.4.19 查询进风口历史温度资源信息
命令功能
查询进风口历史温度资源信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 584

<!-- PDF 第 594 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Thermal/
InletHistoryTemperature
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-232 查询进风口历史温度信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 585

<!-- PDF 第 595 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Thermal/InletHistoryTemperature
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Thermal/InletHistoryTemperature/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Thermal/InletHistoryTemperature",
"@odata.type": "#HwInletHistoryTemperature.v1_0_0.HwInletHistoryTemperature",
"Id": "InletHistoryTemperature",
"Name": "Inlet History Temperature",
"Description": "Inlet History Temperature",
"Data": [
{
"Time": "2018/07/23 15:38:06",
"InletTempCelsius": 26
},
{
"Time": "2018/07/23 15:48:06",
"InletTempCelsius": 26
}
]
}
响应码：200
输出说明
表3-233 进风口历史温度资源信息
字段 类型 说明
@odata.context 字符串 进风口历史温度资源的
OData描述信息
@odata.id 字符串 进风口历史温度资源的访
问路径
@odata.type 字符串 进风口历史温度资源的类
型
Id 字符串 进风口历史温度资源的ID
Description 字符串 进风口历史温度资源的描
述信息
Data 数组 进风口历史温度数据列表
Time 字符串 历史时间节点
InletTempCelsius 数字 进风口温度，单位为摄氏
度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 586

<!-- PDF 第 596 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.4.20 查询历史功率资源信息
命令功能
查询历史功率资源信息
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Power/PowerHistoryData
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-234 查询历史功率资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 587

<!-- PDF 第 597 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Power/PowerHistoryData
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Chassis/Members/1/Power/PowerHistoryData/$entity",
"@odata.id": "/redfish/v1/Chassis/1/Power/PowerHistoryData",
"@odata.type": "#HwPowerHistoryData.v1_0_0.HwPowerHistoryData",
"Id": "PowerHistoryData",
"Name": "Power History Data",
"Description": "Power History Data",
"Data": [
{
"Time": "2018/07/23 15:38:06",
"PowerWatts": 100,
"PowerAverageWatts": 100,
"PowerPeakWatts": 100
},
{
"Time": "2018/07/23 15:48:06",
"PowerWatts": 100,
"PowerAverageWatts": 100,
"PowerPeakWatts": 100
}
]
}
响应码：200
输出说明
表3-235 历史功率资源信息
字段 类型 说明
@odata.context 字符串 历史功率资源的OData描
述信息
@odata.id 字符串 历史功率资源的访问路径
@odata.type 字符串 历史功率资源的类型
Id 字符串 历史功率资源的ID
Description 字符串 历史功率资源的描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 588

<!-- PDF 第 598 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Data 数组 历史功率数据列表
Time 字符串 历史时间节点
PowerWatts 数字 功率值，单位为瓦特
PowerAverageWatts 数字 平均功率值，单位为瓦特
PowerPeakWatts 数字 峰值功率值，单位为瓦特
### 3.4.21 查询门限传感器列表资源信息
命令功能
查询服务器门限传感器列表资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/ThresholdSensors
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-236 查询门限传感器列表资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 589

<!-- PDF 第 599 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/ThresholdSensors
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/Chassis/1/ThresholdSensors",
"@odata.id": "/redfish/v1/Chassis/1/ThresholdSensors",
"@odata.type": "#HwThresholdSensor.HwThresholdSensor",
"Name": "ThresholdSensors",
"Sensors": [
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 590

<!-- PDF 第 600 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "Inlet Temp",
"Status": "ok",
"SensorId": 1
"Unit": "degrees C",
"ReadingValue": 26,
"UpperThresholdNonCritical": 46,
"UpperThresholdCritical": 48,
"UpperThresholdFatal": null,
"LowerThresholdNonCritical": null,
"LowerThresholdCritical": null,
"LowerThresholdFatal": null
}
]
}
响应码：200
输出说明
表3-237 查询门限传感器列表资源信息
字段 类型 说明
@odata.context 字符串 指定连续型传感器资源模
型的OData描述信息
@odata.id 字符串 指定连续型传感器资源的
访问路径
@odata.type 字符串 指定连续型传感器资源的
类型
Sensors 连续型传感器资源列表
Name 字符串 指定连续型传感器名称
Status 字符串 指定连续型传感器健康状
态
SensorId 数字 指定连续型传感器ID
Unit 字符串 指定连续型传感器当前值
的单位
ReadingValue 数字 指定连续型传感器的当前
值
UpperThresholdNonCritic 数字 指定连续型传感器的轻微
al 告警上门限值
UpperThresholdCritical 数字 指定连续型传感器的严重
告警上门限值
UpperThresholdFatal 数字 指定连续型传感器的紧急
告警上门限值
LowerThresholdNonCritic 数字 指定连续型传感器的轻微
al 告警下门限值
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 591

<!-- PDF 第 601 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
LowerThresholdCritical 数字 指定连续型传感器的严重
告警下门限值
LowerThresholdFatal 数字 指定连续型传感器的紧急
告警下门限值
### 3.4.22 查询离散型传感器列表资源信息
命令功能
查询服务器离散型传感器列表资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/DiscreteSensors
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-238 查询离散型传感器列表资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 592

<!-- PDF 第 602 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
chassis_id 机箱资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/DiscreteSensors
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/Chassis/1/DiscreteSensors",
"@odata.id": "/redfish/v1/Chassis/1/DiscreteSensors",
"@odata.type": "#HwDiscreteSensor.HwDiscreteSensor",
"Name": "DiscreteSensors",
"Sensors": [
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 593

<!-- PDF 第 603 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "LOM P1 Link Down",
"Status": "0x8000",
"SensorId": 1
}
]
}
响应码：200
输出说明
表3-239 查询离散型传感器列表资源信息
字段 类型 说明
@odata.context 字符串 指定离散型传感器资源模
型的OData描述信息
@odata.id 字符串 指定离散型传感器资源的
访问路径
@odata.type 字符串 指定离散型传感器资源的
类型
Sensors 离散型传感器资源列表
Name 字符串 指定离散型传感器名称
Status 字符串 指定离散型传感器健康状
态
SensorId 数字 指定离散型传感器ID
### 3.4.23 查询备电集合资源信息
命令功能
查询备电集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/BackupBatteryUnits
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 594

<!-- PDF 第 604 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-240 查询备电集合列表资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 管理资源的ID ● 针对TaiShan 200服务
器，取值为1
● 不支持高密服务器和刀
片服务器
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions
Auth-Token”值用于鉴权 创建会话时获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/BackupBatteryUnits
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata/Chassis/Members/1/BackupBatteryUnits/$entity",
"@odata.id": "/redfish/v1/Chassis/1/BackupBatteryUnits",
"@odata.type": "#HwBackupBatteryUnitCollection.HwBackupBatteryUnitCollection",
"Name": "BackupBatteryUnit Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/1/BackupBatteryUnits/0"
}
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 595

<!-- PDF 第 605 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-241 查询备电集合列表资源信息
字段 类型 说明
@odata.context 字符串 备电集合资源模型的
OData描述信息
@odata.id 字符串 备电集合资源的访问路径
@odata.type 字符串 备电集合资源的类型
Name 字符串 备电集合资源的名称
Members@odata.count 数字 备电资源数量
Members 备电集合资源列表
@odata.id 字符串 单个备电资源节点的访问
路径
### 3.4.24 查询备电单个资源信息
命令功能
查询指定备电单个资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/BackupBatteryUnits/
backupbattery_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-242 查询指定备电资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 管理资源的ID ● 针对TaiShan 200服务
器，取值为1
● 不支持高密服务器和刀
片服务器
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 596

<!-- PDF 第 606 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该 GET 请求时，必须 可通过/redfish/v1/
在“Headers”中携带“X- SessionService/Sessions创
Auth-Token”值用于鉴权 建会话时获得
backupbattery_id 备电资源的ID 查询指定资源信息
使用指南
目前只支持TaiShan 200 (Model 2280)服务器，其他服务器暂不支持。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/1/Boards/BackupBatteryUnits/0
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata/Chassis/Members/1/BackupBatteryUnits/Members/$entity",
"@odata.id": "/redfish/v1/Chassis/1/BackupBatteryUnits/0",
"@odata.type": "#HwBackupBatteryUnit.v1_0_0.HwBackupBatteryUnit",
"Id": 0,
"BoardName": "BC82BBUB",
"FirmwareVersion": "60.00.13T07",
"Status": {
"State": "Enabled",
"Severity": "Informational",
"Health": "OK"
},
"WorkingState": "FullCharged",
"WorkingHours": 3908,
"M2Device1Presence": false,
"M2Device2Presence": true,
"Battery": [
{
"FullChargedMilliWatts": 56880,
"RemainingPowerMilliWatts": 56880,
"RemainingPowerPercent": 100,
"Manufacturer": "Sunwoda",
"PartNumber": "67",
"RemainingHealthPercent": 100,
"RatedCapacityWattHour": 1000,
"DischargeTimes": 150,
"CellMaxTemperatureCelsius": 43,
"CellMinTemperatureCelsius": 40,
"DeviceLocator": "1-1",
"DischargeStatus": "Charging",
"BatteryStringVoltage": 57.112,
"BatteryStringCurrent": 0.000,
"BusbarVoltage": 54.507,
"CellMaxTempHigherThan60CelsiusTime": 17,
"DirectSamplingVoltage": 56.758,
"BusbarCurrentSampling": 0.0,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 597

<!-- PDF 第 607 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"BatteryCurrentSampling": 0.000,
"PowerOutputWatts": 0.000,
"CellVoltage": {
"CellVoltage1": 3.362,
"CellVoltage2": 3.361,
"CellVoltage3": 3.359,
"CellVoltage4": 3.358,
"CellVoltage5": 3.362,
"CellVoltage6": 3.361,
"CellVoltage7": 3.359,
"CellVoltage8": 3.362,
"CellVoltage9": 3.359,
"CellVoltage10": 3.361,
"CellVoltage11": 3.361,
"CellVoltage12": 3.358,
"CellVoltage13": 3.356,
"CellVoltage14": 3.359,
"CellVoltage15": 3.359,
"CellVoltage16": 3.359,
"CellVoltage17": 3.356,
"CellVoltage18": null
},
"CellTemperature": {
"CellTemperature1": 41,
"CellTemperature2": 41,
"CellTemperature3": 39,
"CellTemperature4": 39,
"CellTemperature5": 37,
"CellTemperature6": 37,
"CellTemperature7": 37,
"CellTemperature8": 37,
"CellTemperature9": 38,
"CellTemperature10": 39,
"CellTemperature11": 39,
"CellTemperature12": 39,
"CellTemperature13": 39,
"CellTemperature14": 39,
"CellTemperature15": 40,
"CellTemperature16": 40,
"CellTemperature17": 41,
"CellTemperature18": null
}
"SerialNumber": "2199056KEHEXK4000399",
"ProductionDate": "2019-04-16",
"Model": "4S3P-R0D-V07"
}
]
}
响应码：200
输出说明
表3-243 指定BBU资源信息
字段 类型 说明
@odata.context 字符串 备电资源模型的OData描
述信息
@odata.id 字符串 备电资源的访问路径
@odata.type 字符串 备电资源类型
Id 数字 备电资源ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 598

<!-- PDF 第 608 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BoardName 字符串 备电资源单板名称
M2Device1Presence 布尔值 备电资源的M.2盘槽位1在
位情况
M2Device2Presence 布尔值 备电资源的M.2盘槽位2在
位情况
FirmwareVersion 字符串 备电资源的固件版本
WorkingHours 字符串 备电资源工作时间
WorkingState 字符串 电池所处状态
● Offline - 离线状态
● Init - 初始状态
● Idle - 空闲状态
● Charging - 充电中
● FullCharged - 满电
● Discharging - 放电中
● OnlineTest - 在线测试
状态
● Protect - 保护
● Shutdown - 关机
● Sleep - 休眠
● Undefined - 未定义
Status 对象 指定备电资源的状态，包
括：
● Health：电池健康状态
● Severity：自定义健康
状态
● State：在位状态
Battery 对象数组 电池的配置信息
FullChargedMilliWatts 数字 电池满电容量
RemainingPowerMilliWat 数字 电池剩余电量
ts
RemainingPowerPercent 数字 电池剩余电量百分比
Manufacturer 字符串 电池生产厂商
SerialNumber 字符串 电池序列号
ProductionDate 字符串 电池生产日期
Model 字符串 电池型号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 599

<!-- PDF 第 609 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PartNumber 字符串 电池部件编码
RemainingHealthPercent 数字 电池老化程度
RatedCapacityWattHour 数字 电池额定容量
DischargeTimes 数字 电池放电次数
CellMaxTemperatureCelsi 数字 电池电芯最大温度
us
CellMinTemperatureCelsi 数字 电池电芯最小温度
us
DeviceLocator 字符串 丝印信息
DischargeStatus 字符串 充放电状态，包括：
● Charging
● Discharging
● FullyCharged
● Idle
● Unknown
BatteryStringVoltage 数字 电池组电压
BatteryStringCurrent 数字 电池组电流
BusbarVoltage 数字 母排电压
CellMaxTempHigherThan 数字 电芯最高温度高于60度时
60CelsiusTime 间
DirectSamplingVoltage 数字 电池直接采样电压
BusbarCurrentSampling 数字 母排侧电流采样
BatteryCurrentSampling 数字 电池侧电流采样
PowerOutputWatts 数字 输出功率
CellVoltage 对象 电芯电压
CellTemperature 对象 电芯温度
3.4.25 设置 U 位设备上下架
命令功能
用于设置该U位设备上架或下架。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 600

<!-- PDF 第 610 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/Chassis/Chassis_id/Oem/Huawei/Actions/
Chassis.SetDeviceInstalledStatus
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"InstalledState": install_state
}
参数说明
表3-244 控制机箱定位指示灯状态参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
Chassis _id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320 V2
服务器，取值还可以为
Enc，表示计算节点所在
的机框资源
● 针对设备U位信息，取值
可以为UN(N表示设备U
位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创
建会话时获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 601

<!-- PDF 第 611 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
install_state 字符串 U位设备上下架动作
● Installed – 设备上架
● Removed – 设备下架
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/Chassis/Rack/Oem/Huawei/Actions/Chassis.SetDeviceInstalledStatus
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
● 设置U位上架：
{
"InstalledState":"Installed"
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 602

<!-- PDF 第 612 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-245 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
### 3.4.26 查询交换集合资源信息
命令功能
查询交换集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Switches
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 603

<!-- PDF 第 613 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-246 查询交换集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为BladeN
（N表示节点槽位号），例如
“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块槽
位号），例如“Swi1”
针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取值还
可以为Enc，表示计算节点所在的机
框资源
auth_valu 执行该GET请求时，必须在 可通过/redfish/v1/
e “Headers”中携带“X-Auth- SessionService/Sessions创建会话
Token”值用于鉴权 时获得
使用指南
仅支持TCE系列mesh模块。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/chassis_id/Switches
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#SwitchCollection.SwitchCollection",
"@odata.id": "/redfish/v1/Chassis/Blade1/Switches",
"@odata.type": "#SwitchCollection.SwitchCollection",
"Name": "LAN Switch Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/Blade1/Switches/Mesh0"
}
]
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 604

<!-- PDF 第 614 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应码：200
输出说明
表3-247 查询交换集合资源信息
字段 类型 说明
@odata.context 字符串 交换集合资源模型的OData描述
信息
@odata.id 字符串 交换集合资源的访问路径
@odata.type 字符串 交换集合资源的类型
Name 字符串 交换集合资源的名称
Members@odata.coun 数字 交换资源数量
t
Members 交换资源列表
@odata.id 字符串 单个交换资源节点的访问路径
### 3.4.27 查询指定交换资源信息
命令功能
查询指定交换资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Switches/switch_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-248 查询交换资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 605

<!-- PDF 第 615 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
chassis_id 机箱资源的ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为BladeN
（N表示节点槽位号），例如
“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块槽
位号），例如“Swi1”
针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取值还
可以为Enc，表示计算节点所在的机
框资源
switch_id 交换资源的ID 可通过交换集合资源获取
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X-Auth- SessionService/Sessions创建会话
Token”值用于鉴权 时获得
使用指南
仅支持TCE系列计算板端口。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/chassis_id/Switches/switch_id
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Switch.Switch",
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0",
"@odata.type": "#Switch.v1_1_2.Switch",
"Name": "LAN Switch",
"Ports": {
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports"
},
"Oem": {
"Huawei": {
"Status": "Valid"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 606

<!-- PDF 第 616 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-249 查询交换资源信息
字段 类型 说明
@odata.context 字符串 交换资源模型的OData描述信息
@odata.id 字符串 交换资源的访问路径
@odata.type 字符串 交换资源的类型
Name 字符串 交换资源的名称
Ports 对象 交换端口资源列表导航
@odata.id 字符串 交换端口集合资源的访问路径
Oem.Huawei 自定义属性
Status 字符串 当前交换节点的有效性
Invalid：节点无效
（没有正常启动或者没有在位）
Valid：节点有效
### 3.4.28 查询交换端口集合资源信息
命令功能
查询交换端口集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Switches/switch_id/Ports
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-250 查询交换端口集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 607

<!-- PDF 第 617 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
chassis_id 机箱资源的ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为BladeN
（N表示节点槽位号），例如
“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块槽
位号），例如“Swi1”
针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取值还
可以为Enc，表示计算节点所在的机
框资源
switch_id 交换资源的ID 可通过查询交换集合资源获取
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X-Auth- SessionService/Sessions创建会话
Token”值用于鉴权 时获得
使用指南
仅支持TCE系列计算板板端口。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/chassis_id/Switches/switch_id/Ports
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#PortCollection.PortCollection",
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports",
"@odata.type": "#PortCollection.PortCollection",
"Name": "Lan Switch Port Collection",
"Members@odata.count": 17,
"Members": [
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/DPORT_0"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/DPORT_1"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_0"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_1"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 608

<!-- PDF 第 618 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_2"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_3"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_4"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_5"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/MESH_6"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_2"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_3"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_4"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_5"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_6"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_7"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_8"
},
{
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/ITF_9"
}
]
}
响应码：200
输出说明
表3-251 查询交换端口集合资源信息
字段 类型 说明
@odata.context 字符串 交换端口集合资源模型的OData
描述信息
@odata.id 字符串 交换端口集合资源的访问路径
@odata.type 字符串 交换端口集合资源的类型
Name 字符串 交换端口集合资源的名称
Members@odata.coun 数字 交换端口的资源数量
t
Members 交换端口资源列表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 609

<!-- PDF 第 619 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 单个交换端口资源节点的访问路
径
### 3.4.29 查询指定交换端口资源信息
命令功能
查询指定交换端口资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Chassis/chassis_id/Switches/switch_id/Ports/
Port_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-252 查询交换端口资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
chassis_id 机箱资源的ID ● 针对机架服务器，取值为1
● 针对高密服务器，取值为BladeN
（N表示节点槽位号），例如
“Blade1”
● 针对刀片服务器，取值可以为
BladeN（N表示计算节点槽位
号）或SwiN（N表示交换模块槽
位号），例如“Swi1”
针对X6800 V5，X6000 V5，
G5500，XA320 V2服务器，取值还
可以为Enc，表示计算节点所在的机
框资源
switch_id 交换资源的ID 可通过查询交换集合资源获取
port_id 交换端口资源的ID Id是交换网口编号，可通过查询指定
端口集合资源获取端口号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 610

<!-- PDF 第 620 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须在 可通过/redfish/v1/
“Headers”中携带“X-Auth- SessionService/Sessions创建会话
Token”值用于鉴权 时获得
使用指南
仅支持TCE系列计算板端口。
使用实例
请求样例：
GET https://device_ip/redfish/v1/Chassis/chassis_id/Switches/switch_id/Ports/Port_id
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Port.Port",
"@odata.id": "/redfish/v1/Chassis/Blade5/Switches/Mesh0/Ports/Dport_0",
"@odata.type": "#Port.v1_1_2.Port",
"Name": "Lan Switch Port Attribute",
"PortId": "DPORT_0",
"MaxSpeedGbps": 100,
"Oem": {
"Huawei": {
"Mtu": 9220,
"Pvid": 1,
"LoopMode": "NonLoop",
"LinkStatus": "LinkUp",
"PortEnable": "Enable",
"Autonego": "Disable",
"Duplex": "Full-Duplex",
"WorkRate(bps)": "100(G)",
"Statistics": {
"TotalOctetsReceived": 980,
"TotalOctetsTransmitted": 1044,
"UnicastPacketsReceived": 0,
"MulticastPacketsReceived": 10,
"BroadcastPacketsReceived": 2,
"UnicastPacketsTransmitted": 0,
"MulticastPacketsTransmitted": 10,
"BroadcastPacketsTransmitted": 3,
"TotalDiscardsReceived": 0,
"TotalDiscardsTransmitted": 0,
"TotalErrorReceived": 0,
"TotalErrorTransmitted": 0
}
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 611

<!-- PDF 第 621 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-253 查询交换端口资源信息
字段 类型 说明
@odata.context 字符串 交换端口资源模型的OData描述
信息
@odata.id 字符串 交换端口资源的访问路径
@odata.type 字符串 交换端口资源的类型
Name 字符串 交换端口资源的名称
PortId 字符串 指定交换端口的名称
MaxSpeedGbps 数字 指定交换端口的最大速率
Oem.Huawei 自定义属性
PeerBladeId 字符串 指定Mesh互连端口连接的对端槽
位（仅支持Mesh互连端口
MESH_0~MESH_6）
PeerPortId 字符串 指定Mesh互连端口连接的对端端
口（仅支持Mesh互连端口
MESH_0~MESH_6）
Mtu 数字 指定交换端口的最大传输单元
Pvid 数字 指定交换端口的缺省虚拟局域网
ID
LinkStatus 字符串 指定交换端口的链路状态
LinkUp
LinkDown
PortEnable 字符串 指定交换端口的端口使能
Enable
Disable
LoopMode 字符串 指定交换端口的环回模式
Loop
NonLoop
Autonego 字符串 指定交换端口的自协商状态
Enable
Disable
null
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 612

<!-- PDF 第 622 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Duplex 字符串 指定交换端口的双工模式
Enable
Disable
null
WorkRate 字符串 指定交换端口的速率
Statistic 指定交换端口的统计信息
TotalOctetsReceived 数字 指定交换端口收包总字节数
TotalOctetsTransmitte 数字 指定交换端口发包总字节数
d
UnicastPacketsReceive 数字 指定交换端口单播收包总包数
d
MulticastPacketsRecei 数字 指定交换端口多播收包总包数
ved
BroadcastPacketsRecei 数字 指定交换端口广播收包总包数
ved
UnicastPacketsTransmi 数字 指定交换端口单播发包总包数
tted
MulticastPacketsTrans 数字 指定交换端口多播发包总包数
mitted
BroadcastPacketsTrans 数字 指定交换端口广播发包总包数
mitted
TotalDiscardsReceived 数字 指定交换端口收包方向丢包总包
数
TotalDiscardsTransmitt 数字 指定交换端口发包方向丢包总包
ed 数
TotalErrorReceived 数字 指定交换端口收包方向错包总包
数
TotalErrorTransmitted 数字 指定交换端口发包方向错包总包
数
3.5 SessionService 资源的操作
SessionService资源的属性及各属性支持的操作如表3-254所示。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 613

<!-- PDF 第 623 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
表3-254 SessionService资源属性
URL 属性 说明 操作
/redfish/v1/ Id SessionService资源的ID GET
SessionService
Name SessionService资源的名称 GET
SessionTimeo 会话服务超时时长 GET/
ut PATCH
Sessions 会话列表的访问路径 GET
/redfish/v1/ Name 会话资源的名称 GET
SessionService/
Members@od 当前会话数量 GET
Sessions
ata.count
Members 会话资源列表，提供所有会话 GET
URL的引用
– 会话集合资源 POST
/redfish/v1/ – 指定会话资源 DELETE
SessionService/
Id 指定会话资源的唯一标识 GET
Sessions/
session_id
Name 指定会话的名称 GET
Oem 指定会话的自定义属性 GET
### 3.5.1 查询会话服务信息
命令功能
查询服务器当前会话服务的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/SessionService
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 614

<!-- PDF 第 624 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-255 查询会话服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/SessionService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#SessionService",
"@odata.id": "/redfish/v1/SessionService",
"@odata.type": "#SessionService.v1_0_2.SessionService",
"Id": "SessionService",
"Name": "Session Service",
"SessionTimeout": 3600,
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
},
"Oem": {
"Huawei": {
"WebSessionTimeoutMinutes": 480,
"WebSessionMode": "Shared"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 615

<!-- PDF 第 625 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-256 SessionService资源信息
字段 类型 说明
@odata.context 字符串 SessionService资源模型的
OData描述信息
@odata.id 字符串 SessionService资源节点的
访问路径
@odata.type 字符串 SessionService资源类型
Id 字符串 SessionService资源的ID
Name 字符串 SessionService资源的名称
SessionTimeout 数字 Redfish会话超时时长
Sessions 会话列表
@odata.id 字符串 会话列表的访问路径
Oem/Huawei 自定义属性
WebSessionTimeoutMinu 数字 Web会话超时时长
tes
WebSessionMode 字符串 Web会话模式
### 3.5.2 修改会话服务信息
命令功能
修改服务器当前会话服务的超时时间。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/SessionService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"SessionTimeout": time，
"Oem": {
"Huawei": {
"WebSessionTimeoutMinutes": webtimeout,
"WebSessionMode": mode
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 616

<!-- PDF 第 626 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
}
}
参数说明
表3-257 修改会话服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对会话资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
time Redfish会话超时时间 30～86400的整数，单位
为秒
webtimeout Web会话超时时间 5～480的整数，单位为分
mode Web会话模式 ● Shared：共享模式，一
个账号可以同时登录多
次
● Private：独占模式，一
个账号同时只能登录一
次
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/SessionService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 617

<!-- PDF 第 627 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"SessionTimeout": 1800，
"Oem": {
"Huawei": {
"WebSessionTimeoutMinutes": 400,
"WebSessionMode": "Shared"
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#SessionService",
"@odata.id": "/redfish/v1/SessionService",
"@odata.type": "#SessionService.v1_0_2.SessionService",
"Id": "SessionService",
"Name": "Session Service",
"SessionTimeout": 1800,
"Sessions": {
"@odata.id": "/redfish/v1/SessionService/Sessions"
}，
"Oem": {
"Huawei": {
"WebSessionTimeoutMinutes": 400,
"WebSessionMode": "Shared"
}
}
}
响应码：200
输出说明
表3-258 SessionService资源信息
字段 类型 说明
@odata.context 字符串 SessionService资源模型的
OData描述信息
@odata.id 字符串 SessionService资源节点的
访问路径
@odata.type 字符串 SessionService资源类型
Id 字符串 SessionService资源的ID
Name 字符串 SessionService资源的名称
SessionTimeout 数字 Redfish会话超时时长
Sessions 会话列表
@odata.id 字符串 会话列表的访问路径
WebSessionTimeoutMinu 数字 Web会话超时时长
tes
WebSessionMode 字符串 Web会话模式
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 618

<!-- PDF 第 628 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.5.3 创建会话
命令功能
创建新会话。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/SessionService/Sessions
请求头：
Content-Type: header_type
请求消息体：
{
"UserName":name,
"Password":password,
"Oem":{
"Huawei":{
"Domain":domain
}
}
}
参数说明
表3-259 创建会话参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
name 新建会话对应的用户 iBMC系统的用户
password 新建会话对应的用户的密 iBMC系统的用户对应的密
码 码
domain 用户所在的域，可选参 ● LocaliBMC----本地用
数，无此参数时默认为 户
AutomaticMatching
● AutomaticMatching---
-先匹配本地用户，再
依次匹配LDAP用户
● LDAP的用户域----只匹
配指定LDAP域的用户
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 619

<!-- PDF 第 629 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
在对服务器的Redfish操作过程中，该POST操作是首先要执行的。因为后续大部分操
作，都需要在“Headers”中携带“X-Auth-Token”值用于鉴权，而“X-Auth-
Token”可通过本操作获得。
使用实例
请求样例：
POST https://device_ip/redfish/v1/SessionService/Sessions
请求头：
Content-Type: application/json
请求消息体：
{
"UserName": "username",
"Password": "password"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Session.Session",
"@odata.id": "/redfish/v1/SessionService/Sessions/461360e420ee911d",
"@odata.type": "#Session.v1_0_2.Session",
"Id": "461360e420ee911d",
"Name": "User Session",
"Oem": {
"Huawei": {
"UserAccount": "test1",
"LoginTime": "2017-08-05T14:28:18+00:00",
"UserIP": "10.10.10.1",
"UserTag": "Redfish",
"MySession": false,
"UserId": 4,
"UserValidDays": null,
"AccountInsecurePromptEnabled": false,
"UserRole": ["Administrator"]
}
}
}
响应码：201
响应头样例：
Cache-Control → max-age=0, no-cache, no-store, must-revalidate
Connection → Keep-Alive
Content-Length → 392
Content-Security-Policy → default-src 'none'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; connect-src 'self';
img-src 'self'; frame-src 'self'; font-src 'self'; object-src 'self'; style-src 'self' 'unsafe-inline'
Content-Type → application/json;charset=utf-8
Date → Wed, 17 May 2017 13:26:45 GMT
ETag → W/"49652606"
Expires → 0
Keep-Alive → timeout=1, max=32
Location → /redfish/v1/SessionService/Sessions/8925f1599a34e7cc
OData-Version → 4.0
Strict-Transport-Security → max-age=31536000; includeSubDomains
X-Auth-Token → f38d4148774822d02e4fe8e5bd85ad41
X-Content-Type-Options → nosniff
X-Frame-Options → SAMEORIGIN
X-XSS-Protection → 1; mode=block
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 620

<!-- PDF 第 630 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-260 创建会话资源信息
字段 类型 说明
@odata.context 字符串 新创建会话资源模型的
OData描述信息
@odata.id 字符串 新创建会话资源的访问路
径
说明
您可以访问该资源，获取该
会话的详细信息。
@odata.type 字符串 新创建会话资源的类型
Id 字符串 新创建会话资源的唯一标
识
Name 字符串 新创建会话的名称
Oem 该会话的参数
UserAccount 字符串 新创建会话对应的用户
LoginTime 字符串 新创建会话的创建时间
UserIP 字符串 新创建会话对应的用户的
地址
UserTag 字符串 新创建会话对应的登录接
口
● GUI
● CLI
● Redfish
● VNC
● KVM
MySession 布尔 表示新创建会话是否为当
前用户所创建。
● 是：true
● 否：false
UserId 数字 用户ID
UserValidDays 数字 用户账号有效期
AccountInsecurePromptE 布尔 用户账号不安全提示使能
nabled
UserRole 字符串数组 用户角色
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 621

<!-- PDF 第 631 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.5.4 查询会话集合资源信息
命令功能
查询服务器当前会话集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/SessionService/Sessions
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-261 查询会话集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/SessionService/Sessions
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#SessionService/Sessions/$entity",
"@odata.id": "/redfish/v1/SessionService/Sessions",
"@odata.type": "#SessionCollection.SessionCollection",
"Name": "Session Collection",
"Members@odata.count": 6,
"Members": [
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 622

<!-- PDF 第 632 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/SessionService/Sessions/89abd1ef7686e27c"
},
{
"@odata.id": "/redfish/v1/SessionService/Sessions/49b1cae017c90672"
},
{
"@odata.id": "/redfish/v1/SessionService/Sessions/b65fe6a850bad141"
},
{
"@odata.id": "/redfish/v1/SessionService/Sessions/28e6328de3853cdd"
},
]
}
响应码：200
输出说明
表3-262 会话集合资源信息
字段 类型 说明
@odata.context 字符串 会话资源模型的OData描
述信息
@odata.id 字符串 会话资源节点的访问路径
@odata.type 字符串 会话资源类型
Name 字符串 会话资源的名称
Members@odata.count 数字 当前会话数量
Members 会话列表
@odata.id 字符串 单个会话资源节点的访问
路径
### 3.5.5 查询指定会话资源信息
命令功能
查询服务器指定会话资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/SessionService/Sessions/session_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 623

<!-- PDF 第 633 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-263 查询指定会话资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
session_id 指定会话的ID 可通过会话集合资源获
得。
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/SessionService/Sessions/89abd1ef7686e27c
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Session.Session",
"@odata.id": "/redfish/v1/SessionService/Sessions/89abd1ef7686e27c",
"@odata.type": "#Session.v1_0_2.Session",
"Id": "89abd1ef7686e27c",
"Name": "User Session",
"Oem": {
"UserAccount": "root",
"LoginTime": "2016-09-09T19:48:28+00:00",
"UserIP": "10.10.10.3",
"UserTag": "Redfish",
"MySession": false,
"UserId": 4,
"UserValidDays": null,
"AccountInsecurePromptEnabled": false,
"UserRole": ["Administrator"]
}
}
响应码：200
输出说明
表3-264 指定会话信息
字段 类型 说明
@odata.context 字符串 指定会话资源模型的访问
路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 624

<!-- PDF 第 634 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 指定会话资源节点的访问
路径
@odata.type 字符串 指定会话资源类型
Id 字符串 指定会话资源的唯一标识
Name 字符串 指定会话的名称
Oem 该会话的参数
UserAccount 字符串 该会话对应的用户
LoginTime 字符串 该会话的创建时间
UserIP 字符串 该会话对应的用户的地址
UserTag 字符串 该会话对应的登录接口
● GUI
● CLI
● Redfish
● VNC
● KVM
MySession 布尔 表示查询的会话是否为当
前用户所创建。
● 是：true
● 否：false
UserId 数字 用户ID
UserValidDays 数字 用户账号有效期
AccountInsecurePromptE 布尔 用户账号不安全提示使能
nabled
UserRole 字符串数组 用户角色
### 3.5.6 删除指定会话
命令功能
删除指定会话。
命令格式
操作类型：DELETE
URL：https://device_ip/redfish/v1/SessionService/Sessions/session_id
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 625

<!-- PDF 第 635 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-265 删除指定会话参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
session_id 待删除的会话ID 在查询会话列表的返回信
息中包含各会话的
session_id，可用于删除指
定会话信息
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
使用指南
无
使用实例
请求样例：
DELETE https://device_ip/redfish/v1/SessionService/Sessions/d0f0593601de6483
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 626

<!-- PDF 第 636 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-266 删除指定会话信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 Sessions资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.5.7 创建 Web 会话
命令功能
创建新会话，Web使用此会话可通过Redfish接口获取和设置信息。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/SessionService/Sessions
请求头：
Content-Type: header_type
From: interface
请求消息体：
{
"UserName":name,
"Password":password,
"Oem":{
"Huawei":{
"Domain":domain
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 627

<!-- PDF 第 637 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-267 创建Web会话参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
interface 目前仅在Web页面创建 WebUI
Redfish会话时使用
name 新建会话对应的用户 iBMC系统的用户
password 新建会话对应的用户的密 iBMC系统的用户对应的密
码 码
domain 用户所在的域，可选参 ● LocaliBMC----本地用
数，无此参数时默认为 户
AutomaticMatching
● AutomaticMatching---
-先匹配本地用户，再
匹配Kerberos用户，最
后依次匹配LDAP用户
● LDAP的用户域----只匹
配指定LDAP域的用户
● Kerberos的用户域----
只匹配指定Kerberos域
的用户
● KerberosSSO----单点
登录用户
使用指南
Web对服务器的Redfish接口调用前，该请求需要先执行。因为后续大部分操作，都需
要“Headers”中携带“Cookie”值用于鉴权，“Token”值用于防止CSRF攻击。这些
信息可通过该请求响应头中“Set-Cookie”、“Token”获得。
使用实例
请求样例：
POST https://device_ip/redfish/v1/SessionService/Sessions
请求头：
Content-Type: application/json
From：WebUI
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 628

<!-- PDF 第 638 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"UserName": "username",
"Password": "password"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Session.Session",
"@odata.id": "/redfish/v1/SessionService/Sessions/461360e420ee911d",
"@odata.type": "#Session.v1_0_2.Session",
"Id": "461360e420ee911d",
"Name": "User Session",
"Oem": {
"Huawei": {
"UserAccount": "test1",
"LoginTime": "2017-08-05T14:28:18+00:00",
"UserIP": "10.10.10.1",
"LastLoginTime": "2019-03-07T19:35:21+00:00",
"LastLoginIP": "192.168.2.100",
"UserTag": "GUI",
"MySession": false,
"UserId": 4,
"UserValidDays": null,
"AccountInsecurePromptEnabled": false,
"UserRole": ["Administrator"],
"Actions": {
"#Session.RefreshActivationState": {
"target": "/redfish/v1/SessionService/Sessions/461360e420ee911d/Oem/Huawei/Actions/
Session.RefreshActivationState",
"@Redfish.ActionInfo": "/redfish/v1/SessionService/Sessions/461360e420ee911d/
RefreshActivationStateActionInfo"
}
}
}
}
}
响应码：201
响应头样例：
Cache-Control →max-age=0, no-cache, no-store, must-revalidate
Connection →Keep-Alive
Content-Length →476
Content-Security-Policy →default-src 'none'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; connect-src 'self'
wss://*:*; img-src 'self' data:; frame-src 'self'; font-src 'self'; object-src 'self'; style-src 'self' 'unsafe-inline'
Content-Type →application/json;charset=utf-8
Date →Wed, 28 Nov 2018 10:21:17 GMT
Expires →0
From →WebUI
Keep-Alive →timeout=1, max=32
Location →/redfish/v1/SessionService/Sessions/759d12915010ef9c
OData-Version →4.0
Set-Cookie →SessionId=b2a8ab46d51a8add88618495bcbf99d5; path=/; secure; httponly
Strict-Transport-Security →max-age=31536000; includeSubDomains
Token →172c4234fc85636c4a0130681fbac4a6
X-Content-Type-Options →nosniff
X-Frame-Options →SAMEORIGIN
X-XSS-Protection →1; mode=block
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 629

<!-- PDF 第 639 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-268 创建Web会话资源信息
字段 类型 说明
@odata.context 字符串 新创建会话资源模型的
OData描述信息
@odata.id 字符串 新创建会话资源的访问路
径
说明
您可以访问该资源，获取该
会话的详细信息。
@odata.type 字符串 新创建会话资源的类型
Id 字符串 新创建会话资源的唯一标
识
Name 字符串 新创建会话的名称
Oem 该会话的参数
UserAccount 字符串 新创建会话对应的用户
LoginTime 字符串 新创建会话的创建时间
UserIP 字符串 新创建会话对应的用户的
地址
LastLoginTime 字符串 当前用户上次创建会话的
时间，仅支持本地用户
LastLoginIP 字符串 当前用户上次登录的IP地
址，仅支持本地用户
UserTag 字符串 新创建会话对应的登录接
口
● GUI
MySession 布尔 表示新创建会话是否为当
前用户所创建。
● 是：true
● 否：false
UserId 数字 用户ID
UserValidDays 数字 用户账号有效期
AccountInsecurePromptE 布尔 用户账号不安全提示使能
nabled
UserRole 字符串数组 用户角色
Set-Cookie 字符串 后续操作的鉴权标识
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 630

<!-- PDF 第 640 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Token 字符串 后续操作的CSRF防护标识
3.5.8 Web 执行操作
命令功能
使用Web会话通过Redfish接口执行查询、设置操作。所有请求中不再携带X-Auth-
Token，所有操作响应头中不再返回“ETag”参数，PATCH操作请求头不再携带“If-
Match”。
命令格式
操作类型：GET、POST、PATCH、DELETE
URL：https://device_ip/redfish/v1/SessionService/Sessions
请求头：
From: interface
Token：token
Cookie：SessionId=sessionid
请求消息体：
无
参数说明
表3-269 创建会话参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
interface 目前仅在Web页面创建 WebUI
Redfish会话时使用执行该
请求时，必须在
“Headers”中携带
“From：WebUI”
token 执行该请求时，必须在 可通过/redfish/v1/
“Headers”中携带 SessionService/Sessions
“Token：xxx”用于CSRF 创建Web会话时获得
防护
sessionid 执行该请求时，必须在 可通过/redfish/v1/
“Headers”中携带 SessionService/Sessions
“Cookie： 创建Web会话时获得
SessionId=xxx”用于鉴权
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 631

<!-- PDF 第 641 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
Get https://device_ip/redfish/v1/SessionService/Sessions
请求头：
Content-Type: application/json
From：WebUI
Token：172c4234fc85636c4a0130681fbac4a6
Cookie：SessionId=b2a8ab46d51a8add88618495bcbf99d5
请求消息体：
无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#SessionService/Sessions/$entity",
"@odata.id": "/redfish/v1/SessionService/Sessions",
"@odata.type": "#SessionCollection.SessionCollection",
"Name": "Session Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/SessionService/Sessions/759d12915010ef9c"
}
]
}
响应码：200
响应头样例：
Allow →GET,POST
Cache-Control →max-age=0, no-cache, no-store, must-revalidate
Connection →Keep-Alive
Content-Length →324
Content-Security-Policy →default-src 'none'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; connect-src 'self'
wss://*:*; img-src 'self' data:; frame-src 'self'; font-src 'self'; object-src 'self'; style-src 'self' 'unsafe-inline'
Content-Type →application/json;charset=utf-8
Date →Wed, 28 Nov 2018 10:47:25 GMT
Expires →0
Keep-Alive →timeout=1, max=32
Link →</redfish/v1/SchemaStore/en/SessionCollection.json>;rel=describedby
OData-Version →4.0
Strict-Transport-Security →max-age=31536000; includeSubDomains
X-Content-Type-Options →nosniff
X-Frame-Options →SAMEORIGIN
X-XSS-Protection →1; mode=block
3.5.9 Web 二次认证
命令功能
在Web页面操作中，二次认证包括：修改VNC资源属性（仅VNC密码需要二次认
证）、创建新用户、删除用户、修改指定用户信息、SSH公钥导入、SSH公钥删除、修
改自定义角色权限、修改指定域控制器、修改SNMPV3加密密码的信息。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 632

<!-- PDF 第 642 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/Accounts
请求头：
Content-Type: header_type
From: interface
Token：token
Cookie：SessionId=sessionid
Reauth-Key：password
请求消息体：
{
"UserName":username,
"Password":password,
"RoleId":role
}
参数说明
表3-270 创建会话参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
interface 目前仅在Web页面创建 WebUI
Redfish会话时使用执行该
请求时，必须在
“Headers”中携带
“From：WebUI”
token 执行该请求时，必须在 可通过/redfish/v1/
“Headers”中携带 SessionService/Sessions
“Token：xxx”用于CSRF 创建Web会话时获得
防护
sessionid 执行该请求时，必须在 可通过/redfish/v1/
“Headers”中携带 SessionService/Sessions
“Cookie： 创建Web会话时获得
SessionId=xxx”用于鉴权
password 当前登录用的密码，用于 –
二次认证
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 633

<!-- PDF 第 643 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST https://device_ip/redfish/v1/AccountService/Accounts
请求头：
Content-Type: application/json
From: WebUI Token：172c4234fc85636c4a0130681fbac4a6
Cookie：SessionId=b2a8ab46d51a8add88618495bcbf99d5
Reauth-Key：Admin@9000
请求消息体：
{
"UserName":"username",
"Password":"password",
"RoleId":"Administrator"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts/4",
"@odata.type": "#ManagerAccount.v1_0_2.ManagerAccount",
"Id": "4",
"Name": "User Account",
"Password": null,
"UserName": "username",
"RoleId": "Administrator",
"Locked": false,
"Enabled": true,
"Oem": {
"Huawei": { "AccountInsecurePromptEnabled": false,
"MutualAuthClientCert": null,
"SSHPublicKeyHash": null,
"LoginInterface": [
"Web",
"SNMP",
"IPMI",
"SSH",
"SFTP",
"Local",
"Redfish"
],
"SNMPEncryptPwdInit": false,
"LoginRule": [ ],
"PasswordValidityDays": 1,
"Actions": {
"#Account.ImportMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.ImportMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/
ImportMutualAuthClientCertActionInfo"
},
"#Account.DeleteMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.DeleteMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/
DeleteMutualAuthClientCertActionInfo"
},
"#Account.ImportSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.ImportSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/ImportSSHPublicKeyActionInfo"
},
"#Account.DeleteSSHPublicKey": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 634

<!-- PDF 第 644 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.DeleteSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/DeleteSSHPublicKeyActionInfo"
}
}
}
},
"Links": {
"Role": {
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
}
}
}
响应码：201
3.5.10 刷新 Web 会话活跃状态
命令功能
刷新当前会话的活跃状态。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/SessionService/Sessions/
461360e420ee911d/Oem/Huawei/Actions/Session.RefreshActivationState
请求头：
Content-Type: header_type
From: interface
Token：token
Cookie：SessionId=sessionid
请求消息体：
{ "Mode":modetype
}
参数说明
表3-271 刷新会话活跃状态参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
interface 目前仅在Web页面创建 WebUI
Redfish会话时使用执行该
请求时，必须在
“Headers”中携带
“From：WebUI”
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 635

<!-- PDF 第 645 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
token 执行该请求时，必须在 可通过/redfish/v1/
“Headers”中携带 SessionService/Sessions
“Token：xxx”用于CSRF 创建Web会话时获得
防护
sessionid 执行该请求时，必须在 可通过/redfish/v1/
“Headers”中携带 SessionService/Sessions
“Cookie： 创建Web会话时获得
SessionId=xxx”用于鉴权
modetype 会话刷新类型 支持的会话刷新类型：
● Activate：当前会话活
跃时长重置为Web最大
超时时长
● Deactivate：当前会话
10秒钟后失效
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/SessionService/Sessions/461360e420ee911d/Oem/Huawei/Actions/
Session.RefreshActivationState
请求头：
Content-Type: application/json From: WebUI Token：172c4234fc85636c4a0130681fbac4a6 Cookie：
SessionId=b2a8ab46d51a8add88618495bcbf99d5
Token：172c4234fc85636c4a0130681fbac4a6
请求消息体：
{ "Mode":"Activate" }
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
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 636

<!-- PDF 第 646 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应码：200
3.6 AccountService 资源的操作
AccountService资源的属性及各属性支持的操作如表3-272所示。
表3-272 AccountService资源属性
URL 属性 说明 操作
/redfish/v1/ Id 用户服务资源ID GET
AccountService
Name 用户服务资源名称 GET
AccountLocko 允许输入错误密码的次数 GET/
utThreshold PATCH
AccountLocko 用户登录失败后被锁定的锁定时 GET/
utDuration 长 PATCH
MinPasswordL 密码最小长度 GET
ength
MaxPassword 密码最大长度 GET
Length
Oem 自定义属性 GET/
PATCH/
POST
Accounts 用户集合资源节点的访问路径 GET
Roles 角色集合资源节点的访问路径 GET
PrivilegeMap 权限映射资源节点的访问路径 GET
/redfish/v1/ Name 用户集合资源名称 GET
AccountService/
Members@od 用户资源数量 GET
Accounts
ata.count
Members 用户列表，提供所有用户URL的 GET
引用
– 用户集合资源 POST
/redfish/v1/ – 指定用户 DELETE
AccountService/
Id 用户资源ID GET
Accounts/
account_id
Name 用户资源名称 GET
UserName 用户名 GET/
PATCH
Password 用户密码 GET/
PATCH
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 637

<!-- PDF 第 647 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
RoleId 用户权限 GET/
PATCH
Locked 用户锁定状态 GET/
PATCH
Enabled 用户使能状态 GET/
PATCH
Oem 用户自定义信息 GET/
PATCH/
POST
Links 该用户资源相关链接信息 GET
/redfish/v1/ Id 权限映射资源的ID GET
AccountService/
Name 权限映射资源的名称 GET
Accounts/
PrivilegeMap
PrivilegesUsed 支持使用的权限 GET
OEMPrivileges 支持使用的自定义权限 GET
Used
Mappings 实体与权限映射关系 GET/
PATCH/
POST
Entity 归属资源类 GET/
PATCH/
POST
OperationMap 支持的操作以及操作的权限 GET/
PATCH/
POST
/redfish/v1/ Name 角色集合资源名称 GET
AccountService/
Members@od 角色资源数量 GET
Roles
ata.count
Members 角色资源列表，提供所有角色类 GET
型URL的引用
/redfish/v1/ Id 角色资源ID GET
AccountService/
Name 角色资源名称 GET
Roles/role_id
IsPredefined 指定权限是否已预定义 GET
AssignedPrivil Redfish定义的允许指定权限管理 GET/
eges 的属性 PATCH
OemPrivileges 自定义的允许指定权限管理的属 GET/
性 PATCH
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 638

<!-- PDF 第 648 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
/redfish/v1/ Id Ldap服务资源ID GET
AccountService/
Name Ldap服务资源名称 GET
LdapService
LdapServiceEn Ldap功能使能 GET/
abled PATCH
LdapControlle 域控制器集合 GET
rs
/redfish/v1/ Name 域控制器集合名称 GET
AccountService/
Members@od 域控制器资源个数 GET
LdapService/
ata.count
LdapControllers
Members 域控制器资源列表，提供所有域 GET
控制器URI的引用
/redfish/v1/ Id 域控制器ID GET
AccountService/
Name 域控制器名称 GET
LdapService/
LdapControllers/
LdapServerAd 域控制器的地址 GET/
member_id
dress PATCH
LdapPort 域控制器的端口号 GET/
PATCH
UserDomain 域控制器的用户域 GET/
PATCH
CertificateVerif 证书启用的使能 GET/
icationEnabled PATCH
CertificateVerif 证书校验级别 GET/
icationLevel PATCH
CertificateInfo 证书信息： GET
rmation
● IssueBy：证书的颁发者
● IssueTo：证书的使用者
● ValidFrom：证书的开始时间
● ValidTo：证书的结束时间
● SerialNumber：证书的序列
号
CertificateChai 证书链信息: GET
nInformation
● ServerCert：服务器证书
● IntermediateCert：中间证书
● RootCert：根证书
LdapGroups Ldap用户组 GET
MemberId 用户组ID GET
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 639

<!-- PDF 第 649 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
GroupName 用户组组名 GET/
PATCH
GroupFolder 用户组组文件夹 GET/
PATCH
GroupDomain 用户组组域 GET/
PATCH
GroupRole 用户组角色 GET/
PATCH
GroupLoginRu 用户组登录规则，每一项为对 GET/
le 象，对象中属性： PATCH
● @odata.id：具体登录规则的
路径
GroupLoginInt 登录接口，每一项为字符串。 GET/
erface PATCH
Actions 域控制器资源可执行的操作 GET/
POST
/redfish/v1/ Id Kerberos服务资源ID GET
AccountService/
Name Kerberos服务资源名称 GET
KerberosService
KerberosEnabl Kerberos功能使能 GET/
ed PATCH
KerberosContr 域控制器集合 GET
ollers
/redfish/v1/ Name 域控制器集合名称 GET
AccountService/
Members@od 域控制器资源个数 GET
KerberosService/
ata.count
KerberosControlle
rs
Members 域控制器资源列表，提供所有域 GET
控制器URI的引用
/redfish/v1/ Id 域控制器ID GET
AccountService/
Name 域控制器名称 GET
KerberosService/
KerberosControlle
KerberosServe 域控制器的地址 GET/
rs/member_id
rAddress PATCH
KerberosPort 域控制器的端口号 GET/
PATCH
Realm 域控制器的领域 GET/
PATCH
KerberosGrou Kerberos用户组 GET
ps
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 640

<!-- PDF 第 650 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
MemberId 用户组ID GET
GroupName 用户组组名 GET/
PATCH
GroupDomain 用户组组域 GET/
PATCH
GroupSID 用户组SID GET/
PATCH
GroupRole 用户组角色 GET/
PATCH
GroupLoginRu 用户组登录规则，每一项为对 GET/
le 象，对象中属性： PATCH
● @odata.id：具体登录规则的
路径
GroupLoginInt 登录接口，每一项为字符串。 GET/
erface PATCH
Actions 域控制器资源可执行的操作 GET/
POST
### 3.6.1 查询用户服务信息
命令功能
查询服务器当前用户服务信息，包括密码长度、允许错误密码次数、锁定时长等。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-273 查询用户服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 641

<!-- PDF 第 651 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService",
"@odata.id": "/redfish/v1/AccountService",
"@odata.type": "#AccountService.v1_1_0.AccountService",
"Id": "AccountService",
"Name": "Account Service",
"MinPasswordLength": 8,
"MaxPasswordLength": 20,
"AccountLockoutThreshold": 5,
"AccountLockoutDuration": 300,
"Oem": {
"Huawei": {
"TlsVersion": ["Tls1.2","Tls1.3"],
"OSUserManagementEnabled": true,
"PasswordValidityDays": null,
"MinimumPasswordAgeDays": null,
"PreviousPasswordsDisallowedCount": null,
"SecurityBannerEnabled": true,
"SecurityBanner": "information",
"DefaultSecurityBanner": "WARNING! This system is PRIVATE and PROPRIETARY and may only be
accessed by authorized users. Unauthorized use of the system is prohibited. The owner, or its agents, may
monitor any activity or communication on the system. The owner, or its agents, may retrieve any
information stored within the system. By accessing and using the system, you are consenting to such
monitoring and information retrieval for law enforcement and other purposes.",
"AccountInactiveTimelimit ": 0,
"CLISessionTimeoutMinutes": 5,
"PasswordComplexityCheckEnabled": true,
"SSHPasswordAuthenticationEnabled": true,
"CertificateOverdueWarningTime": 90,
"EmergencyLoginUser": "",
"TwoFactorAuthenticationInformation": {
"TwoFactorAuthenticationStateEnabled": false,
"CertificateRevocationCheckEnabled": false,
"CrlVerificationEnabled": false,
"RootCertificate": [
{
"CertId": 1,
"IssueBy": "CN=huawei.ca.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 642

<!-- PDF 第 652 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"IssueTo": "CN=huawei.ca.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Jan 05 2027 GMT",
"SerialNumber": "e8 ff d7 e0 21 a3 01 96 ",
"IsImportCrl": false,
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048,
"CrlValidFrom": null,
"CrlValidTo": null
}
]
},
"SystemLockDownEnabled": false,
"Actions": {
"#AccountService.ImportRootCertificate": {
"target": "/redfish/v1/AccountService/Oem/Huawei/Actions/AccountService.ImportRootCertificate",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/ImportRootCertificateActionInfo"
},
"#AccountService.DeleteRootCertificate": {
"target": "/redfish/v1/AccountService/Oem/Huawei/Actions/AccountService.DeleteRootCertificate",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/DeleteRootCertificateActionInfo"
}
},
"#AccountService.ImportCrl": {
"target": "/redfish/v1/AccountService/Oem/Huawei/Actions/AccountService.ImportCrl",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/ImportCrlActionInfo"
}
"LdapService": {
"@odata.id": "/redfish/v1/AccountService/LdapService"
},
"KerberosService": {
"@odata.id": "/redfish/v1/AccountService/KerberosService"
}
}
},
"Accounts": {
"@odata.id": "/redfish/v1/AccountService/Accounts"
},
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles"
},
"PrivilegeMap": {
"@odata.id": "/redfish/v1/AccountService/PrivilegeMap"
}
}
响应码：200
输出说明
表3-274 AccountService资源信息
字段 类型 说明
@odata.context 字符串 AccountService资源模型
的OData描述信息
@odata.id 字符串 AccountService资源节点
的访问路径
@odata.type 字符串 AccountService资源类型
Id 字符串 AccountService资源的ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 643

<!-- PDF 第 653 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Name 字符串 AccountService资源的名
称
MinPasswordLength 数字 密码最小长度，可设置为8
～20，默认为8
MinPasswordLength 数字 密码最小长度
MaxPasswordLength 数字 密码最大长度
AccountLockoutThreshol 数字 允许错误密码次数，即输
d 入错误密码次数超过此参
数时，用户被锁定。
取值范围：0～6
0表示不限制。
AccountLockoutDuration 数字 用户登录失败后被锁定的
锁定时长。单位为秒。
取值必须为60的整数倍。
取值范围：60～1800
Oem.Huawei 指定用户服务自定义信息
TlsVersion 数组 支持的TLS协议版本
OSUserManagementEna 布尔 业务侧用户管理使能
bled
PasswordValidityDays 整数 用户密码的使用期限
取值范围为1 ～ 365和
null，单位为天，取值为
null时表示密码无限期
MinimumPasswordAgeD 整数 设置一个密码后，要使用
ays 的最短时间，在此时间内
不能修改密码
取值范围为1 ～ 365和
null，单位为天，取值为
null时表示密码最短使用
期无限期
PreviousPasswordsDisallo 整数 用户修改密码时，禁止使
wedCount 用设置次数内的历史密码
取值范围为1 ～ 5和null，
取值为null时表示不限制
使用历史密码
SecurityBannerEnabled 布尔 安全公告显示使能
SecurityBanner 字符串 安全公告信息
DefaultSecurityBanner 字符串 默认安全公告信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 644

<!-- PDF 第 654 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AccountInactiveTimelimit 数字 用户不活动期限
CLISessionTimeoutMinut 数字 CLI会话超时时长
es
PasswordComplexityChec 布尔 密码复杂度使能
kEnabled
SSHPasswordAuthenticat 布尔 SSH密码认证使能
ionEnabled
CertificateOverdueWarni 数字 证书过期提前告警时间
ngTime
单位为（天）
EmergencyLoginUser 字符串 紧急登录用户
TwoFactorAuthentication 对象 双因素认证信息
Information
TwoFactorAuthentication 布尔 双因素身份验证使能
StateEnabled
CertificateRevocationChe 布尔 证书有效性检查使能
ckEnabled
CrlVerificationEnabled 布尔 双因素客户端证书吊销检
查使能
RootCertificate 数组 双因素根证书信息
CertId 数字 证书Id
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
IsImportCrl 布尔 是否配置证书吊销列表
SignatureAlgorithm 字符串 签名算法
KeyUsage 字符串 秘钥用法
PublicKeyLengthBits 数字 公钥长度
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 645

<!-- PDF 第 655 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SystemLockDownEnable 布尔 系统锁定模式使能
d
Actions 对象
#AccountService.ImportR 对象 导入双因素根证书操作
ootCertificate
target 字符串 导入双因素根证书操作的
路径
@Redfish.ActionInfo 字符串 导入双因素根证书操作的
查询路径
#AccountService.DeleteR 对象 删除双因素根证书操作
ootCertificate
target 字符串 删除双因素根证书操作的
路径
@Redfish.ActionInfo 字符串 删除双因素根证书操作的
查询路径
#AccountService.ImportC 对象 导入双因素客户端证书吊
rl 销列表操作
target 字符串 导入双因素客户端证书吊
销列表操作的路径
@Redfish.ActionInfo 字符串 导入双因素客户端证书吊
销列表操作的查询路径
LdapService 对象 Ldap服务资源访问路径
KerberosService 对象 Kerberos服务资源访问路
径
Accounts 用户资源
@odata.id 字符串 Account资源节点的访问
路径
Roles 角色资源
@odata.id 字符串 Roles资源节点的访问路径
PrivilegeMap 权限映射资源
@odata.id 字符串 PrivilegeMap资源节点的
访问路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 646

<!-- PDF 第 656 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.6.2 修改用户服务信息
命令功能
修改服务器当前用户服务信息，包括允许错误密码次数、锁定时长等。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/AccountService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"AccountLockoutThreshold":count,
"AccountLockoutDuration":time,
"MinPasswordLength": MinPasswordLength_value,
"Oem": {
"Huawei": {
"TlsVersion": [tls_value],
"PasswordComplexityCheckEnabled": PasswordComplexityCheckEnabled_value,
"AccountInactiveTimelimit": AccountInactiveTimelimit_value,
"CLISessionTimeoutMinutes": clitimeout_value,
"SSHPasswordAuthenticationEnabled": SSHPasswordAuthenticationEnabled_value,
"CertificateOverdueWarningTime:" CertificateOverdueWarningTime_value,
"OSUserManagementEnabled": OSUserManagementEnabled_value,
"PasswordValidityDays": PasswordValidityDays_value,
"MinimumPasswordAgeDays": MinimumPasswordAgeDays_value,
"PreviousPasswordsDisallowedCount": PreviousPasswordsDisallowedCount_value,
"SecurityBannerEnabled": SecurityBannerEnabled_value,
"SecurityBanner": SecurityBanner_value,
"EmergencyLoginUser": EmergencyLoginUser_value,
"SystemLockDownEnabled": SystemLockDownEnabled_value,
"TwoFactorAuthenticationInformation": {
"CrlVerificationEnabled": Crl_enabled_value
}
}
}
}
参数说明
表3-275 修改用户服务信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 647

<!-- PDF 第 657 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对服务资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
count 允许输入错误密码次数 0～6的整数
0表示不锁定
time 用户登录失败被锁定后， 60～1800的整数，单位为
自动解锁的时间间隔 秒，默认为300
取值必须为60的整数倍
MinPasswordLength_valu 用户密码最小长度 8～20的整数，默认为8
e
tls_value TLS协议版本 数组内容包括（其中
Tls1.3为必选项）：
● Tls1.2
● Tls1.3
PasswordComplexityChec 密码复杂度使能 ● true：开启
kEnabled_value
● false：关闭
AccountInactiveTimelimit 用户不活动期限 0或者30~365的整数，单
_value 位为天
0表示用户不活动期限无限
制
CLITimeout_value CLI会话超时时间 0～480的整数，单位为分
0表示CLI超时期限无限制
SSHPasswordAuthenticat SSH密码认证使能 ● true：开启
ionEnabled_value
● false：关闭
CertificateOverdueWarni 证书过期提前告警时间 7~180的整数，单位为
ngTime_value 天，默认为90
OSUserManagementEna 业务侧用户管理使能 ● true：开启
bled_value
● false：关闭
PasswordValidityDays_va 用户密码的使用期限 1~365的整数或者null，单
lue 位为天
null表示密码为无限期
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 648

<!-- PDF 第 658 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
MinimumPasswordAgeD 设置一个密码后，要使用 1~365的整数或者null，单
ays_value 的最短时间 位为天
null表示密码最短使用期
无限期
PreviousPasswordsDisallo 用户修改密码时，禁止使 1~5的整数或者null
wedCount_value 用设置次数内的历史密码
null表示不限制使用历史
密码
SecurityBannerEnabled_v 安全公告显示使能 ● true：开启
alue
● false：关闭
SecurityBanner_value 安全公告信息 字符串，0~1024个字节的
字符串
EmergencyLoginUser_val 紧急登录用户 字符串，仅管理员用户可
ue 以被设置为“紧急登录用
户”
空字符串表示无紧急登录
用户
SystemLockDownEnable 系统锁定模式使能 ● true：开启
d_value
● false：关闭
Crl_enabled_value 双因素客户端证书吊销检 ● true: 开启
查使能
● false: 关闭
使用指南
针对指定用户，可同时修改请求消息体中包含的多个属性。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
{
"AccountLockoutThreshold":4,
"AccountLockoutDuration":180,
"MinPasswordLength": 8,
"Oem": {
"Huawei": {
"TlsVersion": ["Tls1.2","Tls1.3"],
"PasswordComplexityCheckEnabled": true,
"AccountInactiveTimelimit":0,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 649

<!-- PDF 第 659 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"CLISessionTimeoutMinutes":5,
"SSHPasswordAuthenticationEnabled": true,
"CertificateOverdueWarningTime": 7,
"OSUserManagementEnabled": true,
"PasswordValidityDays": null,
"MinimumPasswordAgeDays": null,
"PreviousPasswordsDisallowedCount": null,
"SecurityBannerEnabled": true,
"SecurityBanner": "information",
"EmergencyLoginUser": "",
"TwoFactorAuthenticationInformation": {
"CrlVerificationEnabled": false
}
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService",
"@odata.id": "/redfish/v1/AccountService",
"@odata.type": "#AccountService.v1_1_0.AccountService",
"Id": "AccountService",
"Name": "Account Service",
"MinPasswordLength": 8,
"MaxPasswordLength": 20,
"AccountLockoutThreshold": 4,
"AccountLockoutDuration": 180,
"Oem": {
"Huawei": {
"TlsVersion": ["Tls1.2","Tls1.3"],
"OSUserManagementEnabled": true,
"PasswordValidityDays": null,
"CLISessionTimeoutMinutes":5,
"MinimumPasswordAgeDays": null,
"PreviousPasswordsDisallowedCount": null,
"SecurityBannerEnabled": true,
"SecurityBanner": "information",
"DefaultSecurityBanner": "WARNING! This system is PRIVATE and PROPRIETARY and may only be
accessed by authorized users. Unauthorized use of the system is prohibited. The owner, or its agents, may
monitor any activity or communication on the system. The owner, or its agents, may retrieve any
information stored within the system. By accessing and using the system, you are consenting to such
monitoring and information retrieval for law enforcement and other purposes.",
"AccountInactiveTimelimit ": 0,
"CLISessionTimeoutMinutes": 5,
"PasswordComplexityCheckEnabled": true,
"SSHPasswordAuthenticationEnabled": true,
"CertificateOverdueWarningTime": 7,
"EmergencyLoginUser": "",
"TwoFactorAuthenticationInformation": {
"TwoFactorAuthenticationStateEnabled": false,
"CertificateRevocationCheckEnabled": false,
"CrlVerificationEnabled": false,
"RootCertificate": [
{
"CertId": 1,
"IssueBy": "CN=huawei.ca.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"IssueTo": "CN=huawei.ca.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Jan 05 2027 GMT",
"SerialNumber": "e8 ff d7 e0 21 a3 01 96 ",
"IsImportCrl": false,
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048,
"CrlValidFrom": null,
"CrlValidTo": null
}
]
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 650

<!-- PDF 第 660 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
"SystemLockDownEnabled": false,
"Actions": {
"#AccountService.ImportRootCertificate": {
"target": "/redfish/v1/AccountService/Oem/Huawei/Actions/AccountService.ImportRootCertificate",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/ImportRootCertificateActionInfo"
},
"#AccountService.DeleteRootCertificate": {
"target": "/redfish/v1/AccountService/Oem/Huawei/Actions/AccountService.DeleteRootCertificate",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/DeleteRootCertificateActionInfo"
}
"#AccountService.ImportCrl": {
"target": "/redfish/v1/AccountService/Oem/Huawei/Actions/AccountService.ImportCrl",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/ImportCrlActionInfo"
}
},
"LdapService": {
"@odata.id": "/redfish/v1/AccountService/LdapService"
},
"KerberosService": {
"@odata.id": "/redfish/v1/AccountService/KerberosService"
}
}
},
"Accounts": {
"@odata.id": "/redfish/v1/AccountService/Accounts"
},
"Roles": {
"@odata.id": "/redfish/v1/AccountService/Roles"
},
"PrivilegeMap": {
"@odata.id": "/redfish/v1/AccountService/PrivilegeMap"
}
}
响应码：200
输出说明
表3-276 AccountService资源信息
字段 类型 说明
@odata.context 字符串 AccountService资源模型
的OData描述信息
@odata.id 字符串 AccountService资源节点
的访问路径
@odata.type 字符串 AccountService资源类型
Id 字符串 AccountService资源的ID
Name 字符串 AccountService资源的名
称
MinPasswordLength 数字 密码最小长度，可设置为8
～20，默认为8
MinPasswordLength 数字 密码最小长度
MaxPasswordLength 数字 密码最大长度
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 651

<!-- PDF 第 661 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
AccountLockoutThreshol 数字 允许错误密码次数，即输
d 入错误密码次数超过此参
数时，用户被锁定。
取值范围：0～6
0表示不限制。
AccountLockoutDuration 数字 用户登录失败后被锁定的
锁定时长。单位为秒。
取值必须为60的整数倍。
取值范围：60～1800
Oem.Huawei 指定用户服务自定义信息
TlsVersion 数组 支持的TLS协议版本
OSUserManagementEna 布尔 业务侧用户管理使能
bled
PasswordValidityDays 整数 用户密码的使用期限
取值范围为1 ～ 365和
null，单位为天，取值为
null时表示密码为无限期
MinimumPasswordAgeD 整数 设置一个密码后，要使用
ays 的最短时间，在此时间内
不能修改密码
取值范围为1 ～ 365和
null，单位为天，取值为
null时表示密码最短使用
期无限期
PreviousPasswordsDisallo 整数 用户修改密码时，禁止使
wedCount 用设置次数内的历史密码
取值范围为1 ～ 5和null，
取值为null时表示不限制
使用历史密码
SecurityBannerEnabled 布尔 安全公告显示使能
SecurityBanner 字符串 安全公告信息
DefaultSecurityBanner 字符串 默认安全公告信息
AccountInactiveTimelimit 数字 用户不活动期限
CLISessionTimeoutMinut 数字 CLI会话超时时间，0～
es 480的整数，单位为分，0
表示CLI超时期限无限制
PasswordComplexityChec 布尔 密码复杂度使能
kEnabled
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 652

<!-- PDF 第 662 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SSHPasswordAuthenticat 布尔 SSH密码认证使能
ionEnabled
CertificateOverdueWarni 数字 证书过期提前告警时间
ngTime
单位为（天）
EmergencyLoginUser 字符串 紧急登录用户
TwoFactorAuthentication 对象 双因素认证信息
Information
TwoFactorAuthentication 布尔 双因素身份验证使能
StateEnabled
CertificateRevocationChe 布尔 证书有效性检查使能
ckEnabled
CrlVerificationEnabled 布尔 双因素客户端证书吊销检
查使能
RootCertificate 数组 双因素根证书信息
CertId 数字 证书Id
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
IsImportCrl 布尔 是否配置证书吊销列表
SignatureAlgorithm 字符串 签名算法
KeyUsage 字符串 秘钥用法
PublicKeyLengthBits 数字 公钥长度
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
SystemLockDownEnable 布尔 系统锁定模式使能
d
Actions 对象
#AccountService.ImportR 对象 导入双因素根证书操作
ootCertificate
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 653

<!-- PDF 第 663 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
target 字符串 导入双因素根证书操作的
路径
@Redfish.ActionInfo 字符串 导入双因素根证书操作的
查询路径
#AccountService.DeleteR 对象 删除双因素根证书操作
ootCertificate
target 字符串 删除双因素根证书操作的
路径
@Redfish.ActionInfo 字符串 删除双因素根证书操作的
查询路径
#AccountService.ImportC 对象 导入双因素客户端证书吊
rl 销列表操作
target 字符串 导入双因素客户端证书吊
销列表操作的路径
@Redfish.ActionInfo 字符串 导入双因素客户端证书吊
销列表操作的查询路径
LdapService 对象 Ldap服务资源访问路径
KerberosService 对象 Kerberos服务资源访问路
径
Accounts 用户资源
@odata.id 字符串 Account资源节点的访问
路径
Roles 角色资源
@odata.id 字符串 Roles资源节点的访问路径
PrivilegeMap 权限映射资源
@odata.id 字符串 PrivilegeMap资源节点的
访问路径
### 3.6.3 查询用户集合资源信息
命令功能
查询服务器当前用户集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/Accounts
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 654

<!-- PDF 第 664 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-277 查询用户集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/Accounts
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts",
"@odata.type": "#ManagerAccountCollection.ManagerAccountCollection",
"Name": "Accounts Collection",
"Members@odata.count": 8,
"Members": [
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts/2",
"@odata.type": "#ManagerAccount.v1_0_2.ManagerAccount",
"Id": "2",
"Name": "User Account",
"Password": null,
"UserName": "Administrator",
"RoleId": "Administrator",
"Locked": false,
"Enabled": true,
"Oem": {
"Huawei": {
"AccountInsecurePromptEnabled": false,
"MutualAuthClientCert": {
"IssueBy": "Huawei Secure Server CA",
"IssueTo": "10.10.2.108",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 655

<!-- PDF 第 665 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"ValidFrom": "Feb 07 2018 GMT",
"ValidTo": "Feb 05 2028 GMT",
"SerialNumber": "ad 64 85 19 cc 6c 9a 14 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048,
"RootCertUploadedState": true,
"FingerPrint": "03:82:c6:8a:40:d9:47:66:ef:50:b2:a5:2e:28:3d:a8:d1:bb:f8:ce",
"RevokedState": true,
"RevokedDate": "Nov 20 2019 UTC"
},
"SSHPublicKeyHash": null,
"LoginInterface": [
"Web",
"SNMP",
"IPMI",
"SSH",
"SFTP",
"Local",
"Redfish"
],
"SnmpV3AuthProtocol": "SHA256",
"SnmpV3PrivProtocol": "AES",
"SnmpV3PrivPasswd": null,
"SNMPEncryptPwdInit": true,
"Deleteable": false,
"LoginRule": [],
"PasswordValidityDays": 1,
"Actions": {
"#Account.ImportMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.ImportMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
ImportMutualAuthClientCertActionInfo"
},
"#Account.DeleteMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.DeleteMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
DeleteMutualAuthClientCertActionInfo"
},
"#Account.ImportSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.ImportSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
ImportSSHPublicKeyActionInfo"
},
"#Account.DeleteSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.DeleteSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
DeleteSSHPublicKeyActionInfo"
}
}
}
},
"Links": {
"Role": {
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
}
}
},
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts/3",
"@odata.type": "#ManagerAccount.v1_0_2.ManagerAccount",
"Id": "3",
"Name": "User Account",
"Password": null,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 656

<!-- PDF 第 666 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"UserName": "operator",
"RoleId": "Operator",
"Locked": false,
"Enabled": true,
"Oem": {
"Huawei": {
"AccountInsecurePromptEnabled": true,
"MutualAuthClientCert": null,
"SSHPublicKeyHash": null,
"LoginInterface": [
"Web",
"SNMP",
"IPMI",
"SSH",
"SFTP",
"Local",
"Redfish"
],
"SnmpV3AuthProtocol": "SHA256",
"SnmpV3PrivProtocol": "AES",
"SnmpV3PrivPasswd": null,
"SNMPEncryptPwdInit": true,
"Deleteable": false,
"LoginRule": [],
"PasswordValidityDays": null,
"Actions": {
"#Account.ImportMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/3/Oem/Huawei/Actions/
Account.ImportMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/3/
ImportMutualAuthClientCertActionInfo"
},
"#Account.DeleteMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/3/Oem/Huawei/Actions/
Account.DeleteMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/3/
DeleteMutualAuthClientCertActionInfo"
},
"#Account.ImportSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/3/Oem/Huawei/Actions/
Account.ImportSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/3/
ImportSSHPublicKeyActionInfo"
},
"#Account.DeleteSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/3/Oem/Huawei/Actions/
Account.DeleteSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/3/
DeleteSSHPublicKeyActionInfo"
}
}
}
},
"Links": {
"Role": {
"@odata.id": "/redfish/v1/AccountService/Roles/Operator"
}
}
}
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 657

<!-- PDF 第 667 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-278 用户集合资源信息
字段 类型 说明
@odata.context 字符串 Accounts资源模型的
OData描述信息
@odata.id 字符串 Accounts资源节点的访问
路径
@odata.type 字符串 Accounts资源类型
Name 字符串 Accounts资源的名称
Members@odata.count 数字 当前用户数量
Members 用户列表
@odata.context 字符串 指定用户资源模型的
OData描述信息
@odata.id 字符串 指定用户资源节点的访问
路径
@odata.type 字符串 指定用户资源类型
Id 字符串 指定用户资源的ID
Name 字符串 指定用户资源的名称
Password 字符串 该属性与PATCH或POST一
起使用以写入该帐户的密
码，该属性在GET上为空
UserName 字符串 账户用户名
RoleId 字符串 帐户配置的角色资源的ID
Locked 布尔 此属性表示帐户服务已被
自动锁定，因为超出了锁
定阈值，当设置为true
时，该帐户被锁定。用户
管理员可以将该属性写入
false以手动解锁，或者一
旦锁定持续时间过去，帐
户服务就会解锁
Enabled 布尔 用户管理员使用该属性来
禁用具有删除用户信息的
帐户，当设置为true时，
用户可以登录，当设置为
false时，该帐户被管理禁
用，用户无法登录
Oem.Huawei 自定义属性
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 658

<!-- PDF 第 668 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MutualAuthClientCert 对象 双因素客户端证书
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
SignatureAlgorithm 字符串 签名算法
KeyUsage 字符串 秘钥用法
PublicKeyLengthBits 数字 公钥长度
RootCertUploadedState 字符串 根证书状态
FingerPrint 字符串 客户端证书指纹
RevokedState 布尔 客户端证书吊销状态：
● true:已吊销
● false:未吊销
RevokedDate 字符串 吊销日期
SSHPublicKeyHash 字符串 SSH公钥的哈希值
LoginInterface 数组 登录接口
SnmpV3AuthProtocol 字符串 SnmpV3鉴权算法
● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
● SHA384
● SHA512
用户无SNMP权限返回空
SnmpV3PrivProtocol 字符串 SnmpV3加密算法
● DES
● AES
● AES256
SnmpV3PrivPasswd 字符串 Snmp加密密码，固定返
回null
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 659

<!-- PDF 第 669 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SNMPEncryptPwdInit 布尔 SNMP加密密码是否初始
化，其中true为未初始
化，false为已经初始化
Deleteable 布尔 用户是否可删除
LoginRule 数组 本地用户关联的登录规则
PasswordValidityDays 数字 本地用户密码有效期
Actions 对象
#Account.ImportMutual 对象 导入双因素客户端证书操
AuthClientCert 作
target 字符串 导入双因素客户端证书操
作的路径
@Redfish.ActionInfo 字符串 导入双因素客户端证书操
作的查询路径
#Account.DeleteMutualA 对象 删除双因素客户端证书操
uthClientCert 作
target 字符串 删除双因素客户端证书操
作的路径
@Redfish.ActionInfo 字符串 删除双因素客户端证书操
作的查询路径
#Account.ImportSSHPubl 对象 导入SSH公钥操作
icKey
target 字符串 导入SSH公钥操作的路径
@Redfish.ActionInfo 字符串 导入SSH公钥操作的查询
路径
#Account.DeleteSSHPubl 对象 删除SSH公钥操作
icKey
target 字符串 删除SSH公钥操作的路径
@Redfish.ActionInfo 字符串 删除SSH公钥操作的查询
路径
Links 对象 用户资源相关链接信息
Roles 对象 用户对应角色的链接信息
@odata.id 字符串 用户对应角色资源的访问
路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 660

<!-- PDF 第 670 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.6.4 查询指定用户资源信息
命令功能
查询指定用户资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/Accounts/member_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：无
参数说明
表3-279 查询指定用户资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
member_id 用户ID 可通过查询用户列表获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/Accounts/2
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：无
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 661

<!-- PDF 第 671 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts/2",
"@odata.type": "#ManagerAccount.v1_0_2.ManagerAccount",
"Id": "2",
"Name": "User Account",
"Password": null,
"UserName": "root",
"RoleId": "Administrator",
"Locked": false,
"Enabled": true,
"Oem": {
"Huawei": {
"AccountInsecurePromptEnabled": false,
"MutualAuthClientCert":
{
"IssueBy": "BMC3",
"IssueTo": "BMC33",
"ValidFrom": "Dec 16 2016 GMT",
"ValidTo": "Dec 16 2017 GMT",
"SerialNumber": "0c a4 ",
"RootCertUploadedState": true,
"FingerPrint": "aa:aa:aa:aa:aa:aa:aa:aa:aa",
"RevokedState": true,
"RevokedDate": "Nov 20 2019 UTC"
},
"SSHPublicKeyHash": null,
"LoginInterface": [
"Web",
"SNMP",
"IPMI",
"SSH",
"SFTP",
"Local",
"Redfish"
],
"SnmpV3AuthProtocol": "MD5",
"SnmpV3PrivProtocol": "AES",
"SnmpV3PrivPasswd": null,
"SNMPEncryptPwdInit": false,
"Deleteable": false,
"LoginRule": [
{
"@odata.id": "/redfish/v1/Managers/1#/Oem/Huawei/LoginRule/1"
}
],
"PasswordValidityDays": 1,
"Actions": {
"#Account.ImportMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.ImportMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
ImportMutualAuthClientCertActionInfo"
},
"#Account.DeleteMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.DeleteMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
DeleteMutualAuthClientCertActionInfo"
},
"#Account.ImportSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.ImportSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/ImportSSHPublicKeyActionInfo"
},
"#Account.DeleteSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/Account.DeleteSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/DeleteSSHPublicKeyActionInfo"
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 662

<!-- PDF 第 672 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
}
},
"Links": {
"Role": {
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
}
}
}
响应码：200
输出说明
表3-280 指定用户资源信息
字段 类型 说明
@odata.context 字符串 指定用户资源模型的
OData描述信息
@odata.id 字符串 指定用户资源节点的访问
路径
@odata.type 字符串 指定用户资源类型
Id 字符串 指定用户资源的ID
Name 字符串 指定用户资源的名称
Password 字符的 该属性与PATCH或POST一
起使用以写入该帐户的密
码，该属性在GET上为空
UserName 字符串 账户用户名
RoleId 字符串 帐户配置的角色资源的ID
Locked 布尔 此属性表示帐户服务已被
自动锁定，因为超出了锁
定阈值，当设置为true
时，该帐户被锁定。用户
管理员可以将该属性写入
false以手动解锁 ，或者一
旦锁定持续时间过去，帐
户服务就会解锁
Enabled 布尔 用户管理员使用该属性来
禁用具有删除用户信息的
帐户，当设置为true时，
用户可以登录，当设置为
false时，该帐户被管理禁
用，用户无法登录
Oem.Huawei 自定义属性
AccountInsecurePromptE 布尔 账户不安全提示使能
nabled
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 663

<!-- PDF 第 673 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MutualAuthClientCert 对象 双因素客户端证书
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
RootCertUploadedState 字符串 根证书状态
FingerPrint 字符串 客户端证书指纹
RevokedState 布尔 客户端证书吊销状态：
● true:已吊销
● false:未吊销
RevokedDate 字符串 吊销日期
SSHPublicKeyHash 字符串 SSH公钥的哈希值
LoginInterface 数组 登录接口
SnmpV3AuthProtocol 字符串 SnmpV3鉴权算法
● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
● SHA384
● SHA512
用户无SNMP权限返回空
SnmpV3PrivProtocol 字符串 SnmpV3加密算法
● DES
● AES
● AES256
SnmpV3PrivPasswd 字符串 Snmp加密密码，固定返
回null
SNMPEncryptPwdInit 布尔 SNMP加密密码是否初始
化，其中true为未初始
化，false为已经初始化
Deleteable 布尔 用户是否可删除
LoginRule 数组 本地用户关联的登录规则
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 664

<!-- PDF 第 674 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
PasswordValidityDays 数字 密码有效期，永不过期时
显示为null
Actions 对象
#Account.ImportMutual 对象 导入双因素客户端证书操
AuthClientCert 作
target 字符串 导入双因素客户端证书操
作的路径
@Redfish.ActionInfo 字符串 导入双因素客户端证书操
作的查询路径
#Account.DeleteMutualA 对象 删除双因素客户端证书操
uthClientCert 作
target 字符串 删除双因素客户端证书操
作的路径
@Redfish.ActionInfo 字符串 删除双因素客户端证书操
作的查询路径
#Account.ImportSSHPubl 对象 导入SSH公钥操作
icKey
target 字符串 导入SSH公钥操作的路径
@Redfish.ActionInfo 字符串 导入SSH公钥操作的查询
路径
#Account.DeleteSSHPubl 对象 删除SSH公钥操作
icKey
target 字符串 删除SSH公钥操作的路径
@Redfish.ActionInfo 字符串 删除SSH公钥操作的查询
路径
Links 对象 用户资源相关链接信息
Roles 对象 用户对应角色的链接信息
@odata.id 字符串 用户对应角色资源的访问
路径
### 3.6.5 创建新用户
命令功能
创建新用户。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 665

<!-- PDF 第 675 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/Accounts
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Id":user_id,
"UserName":username,
"Password":password,
"RoleId":role
}
参数说明
表3-281 创建新用户参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
user_id 新建用户的Id 可选参数，取值范围：
2-17，不能和已存在用户
的Id重复
username 新建用户的用户名 取值范围：1 ～ 16位的字
符串
取值原则：
● 由特殊符号、英文字母
和数字组成，不能包含
空格且首字符不能是
“#”
● 特殊字符不包
括： :<>&,'"/\%
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 666

<!-- PDF 第 676 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
password 新建用户的密码 最大长度20的字符串。
● 如果其他接口启用了密
码复杂度检查功能，则
设置和修改的密码必须
遵循密码复杂度的规则
● 如果其他接口未启用密
码复杂度检查功能，则
设置和修改的密码可以
为任意字符
role 新建用户的角色 可设置的角色类型包括：
● Administrator
● Operator
● Commonuser
● Noaccess
● CustomRole1
● CustomRole2
● CustomRole3
● CustomRole4
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/AccountService/Accounts
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Id":"4",
"UserName":"username",
"Password":"password",
"RoleId":"Administrator"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts/4",
"@odata.type": "#ManagerAccount.v1_0_2.ManagerAccount",
"Id": "4",
"Name": "User Account",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 667

<!-- PDF 第 677 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Password": null,
"UserName": "username",
"RoleId": "Administrator",
"Locked": false,
"Enabled": true,
"Oem": {
"Huawei": {
"AccountInsecurePromptEnabled": false,
"MutualAuthClientCert": null,
"SSHPublicKeyHash": null,
"LoginInterface": [
"Web",
"SNMP",
"IPMI",
"SSH",
"SFTP",
"Local",
"Redfish"
],
"SnmpV3AuthProtocol": "SHA256",
"SnmpV3PrivProtocol": "AES",
"SnmpV3PrivPasswd": null,
"SNMPEncryptPwdInit": false,
"Deleteable": false,
"LoginRule": [
],
"PasswordValidityDays": 1,
"Actions": {
"#Account.ImportMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.ImportMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/
ImportMutualAuthClientCertActionInfo"
},
"#Account.DeleteMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.DeleteMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/
DeleteMutualAuthClientCertActionInfo"
},
"#Account.ImportSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.ImportSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/ImportSSHPublicKeyActionInfo"
},
"#Account.DeleteSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/4/Oem/Huawei/Actions/
Account.DeleteSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/4/DeleteSSHPublicKeyActionInfo"
}
}
}
},
"Links": {
"Role": {
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
}
}
}
响应码：201
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 668

<!-- PDF 第 678 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-282 创建新用户说明
字段 类型 说明
@odata.context 字符串 新用户资源模型的OData
描述信息
@odata.id 字符串 新用户资源节点的访问路
径
@odata.type 字符串 新用户资源类型
Id 字符串 新用户资源的ID
Name 字符串 新用户资源的名称
Password 字符的 该属性与PATCH或PUT一
起使用以写入该帐户的密
码，该属性在GET上为空
UserName 字符串 账户用户名
RoleId 字符串 帐户配置的角色资源的ID
Locked 布尔 此属性表示帐户服务已被
自动锁定，因为超出了锁
定阈值，当设置为true
时，该帐户被锁定。用户
管理员可以将该属性写入
false以手动解锁 ，或者一
旦锁定持续时间过去，帐
户服务就会解锁
Enabled 布尔 用户管理员使用该属性来
禁用具有删除用户信息的
帐户，当设置为true时，
用户可以登录，当设置为
false时，该帐户被管理禁
用，用户无法登录
Oem.Huawei 自定义属性
AccountInsecurePromptE 布尔 账户不安全提示使能
nabled
MutualAuthClientCert 对象 双因素客户端证书
SSHPublicKeyHash 字符串 SSH公钥的哈希值
LoginInterface 数组 用户登录接口
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 669

<!-- PDF 第 679 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SnmpV3AuthProtocol 字符串 SnmpV3鉴权算法
● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
● SHA384
● SHA512
用户无SNMP权限返回空
SnmpV3PrivProtocol 字符串 SnmpV3加密算法
● DES
● AES
● AES256
SnmpV3PrivPasswd 字符串 Snmp加密密码，固定返
回null
SNMPEncryptPwdInit 布尔 SNMP加密密码是否初始
化，其中true为未初始
化，false为已经初始化
Deleteable 布尔 用户是否可删除
LoginRule 数组 本地用户关联的登录规则
PasswordValidityDays 数字 密码有效期
Actions 对象
#Account.ImportMutual 对象 导入双因素证书操作
AuthClientCert
target 字符串 导入双因素证书操作的路
径
@Redfish.ActionInfo 字符串 导入双因素操作的查询路
径
#Account.DeleteMutualA 对象 删除双因素证书操作
uthClientCert
target 字符串 删除双因素证书操作的路
径
@Redfish.ActionInfo 字符串 删除双因素操作的查询路
径
#Account.ImportSSHPubl 对象 导入SSH公钥操作
icKey
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 670

<!-- PDF 第 680 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
target 字符串 导入SSH公钥操作的路径
@Redfish.ActionInfo 字符串 导入SSH公钥操作的查询
路径
#Account.DeleteSSHPubl 对象 删除SSH公钥操作
icKey
target 字符串 删除SSH公钥操作的路径
@Redfish.ActionInfo 字符串 删除SSH公钥操作的查询
路径
Links 对象 用户资源相关链接信息
Roles 对象 用户对应角色的链接信息
@odata.id 字符串 用户对应角色资源的访问
路径
### 3.6.6 删除用户
命令功能
删除指定用户。
命令格式
操作类型：DELETE
URL：https://device_ip/redfish/v1/AccountService/Accounts/account_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-283 删除用户参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
account_id 用户ID 可通过查询用户列表获得
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 671

<!-- PDF 第 681 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
DELETE https://device_ip/redfish/v1/AccountService/Accounts/9
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "Base.1.0.AccountRemoved",
"RelatedProperties": [],
"Message": "The account was successfully removed.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "No resolution is required."
}
]
}
}
响应码：200
输出说明
表3-284 删除用户信息说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串
message 字符串 与消息注册表中的消息对
应的易读的错误消息
@odata.type 字符串 AccountService资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 672

<!-- PDF 第 682 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
Resolution 字符串 解决建议
### 3.6.7 修改指定用户信息
命令功能
修改指定用户的用户名、密码、权限、锁定状态、使能状态、登录接口等信息。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/AccountService/Accounts/account_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"UserName":username,
"Password":password,
"RoleId":role,
"Locked": state1,
"Enabled": state2,
"Oem"{
"Huawei":{
"AccountInsecurePromptEnabled": AccountInsecurePromptEnabled_value，
"LoginInterface": [
LoginInterface_value
],
"SnmpV3AuthProtocol":SnmpV3AuthProtocol,
"SnmpV3PrivProtocol":SnmpV3PrivProtocol,
"SnmpV3PrivPasswd": password_value,
"LoginRule": [
LoginRule_value
]
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 673

<!-- PDF 第 683 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-285 修改指定用户信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
account_id 待修改的用户的Id 用户Id
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对指定用户资源发
起GET操作，从响应头中
获取（对应于“ETag”参
数）
username 修改后的用户名 取值范围：1 ～ 16位的字
符串
取值原则：
● 由特殊符号、英文字母
和数字组成，不能包含
空格且首字符不能是
“#”
● 特殊字符不包
括： :<>&,'"/\%
password 修改后的用户密码 最大长度20的字符串。
● 如果其他接口启用了密
码复杂度检查功能，则
设置和修改的密码必须
遵循密码复杂度的规则
● 如果其他接口未启用密
码复杂度检查功能，则
设置和修改的密码可以
为任意字符
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 674

<!-- PDF 第 684 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
role 修改后的用户角色 可设置的角色类型包括：
● Administrator
● Operator
● Commonuser
● Noaccess
● CustomRole1
● CustomRole2
● CustomRole3
● CustomRole4
说明
● iBMC V370 及以上版
本支持
● 当iBMC中存在多个
启用的管理员时，可
以修改默认用户的角
色。
● 当仅有一个启用的管
理员用户时，该管理
员用户不能被修改角
色、禁用或删除
state1 修改后的用户锁定状态 修改时只能设置为false
state2 修改后的用户使能状态 ● true
● false
AccountInsecurePromptE 修改后的用户不安全提示 ● true
nabled_value 状态
● false
LoginInterface_value 用户登录接口 数组类型，取值为
"Web"、"Snmp"、
"IPMI"、"SSH"、
"SFTP"、"Local"、
"Redfish"中的一个或者多
个，分别表示用户可支持
登录的接口，若为空则都
不支持
SnmpV3AuthProtocol V3鉴权算法 ● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
● SHA384
● SHA512
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 675

<!-- PDF 第 685 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
SnmpV3PrivProtocol V3加密算法 ● DES
● AES
● AES256
加密算法AES256只能
与鉴权算法SHA256、
SHA384或SHA512搭
配使用
password_value 被用于SNMPv3鉴权的用 字符串，
户的加密密码
取值原则：
关闭密码检查功能后，密
码不能为空，可以是任意
字符组成的长度不大于20
的字符串。
启用密码检查功能后，密
码复杂度要求：
长度为8 ～ 20个字符。
至少包含一个空格或者以
下特殊字符：
`~!@#$%^&*()-_=+\|
[{}];:'",<.>/?
至少包含以下字符中的两
种：
小写字母：a ～ z
大写字母：A ～ Z
数字：0 ～ 9
密码不能是用户名或用户
名的倒序。
新旧口令至少在2个字符位
上不同。
● 弱口令字典认证功能使
能的情况下，密码不能
在弱口令字典中。（弱
口令可通过导出弱口令
字典命令ipmcset -t
user -d weakpwddic -
v export获取。）
Loginrule_value 用户登录规则 类型为数组，取值为
"Rule1"、"Rule2"、
"Rule3"中的一个或者多
个，分别表示规则一，规
则二和规则三
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 676

<!-- PDF 第 686 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
针对指定用户，可同时修改请求消息体中的1个或多个属性。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService/Accounts/2
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match：W/"3d607e36"
请求消息体：
{
"UserName":"newtest",
"Password":"Huawei!@34",
"RoleId":"Operator"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Accounts/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Accounts/2",
"@odata.type": "#ManagerAccount.v1_0_2.ManagerAccount",
"Id": "2",
"Name": "User Account",
"Password": null,
"UserName": "newtest",
"RoleId": "Operator",
"Locked": false,
"Enabled": true,
"Oem": {
"Huawei": {
"AccountInsecurePromptEnabled": false，
"MutualAuthClientCert":
{
"IssueBy": "BMC3",
"IssueTo": "BMC33",
"ValidFrom": "Dec 16 2016 GMT",
"ValidTo": "Dec 16 2017 GMT",
"SerialNumber": "0c a4 ",
"RootCertUploadedState": true,
"FingerPrint": "aa:aa:aa:aa:aa:aa:aa:aa:aa",
"RevokedState": true,
"RevokedDate": "Nov 20 2019 UTC"
},
"SSHPublicKeyHash": null,
"LoginInterface": [
"Web",
"SNMP",
"IPMI",
"SSH",
"SFTP",
"Local",
"Redfish"
],
"SnmpV3AuthProtocol":"MD5",
"SnmpV3PrivProtocol":"AES",
"SnmpV3PrivPasswd":"Admin@9000",
"SNMPEncryptPwdInit": false,
"Deleteable": false,
"LoginRule": [
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 677

<!-- PDF 第 687 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
],
"PasswordValidityDays": 1,
"Actions": {
"#Account.ImportMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.ImportMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
ImportMutualAuthClientCertActionInfo"
},
"#Account.DeleteMutualAuthClientCert": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.DeleteMutualAuthClientCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/
DeleteMutualAuthClientCertActionInfo"
},
"#Account.ImportSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/
Account.ImportSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/ImportSSHPublicKeyActionInfo"
},
"#Account.DeleteSSHPublicKey": {
"target": "/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/Account.DeleteSSHPublicKey",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/Accounts/2/DeleteSSHPublicKeyActionInfo"
}
}
}
},
"Links": {
"Role": {
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
}
}
}
响应码：200
输出说明
表3-286 指定用户信息
字段 类型 说明
@odata.context 字符串 指定用户资源模型的
OData描述信息
@odata.id 字符串 指定用户资源节点的访问
路径
@odata.type 字符串 指定用户资源类型
Id 字符串 指定用户资源的ID
Name 字符串 指定用户资源的名称
Password 字符的 该属性与PATCH或PUT一
起使用以写入该帐户的密
码，该属性在GET上为空
UserName 字符串 账户用户名
RoleId 字符串 帐户配置的角色资源的ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 678

<!-- PDF 第 688 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Locked 布尔 此属性表示帐户服务已被
自动锁定，因为超出了锁
定阈值，当设置为true
时，该帐户被锁定。用户
管理员可以将该属性写入
false以手动解锁 ，或者一
旦锁定持续时间过去，帐
户服务就会解锁
Enabled 布尔 用户管理员使用该属性来
禁用具有删除用户信息的
帐户，当设置为true时，
用户可以登录，当设置为
false时，该帐户被管理禁
用，用户无法登录
Oem.Huawei 自定义属性
AccountInsecurePromptE 布尔 账户不安全提示使能
nabled
MutualAuthClientCert 对象 双因素客户端证书
IssueBy 字符串 颁发者
IssueTo 字符串 使用者
ValidFrom 字符串 证书有效起始日期
ValidTo 字符串 证书有效截止日期
SerialNumber 字符串 序列号
RevokedState 布尔 客户端证书吊销状态：
● true:已吊销
● false:未吊销
RevokedDate 字符串 吊销日期
RootCertUploadedState 字符串 根证书状态
FingerPrint 字符串 客户端证书指纹
SSHPublicKeyHash 字符串 SSH公钥的哈希值
LoginInterface 数组 用户登录接口，当用户增
加IPMI权限时，要求重置
用户登陆密码
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 679

<!-- PDF 第 689 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
SnmpV3PrivProtocol 字符串 SnmpV3加密算法
● DES
● AES
● AES256
加密算法AES256只能
与鉴权算法SHA256、
SHA384或SHA512搭
配使用
SnmpV3AuthProtocol 字符串 SnmpV3鉴权算法
● MD5
● SHA
● SHA1（已废弃，等价
于SHA）
● SHA256
● SHA384
● SHA512
修改鉴权算法时需要重置
用户登陆密码和SNMP加
密密码
SnmpV3PrivPasswd 字符串 SNMP加密密码
SNMPEncryptPwdInit 布尔 SNMP加密密码是否初始
化，其中true为未初始
化，false为已经初始化
Deleteable 布尔 用户是否可删除
LoginRule 数组 本地用户关联的登录规则
PasswordValidityDays 数字 密码有效期
Actions 对象
#Account.ImportMutual 对象 导入双因素证书操作
AuthClientCert
target 字符串 导入双因素证书操作的路
径
@Redfish.ActionInfo 字符串 导入双因素操作的查询路
径
#Account.DeleteMutualA 对象 删除双因素证书操作
uthClientCert
target 字符串 删除双因素证书操作的路
径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 680

<!-- PDF 第 690 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@Redfish.ActionInfo 字符串 删除双因素操作的查询路
径
#Account.ImportSSHPubl 对象 导入SSH公钥操作
icKey
target 字符串 导入SSH公钥操作的路径
@Redfish.ActionInfo 字符串 导入SSH公钥操作的查询
路径
#Account.DeleteSSHPubl 对象 删除SSH公钥操作
icKey
target 字符串 删除SSH公钥操作的路径
@Redfish.ActionInfo 字符串 删除SSH公钥操作的查询
路径
Links 对象 用户资源相关链接信息
Roles 对象 用户对应角色的链接信息
@odata.id 字符串 用户对应角色资源的访问
路径
3.6.8 SSH 公钥导入
命令功能
SSH公钥导入。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/Accounts/account_id/Oem/
Huawei/Actions/Account.ImportSSHPublicKey
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Type":type_value,
"Content":content_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 681

<!-- PDF 第 691 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-287 SSH公钥导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
account_id 用户的ID 2~17
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得。
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
type_value SSH公钥导入的方法 ● URI
● text
content_value SSH公钥导入的路径 导入格式：
1、文本形式导入：填写
SSH公钥的内容
2、本地导入： “/tmp/目
录/文件名”
远程导入：“文件传输协
议：//用户名：密码@ip地
址/目录/文件名”（文件
传输协议包括五种：
sftp、https、nfs、cifs、
scp）
仅支持.pub格式文件。
使用指南
SSH公钥的内容或者公钥路径需要预先存放在Content属性中，否则返回400。
使用实例
请求样例：
POST
https://device_ip/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/Account.ImportSSHPublicKey
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
文本形式：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 682

<!-- PDF 第 692 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"Type":"text",
"Content":""
}
文本形式的响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.ImportPublickeyOK",
"RelatedProperties": [
"#/Account.ImportSSHPublicKey"
],
"Message": "Successfully imported the SSH public key.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：200
文件形式：
远程文件
{
"Type":"URI",
"Content": "sftp://username:password@10.10.10.191/usr/key.pub"
}
本地文件
{
"Type":"URI",
"Content": "/tmp/key.pub"
}
远程文件形式的响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/2",
"Id": "2",
"Name": "Import File Task",
"TaskState": "Running",
"StartTime": "2017-05-17T18:35:01+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
本地文件形式的响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 683

<!-- PDF 第 693 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.ImportPublickeyOK",
"RelatedProperties": [
"#/Account.ImportSSHPublicKey"
],
"Message": "Successfully imported the SSH public key.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：200
输出说明
表3-288 文本形式和本地文件形式
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
表3-289 远程文件形式
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 684

<!-- PDF 第 694 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem.Huawei 自定义属性
TaskPercentage 字符串 任务完成率
3.6.9 SSH 公钥删除
命令功能
SSH公钥删除。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/Accounts/account_id/Oem/
Huawei/Actions/Account.DeleteSSHPublicKey
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 685

<!-- PDF 第 695 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
}
参数说明
表3-290 SSH公钥删除参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
account_id 待修改的用户的ID 2~17
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST
https://device_ip/redfish/v1/AccountService/Accounts/2/Oem/Huawei/Actions/Account.DeleteSSHPublicKey
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.DeletePublicKeyOK",
"RelatedProperties": [
"#/Account.DeleteSSHPublicKey"
],
"Message": "Successfully deleted the SSH public key.",
"MessageArgs": [],
"Severity": "OK",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 686

<!-- PDF 第 696 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Resolution": "None"
}
]
}
}
响应码：200
输出说明
表3-291 SSH公钥删除资源信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.6.10 查询角色集合资源信息
命令功能
查询服务器当前角色集合资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/Roles
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 687

<!-- PDF 第 697 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-292 查询角色集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/Roles
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Roles/$entity",
"@odata.id": "/redfish/v1/AccountService/Roles",
"@odata.type": "#RoleCollection.RoleCollection",
"Name": "Roles Collection",
"Members@odata.count": 8,
"Members": [
{
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/Operator"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/Commonuser"
},
{
"@odata.id": "/redfish/v1/AccountService/Roles/NoAccess"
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
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 688

<!-- PDF 第 698 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
]
}
响应码：200
输出说明
表3-293 角色集合资源信息
字段 类型 说明
@odata.context 字符串 角色列表资源模型的
OData描述信息
@odata.id 字符串 角色列表资源节点的访问
路径
@odata.type 字符串 角色列表资源类型
Name 字符串 角色列表资源的名称
Members@odata.count 数字 服务器当前存在的角色类
型的个数
Members 角色列表
服务器当前支持的角色类型包括：Administrator、
Operator、Commonuser、NoAccess、
CustomRole1、CustomRole2、CustomRole3、
CustomRole4。
@odata.id 字符串 单个角色资源节点的访问
路径
### 3.6.11 查询指定角色信息
命令功能
查询服务器指定角色信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/Roles/role_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 689

<!-- PDF 第 699 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-294 查询指定角色信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
role_id 角色ID 可通过角色集合资源获得
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/Roles/Administrator
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Roles/Members/$entity",
"@odata.id": "/redfish/v1/AccountService/Roles/Administrator",
"@odata.type": "#Role.v1_0_2.Role",
"Id": "Administrator",
"Name": "User Role",
"IsPredefined": true,
"AssignedPrivileges": [
"Login",
"ConfigureUsers",
"ConfigureSelf",
"ConfigureComponents"
],
"OemPrivileges": [
"OemKvm",
"OemVmm",
"OemSecurityMgmt",
"OemPowerControl",
"OemDiagnosis"
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 690

<!-- PDF 第 700 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-295 指定角色信息
字段 类型 说明
@odata.context 字符串 指定角色资源模型的
OData描述信息
@odata.id 字符串 指定角色资源节点的访问
路径
@odata.type 字符串 指定角色资源类型
Id 字符串 指定角色资源的ID
Name 字符串 指定角色资源的名称
IsPredefined 字符串 指定角色是否预定义。
AssignedPrivileges 数组 Redfish定义的权限类型：
● Login：登录
● ConfigureComponents
：常规登录
● ConfigureSelf：配置自
身
● ConfigureUsers：用户
配置
OemPrivileges 数组 华为服务器自定义的权限
类型：
● OemKvm：远程控制
● OemVmm：远程媒体
● OemSecurityMgmt：
安全配置
● OemPowerControl：
电源控制
● OemDiagnosis：调试
诊断
### 3.6.12 修改自定义角色权限
命令功能
修改指定角色的权限。
命令格式
操作类型：PATCH
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 691

<!-- PDF 第 701 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL：https://device_ip/redfish/v1/AccountService/Roles/role_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"AssignedPrivileges": [
Privilegelist1
],
"OemPrivileges": [
Privilegelist2
]
}
参数说明
表3-296 修改自定义角色权限参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
role_id 角色ID 可修改属性的角色类型包
括：CustomRole1、
CustomRole2、
CustomRole3、
CustomRole4
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对指定权限资源发
起GET操作，从响应头中
获取（对应于“ETag”参
数）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 692

<!-- PDF 第 702 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
Privilegelist1 Redfish定义的权限 ● "Login"
● "ConfigureComponent
s"
● "ConfigureSelf"
● ConfigureUsers
（只有管理员用户才有
ConfigureUsers权限，
这个是不能修改的）
可同时配置多种权限，并
以“,”分割。
其中，"Login"为必配参数
Privilegelist2 华为服务器定义的权限 ● "OemKvm"
● "OemVmm"
● "OemSecurityMgmt"
● "OemPowerControl"
● "OemDiagnosis"
可以为空，也可同时配置
多种权限，并以“,”分割
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService/Roles/CustomRole1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match：W/"3d607e36"
请求消息体：
{
"AssignedPrivileges": [
"Login"
],
"OemPrivileges": [
"OemKvm",
"OemVmm"
]
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/Roles/Members/$entity",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 693

<!-- PDF 第 703 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/AccountService/Roles/CustomRole1",
"@odata.type": "#Role.v1_0_2.Role",
"Id": "CustomRole1",
"Name": "User Role",
"IsPredefined": false,
"AssignedPrivileges": [
"Login"
],
"OemPrivileges": [
"OemKvm",
"OemVmm"
]
}
响应码：200
输出说明
表3-297 指定角色信息
字段 类型 说明
@odata.context 字符串 指定角色资源模型的
OData描述信息
@odata.id 字符串 指定角色资源节点的访问
路径
@odata.type 字符串 指定角色资源类型
Id 字符串 指定角色资源的ID
Name 字符串 指定角色资源的名称
IsPredefined 字符串 指定角色是否预定义。
AssignedPrivileges 数组 Redfish定义的权限类型：
● Login：登录
● ConfigureComponents
：常规登录
● ConfigureSelf：配置自
身
● ConfigureUsers：用户
配置
OemPrivileges 数组 华为服务器自定义的权限
类型：
● OemKvm：远程控制
● OemVmm：远程媒体
● OemSecurityMgmt：
安全配置
● OemPowerControl：
电源控制
● OemDiagnosis：调试
诊断
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 694

<!-- PDF 第 704 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.6.13 查询 Ldap 服务资源
命令功能
查询Ldap资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/LdapService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-298 查询Ldap服务参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/LdapService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/LdapService",
"@odata.id": "/redfish/v1/AccountService/LdapService",
"@odata.type": "#HwLdapService.v1_0_0.HwLdapService",
"Id": "LdapService",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 695

<!-- PDF 第 705 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "Ldap Service",
"LdapServiceEnabled": false,
"LdapControllers": {
"@odata.id": "/redfish/v1/AccountService/LdapService/LdapControllers"
}
}
响应码：200
输出说明
表3-299 Ldap服务资源信息
字段 类型 说明
@odata.context 字符串 指定Ldap资源模型的
OData描述信息
@odata.id 字符串 Ldap资源节点的访问路径
@odata.type 字符串 Ldap资源类型
Id 字符串 Ldap资源的ID
Name 字符串 Ldap资源的名称
LdapServiceEnabled 布尔 Ldap功能使能
LdapControllers 对象 域控制器集合：
@odata.id：域控制器集
合路径
3.6.14 修改 Ldap 功能开启使能
命令功能
Ldap功能是否开启。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/AccountService/LdapService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"LdapServiceEnabled": enabled
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 696

<!-- PDF 第 706 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-300 修改Ldap功能开启参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对服务资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
enabled Ldap功能是否开启，控制 true为打开，false为关闭
所有域控制器的使能
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService/LdapService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
{
"LdapServiceEnabled": false
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/LdapService",
"@odata.id": "/redfish/v1/AccountService/LdapService",
"@odata.type": "#HwLdapService.v1_0_0.HwLdapService",
"Id": "LdapService",
"Name": "Ldap Service",
"LdapServiceEnabled": false,
"LdapControllers": {
"@odata.id": "/redfish/v1/AccountService/LdapService/LdapControllers"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 697

<!-- PDF 第 707 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
}
响应码：200
输出说明
表3-301 Ldap服务资源信息
字段 类型 说明
@odata.context 字符串 指定Ldap资源模型的
OData描述信息
@odata.id 字符串 Ldap资源节点的访问路径
@odata.type 字符串 Ldap资源类型
Id 字符串 Ldap资源的ID
Name 字符串 Ldap资源的名称
LdapServiceEnabled 布尔 Ldap功能使能
LdapControllers 对象 域控制器集合：
@odata.id：域控制器集
合路径
3.6.15 查询 Ldap 域控制器集合信息
命令功能
查询Ldap集合信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/LdapService/LdapControllers
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-302 查询Ldap域控制器集合参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 698

<!-- PDF 第 708 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/LdapService/LdapControllers
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/LdapService/LdapControllers/$entity",
"@odata.id": "/redfish/v1/AccountService/LdapService/LdapControllers",
"@odata.type": "#HwLdapControllerCollection.v1_0_0.HwLdapControllerCollection",
"Name": "Ldap Controller Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/AccountService/LdapService/LdapControllers/1"
}
]
}
响应码：200
输出说明
表3-303 Ldap域控制器集合
字段 类型 说明
@odata.context 字符串 指定Ldap资源模型的
OData描述信息
@odata.id 字符串 Ldap资源节点的访问路径
@odata.type 字符串 Ldap资源类型
Name 字符串 Ldap资源的名称
Members@odata.count 数字 集合含有的对象个数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 699

<!-- PDF 第 709 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Members 对象 具体域控制器的地址：
● @odata.id：具体域控
制器路径
### 3.6.16 查询具体域控制器的信息
命令功能
查询Ldap资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/LdapService/
LdapControllers/member_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-304 查询具体域控制器的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
member_id 域控制器Id 通过/redfish/v1/
AccountService/
LdapService/
LdapControllers获取的
信息中Members属性中的
一个
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 700

<!-- PDF 第 710 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/LdapService/LdapControllers/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/LdapService/LdapControllers/1/$entity",
"@odata.id": "/redfish/v1/AccountService/LdapService/LdapControllers/1",
"@odata.type": "#HwLdapController.v1_0_0.HwLdapController",
"Id": "1",
"Name": "Ldap Controller",
"LdapServerAddress": "device_ip",
"LdapPort": 635,
"UserDomain": "CN=test,,DC=huawei,DC=com",
"BindDN": "testname",
"BindPassword": null,
"CertificateVerificationEnabled": false,
"CrlVerificationEnabled" : false,
"CrlValidFrom": null,
"CrlValidTo": null,
"CertificateVerificationLevel": "Demand",
"CertificateInformation": {
"IssueBy": "CN=Second_ca, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"IssueTo": "CN=ibmc.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Jan 05 2027 GMT",
"SerialNumber": "e8 ff d7 e0 21 a3 01 96 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"CertificateChainInformation": {
"ServerCert": {
"IssueBy": "CN=Second_ca, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"IssueTo": "CN=ibmc.com, OU= IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Jan 05 2027 GMT",
"SerialNumber": "e8 ff d7 e0 21 a3 01 96 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"IntermediateCert": [
{
"IssueBy": "CN=Huawei.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"IssueTo": "CN=Second_ca, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Apr 09 2027 GMT",
"SerialNumber": "03 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
}
],
"RootCert": {
"IssueBy": "CN=Huawei.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"IssueTo": "CN=Huawei.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Apr 05 2028 GMT",
"SerialNumber": "01 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 701

<!-- PDF 第 711 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
}
},
"LdapGroups": [
{
"MemberId": 0,
"GroupName": "qwert",
"GroupFolder": "admin",
"GroupDomain": "CN=qwert,OU=admin,DC=huawei,DC=com",
"GroupRole": "Administrator",
"GroupLoginRule": [
{
"@odata.id": "/redfish/v1/Managers/Blade8#/Oem/Huawei/LoginRule/1"
},
{
"@odata.id": "/redfish/v1/Managers/Blade8#/Oem/Huawei/LoginRule/3"
}
],
"GroupLoginInterface": [
"Web",
"SSH",
"Redfish"
]
}
... ...
],
"Actions": {
"#HwLdapController.ImportCert": {
"target": "/redfish/v1/AccountService/LdapService/LdapControllers/1/Actions/
HwLdapController.ImportCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/LdapService/LdapControllers/1/
ImportCertActionInfo"
},
"#LdapController.ImportCrl": {
"target": "/redfish/v1/AccountService/LdapService/LdapControllers/1/Actions/LdapController.ImportCrl",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/LdapService/LdapControllers/1/ImportCrlActionInfo"
}
}
}
响应码：200
输出说明
表3-305 指定域控制器资源信息
字段 类型 说明
@odata.context 字符串 指定Ldap资源模型的
OData描述信息
@odata.id 字符串 Ldap资源节点的访问路径
@odata.type 字符串 Ldap资源类型
Id 字符串 Ldap资源的ID
Name 字符串 Ldap资源的名称
LdapServerAddress 字符串 域控制器的地址
LdapPort 数字 域控制器的端口号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 702

<!-- PDF 第 712 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
UserDomain 字符串 域控制器的用户域
BindDN 字符串 Ldap代理用户标识名
BindPassword 字符串 Ldap代理用户的认证密码
CertificateVerificationEna 布尔 证书启用的使能
bled
CrlVerificationEnabled 布尔 证书吊销检查使能
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
CertificateVerificationLev 字符串 证书校验级别,可选值
el [“Demand”,”Allow”]
,仅在证书启用使能状态下
生效
CertificateInformation 对象 证书信息：
● IssueBy：证书的颁发
者
● IssueTo：证书的使用
者
● ValidFrom：证书的开
始时间
● ValidTo：证书的结束
时间
● SerialNumber：证书
的序列号
● SignatureAlgorithm：
证书的签名算法
● KeyUsage：证书的使
用方法,
● PublicKeyLengthBits：
证书的公钥长度
CertificateChainInformati 数组 证书链信息
on
ServerCert 对象 服务器证书
IntermediateCert 数组 中间证书
RootCert 对象 根证书
LdapGroups 数组 Ldap用户组
MemberId 数字 用户组id
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 703

<!-- PDF 第 713 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
GroupName 字符串 用户组组名
GroupFolder 字符串 用户组组文件夹
GroupDomain 字符串 用户组组域
GroupRole 字符串 用户组角色
GroupLoginRule 数组 用户组登录规则，每一项
为对象，对象中属性：
● @odata.id：具体登录
规则的路径
GroupLoginInterface 数组 登录接口，每一项为字符
串。
Actions.#HwLdapControl 对象 导入证书的action操作：
ler.ImportCert
● target：导入证书的请
求URI
● @Redfish.ActionInfo：
导入证书的请求体信息
说明
# 对象 导入服务器证书吊销列表
LdapController.ImportCrl 的action操作
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
### 3.6.17 修改具体域控制器的信息
命令功能
修改具体域控制器资源属性。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/AccountService/LdapService/
LdapControllers/member_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"LdapServerAddress": server_addr,
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 704

<!-- PDF 第 714 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"LdapPort": port,
"UserDomain": domain,
"BindDN": binddn,
"BindPassword": bindpwd,
"CertificateVerificationEnabled ": enabled,
"CertificateVerificationLevel": "Demand",
"LdapGroups": [
{
"GroupName": group_name,
"GroupFolder": group_folder,
"GroupDomain": group_domain,
"GroupRole": group_role,
"GroupLoginRule": [
Rule_id
]
"GroupLoginInterface": [
Inter_id
]
}
]
}
参数说明
表3-306 修改具体域控制器的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对域控制器资源发
起GET操作，从响应头中
获取（对应于“ETag”参
数）
member_id 域控制器id。 通过/redfish/v1/
AccountService/
LdapService/
LdapControllers获取的
信息中Members属性中的
一个
server_addr 域控制器地址 可以是ipv4或者ipv6地
址，也可以是一个域名
port 域控制器端口号 1到65535的数字
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 705

<!-- PDF 第 715 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
domain 域控制器的用户域 字符串类型，形如：
CN=test,OU=testusers,DC
=huawei,DC=com
说明
其中，
“CN=test,OU=testusers”
为用户应用文件夹名称，
“DC=huawei,DC=com”为
域名。
binddn Ldap代理用户标识名 字符串：0 ~ 255
bindpwd Ldap代理用户的认证密码 字符串：0 ~ 20
enabled 证书开启使能 布尔类型
Demand 证书校验级别 字符串，可选值
[“Demand”,”Allow”]
,仅在证书启用使能状态下
生效
group_name Ldap用户组的组名 字符串
说明
group_name值为null时表示
删除该Group配置信息。
group_folder Ldap用户组的组文件夹 字符串
group_domain Ldap用户组的组域 字符串类型，形如：
CN=qwert,OU=admin,DC
=huawei,DC=com
说明
同时设置GroupName和
GroupDomain或同时设置
GroupFolder和
GroupDomain或三者同时设
置时，group_name值需要
与CN后的内容一致，
group_folder 需要与OU后
的内容一致。 建议只使用
GroupName和GroupFolder
进行组名和组文件夹设置。
group_role Ldap用户组的组角色 字符串类型
rule_id Ldap用户组的登录规则 数组，数组中是字符串，
可填多个，形如：
["Rule1","Rule2","Rule3"
]
inter_id Ldap用户组的登录接口 数组，数组中是字符串，
可填多个
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 706

<!-- PDF 第 716 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService/LdapService/LdapControllers/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
{
"LdapServerAddress": "device_ip"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/LdapService/LdapControllers/1/$entity",
"@odata.id": "/redfish/v1/AccountService/LdapService/LdapControllers/1",
"@odata.type": "#HwLdapController.v1_0_0.HwLdapController",
"Id": "1",
"Name": "Ldap Controller",
"LdapServerAddress": "device_ip",
"LdapPort": 635,
"UserDomain": "CN=test,,DC=huawei,DC=com",
"BindDN": "testname",
"BindPassword": null,
"CertificateVerificationEnabled": false,
"CrlVerificationEnabled": false,
"CrlValidFrom": null,
"CrlValidTo": null,
"CertificateInformation": {
"IssueBy": "CN=huawei.ca.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"IssueTo": "CN=huawei.ca.com, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidFrom": "Jan 07 2017 GMT",
"ValidTo": "Jan 05 2027 GMT",
"SerialNumber": "e8 ff d7 e0 21 a3 01 96 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
},
"LdapGroups": [
{
"MemberId": 0,
"GroupName": "qwert",
"GroupFolder": "admin",
"GroupDomain": "CN=qwert,OU=admin,DC=huawei,DC=com",
"GroupRole": "Administrator",
"GroupLoginRule": [
{
"@odata.id": "/redfish/v1/Managers/Blade8#/Oem/Huawei/LoginRule/1"
},
{
"@odata.id": "/redfish/v1/Managers/Blade8#/Oem/Huawei/LoginRule/3"
}
],
"GroupLoginInterface": [
"Web",
"SSH",
"Redfish"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 707

<!-- PDF 第 717 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
]
}
... ...
],
"Actions": {
"#HwLdapController.ImportCert": {
"target": "/redfish/v1/AccountService/LdapService/LdapControllers/1/Actions/
HwLdapController.ImportCert",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/LdapService/LdapControllers/1/
ImportCertActionInfo"
},
"#LdapController.ImportCrl": {
"target": "/redfish/v1/AccountService/LdapService/LdapControllers/1/Actions/LdapController.ImportCrl",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/LdapService/LdapControllers/1/ImportCrlActionInfo"
}
}
}
响应码：200
输出说明
表3-307 指定域控制器信息
字段 类型 说明
@odata.context 字符串 指定Ldap资源模型的
OData描述信息
@odata.id 字符串 Ldap资源节点的访问路径
@odata.type 字符串 Ldap资源类型
Id 字符串 Ldap资源的ID
Name 字符串 Ldap资源的名称
LdapServerAddress 字符串 域控制器的地址
LdapPort 数字 域控制器的端口号
UserDomain 字符串 域控制器的用户域
BindDN 字符串 Ldap代理用户标识名
BindPassword 字符串 Ldap代理用户的认证密码
CertificateVerificationEna 布尔 证书启用的使能
bled
CrlVerificationEnabled 布尔 证书吊销检查使能
CrlValidFrom 字符串 证书吊销列表有效期起始
日期
CrlValidTo 字符串 证书吊销列表有效期截止
日期
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 708

<!-- PDF 第 718 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CertificateInformation 对象 证书信息：
● IssueBy：证书的颁发
者
● IssueTo：证书的使用
者
● ValidFrom：证书的开
始时间
● ValidTo：证书的结束
时间
● SerialNumber：证书
的序列号
● SignatureAlgorithm：
证书的签名算法
● KeyUsage：证书的使
用方法,
● PublicKeyLengthBits：
证书的公钥长度
LdapGroups 数组 Ldap用户组
LdapGroups： Ldap用户组属性
MemberId 数字 用户组id
GroupName 字符串 用户组组名
说明
group_name值为null时表示
删除该Group配置信息。
GroupFolder 字符串 用户组组文件夹
GroupDomain 字符串 用户组组域
GroupRole 字符串 用户组角色
GroupLoginRule 数组 用户组登录规则，每一项
为对象，对象中属性：
● @odata.id：具体登录
规则的路径
GroupLoginInterface 数组 登录接口，每一项为字符
串。
Actions.#HwLdapControl 对象 导入证书的action操作：
ler.ImportCert
● target：导入证书的请
求URI
● @Redfish.ActionInfo：
导入证书的请求体信息
说明
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 709

<!-- PDF 第 719 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
# 对象 导入服务器证书吊销列表
LdapController.ImportCrl 的action操作
target 字符串 操作路径
@Redfish.ActionInfo 字符串 操作信息查询路径
3.6.18 具体域控制器 Ldap 证书的导入
命令功能
导入Ldap证书。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/LdapService/
LdapControllers/member_id/Actions/HwLdapController.ImportCert
请求头：
Content-Type: header_type
X-Auth-Token: auth_value
请求消息体：
文本导入：
{
"Type":"text",
"Content":cert_text
}
本地导入：
{
"Type":"URI",
"Content": tmp_uri
}
远程导入：
{
"Type":"URI",
"Content": remote_uri
}
参数说明
表3-308 具体域控制器Ldap证书的导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 710

<!-- PDF 第 720 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
member_id 域控制器Id 通过/redfish/v1/
AccountService/
LdapService/
LdapControllers获取的
信息中Members属性中的
一个
cert_text 证书文本 证书的文本内容
tmp_uri 证书本地路径 证书的本地路径，/tmp/
目录/文件名
remote_uri 证书远程路径 远程导入的路径，形如：
sftp://user:password@ip/
path"；目前支持五种传输
协议，https、scp、sftp、
cifs、nfs
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/AccountService/LdapService/LdapControllers/1/Actions/
HwLdapController.ImportCert
请求头：
Content-Type: application/json
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
文本导入：
{
"Type":"text",
"Content":""
}
本地导入：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 711

<!-- PDF 第 721 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"Type":"URI",
"Content":"/tmp/ca.cer"
}
远程导入：
{
"Type":"URI",
"Content":"sftp://username:password@10.10.10.191/home/usr/server.cer"
}
响应样例：
本地导入：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.LDAPCertImportSuccess",
"RelatedProperties": [],
"Message": "The LDAP certificate is imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
远程导入：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "ldap root cert import",
"TaskState": "Running",
"StartTime": "2018-11-01T07:35:15+09:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
输出说明
表3-309 文本形式和本地文件形式
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 712

<!-- PDF 第 722 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
表3-310 远程文件形式
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 713

<!-- PDF 第 723 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.6.19 具体域控制器 Ldap 服务器证书吊销列表导入
命令功能
导入Ldap服务器证书吊销列表。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/LdapService/
LdapControllers/member_id/Actions/LdapController.ImportCrl
请求头：
Content-Type: header_type
X-Auth-Token: auth_value
请求消息体：
文本导入：
{
"Type":"text",
"Content":crl_text
}
本地导入：
{
"Type":"URI",
"Content": tmp_uri
}
远程导入：
{
"Type":"URI",
"Content": remote_uri
}
参数说明
表3-311 具体域控制器Ldap服务器证书吊销列表的导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 714

<!-- PDF 第 724 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得。
鉴权。
member_id 域控制器Id 通过/redfish/v1/
AccountService/
LdapService/
LdapControllers获取的
信息中Members属性中的
一个
crl_text 证书吊销列表文本 吊销列表文件的文本内容
tmp_uri 证书吊销列表的本地路径 证书的本地路径，/tmp/
目录/文件名，文件拓展名
必须是”.crl”
remote_uri 证书吊销列表的远程路径 远程导入的路径，形如：
sftp://user:password@ip/
path"；目前支持五种传输
协议，https、scp、sftp、
cifs、nfs，远程文件的扩
展名必须是“.crl”
使用指南
仅支持导入Base64编码格式的证书吊销列表。
使用实例
请求样例：
POST https://device_ip/redfish/v1/AccountService/LdapService/LdapControllers/1/Actions/
LdapController.ImportCrl
请求头：
Content-Type: application/json
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
文本导入：
{
"Type":"text",
"Content":""
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 715

<!-- PDF 第 725 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
本地导入：
{
"Type":"URI",
"Content":"/tmp/ca.crl"
}
远程导入：
{
"Type":"URI",
"Content":"sftp://username:password@10.10.10.191/home/usr/ca.crl"
}
响应样例：
文本和本地导入：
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
远程导入：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "ldap crl import",
"TaskState": "Running",
"StartTime": "2019-12-01T07:35:15+09:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
输出说明
表3-312 文本形式和本地文件形式
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 716

<!-- PDF 第 726 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
表3-313 远程文件形式
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 717

<!-- PDF 第 727 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem 相关属性
Huawei.TaskPercentage 字符串 任务完成率
3.6.20 查询 Kerberos 服务资源
命令功能
查询Kerberos资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/KerberosService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-314 查询Kerberos服务参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/KerberosService
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 718

<!-- PDF 第 728 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/KerberosService",
"@odata.id": "/redfish/v1/AccountService/KerberosService",
"@odata.type": "#HwKerberosService.v1_0_0.HwKerberosService",
"Id": "KerberosService",
"Name": "Kerberos Service",
"KerberosEnabled": false,
"KerberosControllers": {
"@odata.id": "/redfish/v1/AccountService/KerberosService/KerberosControllers"
}
}
响应码：200
输出说明
表3-315 Kerberos服务资源信息
字段 类型 说明
@odata.context 字符串 指定Kerberos资源模型的
OData描述信息
@odata.id 字符串 Kerberos资源节点的访问
路径
@odata.type 字符串 Kerberos资源类型
Id 字符串 Kerberos资源的ID
Name 字符串 Kerberos资源的名称
KerberosEnabled 布尔 Kerberos功能使能
KerberosControllers 对象 域控制器集合：
@odata.id：域控制器集
合路径
3.6.21 修改 Kerberos 功能开启使能
命令功能
Kerberos功能是否开启。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/AccountService/KerberosService
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 719

<!-- PDF 第 729 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"KerberosEnabled": enabled
}
参数说明
表3-316 修改Kerberos功能开启参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对服务资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
enabled Kerberos功能是否开启， true为打开，false为关闭
控制所有域控制器的使能
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService/KerberosService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
{
"KerberosEnabled": false
}
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 720

<!-- PDF 第 730 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"@odata.context": "/redfish/v1/$metadata#AccountService/KerberosService",
"@odata.id": "/redfish/v1/AccountService/KerberosService",
"@odata.type": "#HwKerberosService.v1_0_0.HwKerberosService",
"Id": "KerberosService",
"Name": "Kerberos Service",
"KerberosEnabled": false,
"KerberosControllers": {
"@odata.id": "/redfish/v1/AccountService/KerberosService/KerberosControllers"
}
}
响应码：200
输出说明
表3-317 Kerberos功能开始使能信息
字段 类型 说明
@odata.context 字符串 指定Kerberos资源模型的
OData描述信息
@odata.id 字符串 Kerberos资源节点的访问
路径
@odata.type 字符串 Kerberos资源类型
Id 字符串 Kerberos资源的ID
Name 字符串 Kerberos资源的名称
KerberosEnabled 布尔 Kerberos功能使能
KerberosControllers 对象 域控制器集合：
@odata.id：域控制器集
合路径
3.6.22 查询 Kerberos 域控制器集合信息
命令功能
查询Kerberos集合信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/KerberosService/
KerberosControllers
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 721

<!-- PDF 第 731 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-318 查询Kerberos域控制器集合参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/KerberosService/KerberosControllers
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/KerberosService/KerberosControllers/$entity",
"@odata.id": "/redfish/v1/AccountService/KerberosService/KerberosControllers",
"@odata.type": "#HwKerberosControllerCollection.v1_0_0.HwKerberosControllerCollection",
"Name": "Kerberos Controller Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1"
}
]
}
响应码：200
输出说明
表3-319 Kerberos域控制器集合
字段 类型 说明
@odata.context 字符串 指定Kerberos资源模型的
OData描述信息
@odata.id 字符串 Kerberos资源节点的访问
路径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 722

<!-- PDF 第 732 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.type 字符串 Kerberos资源类型
Name 字符串 Kerberos资源的名称
Members@odata.count 数字 集合含有的对象个数
Members 对象 具体域控制器的地址：
● @odata.id：具体域控
制器路径
3.6.23 查询具体 Kerberos 域控制器的信息
命令功能
查询Kerberos资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/KerberosService/
KerberosControllers/member_id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-320 查询具体Kerberos域控制器的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
member_id 域控制器Id 通过/redfish/v1/
AccountService/
KerberosService/
KerberosControllers获取
的信息中Members属性中
的一个
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 723

<!-- PDF 第 733 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/KerberosService/KerberosControllers/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/KerberosService/KerberosControllers/
1/$entity",
"@odata.id": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1",
"@odata.type": "#HwKerberosController.v1_0_0.HwKerberosController",
"Id": "1",
"Name": "Kerberos Controller",
"KerberosServerAddress": "device_ip",
"KerberosPort": 88,
"Realm": "IT.SOFTWARE.COM",
"KerberosGroups": [
{
"MemberId": 0,
"GroupName": "admin",
"GroupDomain": "CN=admin",
"GroupSID": "S-1-5-21-1978258557-1930586201-3039480834-1142",
"GroupRole": "Administrator",
"GroupLoginRule": [],
"GroupLoginInterface": [
"Web"
]
},
],
... ...
"Actions": {
"#HwKerberosController.ImportKeyTable": {
"target": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1/Actions/
HwKerberosController.ImportKeyTable",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1/
ImportKeyTableActionInfo"
}
}
}
响应码：200
输出说明
表3-321 指定Kerberos域控制器资源信息
字段 类型 说明
@odata.context 字符串 指定Kerberos资源模型的
OData描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 724

<!-- PDF 第 734 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 Kerberos资源节点的访问
路径
@odata.type 字符串 Kerberos资源类型
Id 字符串 Kerberos资源的ID
Name 字符串 Kerberos资源的名称
KerberosServerAddress 字符串 域控制器的地址，可以是
ipv4或者ipv6地址，也可
以是一个域名
KerberosPort 数字 域控制器的端口号
取值范围：1～65535
默认值：88
Realm 字符串 域控制器的领域，领域名
称由数字、英文字母（推
荐使用大写字母）和特殊
字符（包括空格）组成，
支持的最大字符串长度为
255
KerberosGroups 数组 Kerberos用户组，最多支
持5个Kerberos用户组
MemberId 数字 用户组id
GroupName 字符串 用户组组名，支持的最大
字符串长度为255
GroupDomain 字符串 用户组组域，支持的最大
字符串长度为255
GroupSID 字符串 用户组SID，支持的最大
字符串长度为255
GroupRole 字符串 用户组角色，包括：
● Common User
● Operator
● Administrator
● Custom Role 1
● Custom Role 2
● Custom Role 3
● Custom Role 4
● No Access
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 725

<!-- PDF 第 735 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
GroupLoginRule 数组 用户组登录规则，每一项
为对象，对象中属性：
● @odata.id：具体登录
规则的路径
GroupLoginInterface 数组 登录接口，每一项为字符
串，当前仅支持WebUI登
录
Actions.#HwKerberosControl 对象 导入秘钥表的action操
ler.ImportKeyTable 作：
● target：导入秘钥表的
请求URI
● @Redfish.ActionInfo
：导入秘钥表的请求
体信息说明
3.6.24 修改具体 Kerberos 域控制器的信息
命令功能
修改具体Kerberos域控制器资源属性。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/AccountService/KerberosService/
KerberosControllers/member_id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"KerberosServerAddress": server_addr,
"KerberosPort": port,
"Realm": realm,
"KerberosGroups": [
{
"GroupName": group_name,
"GroupDomain": group_domain,
"GroupSID": group_SID,
"GroupRole": group_role,
"GroupLoginRule": [
Rule_id
]
"GroupLoginInterface": [
Inter_id
]
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 726

<!-- PDF 第 736 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
]
}
参数说明
表3-322 修改具体Kerberos域控制器的信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions创建会话
“X-Auth-Token”值用于 时获得
鉴权
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对域控制器资源发起GET操
作，从响应头中获取（对应于
“ETag”参数）
member_id 域控制器id。 通过/redfish/v1/AccountService/
KerberosService/
KerberosControllers获取的信息中
Members属性中的一个
server_addr 域控制器地址 可以是ipv4或者ipv6地址，也可以是
一个域名
port 域控制器端口号 1到65535的数字
realm 域控制器的领域 字符串类型，形如：
TEST.HUAWEI.COM
group_name Kerberos用户组的组名 字符串
group_domain Kerberos用户组的组域 字符串类型，形如：
CN=qwert,OU=admin,DC=huawei,
DC=com
group_SID Kerberos用户组的SID 字符串
说明
group_SID值为null时表示删除该Group
配置信息。
group_role Kerberos用户组的组角色 字符串类型
rule_id Kerberos用户组的登录规 数组，数组中是字符串，可填多
则 个，形如：
["Rule1","Rule2","Rule3"]
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 727

<!-- PDF 第 737 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
inter_id Kerberos用户组的登录接 数组，数组中是字符串，当前仅可
口 设置为["Web"]
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/AccountService/KerberosService/KerberosControllers/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
{
"KerberosServerAddress": "device_ip"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/KerberosService/KerberosControllers/
1/$entity",
"@odata.id": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1",
"@odata.type": "#HwKerberosController.v1_0_0.HwKerberosController",
"Id": "1",
"Name": "Kerberos Controller",
"KerberosServerAddress": "device_ip",
"KerberosPort": 88,
"Realm": "IT.SOFTWARE.COM",
"KerberosGroups": [
{
"MemberId": 0,
"GroupName": "admin",
"GroupDomain": "CN=admin",
"GroupSID": "S-1-5-21-1978258557-1930586201-3039480834-1142",
"GroupRole": "Administrator",
"GroupLoginRule": [],
"GroupLoginInterface": [
"Web"
]
},
... ...
],
"Actions": {
"#HwKerberosController.ImportKeyTable": {
"target": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1/Actions/
HwKerberosController.ImportKeyTable",
"@Redfish.ActionInfo": "/redfish/v1/AccountService/KerberosService/KerberosControllers/1/
ImportKeyTableActionInfo"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 728

<!-- PDF 第 738 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-323 指定Kerberos域控制器信息
字段 类型 说明
@odata.context 字符串 指定Kerberos资源模型的
OData描述信息
@odata.id 字符串 Kerberos资源节点的访问
路径
@odata.type 字符串 Kerberos资源类型
Id 字符串 Kerberos资源的ID
Name 字符串 Kerberos资源的名称
KerberosServerAddress 字符串 域控制器的地址，可以是
ipv4或者ipv6地址，也可
以是一个域名
KerberosPort 数字 域控制器的端口号
取值范围：1～65535
默认值：88
Realm 字符串 域控制器的领域，领域名
称必须大写
KerberosGroups 数组 Kerberos用户组，最多支
持5个Kerberos用户组
MemberId 数字 用户组id
GroupName 字符串 用户组组名，支持的最大
字符串长度为255
GroupDomain 字符串 用户组组域，支持的最大
字符串长度为255
GroupSID 字符串 用户组SID，支持的最大
字符串长度为255
GroupRole 字符串 用户组角色，包括：
● Common User
● Operator
● Administrator
● Custom Role 1
● Custom Role 2
● Custom Role 3
● Custom Role 4
● No Access
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 729

<!-- PDF 第 739 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
GroupLoginRule 数组 用户组登录规则，每一项
为对象，对象中属性：
● @odata.id：具体登录
规则的路径
GroupLoginInterface 数组 登录接口，每一项为字符
串，当前仅支持WebUI登
录
Actions.#HwKerberosControl 对象 导入秘钥表的action操
ler.ImportKeyTable 作：
● target：导入秘钥表的
请求URI
● @Redfish.ActionInfo
：导入秘钥表的请求
体信息说明
3.6.25 具体 Kerberos 域控制器秘钥表的导入
命令功能
导入Kerberos秘钥表，当前仅支持本地导入。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/AccountService/KerberosService/
KerberosControllers/member_id/Actions/
HwKerberosController.ImportKeyTable
请求头：
Content-Type: header_type
X-Auth-Token: auth_value
请求消息体：
{
"Content": tmp_uri
}
参数说明
表3-324 具体Kerberos域控制器秘钥表的导入参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 730

<!-- PDF 第 740 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
auth_value 执行该GET请求时，必 可通过/redfish/v1/SessionService/
须在“Headers”中携带 Sessions创建会话时获得。
“X-Auth-Token”值用
于鉴权。
member_id 域控制器Id 通过/redfish/v1/AccountService/
KerberosService/
KerberosControllers获取的信息中
Members属性中的一个
tmp_uri 秘钥表本地路径 秘钥表的本地路径，/tmp/目录/文件
名，支持文件名后缀为“.keytab”
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/KerberosService/KerberosControllers/1/Actions/
HwKerberosController.ImportKeyTable
请求头：
Content-Type: application/json
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
{
"Content":"/tmp/Kerberos.keytab"
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.KRBKeytabUploadSuccess",
"RelatedProperties": [],
"Message": "The Kerberos key table is uploaded successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 731

<!-- PDF 第 741 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-325 秘钥表导入返回消息说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.6.26 查询权限映射资源信息
命令功能
查询权限映射资源信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/AccountService/PrivilegeMap
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 732

<!-- PDF 第 742 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-326 查询权限映射资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/AccountService/PrivilegeMap
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#AccountService/PrivilegeMap/$entity",
"@odata.id": "/redfish/v1/AccountService/PrivilegeMap",
"@odata.type": "#PrivilegeRegistry.v1_0_0.PrivilegeRegistry",
"Id": "PrivilegeMap",
"Name": "Privilege Map Registry",
"PrivilegesUsed": [
"Login",
"ConfigureUsers",
"ConfigureSelf",
"ConfigureComponents"
],
"OEMPrivilegesUsed": [
"OemPowerControl",
"OemSecurityMgmt",
"OemKvm",
"OemVmm",
"OemDiagnosis"
],
"Mappings": [
{
"Entity": "ServiceRoot",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 733

<!-- PDF 第 743 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
{
"Entity": "ChassisCollection",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
},
{
"Entity": "Chassis",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
],
"PATCH": [
{
"Privilege": [
"ConfigureComponents"
]
}
]
}
},
{
"Entity": "Power",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
],
"PATCH": [
{
"Privilege": [
"OemPowerControl"
]
}
]
},
"ResourceURIOverrides": [
{
"Targets": [
"/redfish/v1/Chassis/1/Power/Oem/Huawei/Actions/Power.ResetHistoryData"
],
"OperationMap": {
"POST": [
{
"Privilege": [
"OemPowerControl"
]
}
]
}
}
]
},
{
"Entity": "Thermal",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 734

<!-- PDF 第 744 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
},
{
"Entity": "NetworkAdapterCollection",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
},
{
"Entity": "NetworkAdapter",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
},
{
"Entity": "NetworkDeviceFunctionCollection",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
},
{
"Entity": "NetworkDeviceFunction",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
},
{
"Entity": "NetworkPortCollection",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 735

<!-- PDF 第 745 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
...
{
"Entity": "MessageRegistry",
"OperationMap": {
"GET": [
{
"Privilege": [
"Login"
]
}
]
}
}
]
}
响应码：200
输出说明
表3-327 权限映射资源信息
字段 类型 说明
@odata.context 字符串 权限映射资源模型的
OData描述信息
@odata.id 字符串 权限映射资源节点的访问
路径
@odata.type 字符串 权限映射资源类型
Id 字符串 权限映射资源的ID
Name 字符串 权限映射资源的名称
PrivilegesUsed 数组 支持使用的权限
OEMPrivilegesUsed 数组 支持使用的自定义权限
Mappings 数组 实体与权限映射关系
Entity 字符串 归属资源类
OperationMap 对象 支持的操作以及操作的权
限
3.7 UpdateService 资源的操作
UpdateService资源的属性及各属性支持的操作如表3-328所示。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 736

<!-- PDF 第 746 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
表3-328 UpdateService资源属性
URL 属性 说明 操作
/redfish/v1/ Id 升级服务资源的ID GET
UpdateService
Name 升级服务资源的名称 GET
Status 升级服务健康状态 GET
ServiceEnable 升级服务使能状态 GET
d
Actions 升级服务可执行的操作 GET/
POST
FirmwareInve 固件信息资源节点的访问路径 GET
ntory
Oem 自定义属性 GET/
PATCH
/redfish/v1/ Name 可升级固件集合资源的名称 GET
UpdateService/
Members@od 可升级固件的个数 GET
FirmwareInventor
ata.count
y
Members 可升级固件列表 GET
/redfish/v1/ Oem 指定固件的定制信息 GET
UpdateService/
Id 指定可升级固件的ID GET
FirmwareInventor
y/softid
Name 指定可升级固件的名称 GET
Status 指定可升级固件的状态 GET
Version 指定可升级固件的版本 GET
Updateable 指定可升级固件的更新状态 GET
SoftwareId 指定可升级固件的ID GET
RelatedItem 导航资源：关联的部件资源 GET
### 3.7.1 查询升级服务资源信息
命令功能
查询服务器当前升级服务资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/UpdateService
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 737

<!-- PDF 第 747 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-329 查询升级服务资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/UpdateService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#UpdateService",
"@odata.id": "/redfish/v1/UpdateService",
"@odata.type": "#UpdateService.v1_0_0.UpdateService",
"Id": "UpdateService",
"Name": "Update Service",
"Status": {
"Status": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ServiceEnabled": true,
"Actions": {
"#UpdateService.SimpleUpdate": {
"target": "/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate",
"@Redfish.ActionInfo": "/redfish/v1/UpdateService/SimpleUpdateActionInfo"
}
},
"FirmwareInventory": {
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 738

<!-- PDF 第 748 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
"Task": {
"@odata.id": null
},
"Oem": {
"Huawei": {
"DowngradeDisabled": false
}
}
}
响应码：200
输出说明
表3-330 指定驱动器资源信息
字段 类型 说明
@odata.context 字符串 指定升级服务资源模型的
OData描述信息
@odata.id 字符串 指定升级服务资源的访问
路径
@odata.type 字符串 指定升级服务资源的类型
Id 字符串 指定升级服务资源的ID
Name 字符串 指定升级服务资源的名称
Status 对象 指定升级服务资源的状
态，包括：
● Status：使能状态
● Health：健康状态
● Severity：自定义健康
状态
ServiceEnabled 布尔 升级服务使能状态。
Actions 可执行的操作
UpdateService.SimpleUp 对象 升级操作
date
target 字符串 升级操作的路径
@Redfish.ActionInfo 字符串 升级操作信息的查询路径
FirmwareInventory 对象 可升级固件列表的链接。
@odata.id 字符串 可升级固件列表的访问路
径
Task 对象 正在升级的任务链接
@odata.id 字符串 正在升级的任务的访问路
径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 739

<!-- PDF 第 749 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Oem 自定义属性
Huawei.DowgradeDiable 布尔 禁止版本降级的使能状态
d
### 3.7.2 修改升级服务信息
命令功能
修改升级服务设置信息，包括修改版本防回滚使能状态。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/UpdateService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"Oem":{
"Huawei":{
"DowngradeDisabled":state
}
}
}
参数说明
表3-331 修改升级服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 740

<!-- PDF 第 750 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
state 版本禁止回滚状态 ● true
● false
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/UpdateService
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
Content-Type: application/json
If-Match: W/"06348C97"
请求消息体：
{
"Oem":{
"Huawei":{
"DowngradeDisabled":true
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#UpdateService",
"@odata.id": "/redfish/v1/UpdateService",
"@odata.type": "#UpdateService.v1_0_0.UpdateService",
"Id": "UpdateService",
"Name": "Update Service",
"Status": {
"Status": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ServiceEnabled": true,
"Actions": {
"#UpdateService.SimpleUpdate": {
"target": "/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate",
"@Redfish.ActionInfo": "/redfish/v1/UpdateService/SimpleUpdateActionInfo"
}
},
"FirmwareInventory": {
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 741

<!-- PDF 第 751 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
"Task": {
"@odata.id": null
},
"Oem": {
"Huawei": {
"DowngradeDisabled": true
}
}
}
响应码：200
输出说明
表3-332 修改升级服务资源信息
字段 类型 说明
@odata.context 字符串 指定升级服务资源模型的
OData描述信息
@odata.id 字符串 指定升级服务资源的访问
路径
@odata.type 字符串 指定升级服务资源的类型
Id 字符串 指定升级服务资源的ID
Name 字符串 指定升级服务资源的名称
Status 对象 指定升级服务资源的状
态，包括：
● Status：使能状态
● Health：健康状态
● Severity：自定义健康
状态
ServiceEnabled 布尔 升级服务使能状态。
Actions 可执行的操作
UpdateService.SimpleUp 对象 升级操作
date
target 字符串 升级操作的路径
@Redfish.ActionInfo 字符串 升级操作信息的查询路径
FirmwareInventory 对象 可升级固件列表的链接。
@odata.id 字符串 可升级固件列表的访问路
径
Task 对象 正在升级的任务链接
@odata.id 字符串 正在升级的任务的访问路
径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 742

<!-- PDF 第 752 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Oem 自定义属性
Huawei.DowgradeDiable 布尔 禁止版本降级的使能状态
d
### 3.7.3 查询可升级固件集合资源信息
命令功能
查询服务器当前可升级的固件集合资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/UpdateService/FirmwareInventory
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-333 查询可升级固件集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/UpdateService/FirmwareInventory
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 743

<!-- PDF 第 753 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#UpdateService/FirmwareInventory/$entity",
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory",
"@odata.type": "#SoftwareInventoryCollection.SoftwareInventoryCollection",
"Name": "FirmwareInventory Module Collection",
"Members@odata.count": 9,
"Members": [
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/BackupBMC"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/ActiveUboot"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/BackupUboot"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/Bios"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/chassisPSU2"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/MainBoardCPLD"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/chassisBC11THBICPLD"
},
{
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/SDController"
}
]
}
响应码：200
输出说明
表3-334 可升级固件集合资源信息
字段 类型 说明
@odata.context 字符串 可升级固件集合资源模型
的OData描述信息
@odata.id 字符串 可升级固件集合资源的访
问路径
@odata.type 字符串 可升级固件集合资源的类
型
Name 字符串 可升级固件集合资源的名
称
Members@odata.count 数字 可升级固件的个数
Members 可升级固件列表
Members 数组 可升级固件列表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 744

<!-- PDF 第 754 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 单个可升级固件资源的访
问路径
### 3.7.4 查询指定可升级固件资源信息
命令功能
查询服务器指定的可升级固件资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/UpdateService/FirmwareInventory/softid
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-335 查询指定可升级固件资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
softid 可升级固件资源的ID 可通过可升级固件集合资
源获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 745

<!-- PDF 第 755 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#UpdateService/firmwareinventory/members/$entity",
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC",
"@odata.type": "#SoftwareInventory.v1_1_0.SoftwareInventory",
"Oem": {
"Huawei": {
"PositionId": "U25",
"Manufacturer": "huawei",
"ActiveModeSupported":true
}
},
"Id": "ActiveBMC",
"Name": "ActiveBMC",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"Version": "2.32",
"Updateable": true,
"RelatedItem": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
],
"SoftwareId": "BMC-iBMC"
}
响应码：200
输出说明
表3-336 指定可升级固件资源信息
字段 类型 说明
@odata.context 字符串 可升级固件资源模型的
OData描述信息
@odata.id 字符串 可升级固件资源的访问路
径
@odata.type 字符串 可升级固件资源的类型
Oem 相关信息
Huawei.PositionId 字符串 固件资源的位置号
Huawei.Manufacturer 字符串 固件资源所属厂商
Huawei.ActiveModeSupp 布尔 是否支持BMC升级生效分
orted 离
● true
● false
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 746

<!-- PDF 第 756 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Id 字符串 可升级固件资源的ID
Name 字符串 可升级固件资源的名称
Status 对象 可升级固件资源的状态
● State：使能状态
● Health：健康状态
● Severity：自定义健康
状态
Version 字符串 固件版本
Updateable 布尔 是否可更新
● true
● false
RelatedItem 数组 导航资源：关联的部件资
源
@odata.id 字符串 关联的部件资源访问路径
SoftwareId 字符串 固件ID
### 3.7.5 升级固件
命令功能
升级服务器固件。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/UpdateService/Actions/
UpdateService.SimpleUpdate
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"ImageURI": filepath,
"TransferProtocol": protocol,
"ActiveMode": activemode
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 747

<!-- PDF 第 757 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-337 升级固件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
filepath 升级包所在路径 升级包的URL，支持的最
大长度为256个字符（支
持本地tmp目录升级）
例如：“sftp://
username:password@10.
10.10.191/tmp/package/
cpldimage.hpm”
本地升级：“/tmp/
cpldimage.hpm”
protocol iBMC从远程服务器下载升 ● HTTPS
级包时使用的协议
● SCP
● SFTP
● CIFS
● NFS
说明
如果是本地升级则不需要该
字段。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 748

<!-- PDF 第 758 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
activemode BMC升级生效模式 ● Immediately
● ResetBMC
说明
Immediately：升级完成后
自动生效。
ResetBMC：升级完成后手
动生效。
【目前默认支持iBMC升级与
生效分离能力的单板（非以
下单板则不需要该字段）：
Atlas880，
Atlas800_9010，
Atlas500_3000，
Taishan5290V2，
Taishan2280Ev，CN221，
CM221】
如果不加该参数，默认升级
后立即生效。
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"ImageURI": "sftp://username:password@10.10.10.191/tmp/package/cpldimage.hpm",
"TransferProtocol": "SFTP",
"ActiveMode": "Immediately"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Upgarde Task",
"TaskState": "Running",
"StartTime": "2016-11-28T10:36+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 749

<!-- PDF 第 759 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
}
响应码：202
输出说明
表3-338 升级任务信息
字段 类型 说明
@odata.context 字符串 升级任务资源模型的
OData描述信息
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
@odata.type 字符串 升级任务资源的类型
Id 数字 升级任务资源的ID
Name 字符串 升级任务资源的名称
TaskState 字符串 升级任务资源的状态。
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 升级任务的起始时间。
Messages 对象 升级任务的相关信息。
TaskPercentage 字符串 升级任务完成进度。
### 3.7.6 文件上传
命令功能
通过redfish接口进行文件上传，上传成功后文件被放在/tmp/web目录下。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 750

<!-- PDF 第 760 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/UpdateService/FirmwareInventory
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息选择表单形式：
<form enctype="multipart/form-data" action=" https://device_ip/redfish/v1/UpdateService/
FirmwareInventory" method="POST">
<input name="imgfile" type="file">
<input type="submit" value="uploadfile">
</form>
参数说明
表3-339 文件上传参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● multipart/form-data
imgfile 文件所在路径 选择对应的文件。
V3单板允许的文件类型如
下：
{"hpm","cer","pem","cert
","crt","pfx","p12","xml","
keys","pub"}
V5单板允许的文件类型如
下：
{"hpm","zip","asc","cer","
pem","cert","crt","pfx","p
12","xml","keys","pub","k
eytab"}
V3单板hpm文件最大允许
46M，v5单板hpm、zip、
asc文件最大允许90M。
cer、pem、cert、crt、
xml、p12、keytab文件最
大允许1M，pfx、keys文
件最大允许2M，pub文件
最大允许2KB。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 751

<!-- PDF 第 761 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/UpdateService/FirmwareInventory
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: multipart/form-data
请求消息体：
<form enctype="multipart/form-data" action=" https://device_ip/redfish/v1/UpdateService/
FirmwareInventory" method="POST">
<input name="imgfile" type="file">
<input type="submit" value="uploadfile">
</form>
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"Message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.0.1.0.Success",
"RelatedProperties": [],
"Message": "Successfully Completed Request.",
"MessageArgs": [],
"Severity": "Warning",
"Resolution": ""
}
]
}
}
响应码：202
输出说明
表3-340 文件上传信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
@Message.ExtendedInfo 字符串 错误消息扩展信息
MessageId 字符串 消息ID
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 752

<!-- PDF 第 762 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.8 TaskService 资源的操作
TaskService资源的属性及各属性支持的操作如表3-341所示。
表3-341 TaskService资源属性
URL 属性 说明 操作
/redfish/v1/ Id 任务服务资源的ID GET
TaskService
Name 指任务服务资源的名称 GET
DateTime 系统时间 GET
CompletedTas 对已完成的任务的处理方法。 GET
kOverWritePol
icy
LifeCycleEvent 任务状态变化时是否上报事件。 GET
OnTaskStateC
hange
Status 任务服务资源的状态 GET
ServiceEnable 任务服务使能状态 GET
d
Tasks 任务列表 GET
/redfish/v1/ Name 任务集合资源的名称 GET
TaskService/Tasks
Members@od 当前运行的任务数量。 GET
ata.count
Members 任务列表 GET
/redfish/v1/ Id 指定任务资源的ID GET
TaskService/
Name 指定任务资源的名称 GET
Tasks/taskid
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 753

<!-- PDF 第 763 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
TaskState 指定任务的状态。 GET
StartTime 任务的起始时间。 GET
Messages 任务的相关信息。 GET
Oem 自定义属性。 GET
/redfish/v1/ Messages Monitor消息 GET
TaskService/
Tasks/taskid/
Monitor
### 3.8.1 查询任务服务资源信息
命令功能
查询服务器当前任务服务资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/TaskService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-342 查询任务服务资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 754

<!-- PDF 第 764 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
GET https://device_ip/redfish/v1/TaskService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService",
"@odata.id": "/redfish/v1/TaskService",
"@odata.type": "#TaskService.v1_0_2.TaskService",
"Id": "TaskService",
"Name": "Tasks Service",
"DateTime": "2016-07-10T11:50:19+00:00",
"CompletedTaskOverWritePolicy": "Oldest",
"LifeCycleEventOnTaskStateChange": false,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ServiceEnabled": true,
"Tasks": {
"@odata.id": "/redfish/v1/TaskService/Tasks"
}
}
响应码：200
输出说明
表3-343 任务服务资源信息
字段 类型 说明
@odata.context 字符串 任务服务资源模型的
OData描述信息
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
@odata.type 字符串 任务服务资源的类型
Id 字符串 任务服务资源的ID
Name 字符串 指任务服务资源的名称
DateTime 字符串 系统时间
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 755

<!-- PDF 第 765 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
CompletedTaskOverWrit 字符串 对已完成的任务的处理方
ePolicy 法。
● Oldest：新任务覆盖最
早的任务
● Manual：不进行覆盖
LifeCycleEventOnTaskSta 布尔 任务状态变化时是否上报
teChange 事件。
● true
● false
Status 对象 任务服务资源的状态，包
括：
● Status：使能状态
● Health：健康状态
● Severity：自定义健康
状态
ServiceEnabled 布尔 任务服务使能状态。
Tasks 任务列表
@odata.id 字符串 指定任务的访问路径
### 3.8.2 查询任务集合资源信息
命令功能
查询服务器当前任务集合资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/TaskService/Tasks
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 756

<!-- PDF 第 766 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-344 查询任务集合资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/$entity",
"@odata.type": "#TaskCollection.TaskCollection",
"@odata.id": "/redfish/v1/TaskService/Tasks",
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 757

<!-- PDF 第 767 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-345 任务集合资源信息
字段 类型 说明
@odata.context 字符串 任务集合资源模型的
OData描述信息
@odata.id 字符串 任务集合资源的访问路径
@odata.type 字符串 任务集合资源的类型
Name 字符串 任务集合资源的名称
Members@odata.count 数字 当前运行的任务数量
Members 任务列表
@odata.id 字符串 指定任务的访问路径
### 3.8.3 查询指定任务资源信息
命令功能
查询服务器指定任务资源的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/TaskService/Tasks/taskid
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-346 查询指定任务资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
taskid 待查询任务的ID 可从任务集合资源中获得
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 758

<!-- PDF 第 768 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks/16
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/8",
"Id": "8",
"Name": "Upgarde Task",
"TaskState": "Completed",
"TaskStatus": "OK",
"TaskState": "Running",
"StartTime": "2000-03-02T11:09:02+00:00",
"Messages": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.FirmwareUpgradeComponent",
"RelatedProperties": [],
"Message": "Upgrading the Motherboard CPLD.",
"MessageArgs": [ "Motherboard CPLD" ],
"Severity": "OK",
"Resolution": "Wait until the upgrade is complete."
},
"Oem": {
"Huawei": {
"TaskPercentage": "8%"
}
}
}
响应码：200
输出说明
表3-347 指定任务资源信息
字段 类型 说明
@odata.context 字符串 指定任务资源模型的
OData描述信息
@odata.id 字符串 指定任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
@odata.type 字符串 指定任务资源的类型
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 759

<!-- PDF 第 769 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Id 字符串 指定任务资源的ID
Name 字符串 指定任务资源的名称
TaskState 字符串 指定任务资源的状态。
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
TaskStatus 字符串 指定任务的完成状态。
● OK
● Warning
● Major
● Critical
StartTime 字符串 任务的起始时间。
Messages 对象 任务的相关信息。
TaskPercentage 字符串 任务完成进度。
3.8.4 查询指定 Monitor 信息
命令功能
查询服务器指定Monitor的信息。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/TaskService/Tasks/task_id/Monitor
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 760

<!-- PDF 第 770 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-348 查询指定Monitor信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
task_id 待查询任务的ID 可从任务集合资源中获得
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks/1/Monitor
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例1：
{
"Messages": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.TaskInRunning",
"RelatedProperties": [],
"Message": "The task is in process.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
}
响应码：202
响应样例2：
{
"Messages": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.TaskSuccessful",
"RelatedProperties": [],
"Message": "The task is successful.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 761

<!-- PDF 第 771 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例3：
{
"@odata.context": "/redfish/v1/$metadata#Systems/Members/1/Storages/Members/RAIDStorage0/
Volumes/Members/$entity",
"@odata.id": "/redfish/v1/Systems/1/Storages/RAIDStorage0/Volumes/LogicalDrive0",
"@odata.type": "#Volume.v1_0_1.Volume",
"Id": "LogicalDrive0",
"Name": "LogicalDrive0",
"CapacityBytes": 298999349248,
"VolumeType": "Mirrored",
"OptimumIOSizeBytes": 262144,
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": null
}
},
"Health": null
},
"Oem": {
"Huawei": {
"VolumeName": "N/A",
"RaidControllerID": 0,
"VolumeRaidLevel": "RAID1",
"DefaultReadPolicy": "ReadAhead",
"DefaultWritePolicy": "WriteBackWithBBU",
"DefaultCachePolicy": "DirectIO",
"ConsistencyCheck": false,
"SpanNumber": 1,
"NumDrivePerSpan": 2,
"Spans": [
{
"SpanName": "Span0",
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk3"
}
]
}
],
"CurrentReadPolicy": "ReadAhead",
"CurrentWritePolicy": "WriteBackWithBBU",
"CurrentCachePolicy": "DirectIO",
"AccessPolicy": "ReadWrite",
"BootEnable": false,
"BGIEnable": true,
"SSDCachecadeVolume": false,
"SSDCachingEnable": null,
"AssociatedCacheCadeVolume": [],
"DriveCachePolicy": "Unchanged",
"OSDriveName": "/dev/sdb"
}
},
"Links": {
"Drives": [
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk0"
},
{
"@odata.id": "/redfish/v1/Chassis/1/Drives/HDDPlaneDisk3"
}
]
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 762

<!-- PDF 第 772 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应码：201
输出说明
表3-349 指定Monitor资源信息（响应样例1和响应样例2）
字段 类型 说明
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Resolution 字符串 解决建议
表3-350 指定Monitor资源信息（响应样例3）
字段 类型 说明
@odata.context 字符串 逻辑盘资源模型的OData
描述信息
@odata.id 字符串 逻辑盘资源的访问路径
@odata.type 字符串 逻辑盘资源的类型
Id 字符串 逻辑盘资源的ID
Name 字符串 逻辑盘资源的名称
CapacityBytes 数字 逻辑盘的容量
VolumeType 字符串 逻辑盘的冗余类型
● RawDevice
● NonRedundant
● Mirrored
● StripedWithParity
● SpannedMirrors
● SpannedStripesWithP
arity
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 763

<!-- PDF 第 773 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
OptimumIOSizeBytes 数字 逻辑盘的条带大小
Status 对象 逻辑盘的状态
Oem.Huawei 逻辑盘自定义信息
VolumeName 字符串 逻辑盘的名称
RaidControllerID 数字 逻辑盘所属控制器的ID
VolumeRaidLevel 字符串 逻辑盘的RAID级别
● RAID0
● RAID1
● RAID2
● RAID3
● RAID4
● RAID5
● RAID6
● RAID10
● RAID1E
● RAID20
● RAID30
● RAID40
● RAID50
● RAID60
DefaultReadPolicy 字符串 逻辑盘默认的读策略
● NoReadAhead
● ReadAhead
DefaultWritePolicy 字符串 逻辑盘默认的写策略
● WriteThrough
● WriteBackWithBBU
● WriteBack
DefaultCachePolicy 字符串 逻辑盘默认的Cache策略
● CachedIO
● DirectIO
ConsistencyCheck 布尔 一致性检查功能的启用状
态
SpanNumber 数字 逻辑盘包含的子组数
NumDrivePerSpan 数字 子组包含的成员盘个数
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 764

<!-- PDF 第 774 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Spans 对象 子属性如下，其中
ArrayID，
UsedSpaceMiB，
FreeSpaceMiB,
FreeBlocksSpaceMib仅
RAID10/50/60支持：
● SpanName：子组名称
● Drives：子组包含的成
员盘列表
● ArrayID：阵列ID
● UsedSpaceMiB：已使
用的容量
● FreeSpaceMiB：剩余
总容量
● FreeBlocksSpaceMib：
剩余容量
CurrentReadPolicy 字符串 逻辑盘当前读策略
CurrentWritePolicy 字符串 逻辑盘当前写策略
CurrentCachePolicy 字符串 逻辑盘当前Cache策略
AccessPolicy 字符串 逻辑盘的访问策略
● ReadWrite
● ReadOnly
● Blocked
● Hidden
BootEnable 布尔 是否为启动盘
BGIEnable 布尔 后台初始化使能状态
SSDCachecadeVolume 布尔 是否为CacheCade逻辑盘
SSDCachingEnable 布尔 是否可使用CacheCade逻
辑盘
AssociatedCacheCadeVol 数组 所关联的CacheCade逻辑
ume 盘的访问路径
DriveCachePolicy 字符串 物理盘的Cache策略
● Enabled
● Disabled
● Unchanged
OSDriveName 字符串 逻辑盘对应的OS盘符
Links 逻辑盘的成员盘列表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 765

<!-- PDF 第 775 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 成员盘的访问路径
3.9 EventService 资源的操作
EventService资源的属性及各属性支持的操作如表3-351所示。
表3-351 EventService资源属性
URL 属性 说明 操作
/redfish/v1/ Id 事件资源的ID GET
EventService
Name 事件资源的名称 GET
Status 健康状态 GET
ServiceEnable 事件上报开关状态 GET/
d PATCH
DeliveryRetry 事件订阅发送失败尝试次数 GET
Attempts
DeliveryRetryI 指发送任何给定事件的重试尝试 GET
ntervalSecond 之间的秒数
s
EventTypesFor 指可以订阅的事件的类型 GET
Subscription
ServerIdentity BoardSN:使用单板序列号作为服 GET/
Source 务器标识符; PATCH
ProductAssetTag:使用产品资产
标签作为服务器标识符;
HostName:使用主机名作为服务
器标识符。
Subscriptions 指事件目标资源的集合的导航资 GET
源
Oem 事件资源的自定义属性 GET/
PATCH/
POST
Actions 事件资源可执行的操作 GET/
PATCH/
POST
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 766

<!-- PDF 第 776 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
/redfish/v1/ - 模拟测试事件 POST
EventService/
Actions/
EventService.Sub
mitTestEvent
/redfish/v1/ - 对未恢复的事件重新上报 POST
EventService/
Actions/Oem/
Huawei/
EventService.Rear
m
/redfish/v1/ - 模拟精准告警 POST
EventService/
Actions/Oem/
Huawei/
EventService.Moc
kPreciseAlarm
/redfish/v1/ - 屏蔽系统事件上报 POST
EventService/
Actions/Oem/
Huawei/
EventService.Shiel
dSystemAlert
/redfish/v1/ Name 事件订阅集合资源名称 GET
EventService/
Members@od 事件订阅集合资源数量 GET
Subscriptions
ata.count
Members 事件订阅资源列表 GET
/redfish/v1/ Id 事件订阅资源的ID GET
EventService/
Name 事件订阅资源的名称 GET
Subscriptions/
subscription_id
Destination 目的地事件服务的URI GET
EventTypes 包含将要发送到指定的事件的类 GET
型
HttpHeaders 用于设置HTTP标头，例如授权 GET
信息，GET对象将为空
Protocol 事件连接的协议类型 GET
Context 客户端提供的与事件目标订阅一 GET
起存储的字符串
MessageIds 发送的Message Id列表 GET
OriginResourc 发送相关事件的资源列表 GET
es
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 767

<!-- PDF 第 777 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
- 修改事件订阅资源 PATCH
- 删除事件订阅资源 DELETE
### 3.9.1 查询事件服务资源
命令功能
查询服务器事件服务资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/EventService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-352 查询事件服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/EventService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 768

<!-- PDF 第 778 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EventService",
"@odata.id": "/redfish/v1/EventService",
"@odata.type": "#EventService.v1_0_2.EventService",
"Id": "EventService",
"Name": "Event Service",
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ServiceEnabled": false,
"DeliveryRetryAttempts": 3,
"DeliveryRetryIntervalSeconds": 60,
"EventTypesForSubscription": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"Subscriptions": {
"@odata.id": "/redfish/v1/EventService/Subscriptions"
},
"Actions": {
"#EventService.SubmitTestEvent": {
"target": "/redfish/v1/EventService/Actions/EventService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/EventService/SubmitTestEventActionInfo"
},
"Oem": {
"Huawei": {
"#EventService.Rearm": {
"target": "/redfish/v1/EventService/Actions/Oem/Huawei/EventService.Rearm",
"@Redfish.ActionInfo": "/redfish/v1/EventService/RearmActionInfo"
},
"#EventService.MockPreciseAlarm": {
"target": "/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm",
"@Redfish.ActionInfo": "/redfish/v1/EventService/MockPreciseAlarmActionInfo"
},
"#EventService.ShieldSystemAlert": {
"target": "/redfish/v1/EventService/Actions/Oem/Huawei/EventService.ShieldSystemAlert",
"@Redfish.ActionInfo": "/redfish/v1/EventService/ShieldSystemAlertActionInfo"
}
}
}
},
"Oem": {
"Huawei": {
"ServerIdentitySource": "BoardSN",
"ShieldSystemAlert": [
{
"EventCode":"0x00000003"
},
{
"EventCode":"0x00000073"
}
]
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 769

<!-- PDF 第 779 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-353 EventService资源信息
字段 类型 说明
@odata.context 字符串 EventService资源模型的
OData描述信息
@odata.id 字符串 EventService资源节点的
访问路径
@odata.type 字符串 EventService资源类型
Id 字符串 EventService资源的ID
Name 字符串 EventService资源的名称
Status 对象 EventService的状态，包
括：
● Health：EventService
健康状态
● State：EventService使
能状态
● Severity：
EventService的自定义
健康状态
ServiceEnabled 布尔 事件上报开关状态
DeliveryRetryAttempts 数字 指事件订阅发送失败最大
尝试次数
DeliveryRetryIntervalSec 数字 指发送任何给定事件的重
onds 试尝试之间的秒数
EventTypesForSubscriptio 枚举 指可以订阅的事件的类
n 型，取值为以下合法值的
组合：
● StatusChange：资源
状态改变事件
● ResourceUpdated：资
源更新事件
● ResourceAdded：资源
添加事件
● ResourceRemoved：
资源移除事件
● Alert：告警事件
Subscriptions 对象 指事件目标资源的集合的
导航资源
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 770

<!-- PDF 第 780 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 指事件目标资源的访问路
径
Actions 对象 EventService可执行的操
作
#EventService.SubmitTes 对象 发送测试事件
tEvent
target 字符串 发送测试事件操作的路径
@Redfish.ActionInfo 字符串 发送测试事件操作信息的
查询路径
Oem.Huawei 自定义属性
#EventService.Rearm 对象 重新上报未恢复的事件
target 字符串 重新上报未恢复事件的操
作的路径
@Redfish.ActionInfo 字符串 重新上报未恢复事件的操
作信息的查询路径
#EventService.MockPreci 对象 模拟精准告警
seAlarm
target 字符串 模拟精准告警的操作的路
径
@Redfish.ActionInfo 字符串 模拟精准告警的操作信息
的查询路径
#EventService.ShieldSyst 对象 屏蔽系统事件上报
emAlert
target 字符串 屏蔽系统事件上报的操作
的路径
@Redfish.ActionInfo 字符串 屏蔽系统事件上报的操作
信息的查询路径
Oem.Huawei 自定义属性
ServerIdentitySource 枚举 BoardSN:使用电路板序列
号作为服务器标识符;
ProductAssetTag:使用产
品资产标签作为服务器标
识符;
HostName:使用主机名作
为服务器标识符
ShieldSystemAlert 数组 被屏蔽上报的事件码：
EventCode：事件码
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 771

<!-- PDF 第 781 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.9.2 修改事件服务资源
命令功能
修改事件服务资源，包括修改事件上报开关状态和修改事件主机标识源。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/EventService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"ServiceEnabled":enable_state,
"Oem":{
"Huawei":{
"ServerIdentitySource":identity_source
}
}
}
参数说明
表3-354 修改事件服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
enable_state 事件上报开关状态 ● true
● false
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 772

<!-- PDF 第 782 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
identity_source 事件主机标识源 ● BoardSN
● ProductAssetTag
● HostName
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/EventService
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
Content-Type: application/json
If-Match: W/"06348C97"
请求消息体：
{
"ServiceEnabled":false,
"Oem":{
"Huawei":{
"ServerIdentitySource":"BoardSN"
}
}
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EventService",
"@odata.id": "/redfish/v1/EventService",
"@odata.type": "#EventService.v1_0_2.EventService",
"Id": "EventService",
"Name": "Event Service",
"Status": {
"State": "Enabled",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"Health": "OK"
},
"ServiceEnabled": false,
"DeliveryRetryAttempts": 3,
"DeliveryRetryIntervalSeconds": 60,
"EventTypesForSubscription": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"Subscriptions": {
"@odata.id": "/redfish/v1/EventService/Subscriptions"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 773

<!-- PDF 第 783 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
},
"Actions": {
"#EventService.SubmitTestEvent": {
"target": "/redfish/v1/EventService/Actions/EventService.SubmitTestEvent",
"@Redfish.ActionInfo": "/redfish/v1/EventService/SubmitTestEventActionInfo"
},
"Oem": {
"Huawei": {
"#EventService.Rearm": {
"target": "/redfish/v1/EventService/Actions/Oem/Huawei/EventService.Rearm",
"@Redfish.ActionInfo": "/redfish/v1/EventService/RearmActionInfo"
},
"#EventService.MockPreciseAlarm": {
"target": "/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm",
"@Redfish.ActionInfo": "/redfish/v1/EventService/MockPreciseAlarmActionInfo"
},
"#EventService.ShieldSystemAlert": {
"target": "/redfish/v1/EventService/Actions/Oem/Huawei/EventService.ShieldSystemAlert",
"@Redfish.ActionInfo": "/redfish/v1/EventService/ShieldSystemAlertActionInfo"
}
}
}
},
"Oem": {
"Huawei": {
"ServerIdentitySource": "BoardSN",
"ShieldSystemAlert":[]
}
}
}
响应码：200
输出说明
表3-355 EventService资源信息
字段 类型 说明
@odata.context 字符串 EventService资源模型的
OData描述信息
@odata.id 字符串 EventService资源节点的
访问路径
@odata.type 字符串 EventService资源类型
Id 字符串 EventService资源的ID
Name 字符串 EventService资源的名称
Status 对象 EventService的状态，包
括：
● Health：EventService
健康状态
● State：EventService使
能状态
● Severity：
EventService的自定义
健康状态
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 774

<!-- PDF 第 784 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ServiceEnabled 布尔 事件上报开关状态
DeliveryRetryAttempts 数字 指在订阅终止之前重试事
件的尝试次数
DeliveryRetryIntervalSec 数字 指发送任何给定事件的重
onds 试尝试之间的秒数
EventTypesForSubscriptio 枚举 可订阅的事件类型，可以
n 取的合法值为：
● StatusChange：资源
状态改变事件
● ResourceUpdated：资
源更新事件
● ResourceAdded：资源
添加事件
● ResourceRemoved：
资源移除事件
● Alert：告警事件
Subscriptions 对象 指事件目标资源的集合的
导航资源
@odata.id 字符串 指事件目标资源的访问路
径
Actions 对象 EventService可执行的操
作
#EventService.SubmitTes 对象 发送测试事件
tEvent
target 字符串 发送测试事件操作的路径
@Redfish.ActionInfo 字符串 发送测试事件操作信息的
查询路径
Oem.Huawei 自定义属性
#EventService.Rearm 对象 重新上报未恢复的事件
target 字符串 重新上报未恢复事件的操
作的路径
@Redfish.ActionInfo 字符串 重新上报未恢复事件的操
作信息的查询路径
#EventService.MockPreci 对象 模拟精准告警
seAlarm
target 字符串 模拟精准告警的操作的路
径
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 775

<!-- PDF 第 785 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@Redfish.ActionInfo 字符串 模拟精准告警的操作信息
的查询路径
#EventService.ShieldSyst 对象 屏蔽系统事件上报
emAlert
target 字符串 屏蔽系统事件上报的操作
的路径
@Redfish.ActionInfo 字符串 屏蔽系统事件上报的操作
信息的查询路径
Oem.Huawei 自定义属性
ServerIdentitySource 枚举 BoardSN:使用电路板序列
号作为服务器标识符;
ProductAssetTag:使用产
品资产标签作为服务器标
识符;
HostName:使用主机名作
为服务器标识符
ShieldSystemAlert 数组 被屏蔽上报的事件码：
EventCode：事件码
### 3.9.3 模拟测试事件
命令功能
模拟测试事件。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/EventService/Actions/
EventService.SubmitTestEvent
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"EventType": event_type,
"EventId": event_id,
"EventTimestamp":time_stamp,
"Severity": severity,
"Message": message,
"MessageId": message_id,
"MessageArgs": message_args,
"OriginOfCondition": origin_of_condition
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 776

<!-- PDF 第 786 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
参数说明
表3-356 模拟测试事件参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
event_type 测试事件类型 模拟的事件类型，可以取
的合法值为：
● StatusChange：资源
状态改变事件
● ResourceUpdated：资
源更新事件
● ResourceAdded：资源
添加事件
● ResourceRemoved：
资源移除事件
● Alert：告警事件
event_id 模拟事件对应的事件码 字符串
time_stamp 模拟事件产生的时间戳 字符串
格式：YYYY-MM-DD
HH-MM-SS
severity 模拟事件严重等级 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical
message 模拟事件消息 字符串
message_id 模拟事件消息Id 字符串
message_args 模拟事件消息格式化参数 字符串数组
origin_of_condition 模拟事件关联的事件源列 对象数组
表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 777

<!-- PDF 第 787 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
测试事件主要验证事件订阅接收地址的连通性，不进行消息Id和事件源参数的校验。
使用实例
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/EventService.SubmitTestEvent
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventType": "StatusChange",
"EventId": "myEventId",
"EventTimestamp": "2017-02-14T09:42:59Z",
"Severity": "OK",
"Message": "123",
"MessageId": "iBMCEvents.1.0.ResourceStatusChanged",
"MessageArgs": [ "arg0", "201703232106" ],
"OriginOfCondition": {
"@odata.id":"/redfish/v1"
}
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
响应码：200
输出说明
表3-357 模拟测试事件信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 778

<!-- PDF 第 788 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
测试事件收到样例说明
未开启显示事件上报详细信息定制化的响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Event.Event",
"@odata.id": "/redfish/v1/EventService/Events/1",
"@odata.type": "#Event.v1_1_0.Event",
"Id": "1",
"Name": "Event Array",
"Context": "event subscription context string",
"Events": [
{
"EventType": "StatusChange",
"EventId": "myEventId",
"EventTimestamp": "2017-02-14T09:42:59Z",
"Severity": "OK",
"Message": "123",
"MessageId": "iBMCEvents.1.0.ResourceStatusChanged",
"MessageArgs": [
"arg0",
"201703232106"
],
"OriginOfCondition": {
"@odata.id": "/redfish/v1"
},
"Oem": {
"Huawei": {
"EventSubject": null,
"ServerIdentity": "032TRE10J1000017",
"ServerLocation": null
}
}
}
]
}
开启显示事件上报详细信息定制化响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Event.Event",
"@odata.id": "/redfish/v1/EventService/Events/2",
"@odata.type": "#Event.v1_1_0.Event",
"Id": "2",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 779

<!-- PDF 第 789 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Name": "Event Array",
"Context": "event subscription context string",
"Events": [
{
"EventType": "Alert",
"EventId": "0x00000019",
"EventTimestamp": "2020-03-18T16:00:00+00:00",
"Severity": "Major",
"Message": "The iBMC license is incorrect.",
"MessageId": "iBMCEvents.5.3.LicenseFileErrorInfo",
"MessageArgs": [
],
"OriginOfCondition": {
"@odata.id": "/redfish/v1/Managers/1"
},
"Oem": {
"Huawei": {
"EventSubject": "BMC",
"ServerIdentity": "024CXSCNJB000689",
"ServerLocation": null,
"specificProblemID": "0x1A00003D",
"specificProblem": "LicenseFileErrorInfo",
"alarmStatus": 0,
"neUID": "2102312DBVN0JB000001",
"neName": null,
"neType": "server",
"objectUID": "BMC",
"objectName": "BMC",
"objectType": "BMC",
"locationInfo": "BMC",
"addinfo": null
}
}
}
]
}
测试事件收到输出说明
表3-358 收到数据说明
字段 类型 说明
@odata.context 字符串 事件资源模型的OData描
述信息
@odata.id 字符串 事件资源节点的路径
@odata.type 字符串 事件资源类型
Id 字符串 事件资源的ID
Name 字符串 事件资源的名称
Context 字符串 客户端提供的与事件目标
订阅一起存储的字符串
Events 数组
EventType 字符串 当前事件的类型
EventId 字符串 事件码
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 780

<!-- PDF 第 790 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
EventTimestamp 字符串 事件发生时间
Severity 字符串 严重级别
默认的严重级别：OK、
Warning、Critical。
redfish事件上报显示详细
信息定制化打开后的严重
级别：Info、Minor、
Major、Critical。
Message 字符串 消息描述
MessageId 字符串 消息ID
MessageArgs 数组 消息参数
OriginResources 数组 事件源URI
EventSubject 字符串 事件主体信息
ServerIdentity 字符串 产生事件的服务器ID
ServerLocation 字符串 产生事件的位置信息
specificProblemID 字符串 告警问题原因ID（默认不
支持，只有redfish事件上
报显示详细信息定制化打
开才显示）
specificProblem 字符串 告警问题原因（默认不支
持，只有redfish事件上报
显示详细信息定制化打开
才显示）
alarmStatus 数字 告警状态
1：告警产生
0：告警消除
（默认不支持，只有
redfish事件上报显示详细
信息定制化打开才显示）
neUID 字符串 告警服务器的ID（默认不
支持，只有redfish事件上
报显示详细信息定制化打
开才显示）
neName 字符串 告警服务器的名称（默认
不支持，只有redfish事件
上报显示详细信息定制化
打开才显示）
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 781

<!-- PDF 第 791 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
neType 字符串 告警设备的类型（默认不
支持，只有redfish事件上
报显示详细信息定制化打
开才显示，固定为
“server”）
objectUID 字符串 告警部件的ID（默认不支
持，只有redfish事件上报
显示详细信息定制化打开
才显示）
objectName 字符串 告警部件的名称（默认不
支持，只有redfish事件上
报显示详细信息定制化打
开才显示）
objectType 字符串 告警部件的类型（默认不
支持，只有redfish事件上
报显示详细信息定制化打
开才显示）
locationInfo 字符串 告警部件的位置信息（默
认不支持，只有redfish事
件上报显示详细信息定制
化打开才显示）
addinfo 字符串 告警的详细描述（默认不
支持，只有redfish事件上
报显示详细信息定制化打
开才显示）
### 3.9.4 对未恢复的事件重新上报
命令功能
对未恢复的事件重新上报。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/
EventService.Rearm
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 782

<!-- PDF 第 792 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-359 对未恢复的事件重新上报参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.Rearm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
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
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 783

<!-- PDF 第 793 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-360 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.9.5 模拟精准告警
命令功能
模拟精准告警。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/
EventService.MockPreciseAlarm
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"EventCode":EventCode_value,
"SubjectIndex": SubjectIndex_value,
"Type":Type_value
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 784

<!-- PDF 第 794 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-361 对未恢复的事件重新上报参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
EventCode_value 事件码 字符串
格式：0x1200003A
SubjectIndex_value 事件索引 数字
表示模拟告警对应的主体
序号
Type_value 操作类型 操作类型，可以取的合法
值为：
● Assert：模拟产生告
警，此操作类型需携带
有效的事件码
● Deassert：模拟恢复告
警，此操作类型需携带
有效的事件码
● StopAll：停止所有模
拟的告警
使用指南
Type_value取值为Deassert时，用来模拟恢复告警，但是只恢复可以自动恢复的告
警。
使用实例
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
Content-Type: application/json
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 785

<!-- PDF 第 795 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"EventCode":"0x29000001",
"SubjectIndex":1,
"Type":"Assert"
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
响应码：200
输出说明
表3-362 模拟精准告警信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 786

<!-- PDF 第 796 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.9.6 查询事件订阅集合资源
命令功能
查询事件订阅集合资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/EventService/Subscriptions
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-363 事件订阅集合信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/EventService/Subscriptions
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EventService/Subscriptions/$entity",
"@odata.type": "#EventDestinationCollection.EventDestinationCollection",
"@odata.id": "/redfish/v1/EventService/Subscriptions",
"Name": "Event Subscriptions Collection",
"Members@odata.count": 1,
"Members": [
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 787

<!-- PDF 第 797 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/EventService/Subscriptions/1"
}
]
}
响应码：200
输出说明
表3-364 EventService资源信息
字段 类型 说明
@odata.context 字符串 事件订阅集合资源模型的
OData描述信息
@odata.type 字符串 事件订阅集合资源的类型
@odata.id 字符串 事件订阅集合资源的访问
路径
Name 字符串 事件订阅集合资源的名称
Members@odata.count 数字 事件订阅集合资源数量
Members 事件订阅资源列表
@odata.id 字符串 单个事件订阅资源节点的
访问路径
### 3.9.7 创建事件订阅资源
命令功能
创建事件订阅资源。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/EventService/Subscriptions
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"Destination": event_destination,
"EventTypes": event_types,
"HttpHeaders": http_headers,
"Context": context,
"Protocol": protocal,
"MessageIds": message_ids,
"OriginResources": origin_resources
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 788

<!-- PDF 第 798 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-365 创建事件订阅资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
event_destination 事件订阅接收地址 合法的https接收地址
event_types 事件订阅监听的事件类型 事件订阅监听的事件类
型，取值为以下值的组
合：
● StatusChange：资源
状态改变事件
● ResourceUpdated：资
源更新事件
● ResourceAdded：资源
添加事件
● ResourceRemoved：
资源移除事件
● Alert：告警事件
http_headers 事件订阅HTTP头参数，事 可选参数，取值需要符合
件上报时携带。 key:value形式，查询时显
示为null
context 事件订阅上下文信息 字符串
protocal 事件订阅使用的协议 当前取值只能为Redfish
message_ids 事件订阅消息Id匹配列表 可选参数，事件注册表中
定义的合法消息Id的组合
origin_resources 事件订阅事件源匹配列表 合法资源URI的组合
使用指南
创建订阅指定的事件接收地址不能和已存在订阅的接收地址相同。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 789

<!-- PDF 第 799 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
POST https://device_ip/redfish/v1/EventService/Subscriptions
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
Content-Type: application/json
请求消息体：
{
"Destination": "https://10.10.10.191/iBMCRedfishEvents/iBMCEventReceiver.php",
"EventTypes": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"HttpHeaders": {
"Content-Type": "Application/JSON",
"OData-Version": "4.0",
"X-Auth-Token":"5ac44e4c36db20ee69f661f42239b6f5"
},
"Context": "event subscription context string",
"Protocol":"Redfish",
"MessageIds":[
"iBMCEvents.2.0.PSUPredictiveFailure "
],
"OriginResources":[
{
"@odata.id":"/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
}
]
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EventService/Subscriptions/Members/$entity",
"@odata.id": "/redfish/v1/EventService/Subscriptions/1",
"@odata.type": "#EventDestination.v1_1_1.EventDestination",
"Id": "1",
"Name": "EventSubscription 1",
"Destination": "https://10.10.10.191/iBMCRedfishEvents/iBMCEventReceiver.php",
"EventTypes": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"HttpHeaders": null,
"Protocol": "Redfish",
"Context": "event subscription context string",
"MessageIds": [
"iBMCEvents.2.0.PSUPredictiveFailure "
],
"OriginResources": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
}
]
}
响应码：201
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 790

<!-- PDF 第 800 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-366 创建事件订阅资源信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.9.8 查询事件订阅资源
命令功能
查询事件订阅资源。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/EventService/Subscriptions/id
请求头：
X-Auth-Token: auth_value
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 791

<!-- PDF 第 801 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-367 查询事件订阅资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
id 合法的事件订阅资源Id 1~4
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/EventService/Subscriptions/1
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EventService/Subscriptions/Members/$entity",
"@odata.id": "/redfish/v1/EventService/Subscriptions/1",
"@odata.type": "#EventDestination.v1_1_1.EventDestination",
"Id": "1",
"Name": "EventSubscription 1",
"Destination": "https://10.10.10.191/iBMCRedfishEvents/iBMCEventReceiver.php",
"EventTypes": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"HttpHeaders": null,
"Protocol": "Redfish",
"Context": "event subscription context string",
"MessageIds": [
"iBMCEvents.2.0.PSUPredictiveFailure "
],
"OriginResources": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
}
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 792

<!-- PDF 第 802 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-368 事件订阅资源信息
字段 类型 说明
@odata.context 字符串 事件订阅资源模型的
OData描述信息
@odata.id 字符串 事件订阅资源节点的访问
路径
@odata.type 字符串 事件订阅资源类型
Id 字符串 事件订阅资源的ID
Name 字符串 事件订阅资源的名称
Destination 字符串 目的地事件服务的URI
EventTypes 数组 包含将要发送到指定的事
件的类型
HttpHeaders 对象 事件订阅HTTP头，查询时
对外显示为null
Protocol 字符串 事件连接的协议类型
● Redfish
Context 字符串 客户端提供的与事件目标
订阅一起存储的字符串
MessageIds 数组 事件消息Id匹配列表
OriginResources 数组 事件源匹配列表
@odata.id 字符串 事件源的访问路径
### 3.9.9 修改事件订阅资源
命令功能
修改事件订阅资源。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/EventService/Subscriptions/id
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 793

<!-- PDF 第 803 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
{
"HttpHeaders": http_headers,
"Context": context
}
参数说明
表3-369 修改事件订阅资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
id 合法的事件订阅资源ID 1~4
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
http_headers 事件订阅HTTP头参数，事 取值需要符合key:value形
件上报时携带 式。设置时采用直接替换
以前信息的方式
context 事件订阅上下文 字符串
使用指南
无
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/EventService/Subscriptions/1
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
Content-Type: application/json
If-Match: W/"06348C97"
请求消息体：
{
"HttpHeaders": {
"Content-Type": "Application/JSON",
"OData-Version": "4.0",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 794

<!-- PDF 第 804 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"X-Auth-Token": "5ac44e4c36db20ee69f661f42239b6f5"
},
"Context": "abcdefg"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#EventService/Subscriptions/Members/$entity",
"@odata.id": "/redfish/v1/EventService/Subscriptions/1",
"@odata.type": "#EventDestination.v1_1_1.EventDestination",
"Id": "1",
"Name": "EventSubscription 1",
"Destination": "https://10.10.10.191/iBMCRedfishEvents/iBMCEventReceiver.php",
"EventTypes": [
"StatusChange",
"ResourceUpdated",
"ResourceAdded",
"ResourceRemoved",
"Alert"
],
"HttpHeaders": null,
"Protocol": "Redfish",
"Context": "abcdefg",
"MessageIds": [
"iBMCEvents.2.0.PSUPredictiveFailure "
],
"OriginResources": [
{
"@odata.id": "/redfish/v1/Chassis/1/Power#/PowerSupplies/0"
}
]
}
响应码：200
输出说明
表3-370 事件订阅资源信息
字段 类型 说明
@odata.context 字符串 修改事件订阅资源模型的
OData描述信息
@odata.id 字符串 修改事件订阅资源节点的
访问路径
@odata.type 字符串 修改事件订阅资源类型
Id 字符串 修改事件订阅资源的ID
Name 字符串 修改事件订阅资源的名称
Destination 字符串 目的地事件服务的URI
EventTypes 数组 包含订阅接收者监听的事
件类型
HttpHeaders 对象 用于设置HTTP标头，例如
授权信息，GET对象将为
null
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 795

<!-- PDF 第 805 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Protocol 字符串 事件连接的协议类型，包
括：
● Redfish
Context 字符串 客户端提供的与事件目标
订阅一起存储的字符串
MessageIds 数组 发送的Message Id列表
OriginResources 数组 事件源匹配列表
@odata.id 字符串 事件源的访问路径
### 3.9.10 删除事件订阅资源
命令功能
删除事件订阅资源。
命令格式
操作类型：DELETE
URL：https://device_ip/redfish/v1/EventService/Subscriptions/id
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-371 删除事件订阅资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
id 合法的事件订阅资源Id 1~4
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
使用指南
无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 796

<!-- PDF 第 806 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
DELETE https://device_ip/redfish/v1/EventService/Subscriptions/1
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
请求消息体：无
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
响应码：200
输出说明
表3-372 删除事件订阅资源信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 797

<!-- PDF 第 807 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.9.11 屏蔽系统事件上报
命令功能
屏蔽系统事件上报。
命令格式
操作类型：POST
URL：https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/
EventService.ShieldSystemAlert
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"EventCode":EventCode_value,
"Enabled": true
}
参数说明
表3-373 屏蔽系统事件上报参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
application/json
application/
json;charset=utf-8
EventCode_value 事件码 字符串
格式：0x29000001
Enabled 是否开启指定事件码的屏 布尔
蔽功能
true: 开启屏蔽
false: 取消屏蔽
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 798

<!-- PDF 第 808 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.ShieldSystemEvent
请求头：
X-Auth-Token: 4b9d8666c671a55def97bf146b727dac
Content-Type: application/json
请求消息体：
{
"EventCode":"0x29000001",
"Enabled ":true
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
响应码：200
输出说明
表3-374 屏蔽系统事件上报信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 799

<!-- PDF 第 809 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
3.10 DataAcquisitionService 资源的操作
数据采集服务不支持v3的服务器。DataAcquisitionService资源的属性及各属性支持的
操作如表1 DataAcquisitionService资源属性所示。
表3-375 DataAcquisitionService资源属性
URL 属性 说明 操作
/redfish/v1/ Id 事件资源的ID GET
DataAcquisitionService
Name 事件资源的名称 GET
ServiceEnabled 数据采集服务的开 GET/
关状态 PATCH
/redfish/v1/ - 导出数据表操作 POST
DataAcquisitionService/
Actions/
HwDataAcquisitionService.Ex
portAcquisitionData
/redfish/v1/ - 清除“数据采集点 POST
DataAcquisitionService/ 信息表”的数据信
Actions/ 息操作
HwDataAcquisitionService.Cl
earHistoryData
/redfish/v1/ - 创建数据表筛选任 POST
DataAcquisitionService/ 务
Actions/
HwDataAcquisitionService.Da
taFiltering
### 3.10.1 查询数据采集服务资源
命令功能
查询数据采集服务资源。本资源受许可证控制，需要通过许可证授权后才能使用。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 800

<!-- PDF 第 810 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/DataAcquisitionService
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-376 查询事件服务资源参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必 可通过/redfish/v1/
须在“Headers”中携 SessionService/Sessions创建
带“X-Auth-Token”值 会话时获得
用于鉴权
使用指南
V3服务器不支持此功能。
使用实例
请求样例：
GET https://device_ip/redfish/v1/DataAcquisitionService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#DataAcquisitionService",
"@odata.type": "#HwDataAcquisitionService.v1_0_0.HwDataAcquisitionService",
"@odata.id": "/redfish/v1/DataAcquisitionService",
"Id": "DataAcquisitionService",
"Name": "Data Acquisition Service",
"ServiceEnabled": true,
"Health": "OK",
"DataAcquisitionReport": {
"@odata.id": "/redfish/v1/DataAcquisitionService/DataAcquisitionReport"
},
"Actions": {
"#HwDataAcquisitionService.ExportAcquisitionData": {
"target": "/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.ExportAcquisitionData",
"DataSource@Redfish.AllowableValues": [
"Metric",
"Tag",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 801

<!-- PDF 第 811 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"DataPoint"
],
"@Redfish.ActionInfo": "/redfish/v1/DataAcquisitionService/ExportAcquisitionDataActionInfo"
},
"#HwDataAcquisitionService.ClearHistoryData": {
"target": "/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.ClearHistoryData",
"@Redfish.ActionInfo": "/redfish/v1/DataAcquisitionService/ClearHistoryDataActionInfo"
},
"#HwDataAcquisitionService.DataFiltering": {
"target": "/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.DataFiltering",
"@Redfish.ActionInfo": "/redfish/v1/DataAcquisitionService/DataFilteringActionInfo"
}
}
}
{
"@odata.context": "/redfish/v1/$metadata#DataAcquisitionService",
"@odata.type": "#HwDataAcquisitionService.v1_0_0.HwDataAcquisitionService",
"@odata.id": "/redfish/v1/DataAcquisitionService",
"Id": "DataAcquisitionService",
"Name": "Data Acquisition Service",
"ServiceEnabled": true,
"DataAcquisitionReport": {
"@odata.id": "/redfish/v1/DataAcquisitionService/DataAcquisitionReport"
},
"RackDataAcquisitionConfiguration": {
"@odata.id": "/redfish/v1/DataAcquisitionService/RackDataAcquisitionConfiguration"
}
}
响应码：200
输出说明
表3-377 DataAcquisitionService资源信息
字段 类型 说明
@odata.context 字符串 DataAcquisitionServi
ce资源模型的OData
描述信息
@odata.id 字符串 DataAcquisitionServi
ce资源节点的访问路
径
@odata.type 字符串 DataAcquisitionServi
ce资源类型
Id 字符串 DataAcquisitionServi
ce资源的ID
Name 字符串 DataAcquisitionServi
ce资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 802

<!-- PDF 第 812 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
ServiceEnabled 布尔 数据采集服务开关状
态，可以取的合法值
为：
● true：数据采集服
务打开
● false：数据采集服
务关闭
Health 字符串 数据采集服务健康状
态
Actions 对象 DataAcquisitionServi
ce可执行的操作
HwDataAcquisitionService.ExportAcquisi 对象 导出数据表操作
tionData
target 字符串 导出数据表操作的路
径
DataSource@Redfish.AllowableValues 枚举 可导出的表名允许的
参数
，可以取的合法值
为：
● Metric：监控项信
息定义表
● Tag：数据监控项
主体信息表
● DataPoint：数据
采集点信息表
@Redfish.ActionInfo 字符串 Action参数信息说明
HwDataAcquisitionService.ClearHistory 对象 清除“数据采集点信
Data 息表”操作
target 字符串 清除“数据采集点信
息表”操作的路径
@Redfish.ActionInfo 字符串 Action参数信息说明
HwDataAcquisitionService.DataFiltering 对象 创建“数据采集点信
息表”筛选任务的操
作
target 字符串 创建“数据采集点信
息表”筛选任务的路
径
@Redfish.ActionInfo 字符串 Action参数信息说明
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 803

<!-- PDF 第 813 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.10.2 修改数据采集服务开关状态
命令功能
打开/关闭数据采集服务。本资源受许可证控制，需要通过许可证授权后才能使用。
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/DataAcquisitionService
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"ServiceEnabled": enable
}
参数说明
表3-378 修改机箱定位指示灯参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建
会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起GET操
作，从响应头中获取（对应于
“ETag”参数）
enable 数据采集服务的开关状 数据采集服务开关状态，可以
态 取的合法值为：
● true：数据采集服务打开
● false：数据采集服务关闭
使用指南
V3服务器不支持此功能。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 804

<!-- PDF 第 814 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/DataAcquisitionService
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"ServiceEnabled":false
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#DataAcquisitionService",
"@odata.type": "#HwDataAcquisitionService.v1_0_0.HwDataAcquisitionService",
"@odata.id": "/redfish/v1/DataAcquisitionService",
"Id": "DataAcquisitionService",
"Name": "Data Acquisition Service",
"ServiceEnabled": false,
"Health": "OK",
"DataAcquisitionReport": {
"@odata.id": "/redfish/v1/DataAcquisitionService/DataAcquisitionReport"
},
"Actions": {
"#HwDataAcquisitionService.ExportAcquisitionData": {
"target": "/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.ExportAcquisitionData",
"DataSource@Redfish.AllowableValues": [
"Metric",
"Tag",
"DataPoint"
],
"@Redfish.ActionInfo": "/redfish/v1/DataAcquisitionService/ExportAcquisitionDataActionInfo"
},
"#HwDataAcquisitionService.ClearHistoryData": {
"target": "/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.ClearHistoryData",
"@Redfish.ActionInfo": "/redfish/v1/DataAcquisitionService/ClearHistoryDataActionInfo"
},
"#HwDataAcquisitionService.DataFiltering": {
"target": "/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.DataFiltering",
"@Redfish.ActionInfo": "/redfish/v1/DataAcquisitionService/DataFilteringActionInfo"
}
}
{
"@odata.context": "/redfish/v1/$metadata#DataAcquisitionService",
"@odata.type": "#HwDataAcquisitionService.v1_0_0.HwDataAcquisitionService",
"@odata.id": "/redfish/v1/DataAcquisitionService",
"Id": "DataAcquisitionService",
"Name": "Data Acquisition Service",
"ServiceEnabled": false,
"DataAcquisitionReport": {
"@odata.id": "/redfish/v1/DataAcquisitionService/DataAcquisitionReport"
},
"RackDataAcquisitionConfiguration": {
"@odata.id": "/redfish/v1/DataAcquisitionService/RackDataAcquisitionConfiguration"
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 805

<!-- PDF 第 815 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-379 指定机箱资源信息
字段 类型 说明
@odata.context 字符串 DataAcquisitionServi
ce资源模型的OData
描述信息
@odata.id 字符串 DataAcquisitionServi
ce资源节点的访问路
径
@odata.type 字符串 DataAcquisitionServi
ce资源类型
Id 字符串 DataAcquisitionServi
ce资源的ID
Name 字符串 DataAcquisitionServi
ce资源的名称
ServiceEnabled 布尔 数据采集服务开关状
态，可以取的合法值
为：
● true：数据采集服
务打开
● false：数据采集服
务关闭
Health 字符串 数据采集服务健康状
态
Actions 对象 DataAcquisitionServi
ce可执行的操作
HwDataAcquisitionService.ExportAcquisi 对象 导出数据表操作
tionData
target 字符串 导出数据表操作的路
径
DataSource@Redfish.AllowableValues 枚举 可导出的表名允许的
参数
，可以取的合法值
为：
● Metric：监控项信
息定义表
● Tag：数据监控项
主体信息表
● DataPoint：数据
采集点信息表
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 806

<!-- PDF 第 816 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@Redfish.ActionInfo 字符串 Action参数信息说明
HwDataAcquisitionService.ClearHistory 对象 清除“数据采集点信
Data 息表”操作
target 字符串 清除“数据采集点信
息表”操作的路径
@Redfish.ActionInfo 字符串 Action参数信息说明
HwDataAcquisitionService.DataFiltering 对象 创建“数据采集点信
息表”筛选任务的操
作
target 字符串 创建“数据采集点信
息表”筛选任务的路
径
@Redfish.ActionInfo 字符串 Action参数信息说明
### 3.10.3 导出数据表
命令功能
导出对应的数据库表，导出格式：csv文件。本资源受许可证控制，需要通过许可证授
权后才能使用。
命令格式
操作类型：POST
URL:
https://device_ip/redfish/v1/DataAcquisitionService/Actions/
HwDataAcquisitionService.ExportAcquisitionData
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"DataSource":"data_source"
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 807

<!-- PDF 第 817 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数说明
表3-380 导出数据表参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建
会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
DataSource 需要导出的表格名 可以取的合法值为：
● Metric：监控项信息定义表
● Tag：数据监控项主体信息
表
● DataPoint：数据采集点信
息表
使用指南
V3服务器不支持此功能。
使用实例
请求样例：
POST https://device_ip/redfish/v1/DataAcquisitionService/Actions/
HwDataAcquisitionService.ExportAcquisitionData
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"DataSource":"DataPoint"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Export Task",
"TaskState": "Running",
"StartTime": "2017-07-30T05:46:39+00:00",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 808

<!-- PDF 第 818 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
输出说明
表3-381 导出数据表信息
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem.Huawei 自定义属性
TaskPercentage 字符串 任务完成率
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 809

<!-- PDF 第 819 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.10.4 查询导出进度
命令功能
查询导出进度。本资源受许可证控制，需要通过许可证授权后才能使用。
参见2.8.3 查询指定任务资源信息
### 3.10.5 查询导出表
命令功能
查询服务器指定Monitor的信息。本资源受许可证控制，需要通过许可证授权后才能使
用。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/TaskService/Tasks/task_id/Monitor
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-382 查询指定Monitor信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必 可通过/redfish/v1/
须在“Headers”中携 SessionService/Sessions创建
带“X-Auth-Token”值 会话时获得
用于鉴权
task_id 待查询任务的ID 可从任务集合资源中获得
使用指南
V3服务器不支持此功能。
使用实例
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks/1/Monitor
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 810

<!-- PDF 第 820 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：无
响应样例：
响应头：
Content-Type :application/octet-stream
Content-Length : 867793
Content-Disposition :attachment; filename=Datapoint.csv
响应体：
timestamp, value, metricid, tagid
1501405061, 0, 327681, 17
1501405061, 30, 327682, 17
1501405061, 0, 327683, 17
1501405061, 0, 327684, 17
1501405061, 0, 327685, 17
1501405061, 0, 327686, 17
1501405061, 0, 327687, 17
1501405061, 0, 327688, 17
1501405061, 0, 262145, 3
1501405061, 65535.000, 262146, 3
1501405061, 37.000, 262147, 3
1501405061, -52.000, 262148, 3
1501405061, -41.000, 262149, 3
1501405061, 37.000, 262150, 3
1501405061, 36.000, 262151, 3
1501405061, 30.000, 262152, 3
1501405061, 1.790, 262153, 3
1501405061, 1.230, 262154, 3
1501405061, 0.880, 262156, 3
响应码：200
输出说明
表3-383 指定Monitor资源信息
字段 类型 说明
Content-Type 字符串 返回消息的格式
Content-Disposition 字符串 下载附件的默认文件名
Content-Length 数字 HTTP消息实体的传输长度
服务端设置以上3个下载头信息后读取文件内容并直接输出到响应体中。
因此响应体非json格式，而是导出表的数据。
### 3.10.6 清空“数据采集点信息表”
命令功能
清空“数据采集点信息表”。本资源受许可证控制，需要通过许可证授权后才能使
用。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 811

<!-- PDF 第 821 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：POST
URL:
https://device_ip/redfish/v1/DataAcquisitionService/Actions/
HwDataAcquisitionService.ClearHistoryData
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
}
参数说明
表3-384 清空数据表说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建
会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
使用指南
V3服务器不支持此功能。
使用实例
请求样例：
POST https://device_ip/redfish/v1/DataAcquisitionService/Actions/
HwDataAcquisitionService.ClearHistoryData
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 812

<!-- PDF 第 822 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Clear Task",
"TaskState": "Running",
"StartTime": "2017-07-30T05:46:39+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
输出说明
表3-385 清空“数据采集点信息表”信息
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 813

<!-- PDF 第 823 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Oem.Huawei 自定义属性
TaskPercentage 字符串 任务完成率
### 3.10.7 查询清空进度
命令功能
查询清空“数据采集点信息表”进度。本资源受许可证控制，需要通过许可证授权后
才能使用。
参见2.8.3 查询指定任务资源信息
### 3.10.8 查询数据表资源信息
命令功能
查询默认10分钟时间内的数据。同时支持根据设备序列号、部件类型、采集信息类型
及采集时间过滤查询相关数据，当前除内存的Health、内存的Log及硬盘的Smart信息
最长支持查询6小时以内数据、硬盘的Log信息最长支持24小时以内的数据外，其余数
据仅支持20分钟以内的数据查询。本资源在服务器产品上受许可证控制，需要通过许
可证授权后才能使用，在机柜管理模块上则不存在此限制。
命令格式
操作类型：GET
URL：https://device_ip//redfish/v1/DataAcquisitionService/
DataAcquisitionReport?
ComponentType=component&MetricType=metric&StartTime=start_time&EndTi
me=end_time&SerialNumber=serial_number
请求头：
X-Auth-Token: auth_value
请求消息体：
无
参数说明
表3-386 查询数据表资源信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 814

<!-- PDF 第 824 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建会话
时获得
component 需要查询的部件名， 支持的部件包括：
未指定时默认查询所
● CPU
有部件
● Memory
● Disk
● Mainboard
● PSU
● Chassis
● System
● Fan
metric 需要查询的指标类 支持的指标类型包括：
型，未指定时默认查
● Temperature：温度
询所有指标
● Voltage：电压
● Current：电流
● Performance：部件性能指标
● Health：内存的health信息可查
询6小时以内的数据，其他类型
数据仅支持20分钟时间内的数
据查询
● Log：内存的ErrorLog，可查询
6小时以内的数据；硬盘的Log
信息可查询24小时内的数据
● Smart：硬盘的Smart信息，可
查询6小时以内的数据
start_time 起始时间 时间戳
end_time 结束时间 时间戳
serial_number 序列号 柜内设备的序列号
使用指南
1. 对于服务器产品，V3服务器不支持此功能。
2. 当查询参数EndTime与StartTime的时间间隔大于对应查询指标的最大查询时间段
TimeLimit时，返回EndTime – TimeLimit到EndTime时间范围内的数据采集结
果。
使用实例
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 815

<!-- PDF 第 825 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
GET https://device_ip/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=CPU&metrictype=Performance&StartTime=1501416640&EndTime=1501416940&SerialNum
ber=2102311TXHN0K3001788
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：
无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#HwDataAcquisitionReport.HwDataAcquisitionReport",
"@odata.type": "#HwDataAcquisitionReport.v1_0_0.HwDataAcquisitionReport",
"@odata.id": "/redfish/v1/DataAcquisitionService/DataAcquisitionReport",
"Id": "DataAcquisitionReport",
"Name": "Data Acquisition Report",
"Data": [
{
"SerialNumber": "125554812122365811",
"@odata.id": "/redfish/v1/Systems/Blade14/Processors/1",
"MetricInfo": [
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"CacheIntervalSec": 60,
"CacheIntervalHour": 336,
"UpperThresholdFatal": "",
"LowerThresholdFatal": "",
"UpperThresholdCritical": "",
"LowerThresholdCritical": "",
"UpperThresholdNonCritical": "",
"LowerThresholdNonCritical": ""
}
],
"TagInfo": {
"Type": "CPU",
"Classifications": [
{
"PropertyName": "CoreCount",
"PropertyValue": "24"
},
{
"PropertyName": "Manufacturer",
"PropertyValue": "Intel(R) Corporation"
},
{
"PropertyName": "MaxSpeed",
"PropertyValue": "3500 MHz"
},
{
"PropertyName": "ThreadCount",
"PropertyValue": "48"
},
{
"PropertyName": "Version",
"PropertyValue": "Intel(R) Xeon(R) Gold 6252 CPU "
}
],
"Identifications": [
{
"PropertyName": "DeviceName",
"PropertyValue": "CPU1"
},
{
"PropertyName": "SN",
"PropertyValue": "Unknown"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 816

<!-- PDF 第 826 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
}
]
},
"DataPoint": [
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483703,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483763,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483823,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483883,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483943,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484003,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484063,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484123,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484183,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484243,
"Value": "65535.000"
}
]
},
{
"SerialNumber": "125554812122365811",
"@odata.id": "/redfish/v1/Systems/Blade14/Processors/2",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 817

<!-- PDF 第 827 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"MetricInfo": [
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"CacheIntervalSec": 60,
"CacheIntervalHour": 336,
"UpperThresholdFatal": "",
"LowerThresholdFatal": "",
"UpperThresholdCritical": "",
"LowerThresholdCritical": "",
"UpperThresholdNonCritical": "",
"LowerThresholdNonCritical": ""
}
],
"TagInfo": {
"Type": "CPU",
"Classifications": [
{
"PropertyName": "CoreCount",
"PropertyValue": "24"
},
{
"PropertyName": "Manufacturer",
"PropertyValue": "Intel(R) Corporation"
},
{
"PropertyName": "MaxSpeed",
"PropertyValue": "3500 MHz"
},
{
"PropertyName": "ThreadCount",
"PropertyValue": "48"
},
{
"PropertyName": "Version",
"PropertyValue": "Intel(R) Xeon(R) Gold 6252 CPU "
}
],
"Identifications": [
{
"PropertyName": "DeviceName",
"PropertyValue": "CPU2"
},
{
"PropertyName": "SN",
"PropertyValue": "Unknown"
}
]
},
"DataPoint": [
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483703,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483763,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483823,
"Value": "65535.000"
},
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 818

<!-- PDF 第 828 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483883,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547483943,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484003,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484063,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484123,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484183,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1547484243,
"Value": "65535.000"
}
]
}
]
}
响应码：200
输出说明
表3-387 查询数据表资源信息
字段 类型 说明
@odata.context 字符串 数据表资源模型的OData
描述信息
@odata.id 字符串 数据表资源节点的访问路
径
@odata.type 字符串 数据表资源类型
Id 字符串 数据表资源的ID
Name 字符串 数据表资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 819

<!-- PDF 第 829 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Data 对象数组
@odata.id 字符串 资源索引
SerialNumber 序列号 柜内设备的序列号
IndicatorLED 字符串 指定机箱资源的定位指示
灯的状态，包括：
● Lit
● Off
● Blinking
● Unknown
Type 字符串 Metric类型，包括：
● Temperature
● Voltage
● Current
● Performance Indicator
● Health Status
Indicator
● Log
● Smart
Source 字符串 Metric对应的资源名称
CacheIntervalSec 数字 采集频率，单位秒
CacheDurationHour 数字 采集间隔时长，单位小时
UpperThresholdFatal 字符串 致命告警上门限值
UpperThresholdCritical 字符串 紧急告警上门限值
UpperThresholdNonCritic 字符串 非紧急告警上门限值
al
LowerThresholdNonCritic 字符串 非紧急告警下门限值
al
LowerThresholdCritical 字符串 紧急告警下门限值
LowerThresholdFatal 字符串 致命告警下门限值
TagInfo 对象 Tag信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 820

<!-- PDF 第 830 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Type 字符串 部件类型，包括：
● CPU
● Memory
● Disk
● Mainboard
● PSU
● Chassis
● System
● Fan
Classifications 对象数组 分类信息
Identifications 对象数组 标识信息
PropertyName 字符串 分类属性名称
PropertyValue 字符串 分类属性值
DataPoint 对象数组 采集到的部件相关指标的
数据
Type 字符串 Metric类型，包括：
● Temperature
● Voltage
● Current
● Performance Indicator
● Health Status
Indicator
● Log
● Smart
Source 字符串 Metric对应的资源名称
TimeStamp 数字 时间戳
Value 字符串 部件对应指标该时间点采
集到的数据
### 3.10.9 设置机柜数据采集项
命令功能
内部接口，用于上层管理软件下发需要由智能机柜管理模块采集和汇聚的设备数据采
集项。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 821

<!-- PDF 第 831 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
命令格式
操作类型：PATCH
URL：https://device_ip/redfish/v1/DataAcquisitionService/
RackDataAcquisitionConfiguration
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
"ConfigurationContent": [
{
"SerialNumber": serial_num_1,
"AcquisitionItems": [
rsc_url_1,
rsc_url_2,
]
},
{
"SerialNumber": serial_num_2,
"AcquisitionItems": [
rsc_url_1,
rsc_url_2
]
}
]
}
参数说明
表3-388 修改机箱定位指示灯参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建
会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对相应资源发起GET操
作，从响应头中获取（对应于
“ETag”参数）
serial_num_N 机柜内设备的序列号 机柜内支持数据采集功能的智
能服务器设备的序列号
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 822

<!-- PDF 第 832 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
rsc_url_N 查询数据表资源的url 智能服务器设备某类数据表资
源的url，例如，如下url表示需
要采集设备的CPU的温度数
据：
/redfish/v1/
DataAcquisitionService/
DataAcquisitionReport?
ComponentType=cpu&Metric
Type=Temperature
使用指南
只在智能机柜管理模块支持此功能。
使用实例
请求样例：
PATCH https://device_ip/redfish/v1/DataAcquisitionService/RackDataAcquisitionConfiguration
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"3d607e36"
请求消息体：
{
"ConfigurationContent": [
{
"SerialNumber": "125554812122365811",
"AcquisitionItems": [
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=system&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=chassis&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=disk&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=memory&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=fan&MetricType=Performance"
]
},
{
"SerialNumber": "125554886512365811",
"AcquisitionItems": [
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=system&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=chassis&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 823

<!-- PDF 第 833 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
ComponentType=cpu&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=disk&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=memory&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=fan&MetricType=Performance"
]
}
]
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#DataAcquisitionService/RackDataAcquisitionConfiguration",
"@odata.id": "/redfish/v1/DataAcquisitionService/RackDataAcquisitionConfiguration",
"@odata.type": "#HwRackDataAcquisitionConfiguration.v1_0_0.HwRackDataAcquisitionConfiguration",
"Id": "RackDataAcquisitionConfiguration",
"Name": "Rack Data Acquisition Configuration",
"ConfigurationContent": [
{
"SerialNumber": "125554812122365811",
"AcquisitionItems": [
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=system&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=chassis&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=disk&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=memory&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=fan&MetricType=Performance"
]
},
{
"SerialNumber": "125554886512365811",
"AcquisitionItems": [
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=system&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=chassis&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=cpu&MetricType=Performance",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=disk&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=memory&MetricType=Temperature",
"/redfish/v1/DataAcquisitionService/DataAcquisitionReport?
ComponentType=fan&MetricType=Performance"
]
}
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 824

<!-- PDF 第 834 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-389 指定机箱资源信息
字段 类型 说明
@odata.context 字符串 DataAcquisitionServi
ce资源模型的OData
描述信息
@odata.id 字符串 DataAcquisitionServi
ce资源节点的访问路
径
@odata.type 字符串 DataAcquisitionServi
ce资源类型
Id 字符串 DataAcquisitionServi
ce资源的ID
Name 字符串 DataAcquisitionServi
ce资源的名称
ConfigurationContent 机柜数据采集 需要智能机柜管理模
配置内容 块进行数据采集和汇
聚的配置项，为对象
数据形式
SerialNumber 机柜内设备的 机柜内支持数据采集
序列号 功能的智能服务器设
备的序列号
AcquisitionItems 对应设备的数 需要为该设备采集和
据采集项 汇聚的数据表资源的
url数组
### 3.10.10 创建数据表筛选任务
命令功能
创建对数据表的筛选任务。本资源受许可证控制，需要通过许可证授权后才能使用。
命令格式
操作类型：POST
URL:
https://device_ip/redfish/v1/DataAcquisitionService/Actions/
HwDataAcquisitionService.DataFiltering
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 825

<!-- PDF 第 835 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求消息体：
{
"AcquisitionItems": [
{
"ComponentType": componenttype,
"MetricType": [
metrictype,
…
],
"StartTime": starttime,
"EndTime": endtime
},
{
},
…
]
}
参数说明
表3-390 创建数据表筛选任务参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions创建会话
时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
componenttype 需要查询的部件名， 支持的部件包括：
未指定时默认查询所
● CPU
有部件
● Memory
● Disk
● Mainboard
● PSU
● Chassis
● System
● Fan
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 826

<!-- PDF 第 836 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
metrictype 需要查询的指标类 支持的指标类型包括：
型，未指定时默认查
● Temperature：温度
询所有指标
● Voltage：电压
● Current：电流
● Performance：部件性能指标
以上数据仅支持20分钟时间内的数
据查询。
● Health：内存的Health信息，
可查询6小时以内的数据
● Log：内存的ErrorLog，可查询
6小时以内的数据；硬盘的Log
信息可查询24小时内的数据
● Smart：硬盘的Smart信息，可
查询6小时以内的数据
starttime 起始时间 时间戳
endtime 结束时间 时间戳
使用指南
V3服务器不支持此功能。
使用实例
请求样例：
POST https://device_ip/redfish/v1/DataAcquisitionService/Actions/HwDataAcquisitionService.DataFiltering
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"AcquisitionItems": [
{
"ComponentType": "CPU",
"MetricType": [
"Voltage",
"Performance"
],
"StartTime": 1559001600,
"EndTime": 1559002800
}
]
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 827

<!-- PDF 第 837 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Data Filtering Task",
"TaskState": "Running",
"StartTime": "2017-07-30T05:46:39+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
输出说明
表3-391 创建数据表筛选任务信息
字段 类型 说明
@odata.context 字符串 任务资源的OData描述信
息
@odata.type 字符串 任务资源类型
@odata.id 字符串 当前任务资源的访问路径
说明
您可以访问该资源，获取该
任务的详细信息。
Id 字符串 任务ID
Name 字符串 任务的名称
TaskState 字符串 任务的状态
● New
● Starting
● Running
● Suspended
● Interrupted
● Pending
● Stopping
● Completed
● Killed
● Exception
● Service
StartTime 字符串 任务开始时间
Messages 数组 任务相关的消息
Oem.Huawei 自定义属性
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 828

<!-- PDF 第 838 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TaskPercentage 字符串 任务完成率
### 3.10.11 查询数据表筛选结果
命令功能
查询指定Monitor的信息，包含数据表筛选结果。本资源受许可证控制，需要通过许可
证授权后才能使用。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/TaskService/Tasks/task_id/Monitor
请求头：
X-Auth-Token: auth_value
请求消息体：无
参数说明
表3-392 查询指定Monitor信息参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时，必 可通过/redfish/v1/
须在“Headers”中携 SessionService/Sessions创建
带“X-Auth-Token”值 会话时获得
用于鉴权
task_id 待查询任务的ID 可从任务集合资源中获得
使用指南
V3服务器不支持此功能。
使用实例
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks/1/Monitor
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 829

<!-- PDF 第 839 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
响应样例：
{
"Messages": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.TaskSuccessful",
"RelatedProperties": [],
"Message": "The task is successful.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
},
"Data": [
{
"@odata.id": "/redfish/v1/Systems/1/Processors/1",
"MetricInfo": [
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"CacheIntervalSec": 5,
"CacheIntervalHour": 336,
"UpperThresholdFatal": "",
"LowerThresholdFatal": "",
"UpperThresholdCritical": "",
"LowerThresholdCritical": "",
"UpperThresholdNonCritical": "",
"LowerThresholdNonCritical": ""
},
…
],
"TagInfo": {
"Type": "CPU",
"Classifications": [
{
"PropertyName": "CoreCount",
"PropertyValue": "22"
},
…
],
"Identifications": [
{
"PropertyName": "DeviceName",
"PropertyValue": "CPU1"
},
…
]
},
"DataPoint": [
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1559001600,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1559001605,
"Value": "65535.000"
},
{
"Type": "Performance Indicator",
"Source": "cpu.cpuusage",
"TimeStamp": 1559001610,
"Value": "65535.000"
},
…
]
},
…
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 830

<!-- PDF 第 840 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
]
}
响应码：200
输出说明
表3-393 查询数据表筛选结果资源信息
字段 类型 说明
Messages 对象
@odata.type 字符串 消息资源的OData描述
信息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性级别
● OK
● Warning
● Critical
Resolution 字符串 解决建议
Data 对象数组
@odata.id 字符串 资源索引
MetricInfo 对象数组 Metric信息
Type 字符串 Metric类型，包括：
● Temperature
● Voltage
● Current
● Performance
Indicator
● Health Status
Indicator
● Log
● Smart
Source 字符串 Metric对应的资源名称
CacheIntervalSec 数字 采集频率，单位秒
CacheDurationHour 数字 采集间隔时长，单位小
时
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 831

<!-- PDF 第 841 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
UpperThresholdFatal 字符串 致命告警上门限值
UpperThresholdCritical 字符串 紧急告警上门限值
UpperThresholdNonCritic 字符串 非紧急告警上门限值
al
LowerThresholdNonCritic 字符串 非紧急告警下门限值
al
LowerThresholdCritical 字符串 紧急告警下门限值
LowerThresholdFatal 字符串 致命告警下门限值
TagInfo 对象 Tag信息
Type 字符串 部件类型，包括：
● CPU
● Memory
● Disk
● Mainboard
● PSU
● Chassis
● System
● Fan
Classifications 对象数组 分类信息
Identifications 对象数组 标识信息
PropertyName 字符串 分类属性名称
PropertyValue 字符串 分类属性值
DataPoint 对象数组 采集到的部件相关指标
的数据
Type 字符串 Metric类型，包括：
● Temperature
● Voltage
● Current
● Performance
Indicator
● Health Status
Indicator
● Log
● Smart
Source 字符串 Metric对应的资源名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 832

<!-- PDF 第 842 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
TimeStamp 数字 时间戳
Value 字符串 部件对应指标该时间点
采集到的数据
3.11 RackManagementService 资源的操作
RackManagementService资源的属性及各属性支持的操作如表3-394所示。
表3-394 RackManagementService资源属性
URL 属性 说明 操作
/redfish/v1/ Id RackManagementService GET
RackManagement 资源的ID
Service
Name RackManagementService GET
资源的名称
ServiceEna RackManagementService GET
bled 资源服务的使能开关
SessionAge RackManagementService GET
nt 资源下的会话代理资源访
问路径
NetworkAg RackManagementService GET
ent 资源下的网络代理资源访
问路径
PowerAgen RackManagementService GET
t 资源下的功率管理资源访
问路径
/redfish/v1/ Name 网络代理资源的名字 GET
RackManagement
Discovered 已经发现设备的数量 GET
Service/
DevicesCou
NetworkAgent
nt
NetworkInf 已经发现设备的网络信息 GET
oOfDevices 列表，包括IPv4地址和
IPv6地址
Actions 网络代理资源可执行的操 POST
作
/redfish/v1/ Name 会话代理资源的名字 GET
RackManagement
SessionInfo 已经发现设备的会话信 GET
Service/
OfDevices 息，包含设备序列号和
SessionAgent
Token可用状态信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 833

<!-- PDF 第 843 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
URL 属性 说明 操作
Actions 会话代理资源可执行的操 POST
作
/redfish/v1/ Name PowerAgent资源的名称 GET
RackManagement
Id PowerAgent资源的ID GET
Service/
PowerAgent
DevicePow 设备功耗相关信息 GET
erCappingI
nfo
Actions 功耗封顶资源可执行的操 POST
作
### 3.11.1 查询已经发现设备的网络信息
命令功能
查询在本机柜内已经发现的服务器设备的网络信息，包括IPv4地址和IPv6地址。
命令格式
操作类型：GET
URL：https://deviceip/redfish/v1/RackManagementService/NetworkAgent
请求头：
X-Auth-Token: auth_value
请求消息体：无
命令参数
表3-395 查询网络代理资源的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/SessionService/
Sessions创建会话时获得
使用指南
无
使用实例
请求样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 834

<!-- PDF 第 844 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
GET https://device_ip/redfish/v1/RackManagementService/NetworkAgent
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
响应消息体：
{
"@odata.context": "/redfish/v1/$metadata#RackManagementService/NetworkAgent/$entity",
"@odata.id": "/redfish/v1/RackManagementService/NetworkAgent",
"@odata.type": "#HwSessionAgent.v1_0_0.HwNetworkAgent",
"Id": "NetworkAgent",
"Name": "Network Agent",
"DiscoveredDevicesCount": 6,
"NetworkInfoOfDevices": [
{
"SerialNumber": "125511112125661236",
"IPv4Addresses": "172.66.170.4",
"IPv6Addresses": "2017:66::361e:6bff:fe40:79b5"
},
{
"SerialNumber": "TEST_SN_1234",
"IPv4Addresses": "172.66.6.196",
"IPv6Addresses": "2017:66::201:2ff:fe30:2038"
},
{
"SerialNumber": "022MKMCNG400015110",
"IPv4Addresses": "172.66.6.198",
"IPv6Addresses": "2017:66::2218:9ff:fe14:1107"
},
{
"SerialNumber": "SN_123456789",
"IPv4Addresses": "172.66.6.201",
"IPv6Addresses": "2017:66::2218:9ff:fe14:1104"
},
{
"SerialNumber": "1DD211B2BE430018",
"IPv4Addresses": "172.66.170.150",
"IPv6Addresses": null
},
{
"SerialNumber": "3457657512234",
"IPv4Addresses": "172.66.170.149",
"IPv6Addresses": null
}
],
"Actions": {
"#NetworkAgent.SetDeviceIPInfo": {
"target": "/redfish/v1/RackManagementService/NetworkAgent/Actions/
NetworkAgent.SetDeviceIPInfo",
"@Redfish.ActionInfo": "/redfish/v1/RackManagementService/NetworkAgent/
SetDeviceIPInfoActionInfo"
}
}
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 835

<!-- PDF 第 845 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
输出说明
表3-396 网络代理资源信息
字段 类型 说明
@odata.context 字符串 NetworkAgent资源模型
的OData描述信息
@odata.id 字符串 NetworkAgent资源的访
问路径
@odata.type 字符串 NetworkAgent资源的类
型
Id 字符串 NetworkAgent资源的ID
Name 字符串 NetworkAgent资源的名
称
DiscoveredDevicesCount 数字 已经发现设备的数量
NetworkInfoOfDevices 发现设备的IP信息列表
SerialNumber 字符串 发现设备的序列号
IPv4Addresses 字符串 发现设备的IPv4地址
IPv6Addresses 字符串 发现设备的IPv6地址
Actions NetworkAgent资源支持的操作
SetDeviceIPInfo 对象 设置指定Serial Number的
IP信息
3.11.2 修改指定 SN 设备的网络信息
命令功能
设置指定SN设备的网络信息
命令格式
操作类型：POST
URL：https://deviceip/redfish/v1/RackManagementService/NetworkAgent/
Actions/NetworkAgent.SetDeviceIPInfo
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: ifmatch_value
请求消息体：
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 836

<!-- PDF 第 846 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SerialNumber":"serialnumber",
"UserName":"username",
"Password":"password",
"IPv4Addresses":[ipv4addr],
"IPv6Addresses":[ipv6addr],
"IPv6DefaultGateway":[gateway6]
}
命令参数
表3-397 修改指定设备的网络信息
参数 参数说明 取值
device_ip 登录iRM设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/
SessionService/Sessions
创建会话时获得
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/
json;charset=utf-8
ifmatch_value 请求消息的匹配参数 可通过对会话资源发起
GET操作，从响应头中获
取（对应于“ETag”参
数）
UserName 待修改网络信息的设备登 字符串
入账户
Password 待修改网络信息的设备账 字符串
户密码
ipv4addr 设备管理网口的IPv4地址 ● Address：IPv4地址
信息
● SubnetMask：IPv4地
格式为： 址的子网掩码
{ ● AddressOrigin：IPv4
"Address":"Address", 地址获取模式，可设置
为“Static”或
"SubnetMask":"SubnetM
“DHCP”
ask",
● Gateway：IPv4网关地
"AddressOrigin":"Address
址
Origin"
说明
"Gateway":"Gateway"
当前获取模式为DHCP时，
} 单独设置IP地址属性有效，
同时设置IP地址、子网掩码
和网关地址会报错
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 837

<!-- PDF 第 847 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
ipv6addr 设备管理网口的IPv6地址 ● Address：IPv6地址
信息
● PrefixLength：IPv6地
格式为： 址的前缀长度
{ ● AddressOrigin：IPv6
"Address":"Address", 地址获取模式，可设置
为“Static”或
"PrefixLength":"PrefixLen
“DHCPv6”
gth",
说明
"AddressOrigin":"Address
● 当前获取模式为DHCPv6
Origin"
时，单独设置IPv6地址属
} 性有效，同时设置IPv6地
址、前缀长度会报错
● 当同时设置获取模式和
其他网络属性（IP地址、
前缀长度）时，获取模
式为DHCPv6时会报错
● IPv6地址的前缀长度只支
持整数，当输入值为小
数时，会报属性格式错
误
gateway6 iBMC网口的IPv6网关地址 数据类型为IPv6，表示形
式为
xxxx:xxxx:xxxx:xxxx:xxxx:x
xxx:xxxx:xxxx当多个xxxx
连续为0时，表现形式可缩
写为xxxx::xxxx
说明
当IPv6的获取地址模式为
DHCPv6时，不允许设置网
关
使用指南
无
使用实例
请求样例：
POST https://deviceip/redfish/v1/RackManagementService/NetworkAgent/Actions/
NetworkAgent.SetDeviceIPInfo
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
If-Match: W/"bc428df5"
请求消息体：
{
"SerialNumber": "022MKMCNG400015110",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 838

<!-- PDF 第 848 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"UserName": "Administrator",
"Password": "Admin@9000",
"IPv4Addresses": [
{
"Address": "172.66.6.198",
"SubnetMask": "255.255.0.0",
"Gateway": "172.66.0.1",
"AddressOrigin": "Static"
}
],
"IPv6Addresses": [
{
"Address": "2017:66::2218:9ff:fe14:1125",
"PrefixLength": 64,
"AddressOrigin": "Static"
}
]
}
响应样例：
响应消息体：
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
响应码：200
输出说明
表3-398 更改指定序列号设备的网络信息
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源的OData描述信
息
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 839

<!-- PDF 第 849 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.11.3 查询机柜能效配置信息
命令功能
查看当前已经发现设备的功率封顶功能触发状态和相关参数；
查询当前机柜的削峰填谷配置信息
命令格式
操作类型：GET
URL：https://deviceip/redfish/v1/RackManagementService/PowerAgent
请求头：
X-Auth-Token: auth_value
请求消息体：无
命令参数
表3-399 查询机柜能效配置的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/SessionService/
Sessions创建会话时获得。
使用指南
无
使用实例
请求样例：
GET https://deviceip/redfish/v1/RackManagementService/PowerAgent
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 840

<!-- PDF 第 850 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#RackManagementService/PowerAgent/$entity",
"@odata.id": "/redfish/v1/RackManagementService/PowerAgent",
"@odata.type": "#HwPowerAgent.v1_0_0.HwPowerAgent",
"Id": "PowerAgent",
"Name": "Power Agent",
"EnablePowerCapping": "Enable",
"RackPowerCapping": 900,
"CappingStrategy": "Designation",
"CappingNumbers": 3,
"PeakPowerClippingEnabled": true,
"BackupPowerWatts": 900,
"BackupPeriodSeconds": 180,
"DevicePowerCappingInfo": [
{
"SerialNumber": "125511112125661236",
"PowerCappingStatus": "untriggered",
"PowerConsumedWatts": 0,
"LimitInWatts": 0,
"MinPowerLimitInWatts": 0,
"ServerPriority": 5
},
{
"SerialNumber": "125554812125665811",
"PowerCappingStatus": "untriggered",
"PowerConsumedWatts": 0,
"LimitInWatts": 0,
"MinPowerLimitInWatts": 0,
"ServerPriority": 5
}
],
"Actions": {
"#PowerAgent.SetRackPowerCapping": {
"target": "/redfish/v1/RackManagementService/PowerAgent/Actions/
PowerAgent.SetRackPowerCapping",
"@Redfish.ActionInfo": "/redfish/v1/RackManagementService/PowerAgent/
SetRackPowerCappingActionInfo"
},
"#PowerAgent.PeriodPreRackPowerCapping": {
"target": "/redfish/v1/RackManagementService/PowerAgent/Actions/
PowerAgent.PeriodPreRackPowerCapping",
"@Redfish.ActionInfo": "/redfish/v1/RackManagementService/PowerAgent/
PeriodPreRackPowerCappingActionInfo"
}
}
}
响应码：200
输出说明
表3-400 能效代理资源信息
字段 类型 说明
@odata.context 字符串 PowerAgent资源模型的
OData描述信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 841

<!-- PDF 第 851 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
@odata.id 字符串 PowerAgent资源的访问路
径
@odata.type 字符串 PowerAgent资源的类型
Id 字符串 PowerAgent资源的ID
Name 字符串 PowerAgent资源的名称
DevicePowerCappingInfo 已发现设备的功率封顶功能的触发状态列表
SerialNumber 字符串 设备序列号
PowerCappingStatus 字符串 功率封顶触发状态
● Untriggered：未触发
● Triggered：触发
PowerConsumedWatts 数值 设备当前功率
LimitInWatts 数值 设备封顶功率
MinPowerLimitInWatts 数值 设备限制最小功率
ServerPriority 数值 设备功耗封顶优先级
● 1为最高优先级，5为最
低优先级
EnablePowerCapping 字符串 机柜功耗封顶使能状态
● Enable：使能
● Disable：未使能
RackPowerCapping 数值 机柜功耗封顶值
CappingStrategy 字符串 机柜功耗封顶策略：
● Equalization：均衡封
顶
● Designation：高负载
优先封顶
CappingNumbers 数值 机柜功耗封顶高负载服务
器数量
PeakPowerClippingEnabl 布尔 削峰填谷使能状态
ed
● true：开启
● false：关闭
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 842

<!-- PDF 第 852 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BackupPowerWatts 数值 备电功率，单位瓦特
说明
1、若未配置备电功率，且
未使能削峰，该字段取值为
NULL。
2、若未配置备电功率，但
使能了削峰，该字段取值为
功率封顶值。
BackupPeriodSeconds 数值 备电时间，单位秒
说明
1、若未配置备电时间，且
未使能削峰，该字段取值为
NULL。
2、若未配置备电时间，但
使能了削峰，该字段取值为
180（默认值）。
### 3.11.4 修改机柜能效配置信息
命令功能
修改智能机柜管理模块iRM的能效配置信息，包含削峰填谷配置及其他参数。
命令格式
操作类型：PATCH
URL：https://deviceip/redfish/v1/RackManagementService/PowerAgent
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
If-Match: W/"3d607e36"
请求消息体：
{
"PeakPowerClippingEnabled": true,
"BackupPowerWatts": 3000,
"BackupPeriodSeconds": 180
}
命令参数
表3-401 设置削峰填谷配置的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 843

<!-- PDF 第 853 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
X-Auth-Token 执行该GET请求时， 可通过/redfish/v1/SessionService/
必须在“Headers”中 Sessions创建会话时获得。
携带“X-Auth-
Token”值用于鉴权
Content-Type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
If-Match etag信息 查询接口返回的etag值
PeakPowerClippin 削峰填谷使能状态 取值范围：
gEnabled
● true：开启
● false：关闭
说明
功率封顶未开启，不能使能削峰填谷。
机柜未配置电池，不能使能削峰填谷。
BackupPowerWatt 机柜备电功率 取值范围：(0, 最大值]
s
最大值 = 电源额定功率 * 24
24为FPoD最大规划的电源个数。若
未配置此参数，默认取值为功率封顶
值。
BackupPeriodSeco 机柜备电时间 取值范围：(0, 180]，若未配置此参
nds 数，默认取值180秒
使用指南
无
使用实例
请求样例：
PATCH https://deviceip/redfish/v1/RackManagementService/PowerAgent
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"PeakPowerClippingEnabled": true,
"BackupPowerWatts": 3000,
"BackupPeriodSeconds": 180
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#RackManagementService/PowerAgent/$entity",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 844

<!-- PDF 第 854 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"@odata.id": "/redfish/v1/RackManagementService/PowerAgent",
"@odata.type": "#HwPowerAgent.v1_0_0.HwPowerAgent",
"Id": "PowerAgent",
"Name": "Power Agent",
"EnablePowerCapping": "Enable",
"RackPowerCapping": 900,
"CappingStrategy": "Designation",
"CappingNumbers": 3,
"PeakPowerClippingEnabled": true,
"BackupPowerWatts": 900,
"BackupPeriodSeconds": 180,
"DevicePowerCappingInfo": [
{
"SerialNumber": "125511112125661236",
"PowerCappingStatus": "untriggered",
"PowerConsumedWatts": 0,
"LimitInWatts": 0,
"MinPowerLimitInWatts": 0,
"ServerPriority": 5
},
{
"SerialNumber": "125554812125665811",
"PowerCappingStatus": "untriggered",
"PowerConsumedWatts": 0,
"LimitInWatts": 0,
"MinPowerLimitInWatts": 0,
"ServerPriority": 5
}
],
"Actions": {
"#PowerAgent.SetRackPowerCapping": {
"target": "/redfish/v1/RackManagementService/PowerAgent/Actions/
PowerAgent.SetRackPowerCapping",
"@Redfish.ActionInfo": "/redfish/v1/RackManagementService/PowerAgent/
SetRackPowerCappingActionInfo"
},
"#PowerAgent.PeriodPreRackPowerCapping": {
"target": "/redfish/v1/RackManagementService/PowerAgent/Actions/
PowerAgent.PeriodPreRackPowerCapping",
"@Redfish.ActionInfo": "/redfish/v1/RackManagementService/PowerAgent/
PeriodPreRackPowerCappingActionInfo"
}
}
}
响应码：200
输出说明
表3-402 操作回显说明
字段 类型 说明
@odata.context 字符串 PowerAgent资源模型的
OData描述信息
@odata.id 字符串 PowerAgent资源的访问路
径
@odata.type 字符串 PowerAgent资源的类型
Id 字符串 PowerAgent资源的ID
Name 字符串 PowerAgent资源的名称
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 845

<!-- PDF 第 855 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
DevicePowerCappingInfo 已发现设备的功率封顶功能的触发状态列表
SerialNumber 字符串 设备序列号
PowerCappingStatus 字符串 功率封顶触发状态
● Untriggered：未触发
● Triggered：触发
PowerConsumedWatts 数值 设备当前功率
LimitInWatts 数值 设备封顶功率
MinPowerLimitInWatts 数值 设备限制最小功率
ServerPriority 数值 设备功耗封顶优先级
● 1为最高优先级，5为最
低优先级
EnablePowerCapping 字符串 机柜功耗封顶使能状态
● Enable：使能
● Disable：未使能
RackPowerCapping 数值 机柜功耗封顶值
CappingStrategy 字符串 机柜功耗封顶策略：
● Equalization：均衡封
顶
● Designation：高负载
优先封顶
CappingNumbers 数值 机柜功耗封顶高负载服务
器数量
PeakPowerClippingEnabl 布尔 削峰填谷使能状态
ed
● true：开启
● false：关闭
BackupPowerWatts 数值 备电功率，单位瓦特
说明
1、若未配置备电功率，且
未使能削峰，该字段取值为
NULL。
2、若未配置备电功率，但
使能了削峰，该字段取值为
功率封顶值。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 846

<!-- PDF 第 856 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
BackupPeriodSeconds 数值 备电时间，单位秒
说明
1、若未配置备电时间，且
未使能削峰，该字段取值为
NULL。
2、若未配置备电时间，但
使能了削峰，该字段取值为
180（默认值）。
### 3.11.5 查询机柜设备会话代理信息
命令功能
实现iRM上查询柜内iBMC设备的会话代理信息。
命令格式
操作类型：GET
URL：https://deviceip/redfish/v1/RackManagementService/SessionAgent
请求头：
X-Auth-Token: auth_value
请求消息体：无
命令参数
表3-403 查询机柜会话代理资源的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 请求消息的鉴权参数 可通过/redfish/v1/SessionService/
Sessions创建会话时获得
使用指南
无
使用实例
请求样例：
GET https://deviceip/redfish/v1/RackManagementService/SessionAgent
请求头：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 847

<!-- PDF 第 857 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#RackManagementService/SessionAgent/$entity",
"@odata.id": "/redfish/v1/RackManagementService/SessionAgent",
"@odata.type": "#HwSessionAgent.v1_0_0.HwSessionAgent",
"Id": "SessionAgent",
"Name": "Session Agent",
"SessionInfoOfDevices": [
{
"SerialNumber": "125554886512365811",
"TokenAvailable": true
},
{
"SerialNumber": "125554812122365811",
"TokenAvailable": false
}
],
"Actions": {
"#SessionAgent.SetDeviceToken": {
"target": "/redfish/v1/RackManagementService/SessionAgent/Actions/
SessionAgent.SetDeviceToken",
"@Redfish.ActionInfo": "/redfish/v1/RackManagementService/SessionAgent/
SetDeviceTokenActionInfo"
}
}
}
响应码：200
输出说明
表3-404 操作回显说明
字段 类型 说明
@odata.context 字符串 SessionAgent资源模型的
OData描述信息
@odata.id 字符串 SessionAgent资源的访问
路径
@odata.type 字符串 SessionAgent资源的类型
Id 字符串 SessionAgent资源的ID
Name 字符串 SessionAgent资源的名称
SessionInfoOfDevices 发现设备的IP信息列表
SerialNumber 字符串 已发现设备的序列号
TokenAvailable 布尔 已发现设备的Token可用
状态
Actions SessionAgent资源支持的操作
SetDeviceToken 对象 下发指定Serial Number设
备的Token信息
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 848

<!-- PDF 第 858 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
3.11.6 下发指定 SN 设备的 Token
命令功能
将机柜内指定序列号设备的有效会话Token共享给智能机柜管理模块。
命令格式
操作类型：POST
URL：https://deviceip/redfish/v1/RackManagementService/SessionAgent/
Actions/SessionAgent.SetDeviceToken
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"SerialNumber":serialnumber,
"Token":token,
}
命令参数
表3-405 下发设备Token参数说明
参数 参数说明 取值
device_ip 登录机柜管理模块的IP IPv4或IPv6地址
地址
auth_value 执行该GET请求时， 可通过/redfish/v1/SessionService/
必须在“Headers”中 Sessions
携带“X-Auth-
创建会话时获得
Token”值用于鉴权
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
serialnumber 柜内设备的序列号 设备的序列号
token 柜内设备的X-Auth- 支持的形式有：
Token
● 设备的Token，可通过在对应序列
号的设备上，通过/redfish/v1/
SessionService/Sessions创建会
话时获得
● null，下发无效Token，停止
Token共享
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 849

<!-- PDF 第 859 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
使用指南
无
使用实例
请求样例：
POST https://deviceip/redfish/v1/RackManagementService/SessionAgent/Actions/
SessionAgent.SetDeviceToken
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"SerialNumber": "125554812122365811",
"Token": "61c495b32d76e69f8bf87e64a34be0eb"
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
响应码：200
输出说明
表3-406 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 850

<!-- PDF 第 860 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
字段 类型 说明
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
### 3.11.7 设置机柜功耗封顶
命令功能
上层管理软件下发给智能机柜管理模块iRM功耗封顶参数，由iRM对智能机柜内的
iBMC进行功耗封顶管理；
命令格式
操作类型：POST
URL：https://deviceip/redfish/v1/RackManagementService/PowerAgent/
Actions/PowerAgent.SetRackPowerCapping
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"RackPowerCapping": rackpowercapping_value,
"Priority": [serverpriorityinfo],
"EnablePowerCapping": powercappingstatus,
"CappingStrategy": cappingstrategy,
"CappingNumbers": cappingnumbers
}
命令参数
表3-407 查询功率封顶代理资源的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时， 可通过/redfish/v1/SessionService/
必须在“Headers”中 Sessions创建会话时获得。
携带“X-Auth-
Token”值用于鉴权
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 851

<!-- PDF 第 861 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
rackpowercapping 智能机柜功耗封顶值 数值
_value
serverpriorityinfo 智能机柜内设备功耗 serialnumber：智能机柜内设备的序
封顶优先级信息 列号
{ serverpriority：智能机柜内设备的优
先级级别
"SerialNumber":
serialnumber, 说明
"ServerPriority": ● serverpriority 设备优先级取值为1~5
serverpriority
}
powercappingstat 智能机柜功耗封顶状 Enable：开启功耗封顶；
us 态
Disable：关闭功耗封顶；
cappingstrategy 智能机柜功耗封顶策 Equalization：平均分配，均分策
略 略；
Designation：指定分配，高负载优
先策略；
cappingnumbers 智能机柜高负载优先 2~100的整数，且不得超过当前智能
功耗封顶设备数量 机柜纳管的设备数量。
使用指南
无
使用实例
请求样例：
POST https://deviceip/redfish/v1/RackManagementService/PowerAgent/Actions/
PowerAgent.SetRackPowerCapping
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"RackPowerCapping": 700,
"Priority": [
{
"SerialNumber": "F5-A11-170-12",
"ServerPriority": 5
},
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 852

<!-- PDF 第 862 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
"SerialNumber": "F5-A11-170-13",
"ServerPriority": 5
},
{
"SerialNumber": "F5-A11-170-14",
"ServerPriority": 5
}
],
"EnablePowerCapping": "Enable",
"CappingStrategy": "Equalization",
"CappingNumbers": 2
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
响应码：200
输出说明
表3-408 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 853

<!-- PDF 第 863 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
### 3.11.8 设置机柜周期预测功耗封顶
命令功能
上层管理软件下发给智能机柜管理模块iRM周期预测的功耗封顶参数，由iRM对智能机
柜内的iBMC进行周期功耗封顶；
命令格式
操作类型：POST
URL：https://deviceip/redfish/v1/RackManagementService/PowerAgent/
Actions/PowerAgent.PeriodPreRackPowerCapping
请求头：
X-Auth-Token: auth_value
Content-Type: header_type
请求消息体：
{
"PeriodPredictPara":[periodpredict_para]
}
命令参数
表3-409 查询功率封顶代理资源的参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
auth_value 执行该GET请求时， 可通过/redfish/v1/SessionService/
必须在“Headers”中 Sessions创建会话时获得。
携带“X-Auth-
Token”值用于鉴权
header_type 请求消息的格式 支持的消息格式包括：
● application/json
● application/json;charset=utf-8
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 854

<!-- PDF 第 864 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
参数 参数说明 取值
periodpredict_para 功耗封顶周期预测参 serialnumber：智能机柜内设备的序
数： 列号
{ averagepower：设备周期预测的平
均功耗
"SerialNumber":serial
number, peakpower：设备周期预测的峰值功
耗
"AveragePowerWatts
":averagepower, 说明
"PeakPowerWatts":pe ● averagepower和peakpower为取值从
0~N的整数；
akpower
}
使用指南
无
使用实例
请求样例：
POST https://deviceip/redfish/v1/RackManagementService/PowerAgent/Actions/
PowerAgent.PeriodPreRackPowerCapping
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"PeriodPredictPara":[
{
"SerialNumber":"F5-A11-170-12",
"AveragePowerWatts":180,
"PeakPowerWatts":190
},
{
"SerialNumber":"F5-A11-170-14",
"AveragePowerWatts":185,
"PeakPowerWatts":195
},
{
"SerialNumber":"F5-A11-170-13",
"AveragePowerWatts":200,
"PeakPowerWatts":210
}
]
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 855

<!-- PDF 第 865 页 -->
华为 iRM
Redfish 接口说明 3 接口介绍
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
响应码：200
输出说明
表3-410 操作回显说明
字段 类型 说明
code 字符串 指示消息注册表中特定消
息ID的字符串。
message 字符串 与消息注册表中的消息对
应的易读的错误消息。
@odata.type 字符串 消息资源类型
MessageId 字符串 消息ID
RelatedProperties 数组 消息相关属性
Message 字符串 详细信息
MessageArgs 数组 信息参数
Severity 字符串 严重性
Redfish支持的严重级别包
括：OK、Warning、
Critical。
Resolution 字符串 解决建议
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 856

<!-- PDF 第 866 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
4
使用案例
## 4.1 调试环境安装
## 4.2 创建会话案例
## 4.3 升级固件案例
## 4.4 导入BIOS、BMC和RAID控制器配置&设置BIOS案例
## 4.5 证书生成和导入案例
## 4.6 模拟精准告警
## 4.7 数据采集服务下载附件案例
## 4.8 文件上传案例
## 4.1 调试环境安装
本说明文档中所有示例结果均来自postman。使用uREST工具或curl工具也可实现通过
redfish接口与服务器交互信息，详细使用方法可查阅工具说明指导。
步骤1 下载并安装Google Chrome。
打开链接https://www.google.com/intl/en/chrome/browser/desktop/下载Google
Chrome并安装。
步骤2 下载安装postman插件。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 857

<!-- PDF 第 867 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
1. 打开链接https://www.getpostman.com/apps下载postman插包版并安装到
Google Chrome中。
2. 解压postman压缩包到本机目录。
3. 在Google Chrome中选择 ->更多工具->扩展程序。
4. 勾选开发者模式，Google Chrome中加载已解压的postman插件扩展程序。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 858

<!-- PDF 第 868 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
5. 加载完成后，勾选“已启用”复选框，点击“启动”即可使用。
6. postman访问BMC redfish接口失败，解决办法。
a. 可能该BMC站点证书未经过CA认证，通过浏览器登录该站点，在界面提示信
息选择忽略证书检查，再次使用postman访问即可解决问题。
b. 可能网络出现问题，请检查网络，再执行步骤2.6.a。
----结束
## 4.2 创建会话案例
### 4.2.1 创建会话
请求样例：
POST https://device_ip/redfish/v1/SessionService/Sessions
请求头：
Content-Type: application/json
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 859

<!-- PDF 第 869 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
请求消息体：
{
"UserName": "username",
"Password": "password"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Session.Session",
"@odata.id": "/redfish/v1/SessionService/Sessions/d8899013a6beb9e6",
"@odata.type": "#Session.v1_0_2.Session",
"Id": "d8899013a6beb9e6",
"Name": "User Session",
"Oem": {
"Huawei": {
"UserAccount": "Administrator",
"LoginTime": "2015-09-03T04:39:08+00:00",
"UserId": 2,
"UserValidDays": null,
"AccountInsecurePromptEnabled": false,
"UserIP": "10.10.10.10",
"UserTag": "Redfish",
"MySession": true,
"UserRole": [
"Administrator"
]
}
}
}
响应码：200
响应头样例：
Cache-Control → max-age=0, no-cache, no-store, must-revalidate
Connection → Keep-Alive
Content-Length → 392
Content-Security-Policy → default-src 'none'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; connect-src 'self';
img-src 'self'; frame-src 'self'; font-src 'self'; object-src 'self'; style-src 'self' 'unsafe-inline'
Content-Type → application/json;charset=utf-8
Date → Wed, 17 May 2017 13:26:45 GMT
ETag → W/"49652606"
Expires → 0
Keep-Alive → timeout=1, max=32
Location → /redfish/v1/SessionService/Sessions/8925f1599a34e7cc
OData-Version → 4.0
Strict-Transport-Security → max-age=31536000; includeSubDomains
X-Auth-Token → f38d4148774822d02e4fe8e5bd85ad41
X-Content-Type-Options → nosniff
X-Frame-Options → SAMEORIGIN
X-XSS-Protection → 1; mode=block
## 4.3 升级固件案例
### 4.3.1 查询指定固件资源
请求样例：
GET https://device_ip/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC
请求头：
X-Auth-Token: f38d4148774822d02e4fe8e5bd85ad41
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 860

<!-- PDF 第 870 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#UpdateService/firmwareinventory/members/$entity",
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC",
"@odata.type": "#SoftwareInventory.v1_0_0.SoftwareInventory",
"Oem": {
"Huawei": {
"PositionId": "U25",
"Manufacturer": "Huawei",
"ActiveModeSupported": true
}
},
"Id": "ActiveBMC",
"Name": "ActiveBMC",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"Version": "2.32",
"Updateable": true,
"RelatedItem": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
],
"SoftwareId": "BMC-iBMC"
}
响应码：200
### 4.3.2 升级固件
请求样例：
POST https://device_ip/redfish/v1/UpdateService/Actions/UpdateService.SimpleUpdate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"ImageURI": "sftp://username:password@10.10.10.191/tmp/package/RH2288v3.hpm",
"TransferProtocol": "SFTP",
"ActiveMode": "Immediately"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Upgarde Task",
"TaskState": "Running",
"StartTime": "2016-11-28T10:36+00:00",
"Messages": [],
"Oem": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 861

<!-- PDF 第 871 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
### 4.3.3 查询固件升级任务信息
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks/1
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Upgarde Task",
"TaskState": "Running",
"StartTime": "2000-03-02T11:09+00:00",
"Messages": {
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.FirmwareUpgradeComponent",
"RelatedProperties": [],
"Message": "Upgrading the BMC.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "Wait and until the upgrade process finishes."
},
"Oem": {
"Huawei": {
"TaskPercentage": "8%"
}
}
}
响应码：200
### 4.3.4 升级完成后查询升级后的固件信息
请求样例：
GET https://device_ip/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#UpdateService/firmwareinventory/members/$entity",
"@odata.id": "/redfish/v1/UpdateService/FirmwareInventory/ActiveBMC",
"@odata.type": "#SoftwareInventory.v1_1_0.SoftwareInventory",
"Oem": {
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 862

<!-- PDF 第 872 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
"Huawei": {
"PositionId": "U25",
"Manufacturer": "huawei"
}
},
"Id": "ActiveBMC",
"Name": "ActiveBMC",
"Status": {
"Health": "OK",
"Oem": {
"Huawei": {
"Severity": "Informational"
}
},
"State": "Enabled"
},
"Version": "2.33",
"Updateable": true,
"RelatedItem": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
],
"SoftwareId": "BMC-iBMC"
}
响应码：200
4.4 导入 BIOS、BMC 和 RAID 控制器配置&设置 BIOS 案例
4.4.1 导出 BIOS、BMC 和 RAID 控制器配置
请求样例：
POST
https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ExportConfiguration
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
本地导出：
{ "Type":"URI", "Content": "/tmp/configuration/config.xml" }
远程导出：
{ "Type":"URI", "Content": "sftp://username:password@10.10.10.191/usr/config.xml"}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": " Export Config File Task",
"TaskState": "Running",
"StartTime": "2017-05-10T22:50:14+08:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 863

<!-- PDF 第 873 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
响应码：202
4.4.2 导入 BIOS、BMC 和 RAID 控制器配置
请求样例：
POST
https://device_ip/redfish/v1/Managers/1/Actions/Oem/Huawei/Manager.ImportConfiguration
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
本地导入：
{ "Type":"URI", "Content":"/tmp/configuration/config.xml" }
远程导入：
{ "Type":"URI", "Content": "sftp://username:password@10.10.10.191/usr/config.xml"}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Import Config File Task",
"TaskState": "Running",
"StartTime": "2017-05-10T22:50:14+08:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
### 4.4.3 查询导入任务信息
同3.3.3操作
## 4.5 证书生成和导入案例
4.5.1 生成 CSR 证书
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert/Actions/HttpsCert.GenerateCSR
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Country":"CN",
"CommonName":"iBMC",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 864

<!-- PDF 第 874 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
"City":"Shenzhen",
"State":"Guangdong",
"OrgName":"Huawei",
"OrgUnit":"IT"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "csr generation task",
"TaskState": "Running",
"StartTime": "2016-07-10T11:31:02+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：202
### 4.5.2 查询证书生成任务信息
同3.3.3操作
### 4.5.3 查询证书信息
请求样例：
GET https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers/Members/Blade8/SecurityService/HttpsCert/$entity",
"@odata.id": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert",
"@odata.type": "#HttpsCert.v1_0_0.HttpsCert",
"Id": "HttpsCert",
"Name": "Https cert info",
"X509CertificateInformation": {
"ServerCert": {
"Subject": "CN=Server, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"Issuer": "CN=Server, OU=IT, O=Huawei, L=ShenZhen, S=GuangDong, C=CN",
"ValidNotBefore": "Jul 25 2014 GMT",
"ValidNotAfter": "Jul 22 2024 GMT",
"SerialNumber": "07 ",
"SignatureAlgorithm": "sha256WithRSAEncryption",
"KeyUsage": "Certificate Signing, CRL Sign",
"PublicKeyLengthBits": 2048
}
},
"CertificateSigningRequest": null,
"Actions": {
"#HttpsCert.GenerateCSR": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/HttpsCert.GenerateCSR",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/GenerateCSRActionInfo"
},
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 865

<!-- PDF 第 875 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
"#HttpsCert.ImportServerCertificate": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/
HttpsCert.ImportServerCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/
ImportServerCertificateActionInfo"
},
"#HttpsCert.ImportCustomCertificate": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/
HttpsCert.ImportCustomCertificate",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/
ImportCustomCertificateActionInfo"
},
"#HttpsCert.ExportCSR": {
"target": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/Actions/HttpsCert.ExportCSR",
"@Redfish.ActionInfo": "/redfish/v1/Managers/Blade8/SecurityService/HttpsCert/ExportCSRActionInfo"
}
}
}
响应码：200
### 4.5.4 导入服务器证书
请求样例：
POST https://device_ip/redfish/v1/Managers/1/SecurityService/HttpsCert/Actions/
HttpsCert.ImportServerCertificate
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Certificate": ""
}
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "/redfish/v1/$metadata#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.1.0.CertImportOK",
"RelatedProperties": [],
"Message": "The certificate has been imported successfully.",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "Restart the iBMC for the certificate to take effect."
}
]
}
}
响应码：200
## 4.6 模拟精准告警
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 866

<!-- PDF 第 876 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
### 4.6.1 模拟产生全部告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0xFFFFFFFF",
"Type":"Assert"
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
响应码：200
### 4.6.2 模拟产生部件类的全部告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0x01FFFFFF",
"Type":"Assert"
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
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 867

<!-- PDF 第 877 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
"RelatedProperties": [],
"Message": "Successfully Completed Request",
"MessageArgs": [],
"Severity": "OK",
"Resolution": "None"
}
]
}
}
响应码：200
### 4.6.3 模拟产生部件类的一条告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0x2C000032",
"Type":"Assert"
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
响应码：200
### 4.6.4 模拟产生部件类的某个部件的一条告警
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0x2C000032",
"SubjectIndex":1,
"Type":"Assert"
}
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 868

<!-- PDF 第 878 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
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
响应码：200
### 4.6.5 模拟恢复全部告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0xFFFFFFFF",
"Type":"Deassert"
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
响应码：200
### 4.6.6 模拟恢复部件类的全部告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 869

<!-- PDF 第 879 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0x01FFFFFF
"Type":"Deassert"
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
响应码：200
### 4.6.7 模拟恢复部件类的一条告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0x2C000032",
"Type":"Deassert"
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
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 870

<!-- PDF 第 880 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
]
}
}
响应码：200
### 4.6.8 模拟恢复部件类的某个部件的一条告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"EventCode":"0x2C000032",
"SubjectIndex":1,
"Type":"Deassert"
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
响应码：200
### 4.6.9 停止所有模拟的告警
请求样例：
POST https://device_ip/redfish/v1/EventService/Actions/Oem/Huawei/EventService.MockPreciseAlarm
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"Type":"StopAll"
}
响应样例：
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 871

<!-- PDF 第 881 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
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
响应码：200
## 4.7 数据采集服务下载附件案例
4.7.1 生成 csv 附件
请求样例：
POST https://device_ip/redfish/v1/DataAcquisitionService/Actions/
HwDataAcquisitionService.ExportAcquisitionData
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
Content-Type: application/json
请求消息体：
{
"DataSource":"DataPoint"
}
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#TaskService/Tasks/Members/$entity",
"@odata.type": "#Task.v1_0_2.Task",
"@odata.id": "/redfish/v1/TaskService/Tasks/1",
"Id": "1",
"Name": "Export Task",
"TaskState": "Running",
"StartTime": "2017-07-30T05:46:39+00:00",
"Messages": [],
"Oem": {
"Huawei": {
"TaskPercentage": null
}
}
}
响应码：200
4.7.2 查询 csv 附件生成进度
同3.3.3操作
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 872

<!-- PDF 第 882 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
4.7.3 下载 csv 附件
请求样例：
GET https://device_ip/redfish/v1/TaskService/Tasks/1/Monitor
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
响应头：
Content-Type :application/octet-stream
Content-Length : 867793
Content-Disposition :attachment; filename=Datapoint.csv
响应体：
timestamp, value, metricid, tagid
1501405061, 0, 327681, 17
1501405061, 30, 327682, 17
1501405061, 0, 327683, 17
1501405061, 0, 327684, 17
1501405061, 0, 327685, 17
1501405061, 0, 327686, 17
1501405061, 0, 327687, 17
1501405061, 0, 327688, 17
1501405061, 0, 262145, 3
1501405061, 65535.000, 262146, 3
1501405061, 37.000, 262147, 3
1501405061, -52.000, 262148, 3
1501405061, -41.000, 262149, 3
1501405061, 37.000, 262150, 3
1501405061, 36.000, 262151, 3
1501405061, 30.000, 262152, 3
1501405061, 1.790, 262153, 3
1501405061, 1.230, 262154, 3
1501405061, 0.880, 262156, 3
响应码：200
响应说明：
服务端返回http响应时增加以下3个头部信息给客户端：
header(‘Content-Type:application/octet-stream’); //以流的方式下载文件
header(‘Content-Disposition:attachment; filename=” Datapoint.csv” ’); //发送
描述文件的头信息，附件和文件名
header(‘Content-Length:3390’); //发送指定文件大小的信息，单位字节
客户端可以基于以上3个头信息，实现文件下载功能
## 4.8 文件上传案例
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 873

<!-- PDF 第 883 页 -->
华为 iRM
Redfish 接口说明 4 使用案例
### 4.8.1 客户端上传文件
客户端用表单方式上传文件。
<form>标签的enctype属性规定了在提交表单时要使用哪种内容类型。在表单需要二
进制数据时，比如文件内容，请使用"multipart/form-data"。
请求样例1：(省略鉴权)
<form enctype="multipart/form-data" action=" https://device_ip/redfish/v1/UpdateService/
FirmwareInventory" method="POST">
<input name="imgfile" type="file">
<input type="submit" value="uploadfile">
</form>
请求样例2：(省略鉴权)
def upload_file(client, args, filesname,timeout):
'''
#====================================================================================
# @Method: upload file
# @Param:
# @Return:
# @author:
#====================================================================================
'''
url_upload ="https://device_ip/redfish/v1/UpdateService/FirmwareInventory"
files = {'imgfile': (filesname, open(args.file, 'rb'), "multipart/form-data")}
resp = requests.post(url_upload, files = files, headers = headers,
auth = requests.auth.HTTPBasicAuth(username,password), verify = False, timeout =
timeout)
if resp['status_code'] != 202:
print('Failure: Upload files failed')
return False
return None
响应样例：
{
"error": {
"code": "Base.1.0.GeneralError",
"Message": "A general error has occurred. See ExtendedInfo for more information.",
"@Message.ExtendedInfo": [
{
"@odata.type": "#MessageRegistry.1.0.0.MessageRegistry",
"MessageId": "iBMC.0.1.0.Success",
"RelatedProperties": [],
"Message": "Successfully Completed Request.",
"MessageArgs": [],
"Severity": "Warning",
"Resolution": ""
}
]
}
}
响应码：202
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 874

<!-- PDF 第 884 页 -->
华为 iRM
Redfish 接口说明 5 附录
5
附录
## 5.1 查询ActionInfo信息
## 5.2 Basic Auth鉴权方式
## 5.3 筛选和分页显示（$skip, $top）
5.1 查询 ActionInfo 信息
命令功能
本命令查询指定ActionInfo的信息
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Systems/System_Id/ResetActionInfo或任意
ActionInfo资源URL
请求头：
X-Auth-Token: auth_value
参数说明
表5-1 查询ActionInfo参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 875

<!-- PDF 第 885 页 -->
华为 iRM
Redfish 接口说明 5 附录
参数 参数说明 取值
system_id 系统资源的ID ● 针对机架服务器，取值
为1
● 针对高密服务器，取值
为BladeN（N表示节点
槽位号），例如
“Blade1”
● 针对刀片服务器，取值
可以为BladeN（N表示
计算节点槽位号）或
SwiN（N表示交换模块
槽位号），例如
“Swi1”
● 针对X6800 V5，X6000
V5，G5500，XA320
V2服务器，取值还可以
为Enc，表示计算节点
所在的机框资源
● 针对设备U位信息，取
值可以为UN(N表示设
备U位号)，例如"U1"
● 针对机柜资源，取值为
Rack
auth_value 执行该GET请求时，必须 可通过/redfish/v1/
在“Headers”中携带 SessionService/Sessions
“X-Auth-Token”值用于 创建会话时获得
鉴权
使用指南
无
使用实例
请求样例：
GET https://device_ip/redfish/v1/Systems/1/ResetActionInfo
请求头：
X-Auth-Token: 6599174c38c36838737d9749179e1ee1
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#ActionInfo.ActionInfo",
"@odata.id": "/redfish/v1/Systems/1/ResetActionInfo",
"@odata.type": "#ActionInfo.v1_0_0.ActionInfo",
"Id": "ResetActionInfo",
"Name": "Reset Action Info",
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 876

<!-- PDF 第 886 页 -->
华为 iRM
Redfish 接口说明 5 附录
"Parameters": [
{
"Name": "ResetType",
"Required": true,
"DataType": "String",
"AllowableValues": [
"On",
"ForceOff",
"GracefulShutdown",
"ForceRestart",
"Nmi",
"ForcePowerCycle"
]
}
],
"Oem": {}
}
响应码：200
表5-2 查询ActionInfo信息
字段 类型 说明
@odata.context 字符串 指定ActionInfo信息资源
模型的OData描述信息
@odata.id 字符串 指定ActionInfo信息资源
的访问路径
@odata.type 字符串 指定ActionInfo信息资源
的类型
Id 字符串 指定ActionInfo信息资源
的Id
Name 字符串 指定ActionInfo信息资源
的名称
Parameters 参数信息
Name 字符串 参数的名称
Required 布尔 是否必要的参数
DataType 字符串 参数的类型
AllowableValues 数组 参数可取的值列表
Oem 对象 自定义参数
5.2 Basic Auth 鉴权方式
命令功能
本命令是一种认证方式，适用于访问时可选择的鉴权方法，当对Redfish任意需要鉴权
才能访问的URL时，使用Basic Auth方式，可以代替请求头中X-Auth-Token参数。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 877

<!-- PDF 第 887 页 -->
华为 iRM
Redfish 接口说明 5 附录
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/Managers或任意资源URL
请求头：
Authorization: Authorization_value
参数说明
表5-3 Basic Auth鉴权方式参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
Authorization_value 请求消息的鉴权参数 可通过用户名密码进行
Base64编码获得
例：用户名:HW
密码:Huawei
则Authorization_value值
为Basic SFc6SHVhd2Vp
使用指南
鉴权方式
使用实例
请求样例：
GET https://device_ip/redfish/v1/Managers
请求头：
Authorization: Basic SFc6SHVhd2Vp
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#Managers",
"@odata.id": "/redfish/v1/Managers",
"@odata.type": "#ManagerCollection.ManagerCollection",
"Name": "Manager Collection",
"Members@odata.count": 1,
"Members": [
{
"@odata.id": "/redfish/v1/Managers/1"
}
]
}
响应码：200
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 878

<!-- PDF 第 888 页 -->
华为 iRM
Redfish 接口说明 5 附录
输出说明
表5-4 管理集合资源信息
字段 类型 说明
@odata.context 字符串 管理集合资源模型的
OData描述信息
@odata.id 字符串 管理集合资源节点的访问
路径
@odata.type 字符串 管理集合资源类型
Name 字符串 管理集合资源的名称
Members@odata.count 数字 当前管理资源数量
Members 管理资源列表
@odata.id 字符串 单个管理资源节点的访问
路径
## 5.3 筛选和分页显示（$skip, $top）
命令功能
本命令适用于包含多个成员的集合资源的查询，当“GET”操作的回显信息中包含的
成员过多时，您可以使用Redfish提供筛选和分页显示功能，实现便捷查找。
● 分页显示：当显示的成员个数大于32时，系统自动将剩余回显信息分屏到下一
页，并在本页提供到下一页的链接。
● 筛选：您可以使用“$skip”和“$top”对显示的条目进行控制。
下面以“GET”服务器当前所有资源的Schemas文件的命令举例说明“$skip”和
“$top”的使用方法，操作过程中所需请求头此处忽略，请在各资源的对应章节查
找。
命令格式
操作类型：GET
URL：https://device_ip/redfish/v1/JSONSchemas/?$skip=skip_num&
$top=top_num
或
URL：https://device_ip/redfish/v1/JSONSchemas/?$top=top_num&
$skip=skip_num
或
URL：https://device_ip/redfish/v1/JSONSchemas/?$skip=skip_num
或
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 879

<!-- PDF 第 889 页 -->
华为 iRM
Redfish 接口说明 5 附录
URL：https://device_ip/redfish/v1/JSONSchemas/?$top=top_num
参数说明
表5-5 筛选和分页显示（$skip, $top）参数说明
参数 参数说明 取值
device_ip 登录设备的IP地址 IPv4或IPv6地址
skip_num 从第一个成员算起，跳过 大于等于0，小于
多少个成员开始显示。 Members@odata.count
的取值。
Members@odata.count
的值可从对应集合资源中
获得。
top_num 显示的成员个数 大于等于0，小于等于
Members@odata.count
的取值。
说明
受分页条数限制，当
top_num大于32时，实际返
回的集合成员数量不超过
32。
使用指南
集合资源的回显受分页限制：
● 回显信息中每页最多显示32个成员。
● 当前页不是最后一页时，提供“Members@odata.nextLink”属性链接到下一
页。
使用实例
# 查询服务器当前所有资源的Schemas文件。
请求样例：
GET https://device_ip/redfish/v1/JSONSchemas
请求头：无
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#JsonSchemas",
"@odata.id": "/redfish/v1/JSONSchemas",
"@odata.type": "#JsonSchemaFileCollection.JsonSchemaFileCollection",
"Name": "Schema Repository",
"Description": "Schema Repository",
"Members@odata.count": 178,
"Members": [
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 880

<!-- PDF 第 890 页 -->
华为 iRM
Redfish 接口说明 5 附录
{
"@odata.id": "/redfish/v1/JSONSchemas/AccountService.1.0.0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/AccountService"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/AccountService.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/AccountService.v1_0_2"
},
......
{
"@odata.id": "/redfish/v1/JSONSchemas/AttributeRegistry"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/AttributeRegistry.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Bios"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Bios.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/iBMCPrivileges.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/iBMCSession.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_0_1"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_1_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_1_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_2_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Chassis.v1_3_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ChassisCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystem"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystem.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystem.v1_0_1"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystem.v1_0_2"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 881

<!-- PDF 第 891 页 -->
华为 iRM
Redfish 接口说明 5 附录
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystem.v1_1_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystem.v1_2_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/ComputerSystemCollection"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Drive"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Drive.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Drive.v1_1_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/EthernetInterface"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/EthernetInterface.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/EthernetInterface.v1_0_2"
}
],
"Members@odata.nextLink": "/redfish/v1/JSONSchemas?$skip=32&$top=32"
}
响应码：200
说明
此处回显的成员个数超过32，进行分页。“Members@odata.nextLink”为下一页的链接。
# 跳过35个成员，顺序显示5个成员。
请求样例：
GET https://device_ip/redfish/v1/JSONSchemas?$skip=35&$top=5
请求头：无
请求消息体：无
响应样例：
{
"@odata.context": "/redfish/v1/$metadata#JsonSchemas",
"@odata.id": "/redfish/v1/JSONSchemas",
"@odata.type": "#JsonSchemaFileCollection.JsonSchemaFileCollection",
"Name": "Schema Repository",
"Members@odata.count": 178,
"Members":
[
{
"@odata.id": "/redfish/v1/JSONSchemas/Event.v1_0_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Event.v1_0_2"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/Event.v1_1_0"
},
{
"@odata.id": "/redfish/v1/JSONSchemas/EventDestination"
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 882

<!-- PDF 第 892 页 -->
华为 iRM
Redfish 接口说明 5 附录
},
{
"@odata.id": "/redfish/v1/JSONSchemas/EventDestination.v1_0_0"
}
],
"Members@odata.nextLink": "/redfish/v1/JSONSchemas?$skip=40&$top=32"
}
响应码：200
说明
最后一页无“Members@odata.nextLink”属性。
文档版本 02 (2021-01-08) 版权所有 © 华为技术有限公司 883

