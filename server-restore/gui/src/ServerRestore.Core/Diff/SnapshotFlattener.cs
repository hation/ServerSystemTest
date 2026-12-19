using System.Globalization;
using ServerRestore.Core.Model;

namespace ServerRestore.Core.Diff;

/// <summary>
/// 把一份快照摊平成 <c>路径 → 字符串值</c> 的字典，供差异引擎（本层）与报告使用。
/// <para>
/// 键的形态是 <c>域.路径</c>：域内字段用小写蛇形（与 <c>SnapshotJson</c> 落盘的属性名一致），
/// 数组用下标 <c>[i]</c>，字典键原样保留，例如 <c>bios.attributes.SecureBoot</c>、
/// <c>raid.controllers[0].vds[0].level</c>。
/// </para>
/// <para>
/// 类型稳定：模型里的 <see langword="bool"/> 统一成小写 <c>"true"/"false"</c>，
/// <see langword="int"/> 统一成不变文化十进制，可空字符串统一成空串（采集器已把设备侧的
/// <c>true</c>/<c>"true"</c> 归一到字符串，这里不再做任何数值归一）。这样同一台机器的同一状态
/// 重采后摊平结果逐字一致，差异引擎不会误判成"变了"。
/// </para>
/// <para>
/// 空集合写 <see cref="NonePlaceholder"/> 占位（如 <c>raid.controllers=&lt;none&gt;</c>），
/// 让"基线有、当前空数组"能被表达成一条差异，而不是键凭空消失、无从判断。
/// 例外是 <c>meta</c> 的三个清单：<c>channels_used</c>/<c>warnings</c> 本就被差异引擎忽略，
/// <c>unknowns</c> 逐条按下标比，空列表不写占位——它的"从无到有"已由下标键的增删表达，
/// 再加占位会把一次变化拆成两条差异。
/// </para>
/// </summary>
public static class SnapshotFlattener
{
    /// <summary>空集合的占位值。</summary>
    public const string NonePlaceholder = "<none>";

    public static IReadOnlyDictionary<string, string> Flatten(Snapshot snapshot)
    {
        ArgumentNullException.ThrowIfNull(snapshot);

        var flat = new Dictionary<string, string>(StringComparer.Ordinal);

        FlattenMeta(snapshot.Meta, flat);
        FlattenIdentity(snapshot.Identity, flat);
        FlattenFirmware(snapshot.Firmware, flat);
        FlattenBios(snapshot.Bios, flat);
        FlattenBoot(snapshot.Boot, flat);
        FlattenRaid(snapshot.Raid, flat);
        FlattenBmc(snapshot.Bmc, flat);

        return flat;
    }

    private static void FlattenMeta(SnapshotMeta meta, Dictionary<string, string> flat)
    {
        flat["meta.snapshot_id"] = meta.SnapshotId;
        flat["meta.stage"] = meta.Stage;
        flat["meta.collected_at"] = meta.CollectedAt.ToString("O", CultureInfo.InvariantCulture);
        flat["meta.collector_version"] = meta.CollectorVersion;
        FlattenTexts("meta.channels_used", meta.ChannelsUsed, flat);
        FlattenTexts("meta.unknowns", meta.Unknowns, flat);
        FlattenTexts("meta.warnings", meta.Warnings, flat);
    }

    private static void FlattenIdentity(IdentitySection identity, Dictionary<string, string> flat)
    {
        flat["identity.vendor"] = identity.Vendor;
        flat["identity.model"] = identity.Model;
        flat["identity.serial_number"] = identity.SerialNumber;
        flat["identity.memory_total_gb"] = Integer(identity.MemoryTotalGb);

        if (identity.Cpus.Count == 0)
        {
            flat["identity.cpus"] = NonePlaceholder;
        }
        else
        {
            for (var i = 0; i < identity.Cpus.Count; i++)
            {
                var cpu = identity.Cpus[i];
                flat[$"identity.cpus[{i}].model"] = cpu.Model;
                flat[$"identity.cpus[{i}].count"] = Integer(cpu.Count);
            }
        }

        if (identity.Nics.Count == 0)
        {
            flat["identity.nics"] = NonePlaceholder;
        }
        else
        {
            for (var i = 0; i < identity.Nics.Count; i++)
            {
                var nic = identity.Nics[i];
                flat[$"identity.nics[{i}].name"] = nic.Name;
                flat[$"identity.nics[{i}].mac"] = nic.Mac;
            }
        }
    }

    private static void FlattenFirmware(FirmwareSection firmware, Dictionary<string, string> flat)
    {
        flat["firmware.bios"] = firmware.Bios;
        flat["firmware.bmc"] = firmware.Bmc;
        flat["firmware.raid_controller"] = firmware.RaidController;
    }

