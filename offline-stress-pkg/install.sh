#!/bin/bash
# install.sh —— 离线安装脚本（stress + dmidecode + nvme-cli，Kylin V10 SP3 x86_64/aarch64，服务器无网络）
# 用法：sudo bash install.sh
# 退出码：0=成功（含已装可用版本）；1=失败（非 root / 架构不支持 / 校验失败 / stress 安装失败）
# 测试接缝：INSTALL_SKIP_ROOT_CHECK=1 跳过 root 检查；INSTALL_ARCH=x86_64|aarch64 覆盖架构探测（仅本地测试用）

# 1. 解析自身目录并切换，保证任意位置调用
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$SCRIPT_DIR"

# 2. 架构判定：rpm 按架构区分（x86_64 / aarch64），不支持的架构直接退出，避免装错包
ARCH_RAW=$(uname -m 2>/dev/null)
ARCH_USE="${INSTALL_ARCH:-$ARCH_RAW}"
case "$ARCH_USE" in
    x86_64|amd64)  ARCH=x86_64 ;;
    aarch64|arm64) ARCH=aarch64 ;;
    *)
        echo "不支持的 CPU 架构：${ARCH_USE:-未知}，本离线包只提供 x86_64 与 aarch64 的 RPM"
        exit 1
        ;;
esac
echo "本机架构：${ARCH_RAW:-未知}（使用 rpms 内 ${ARCH} 安装包）"

# 3. 安装清单：rpm 路径 | 锁定 SHA256 | 包名 | 可用性判定命令 | 判定版本串（空=不校验版本） | 必需1/可选0
#    dmidecode 用于自动探测内存条根数（/sys 与 EDAC 都不可用时仍可手动 --vm）
#    nvme-cli 用于 check-nvme-health.sh 健康检查（nvme smart-log / nvme list）
#    dmidecode / nvme-cli 为可选组件：安装失败只告警，不阻断 stress 安装
case "$ARCH" in
    aarch64)
        RPM_LIST=(
            "rpms/stress-1.0.4-24.el8.aarch64.rpm|7A5CEEDC058E06AED4D4617CB1A78E6D470926CA09B037296ED040BE3DA1A865|stress|stress|1.0.4|1"
            "rpms/dmidecode-3.2-10.el8.aarch64.rpm|066D47B6D9A955BA52AB53525DB1C7F92CB09C9A8DB40CF0F28E050E119A344D|dmidecode|dmidecode|3.2|0"
            "rpms/nvme-cli-1.14-3.el8.aarch64.rpm|D0289971C1472DB7F5DF8058A284E2279BB3CECCECAA393C5F58DCB3C88BEDE3|nvme-cli|nvme|1.14|0"
        )
        ;;
    x86_64)
        RPM_LIST=(
            "rpms/stress-1.0.4-24.el8.x86_64.rpm|0090571FD05C307DBE894E0FCF1E9804DBB27EA64D11A6D0248FFA61AE93EFDA|stress|stress|1.0.4|1"
            "rpms/dmidecode-3.2-10.el8.x86_64.rpm|CD2F140BD1718B4403AD66568155264B69231748A3C813E2FEAAC1B704DA62C6|dmidecode|dmidecode|3.2|0"
            "rpms/nvme-cli-1.14-3.el8.x86_64.rpm|691F4B28D1E1668CABD38A01952F6E877FBFE0D53491E49790808C8878703FA0|nvme-cli|nvme|1.14|0"
        )
        ;;
esac

# 4. root 检查（非 root 且未跳过时退出）
if [ "$(id -u)" -ne 0 ] && [ "${INSTALL_SKIP_ROOT_CHECK:-}" != "1" ]; then
    echo "请以 root 运行：sudo bash install.sh"
    exit 1
fi

# 5. 文件存在检查（必需包缺失整体退出；可选包缺失只告警并跳过，避免拖累 stress 安装）
VERIFY_LIST=()
missing=0
for entry in "${RPM_LIST[@]}"; do
    IFS='|' read -r rpm_file _sha _pkg _cmd _ver need <<< "$entry"
    if [ ! -f "$rpm_file" ]; then
        if [ "$need" = "1" ]; then
            echo "RPM 文件不存在：$rpm_file（请确认拷贝的是完整的 ${ARCH} 离线包），请重新拷贝"
            missing=1
        else
            echo "警告：可选组件 RPM 不存在：$rpm_file，已跳过（不影响压测）"
        fi
        continue
    fi
    VERIFY_LIST+=("$entry")
done
[ "$missing" -eq 0 ] || exit 1
RPM_LIST=("${VERIFY_LIST[@]}")

# 6. SHA256 完整性校验（任一不匹配整体退出）
for entry in "${RPM_LIST[@]}"; do
    IFS='|' read -r rpm_file locked_sha _rest <<< "$entry"
    if ! echo "$locked_sha  $rpm_file" | sha256sum -c - >/dev/null 2>&1; then
        echo "RPM 校验失败：$rpm_file，文件可能损坏，请重新拷贝"
        exit 1
    fi
done

# 7. 逐个安装（已装可用版本则跳过；NOKEY 签名警告属正常现象，退出码判定成败）
for entry in "${RPM_LIST[@]}"; do
    IFS='|' read -r rpm_file _sha pkg cmd ver need <<< "$entry"
    # 7.1 已用 rpm 装过：包名匹配且（不校验版本或版本串命中）则跳过
    if installed=$(rpm -q "$pkg" 2>/dev/null) && [ -n "$installed" ]; then
        if [ -z "$ver" ] || printf '%s\n' "$installed" | grep -qE -- "-${ver}([^0-9]|$)"; then
            echo "已安装：$installed"
            continue
        fi
    fi
    # 7.2 非 rpm 途径已可用（如 Kylin 自带同版本）：命令存在且版本串命中则跳过
    if [ -n "$ver" ] && command -v "$cmd" >/dev/null 2>&1 && "$cmd" --version 2>&1 | grep -q "$ver"; then
        echo "已可用：$("$cmd" --version 2>&1 | head -1)，跳过"
        continue
    fi
    # 7.3 安装
    if rpm -Uvh "$rpm_file"; then
        echo "${pkg} 安装成功：$(rpm -q "$pkg")"
    elif [ "$need" = "1" ]; then
        echo "安装失败：$rpm_file，请检查上方 rpm 输出"
        exit 1
    else
        echo "警告：${pkg} 安装失败（可选组件，不影响压测；详见上方 rpm 输出）"
    fi
done

# 8. 收尾自检：stress 必须可用
if ! command -v stress >/dev/null 2>&1; then
    echo "安装失败：未找到 stress 命令，请检查上方输出"
    echo "可尝试强制重装：sudo rpm -Uvh --replacepkgs rpms/stress-1.0.4-24.el8.${ARCH}.rpm"
    exit 1
fi

echo "下一步运行 bash verify.sh"
exit 0
