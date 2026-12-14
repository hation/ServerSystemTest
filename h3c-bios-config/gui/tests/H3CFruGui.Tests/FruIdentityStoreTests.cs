using System.Text;
using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>
/// FruIdentityStore：只读身份注册表（fru-identity.json）+ sidecar 元数据解析。
/// 数据格式对齐 scripts/H3C-Fru-Identity.ps1（Register-FruIdentityDevice / Register-FruIdentityBackup /
/// Get-FruBackupMeta / Get-FruUnclaimedBackups / Get-FruIdentityForDevice）。
/// </summary>
public class FruIdentityStoreTests
{
    private const string Id1 = "11111111-1111-1111-1111-111111111111";
    private const string Id2 = "22222222-2222-2222-2222-222222222222";

    private static string NewTempDir()
    {
        var dir = Path.Combine(Path.GetTempPath(), $"fru_identity_test_{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        return dir;
    }

    private static void WriteJson(string path, string json) =>
        File.WriteAllText(path, json, new UTF8Encoding(true));   // 脚本写盘带 UTF-8 BOM

    /// <summary>注册表最小写盘：devices/backups 用原始 JSON 片段传入（空串 = 空数组）。</summary>
    private static void WriteRegistry(string dir, string devicesJson = "", string backupsJson = "") =>
        WriteJson(Path.Combine(dir, FruIdentityStore.RegistryFileName),
            $"{{\"schemaVersion\":1,\"devices\":[{devicesJson}],\"backups\":[{backupsJson}]}}");

    private static string Device(string id, string[] serials, int deviceId, string name, string lastHost = "") =>
        $"{{\"identityId\":\"{id}\"," +
        $"\"serials\":[{string.Join(",", serials.Select(s => $"{{\"value\":\"{s}\",\"firstSeen\":\"2026-12-14T12:00:00\"}}"))}]," +
        $"\"currentSerial\":\"{(serials.Length > 0 ? serials[0] : "")}\",\"deviceId\":{deviceId}," +
        $"\"deviceName\":\"{name}\",\"lastHost\":\"{lastHost}\",\"legacy\":false}}";

    private static string Backup(string file, string id, string serial, int deviceId = -1, string name = "") =>
        $"{{\"file\":\"{file}\",\"identityId\":\"{id}\",\"serialAtBackup\":\"{serial}\"," +
        $"\"deviceId\":{deviceId},\"deviceName\":\"{name}\",\"host\":\"10.0.0.10\",\"time\":\"2026-12-14T12:00:00\"}}";

    private static string Sidecar(string id, string serial, int deviceId, string name) =>
        $"{{\"serialAtBackup\":\"{serial}\",\"deviceId\":{deviceId},\"deviceName\":\"{name}\"," +
        $"\"host\":\"10.0.0.10\",\"identityId\":\"{id}\",\"length\":1024,\"sha256\":\"AB\",\"time\":\"2026-12-14T12:00:00\"}}";

    private static string Image(string dir, string name)
    {
        var path = Path.Combine(dir, name);
        File.WriteAllBytes(path, new byte[] { 1, 2, 3 });
        return path;
    }

    // ---------------- ResolveIdentityId：sidecar 优先级 ----------------

    [Fact]
    public void ResolveIdentityId_SidecarJson_Hit()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", Sidecar(Id1, "SN1", 9, "RISERA"));

            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_MetaJsonWinsOverJson()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", Sidecar(Id2, "SN1", 9, "RISERA"));        // 迁移期旧 sidecar
            WriteJson(bin + ".meta.json", Sidecar(Id1, "SN1", 9, "RISERA"));   // .meta.json 优先

            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_ChangedExtensionJson_Hit()
    {
        var dir = NewTempDir();
        try
        {
            // 换扩展名的同名 .json（Get-FruBackupMeta 第 3 个来源）：FRU-….bin → FRU-….json
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            var json = Path.ChangeExtension(bin, ".json");
            WriteJson(json, $"{{\"serialAtBackup\":\"SN1\",\"identityId\":\"{Id1}\"}}");

            Assert.False(File.Exists(bin + ".json"));   // 确认只存在第 3 来源
            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_BackupJsonItself_Hit()
    {
        var dir = NewTempDir();
        try
        {
            // 第 4 来源：字段备份 *-backup.json 内嵌元数据（自身即 sidecar）
            var json = Path.Combine(dir, "SN1-20261214120000-backup.json");
            WriteJson(json, $"{{\"sn\":\"SN1\",\"host\":\"10.0.0.10\",\"identityId\":\"{Id1}\"}}");

            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveIdentityId(json));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_SidecarWinsOverRegistry()
    {
        var dir = NewTempDir();
        try
        {
            // sidecar 与注册表冲突：sidecar 优先（Get-FruBackupMeta 先读 sidecar）
            const string name = "FRU-SN1-dev9-RISERA-20261214120000.bin";
            var bin = Image(dir, name);
            WriteJson(bin + ".json", Sidecar(Id2, "SN1", 9, "RISERA"));
            WriteRegistry(dir, backupsJson: Backup(name, Id1, "SN1", 9, "RISERA"));

            Assert.Equal(Id2, new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_CorruptSidecar_SkipsToNextSource()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", "{not-json");
            File.WriteAllText(bin + ".meta.json", "{\"identityId\":\"" + Id1 + "\"}", new UTF8Encoding(true));

            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    // ---------------- ResolveIdentityId：注册表兜底 ----------------

    [Fact]
    public void ResolveIdentityId_FallsBackToRegistryBackups()
    {
        var dir = NewTempDir();
        try
        {
            const string name = "FRU-SN1-dev9-RISERA-20261214120000.bin";
            var bin = Image(dir, name);
            WriteRegistry(dir, backupsJson: Backup(name, Id1, "SN1", 9, "RISERA"));

            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_NoSource_ReturnsNull()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            Assert.Null(new FruIdentityStore(dir).ResolveIdentityId(bin));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveIdentityId_CorruptOrMissingRegistry_DoesNotThrow()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            File.WriteAllText(Path.Combine(dir, FruIdentityStore.RegistryFileName), "{broken", new UTF8Encoding(true));

            var store = new FruIdentityStore(dir);   // 损坏注册表 → 视为空，不抛
            Assert.Null(store.ResolveIdentityId(bin));
            // 空注册表 → 目录里的镜像都算未认领（GUI 据此提示「关联旧备份」）
            var unclaimed = Assert.Single(store.Unclaimed());
            Assert.Equal("SN1", unclaimed.Serial);
        }
        finally { Directory.Delete(dir, true); }
    }

    // ---------------- TryReadMeta ----------------

    [Fact]
    public void TryReadMeta_ReturnsSidecarFields()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", Sidecar(Id1, "SN1", 9, "RISERA"));

            var meta = new FruIdentityStore(dir).TryReadMeta(bin);
            Assert.NotNull(meta);
            Assert.Equal(Id1, meta!.IdentityId);
            Assert.Equal("SN1", meta.SerialAtBackup);
            Assert.Equal(9, meta.DeviceId);
            Assert.Equal("RISERA", meta.DeviceName);
        }
        finally { Directory.Delete(dir, true); }
    }

    // ---------------- IsSameDevice ----------------

    [Fact]
    public void IsSameDevice_BothIdentities_SameIsTrue()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", Sidecar(Id1, "SN1", 9, "RISERA"));

            Assert.True(new FruIdentityStore(dir).IsSameDevice(bin, Id1, "SN1"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameDevice_BothIdentities_DifferentIsFalse()
    {
        var dir = NewTempDir();
        try
        {
            var bin = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", Sidecar(Id2, "SN1", 9, "RISERA"));

            var store = new FruIdentityStore(dir);
            // 备份有身份、当前无身份 → 无法确认（不能因为 SN 相同就放行）
            Assert.False(store.IsSameDevice(bin, null, "SN1"));
            Assert.False(store.IsSameDevice(bin, Id1, "SN1"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameDevice_NoIdentities_FallsBackToSerial()
    {
        var dir = NewTempDir();
        try
        {
            var legacy = Image(dir, "FRU-SN1-20261214120000.bin");   // 旧命名、无 sidecar/注册表
            var store = new FruIdentityStore(dir);
            Assert.True(store.IsSameDevice(legacy, null, "SN1"));
            Assert.False(store.IsSameDevice(legacy, null, "SN9"));
            Assert.False(store.IsSameDevice(legacy, null, ""));
            Assert.False(store.IsSameDevice(legacy, null, "NOSN"));   // 占位 SN 不是身份键
            // 备份无身份 → 仍按 SN 兜底（当前有身份不影响；SN 相同才是同一台设备）
            Assert.True(store.IsSameDevice(legacy, "abc", "SN1"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameDevice_NullOrEmptyFile_ReturnsFalse()
    {
        var dir = NewTempDir();
        try
        {
            var store = new FruIdentityStore(dir);
            Assert.False(store.IsSameDevice(null!, "abc", "SN1"));
            Assert.False(store.IsSameDevice("", "abc", "SN1"));
            Assert.Null(store.ResolveIdentityId(null!));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void IsSameDevice_UsesSidecarSerialOverFileName()
    {
        var dir = NewTempDir();
        try
        {
            // 迁移/改名场景：文件名 ident 是旧 SN，sidecar 的 serialAtBackup 才是当前 SN
            var bin = Image(dir, "FRU-OLD9-dev9-RISERA-20261214120000.bin");
            WriteJson(bin + ".json", Sidecar("", "SN1", 9, "RISERA"));

            var store = new FruIdentityStore(dir);
            Assert.True(store.IsSameDevice(bin, null, "SN1"));
            Assert.False(store.IsSameDevice(bin, null, "OLD9"));
        }
        finally { Directory.Delete(dir, true); }
    }

    // ---------------- Unclaimed ----------------

    [Fact]
    public void Unclaimed_GroupsNewAndLegacyNames_SkipsPlaceholdersAndClaimed()
    {
        var dir = NewTempDir();
        try
        {
            var newer = Image(dir, "FRU-SN1-dev9-RISERA-20261214120000.bin");
            var older = Image(dir, "FRU-SN1-20261213120000.bin");
            Image(dir, "FRU-SN1-dev9-RISERA-20261212120000.bin");
            Image(dir, "FRU-NOSN-dev9-20261214120000.bin");        // 占位 SN → 跳过
            Image(dir, "FRU-10.1.1.1-20261214120000.bin");         // IP 不是 SN → 跳过
            Image(dir, "FRU-CLAIMED-dev9-RISERA-20261214120000.bin"); // 已登记 → 跳过
            File.WriteAllText(Path.Combine(dir, "SN9-20261214120000-backup.json"), "{\"sn\":\"SN9\"}"); // 非 .bin → 不参与

            var t1 = new DateTime(2026, 12, 14, 12, 0, 0);
            var t2 = new DateTime(2026, 12, 13, 12, 0, 0);
            var t3 = new DateTime(2026, 12, 12, 12, 0, 0);
            File.SetLastWriteTime(newer, t1);
            File.SetLastWriteTime(older, t2);
            File.SetLastWriteTime(Path.Combine(dir, "FRU-SN1-dev9-RISERA-20261212120000.bin"), t3);
            WriteRegistry(dir, devicesJson: Device(Id1, new[] { "SN1", "CLAIMED" }, 9, "RISERA"));

            var unclaimed = new FruIdentityStore(dir).Unclaimed();
            Assert.Empty(unclaimed);   // SN1/CLAIMED 已登记；其余全是占位/已认领
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void Unclaimed_CountsAndLastTime_AreGroupedBySerial()
    {
        var dir = NewTempDir();
        try
        {
            var a = Image(dir, "FRU-OLDSN-dev9-RISERA-20261214120000.bin");
            var b = Image(dir, "FRU-OLDSN-20261213120000.bin");
            var c = Image(dir, "FRU-OTHER-20261210120000.bin");
            File.SetLastWriteTime(a, new DateTime(2026, 12, 14, 12, 0, 0));
            File.SetLastWriteTime(b, new DateTime(2026, 12, 15, 12, 0, 0));
            File.SetLastWriteTime(c, new DateTime(2026, 12, 10, 12, 0, 0));
            WriteRegistry(dir, devicesJson: Device(Id1, new[] { "SN1" }, 9, "RISERA"));

            var unclaimed = new FruIdentityStore(dir).Unclaimed();
            Assert.Equal(2, unclaimed.Count);
            Assert.Equal("OLDSN", unclaimed[0].Serial);         // LastTime 倒序
            Assert.Equal(2, unclaimed[0].Count);
            Assert.Equal(new DateTime(2026, 12, 15, 12, 0, 0), unclaimed[0].LastTime);
            Assert.Equal("OTHER", unclaimed[1].Serial);
            Assert.Equal(1, unclaimed[1].Count);
        }
        finally { Directory.Delete(dir, true); }
    }

    // ---------------- ResolveCurrentIdentityId ----------------

    [Fact]
    public void ResolveCurrentIdentityId_SerialWinsOverSlot()
    {
        var dir = NewTempDir();
        try
        {
            WriteRegistry(dir,
                Device(Id1, new[] { "SN1" }, 9, "RISERA") + "," + Device(Id2, Array.Empty<string>(), 15, "BMC", "10.0.0.20"));

            // SN 命中优先于槽位（本次给的是 BMC 槽位，但仍按 SN 归到 A）
            Assert.Equal(Id1, new FruIdentityStore(dir).ResolveCurrentIdentityId("SN1", 15, "BMC", "10.0.0.20"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveCurrentIdentityId_PlaceholderSerial_UsesSlot()
    {
        var dir = NewTempDir();
        try
        {
            WriteRegistry(dir,
                Device(Id1, new[] { "SN1" }, 9, "RISERA") + "," + Device(Id2, Array.Empty<string>(), 15, "BMC", "10.0.0.20"));

            var store = new FruIdentityStore(dir);
            Assert.Equal(Id2, store.ResolveCurrentIdentityId("NOSN", 15, "BMC", "10.0.0.20"));
            Assert.Equal(Id2, store.ResolveCurrentIdentityId("", 15, "BMC", "10.0.0.20"));
            Assert.Null(store.ResolveCurrentIdentityId("", 15, "BMC", "10.0.0.30"));   // 主机不兼容 → 另一台机器的同号槽位
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveCurrentIdentityId_EmptyLastHost_AcceptsAnyHost()
    {
        var dir = NewTempDir();
        try
        {
            WriteRegistry(dir, devicesJson: Device(Id1, new[] { "SN1" }, 9, "RISERA"));

            var store = new FruIdentityStore(dir);
            Assert.Equal(Id1, store.ResolveCurrentIdentityId("", 9, "RISERA", "10.0.0.99"));
            Assert.Null(store.ResolveCurrentIdentityId("", 9, "RISERA2", "10.0.0.99"));
            Assert.Null(store.ResolveCurrentIdentityId("", 10, "RISERA", "10.0.0.99"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveCurrentIdentityId_MultipleCandidates_PrefersExactLastHost()
    {
        var dir = NewTempDir();
        try
        {
            // 同一备份目录纳管两台同槽位机器：两条身份 deviceId/deviceName 相同，lastHost 不同
            WriteRegistry(dir,
                Device(Id1, Array.Empty<string>(), 9, "RISERA", "10.0.0.10") + "," +
                Device(Id2, Array.Empty<string>(), 9, "RISERA", "10.0.0.20"));

            var store = new FruIdentityStore(dir);
            Assert.Equal(Id2, store.ResolveCurrentIdentityId("", 9, "RISERA", "10.0.0.20"));   // 完全相同优先
            Assert.Equal(Id1, store.ResolveCurrentIdentityId("", 9, "RISERA", "https://10.0.0.10/"));
            Assert.Null(store.ResolveCurrentIdentityId("", 9, "RISERA", "10.0.0.30"));         // 都不兼容
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveCurrentIdentityId_DeviceNameAndHostAreCaseInsensitive()
    {
        var dir = NewTempDir();
        try
        {
            WriteRegistry(dir, devicesJson: Device(Id1, new[] { "SN1" }, 9, "RISERA", "BMC-01"));

            var store = new FruIdentityStore(dir);
            Assert.Equal(Id1, store.ResolveCurrentIdentityId("", 9, "risera", "bmc-01"));
            // SN 有意从严：大小写不同不算命中，槽位名/主机也不匹配 → null
            Assert.Null(store.ResolveCurrentIdentityId("sn1", 9, "other", "bmc-01"));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void ResolveCurrentIdentityId_NoRegistry_ReturnsNull()
    {
        var dir = NewTempDir();
        try
        {
            Assert.Null(new FruIdentityStore(dir).ResolveCurrentIdentityId("SN1", 9, "RISERA", "10.0.0.10"));
        }
        finally { Directory.Delete(dir, true); }
    }
}
