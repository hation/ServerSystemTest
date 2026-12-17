using H3CFruGui.Core;

namespace H3CFruGui.Tests;

/// <summary>FruArgsBuilder：ps1 参数装配（-Base/-User/-Pass/-Action/-DeviceId/-Set/-JsonFile/-RestoreImage/-Yes/-OutDir）+ 打码 + host 规范化 + IPMI 参数。</summary>
public class FruArgsBuilderTests
{
    // ---- Show ----
    [Fact]
    public void Show_AssemblesFixedOrderWithJsonYes()
    {
        var s = FruArgsBuilder.Show("https://10.0.0.10", "admin", "pwd 123", 0, @"C:\out").ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action Show -DeviceId 0 -Json -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Show_PassWithSingleQuote_DoublesQuote()
    {
        var s = FruArgsBuilder.Show("https://10.0.0.10", "admin", "p'wd", 1, @"C:\out").ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'p''wd' -Action Show -DeviceId 1 -Json -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Show_EmptyPass_Omitted()
    {
        // 约定：空密码省略 -Pass（脚本 -Yes 时缺密码直接报错，绝不 Read-Host 挂起；
        // 空字符串经 JoinArgs 无法安全表示为 ps1 字面量，传空引号会被误转义成字面 ''）
        var s = FruArgsBuilder.Show("https://10.0.0.10", "admin", "", 0, @"C:\out").ToCommandLine();
        Assert.DoesNotContain("-Pass", s);
    }

    // ---- Set ----
    [Fact]
    public void Set_WithSetItems_QuotesApostropheValue()
    {
        var s = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd 123", 0,
            new[] { "asset_tag=A'B" }, null, force: true, yes: true, @"C:\out", null).ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action Set -DeviceId 0 -Set 'asset_tag=A''B' -Force -Yes -OutDir C:\out", s);
    }

    [Fact]
    public void Set_WithJsonFileAndBackup_OmitsSet()
    {
        var s = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd 123", 0,
            null, @"C:\data\set file.json", force: false, yes: true, @"C:\out", @"C:\bak\fru bak.json").ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action Set -DeviceId 0 -JsonFile 'C:\data\set file.json' -Yes -OutDir C:\out -BackupFile 'C:\bak\fru bak.json'", s);
    }