    private static void FlattenBios(BiosSection bios, Dictionary<string, string> flat)
    {
        flat["bios.boot_mode"] = bios.BootMode ?? string.Empty;
        flat["bios.secure_boot"] = bios.SecureBoot ?? string.Empty;

        if (bios.Attributes.Count == 0)
        {
            flat["bios.attributes"] = NonePlaceholder;
            return;
        }

        foreach (var (key, value) in bios.Attributes)
        {
            flat[$"bios.attributes.{key}"] = value;
        }
    }

    private static void FlattenBoot(BootSection boot, Dictionary<string, string> flat)
    {
        flat["boot.mode"] = boot.Mode ?? string.Empty;

        if (boot.Order.Count == 0)
        {
            flat["boot.order"] = NonePlaceholder;
        }
        else
        {
            FlattenTexts("boot.order", boot.Order, flat);
        }

        if (boot.Entries.Count == 0)
        {
            flat["boot.entries"] = NonePlaceholder;
            return;
        }

        for (var i = 0; i < boot.Entries.Count; i++)
        {
            var entry = boot.Entries[i];
            flat[$"boot.entries[{i}].name"] = entry.Name;
            flat[$"boot.entries[{i}].active"] = Boolean(entry.Active);
        }
    }

    private static void FlattenRaid(RaidSection raid, Dictionary<string, string> flat)
    {
        if (raid.Controllers.Count == 0)
        {
            flat["raid.controllers"] = NonePlaceholder;
            return;
        }

        for (var i = 0; i < raid.Controllers.Count; i++)
        {
            var controller = raid.Controllers[i];
            var prefix = $"raid.controllers[{i}]";
            flat[$"{prefix}.index"] = Integer(controller.Index);
            flat[$"{prefix}.model"] = controller.Model;
            flat[$"{prefix}.has_foreign"] = Boolean(controller.HasForeign);

            if (controller.Vds.Count == 0)
            {
                flat[$"{prefix}.vds"] = NonePlaceholder;
            }
            else
            {
                for (var j = 0; j < controller.Vds.Count; j++)
                {
                    FlattenVd(controller.Vds[j], $"{prefix}.vds[{j}]", flat);
                }
            }

            if (controller.Pds.Count == 0)
            {
                flat[$"{prefix}.pds"] = NonePlaceholder;
            }
            else
            {
                for (var j = 0; j < controller.Pds.Count; j++)
                {
                    var drive = controller.Pds[j];
                    flat[$"{prefix}.pds[{j}].slot"] = Integer(drive.Slot);
                    flat[$"{prefix}.pds[{j}].state"] = drive.State;
                }
            }
        }
    }

    private static void FlattenVd(VirtualDrive vd, string prefix, Dictionary<string, string> flat)
    {
        flat[$"{prefix}.id"] = vd.Id;
        flat[$"{prefix}.level"] = vd.Level;

        if (vd.DriveSlots.Count == 0)
        {
            flat[$"{prefix}.drive_slots"] = NonePlaceholder;
            return;
        }

        for (var i = 0; i < vd.DriveSlots.Count; i++)
        {
            flat[$"{prefix}.drive_slots[{i}]"] = Integer(vd.DriveSlots[i]);
        }
    }

    private static void FlattenBmc(BmcSection bmc, Dictionary<string, string> flat)
    {
        if (bmc.Users.Count == 0)
        {
            flat["bmc.users"] = NonePlaceholder;
        }
        else
        {
            for (var i = 0; i < bmc.Users.Count; i++)
            {
                var user = bmc.Users[i];
                flat[$"bmc.users[{i}].name"] = user.Name;
                flat[$"bmc.users[{i}].role"] = user.Role;
                flat[$"bmc.users[{i}].enabled"] = Boolean(user.Enabled);
            }
        }

        flat["bmc.network.ip"] = bmc.Network.Ip;
        flat["bmc.network.dhcp"] = Boolean(bmc.Network.Dhcp);

        // 服务键为小写协议名（跨任务契约），这里原样保留，不做大小写归并
        if (bmc.Services.Count == 0)
        {
            flat["bmc.services"] = NonePlaceholder;
            return;
        }

        foreach (var (key, enabled) in bmc.Services)
        {
            flat[$"bmc.services.{key}"] = Boolean(enabled);
        }
    }

    private static void FlattenTexts(string prefix, IReadOnlyList<string> values, Dictionary<string, string> flat)
    {
        for (var i = 0; i < values.Count; i++)
        {
            flat[$"{prefix}[{i}]"] = values[i];
        }
    }

    private static string Boolean(bool value) => value ? "true" : "false";

    private static string Integer(int value) => value.ToString(CultureInfo.InvariantCulture);
}