    [Fact]
    public void Set_ForceFalse_OmitsForceKeepsYes()
    {
        var s = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd 123", 0,
            new[] { "asset_tag=ASSET-001" }, null, force: false, yes: true, @"C:\out", null).ToCommandLine();
        Assert.DoesNotContain("-Force", s);
        Assert.Contains("-Yes", s);
    }

    [Fact]
    public void Set_MultipleSetItems_EachEmitted()
    {
        // 脚本 [string[]]$Set 重复传参会绑定失败，故多条目合并为单个 -Set 的 PS 数组字面量
        var s = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd 123", 0,
            new[] { "asset_tag=ASSET-001", "product_serial_number=SN123", "" }, null, force: true, yes: true, @"C:\out", null).ToCommandLine();
        Assert.Contains("-Set 'asset_tag=ASSET-001','product_serial_number=SN123'", s);
        // 空项跳过
        Assert.Equal(1, CountOccurrences(s, "-Set "));
    }

    [Fact]
    public void Set_WithBackupDir_EmitsBackupDirBeforeIpmiArgs()
    {
        var s = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd", 0,
            new[] { "asset_tag=A" }, null, force: true, yes: true, @"C:\out", @"C:\bak\fru.json",
            new IpmiOptions("ipmitool.exe", "admin", "ipmi pwd"), @"C:\bak\images").ToCommandLine();
        // 固定顺序：-BackupFile → -BackupDir → IpmiArgs（无空格路径不引号）
        Assert.Contains("-BackupFile C:\\bak\\fru.json -BackupDir C:\\bak\\images -IpmiTool ipmitool.exe", s);
    }

    [Fact]
    public void Set_EmptyBackupDir_Omitted()
    {
        var s = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd", 0,
            new[] { "asset_tag=A" }, null, force: true, yes: true, @"C:\out", null, backupDir: "").ToCommandLine();
        Assert.DoesNotContain("-BackupDir", s);
    }

    // ---- RestoreImage ----
    [Fact]
    public void RestoreImage_IncludesRestoreImageYesOutDir()
    {
        // 约定：含 -Action Show（脚本以 $RestoreImage 分支触发，先于 -Action 分支，取值不影响恢复流程）
        var s = FruArgsBuilder.RestoreImage("https://10.0.0.10", "admin", "pwd 123", 0,
            @"C:\img\fru backup.bin", yes: true, @"C:\out").ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action Show -DeviceId 0 -RestoreImage 'C:\img\fru backup.bin' -Yes -OutDir C:\out", s);
    }

    // ---- ListDevices ----
    [Fact]
    public void ListDevices_AssemblesFixedOrderWithoutDeviceId()
    {
        // List 不选设备：脚本侧 deviceId 固定 -1，故不输出 -DeviceId
        var s = FruArgsBuilder.ListDevices("https://10.0.0.10", "admin", "pwd 123", @"C:\out").ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass 'pwd 123' -Action List -Json -Yes -OutDir C:\out", s);
        Assert.DoesNotContain("-DeviceId", s);
    }

    [Fact]
    public void ListDevices_WithEnabledIpmi_AppendsIpmiArgs()
    {
        // 整串精确断言：-Yes 恒传、-OutDir 在 IpmiArgs 之前、ipmi 段必须在末尾
        var s = FruArgsBuilder.ListDevices("https://10.0.0.10", "admin", "pwd", @"C:\out",
            new IpmiOptions("ipmitool.exe", "admin", "ipmi pwd")).ToCommandLine();
        Assert.Equal(@"-Base https://10.0.0.10 -User admin -Pass pwd -Action List -Json -Yes -OutDir C:\out -IpmiTool ipmitool.exe -IpmiUser admin -IpmiPass 'ipmi pwd' -IpmiPort 623", s);
    }

    [Fact]
    public void ListDevices_WithDisabledIpmi_AppendsNoIpmi()
    {
        var s = FruArgsBuilder.ListDevices("https://10.0.0.10", "admin", "pwd", @"C:\out",
            new IpmiOptions(null, null, null) { Enabled = false }).ToCommandLine();
        Assert.EndsWith("-NoIpmi", s);
    }

    [Fact]
    public void ListDevices_NullBaseAndEmptyPass_Omitted()
    {
        var s = FruArgsBuilder.ListDevices(null, "admin", "", @"C:\out").ToCommandLine();
        Assert.Equal(@"-User admin -Action List -Json -Yes -OutDir C:\out", s);
    }

    // ---- LinkOldSerial（H3C-Fru-Identity.ps1 -Action Link）----
    [Fact]
    public void LinkOldSerial_AssemblesFixedOrder()
    {
        // -Yes 必须传（否则脚本 Read-Host 交互挂起）；-Json 保证 stdout 纯 JSON；-Force 绝不出现
        var s = FruArgsBuilder.LinkOldSerial(@"C:\bak", "id-1", "OLD SN1", @"C:\out\L1").ToCommandLine();
        Assert.Equal(@"-Action Link -BackupDir C:\bak -IdentityId id-1 -OldSerial 'OLD SN1' -Yes -Json -OutDir C:\out\L1", s);
        Assert.DoesNotContain("-Force", s);
    }

    // ---- MigrateIdentity（H3C-Fru-Identity.ps1 -Action Migrate）----
    [Fact]
    public void MigrateIdentity_TwoDirs_DryRun_AssemblesArrayLiteral()
    {
        // -BackupDir 是 PS 数组参数：必须拼成单引号 + 逗号，且 dry-run 绝不出现 -Apply
        var s = FruArgsBuilder.MigrateIdentity(new[] { @"C:\b1", @"C:\b2" }, apply: false, @"C:\out\M1").ToCommandLine();
        Assert.Equal(@"-Action Migrate -BackupDir 'C:\b1','C:\b2' -Json -OutDir C:\out\M1", s);
        Assert.DoesNotContain("-Apply", s);
    }

    [Fact]
    public void MigrateIdentity_Apply_EmitsApplyBetweenBackupDirAndJson()
    {
        var s = FruArgsBuilder.MigrateIdentity(new[] { @"C:\b1", @"C:\b2" }, apply: true, @"C:\out\M2").ToCommandLine();
        Assert.Equal(@"-Action Migrate -BackupDir 'C:\b1','C:\b2' -Apply -Json -OutDir C:\out\M2", s);
    }

    [Fact]
    public void MigrateIdentity_SingleDir_QuotedOnce()
    {
        var s = FruArgsBuilder.MigrateIdentity(new[] { @"C:\bak" }, apply: false, @"C:\out\M3").ToCommandLine();
        Assert.Equal(@"-Action Migrate -BackupDir 'C:\bak' -Json -OutDir C:\out\M3", s);
        Assert.Equal(1, CountOccurrences(s, "-BackupDir "));
    }

    [Fact]
    public void MigrateIdentity_BlankItems_Skipped()
    {
        // 空白项跳过（GUI 侧已保证非空：脚本对空白目录会当作缺失目录报错）
        var s = FruArgsBuilder.MigrateIdentity(new[] { "", @"  ", @"C:\b1" }, apply: false, @"C:\out\M4").ToCommandLine();
        Assert.Contains("-BackupDir 'C:\\b1'", s);
        Assert.Equal(1, CountOccurrences(s, "-BackupDir "));
    }

    [Fact]
    public void MigrateIdentity_EmptyList_Throws()
    {
        Assert.Throws<ArgumentException>(() => FruArgsBuilder.MigrateIdentity(Array.Empty<string>(), false, @"C:\out"));
        Assert.Throws<ArgumentException>(() => FruArgsBuilder.MigrateIdentity(new[] { "", "  " }, false, @"C:\out"));
    }

    [Fact]
    public void MigrateIdentity_NullList_Throws()
    {
        // null 与空列表同语义：GUI 保证非空，抛 ArgumentException 暴露编程错误（不能 NRE）
        Assert.Throws<ArgumentException>(() => FruArgsBuilder.MigrateIdentity(null!, apply: true, @"C:\out"));
    }

    [Fact]
    public void MigrateIdentity_PathWithSpace_Quoted()
    {
        // 空格路径必须整体单引号包裹（ArgsBuilder.Quote），否则 PowerShell 会拆成两个位置参数
        var s = FruArgsBuilder.MigrateIdentity(new[] { @"C:\my backups\a", @"C:\b2" }, apply: false, @"C:\out\M5").ToCommandLine();
        Assert.Equal(@"-Action Migrate -BackupDir 'C:\my backups\a','C:\b2' -Json -OutDir C:\out\M5", s);
    }

    // ---- Redact ----
    [Theory]
    [InlineData("-Pass 'a b c'", "-Pass ***")]
    [InlineData("-Pass abc", "-Pass ***")]
    [InlineData("-Pass ''", "-Pass ***")]
    [InlineData("-Pass 'a''b'", "-Pass ***")]
    [InlineData("-IpmiPass 'x y'", "-IpmiPass ***")]
    [InlineData("-IpmiPass qq", "-IpmiPass ***")]
    public void Redact_MasksPassAndIpmiPass(string line, string expected)
        => Assert.Equal(expected, FruArgsBuilder.Redact(line));

    [Fact]
    public void Redact_LeavesPasswordFileAndUnrelatedText()
    {
        Assert.Equal(@"-PasswordFile C:\p.txt -Base https://10.0.0.10",
            FruArgsBuilder.Redact(@"-PasswordFile C:\p.txt -Base https://10.0.0.10"));
        Assert.Equal("hello world", FruArgsBuilder.Redact("hello world"));
    }

    // ---- Discover / SessionCache ----
    [Fact]
    public void Discover_EmitsUserJsonOutDir()
    {
        var s = FruArgsBuilder.Discover("admin", null, null, 15, @"C:\out").ToCommandLine();
        Assert.Equal(@"-User admin -TimeoutSec 15 -Json -OutDir C:\out", s);
    }

    [Fact]
    public void Discover_WithPassRangesTimeout_AssemblesFixedOrder()
    {
        var s = FruArgsBuilder.Discover("admin", "pwd", new[] { "10.0.0.0/24", "10.0.0.0/25" }, 30, @"C:\out").ToCommandLine();
        // 逗号分隔的网段整体被 JoinArgs 用单引号包裹（与 Config GUI 一致，PowerShell 下仍是单个字符串，脚本再按逗号拆分）
        Assert.Equal(@"-User admin -Pass pwd -TimeoutSec 30 -ScanRanges '10.0.0.0/24,10.0.0.0/25' -Json -OutDir C:\out", s);
    }

    [Fact]
    public void Discover_EmptyPassAndNullRanges_OmitsThemKeepsTimeout()
    {
        var s = FruArgsBuilder.Discover("", null, null, 15, @"C:\out").ToCommandLine();
        Assert.Equal(@"-TimeoutSec 15 -Json -OutDir C:\out", s);
    }

    [Fact]
    public void SessionCacheClear_EmitsActionJsonOutDir()
    {
        var s = FruArgsBuilder.SessionCacheClear(@"C:\out").ToCommandLine();
        Assert.Equal(@"-Action Clear -Json -OutDir C:\out", s);
    }

    [Fact]
    public void SessionCacheRemove_EmitsActionBaseUserJsonOutDir()
    {
        var s = FruArgsBuilder.SessionCacheRemove("https://10.0.0.10", "admin", @"C:\out").ToCommandLine();
        Assert.Equal(@"-Action Remove -Base https://10.0.0.10 -User admin -Json -OutDir C:\out", s);
    }

    [Fact]
    public void SessionCacheRemove_NoSchemeHost_NormalizedToHttps()
    {
        var s = FruArgsBuilder.SessionCacheRemove("10.0.0.10", "admin", @"C:\out").ToCommandLine();
        Assert.Contains("-Base https://10.0.0.10", s);
        Assert.DoesNotContain("-Base 10.0.0.10 ", s);
    }

    [Fact]
    public void Redact_DoesNotTouchDiscoverOrSessionCacheLines()
    {
        // 打码不误伤：Discover/SessionCache 行不含 -Pass/-IpmiPass，Redact 应原样保留
        var discover = FruArgsBuilder.Discover("admin", null, null, 15, @"C:\out").ToCommandLine();
        Assert.Equal(discover, FruArgsBuilder.Redact(discover));
        var remove = FruArgsBuilder.SessionCacheRemove("10.0.0.10", "admin", @"C:\out").ToCommandLine();
        Assert.Equal(remove, FruArgsBuilder.Redact(remove));
    }

    // ---- NormalizeHost ----
    [Theory]
    [InlineData("https://10.0.0.10/", "10.0.0.10")]
    [InlineData("http://10.0.0.10", "10.0.0.10")]
    [InlineData("HTTPS://10.0.0.10///", "10.0.0.10")]
    [InlineData("10.0.0.10", "10.0.0.10")]
    [InlineData("https://BMC-01.example.com", "bmc-01.example.com")]
    public void NormalizeHost_StripsProtocolSlashesLowercases(string address, string expected)
        => Assert.Equal(expected, FruArgsBuilder.NormalizeHost(address));

    // ---- NormalizeHosts（地址记忆列表归一化） ----
    [Fact]
    public void NormalizeHosts_TrimsStripsSchemeAndDropsEmpty()
    {
        var r = FruArgsBuilder.NormalizeHosts(new[] { " https://10.0.0.10/ ", "HTTP://Server2/", "   ", "" });
        Assert.Equal(new[] { "10.0.0.10", "server2" }, r);
    }

    [Fact]
    public void NormalizeHosts_DedupesCaseInsensitivePreservingOrder()
    {
        var r = FruArgsBuilder.NormalizeHosts(new[] { "10.0.0.10", "https://SERVER2", "10.0.0.10", "server2/" });
        Assert.Equal(new[] { "10.0.0.10", "server2" }, r);
    }

    [Fact]
    public void NormalizeHosts_NullInput_IsEmpty()
        => Assert.Empty(FruArgsBuilder.NormalizeHosts(null!));

    [Fact]
    public void NormalizeHosts_NullElements_Dropped()
        => Assert.Equal(new[] { "server3" }, FruArgsBuilder.NormalizeHosts(new[] { null!, " HTTPS://Server3/ ", "   " }));

    // ---- IpmiArgs ----
    [Fact]
    public void IpmiArgs_Null_IsEmpty()
        => Assert.Empty(FruArgsBuilder.IpmiArgs(null));

    [Fact]
    public void IpmiArgs_Disabled_IsNoIpmi()
        => Assert.Equal(new[] { "-NoIpmi" }, FruArgsBuilder.IpmiArgs(new IpmiOptions("ipmitool.exe", "admin", "ipmi pwd") { Enabled = false }));

    [Fact]
    public void IpmiArgs_Enabled_EmitsToolUserPassPort()
        => Assert.Equal(new[] { "-IpmiTool", "ipmitool.exe", "-IpmiUser", "admin", "-IpmiPass", "ipmi pwd", "-IpmiPort", "623" },
            FruArgsBuilder.IpmiArgs(new IpmiOptions("ipmitool.exe", "admin", "ipmi pwd")));

    [Fact]
    public void IpmiArgs_Enabled_EmptyToolUserPass_EmitsPortOnly()
        => Assert.Equal(new[] { "-IpmiPort", "623" }, FruArgsBuilder.IpmiArgs(new IpmiOptions(null, null, null)));

    [Fact]
    public void IpmiArgs_Enabled_CustomPort()
    {
        var a = FruArgsBuilder.IpmiArgs(new IpmiOptions("ipmitool.exe", "admin", "p", Port: 10000));
        Assert.Contains("-IpmiPort", a);
        Assert.Contains("10000", a);
    }

    // ---- 组合：Show + IpmiArgs ----
    [Fact]
    public void Show_WithEnabledIpmi_AppendsIpmiArgs()
    {
        var s = FruArgsBuilder.Show("https://10.0.0.10", "admin", "pwd", 0, @"C:\out",
            new IpmiOptions("ipmitool.exe", "admin", "ipmi pwd")).ToCommandLine();
        Assert.EndsWith("-IpmiTool ipmitool.exe -IpmiUser admin -IpmiPass 'ipmi pwd' -IpmiPort 623", s);
    }

    [Fact]
    public void Show_WithDisabledIpmi_AppendsNoIpmi()
    {
        var s = FruArgsBuilder.Show("https://10.0.0.10", "admin", "pwd", 0, @"C:\out",
            new IpmiOptions(null, null, null) { Enabled = false }).ToCommandLine();
        Assert.EndsWith("-NoIpmi", s);
    }

    // ---- 手动 IPMI 优先（-IpmiPreferred） ----
    [Fact]
    public void IpmiArgs_PreferredAppendsFlagWhenEnabled()
    {
        var args = FruArgsBuilder.IpmiArgs(new IpmiOptions("t", null, null, 623, Enabled: true, Preferred: true));
        Assert.Contains("-IpmiPreferred", args);
        Assert.Contains("-IpmiTool", args);
    }

    [Fact]
    public void IpmiArgs_PreferredAbsentByDefault()
    {
        var args = FruArgsBuilder.IpmiArgs(new IpmiOptions("t", null, null, 623, Enabled: true, Preferred: false));
        Assert.DoesNotContain("-IpmiPreferred", args);
    }

    [Fact]
    public void IpmiArgs_PreferredDefaultsToFalseWhenOmitted()
    {
        var args = FruArgsBuilder.IpmiArgs(new IpmiOptions("t", null, null));
        Assert.Contains("-IpmiTool", args);
        Assert.DoesNotContain("-IpmiPreferred", args);
    }

    [Fact]
    public void IpmiArgs_PreferredIgnoredWhenDisabled()
    {
        var args = FruArgsBuilder.IpmiArgs(new IpmiOptions("t", null, null, 623, Enabled: false, Preferred: true));
        Assert.Equal(new[] { "-NoIpmi" }, args);
    }

    [Fact]
    public void Show_WithPreferredIpmi_AppendsFlag()
    {
        var cmd = FruArgsBuilder.Show("https://10.0.0.10", "admin", "p", 0, @"Z:\out",
            new IpmiOptions("t", null, null, 623, Enabled: true, Preferred: true)).ToCommandLine();
        Assert.Contains("-IpmiPreferred", cmd.Split(' '));
    }

    // ---- PsArgs 双形态：常驻会话协议用的 JSON 参数对象（键 = 不含 '-' 的 ps1 参数名） ----
    [Fact]
    public void Show_ToJsonArgs_KeysWithoutDashAndSwitchesAreBool()
    {
        var args = FruArgsBuilder.Show("https://10.0.0.10", "admin", "pwd 123", 0, @"C:\out").ToJsonArgs();

        Assert.Equal(new[] { "Base", "User", "Pass", "Action", "DeviceId", "Json", "Yes", "OutDir" }, args.Keys);
        Assert.Equal("Show", args["Action"]);
        Assert.Equal("0", args["DeviceId"]);
        Assert.IsType<bool>(args["Json"]);
        Assert.Equal(true, args["Yes"]);
    }

    [Fact]
    public void Set_ToJsonArgs_SetItemsAsStringArray_AndEmptyTailOmitted()
    {
        var args = FruArgsBuilder.Set("https://10.0.0.10", "admin", "pwd", 0,
            new[] { "asset_tag=A", "product_serial_number=SN1" }, null, force: false, yes: true,
            @"C:\out", null).ToJsonArgs();

        Assert.Equal(new[] { "asset_tag=A", "product_serial_number=SN1" }, Assert.IsType<string[]>(args["Set"]));
        Assert.False(args.ContainsKey("Force"));
        Assert.False(args.ContainsKey("JsonFile"));
        foreach (var key in args.Keys) { Assert.DoesNotContain("-", key); }
    }

    private static int CountOccurrences(string s, string needle)
    {
        var count = 0;
        var idx = 0;
        while ((idx = s.IndexOf(needle, idx, StringComparison.Ordinal)) >= 0) { count++; idx += needle.Length; }
        return count;
    }
}
