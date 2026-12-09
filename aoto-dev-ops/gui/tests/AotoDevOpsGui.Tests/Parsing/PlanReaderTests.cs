using AotoDevOpsGui.Core.Parsing;

namespace AotoDevOpsGui.Tests.Parsing;

public sealed class PlanReaderTests
{
    [Fact]
    public void ReadsAllGoldenSampleFields()
    {
        var plan = new PlanReader().Read(FixturePath("plan.json"));

        Assert.Equal("20261210-064850", plan.PlanId);
        Assert.Equal("windows", plan.Os);
        Assert.False(string.IsNullOrWhiteSpace(plan.Iso));
        Assert.NotNull(plan.Share);
        Assert.Equal("share", plan.Share!.CredentialRef);
        Assert.NotNull(plan.Raid);
        Assert.Equal("auto", plan.Raid!.Mode);
        Assert.Equal("RAID1", plan.Raid.Level);
        Assert.True(plan.Raid.CreateIfAbsent);
        Assert.NotNull(plan.Firmware);
        Assert.Equal("3.31", plan.Firmware!.MinHdm);
        Assert.Equal("gate", plan.Firmware.OnUnsupported);
        Assert.NotNull(plan.Windows);
        Assert.Equal("Windows Server 2022 SERVERSTANDARD", plan.Windows!.ImageName);
        Assert.Equal(2, plan.Hosts.Count);

        var host = plan.Hosts[0];
        Assert.Equal("192.168.1.12", host.Ip);
        Assert.Equal("H3C", host.Brand);
        Assert.Equal("node-012", host.Hostname);
        Assert.Equal("192.168.1.12", host.BmcCredRef);
        Assert.Equal(0, host.DiskIndex);
        Assert.False(host.AllowReinstall);
        Assert.True(host.Allowed);
        Assert.Equal("DISCOVERED", host.State);
        Assert.Equal(0, host.Attempts);
        Assert.Equal("Windows Server 2022 SERVERSTANDARD", host.ImageName);
    }

    [Fact]
    public void ToleratesUnknownFieldsAndKeepsRawNodes()
    {
        const string json = """
            {
              "planId": "p1",
              "os": "windows",
              "share": { "path": "D:\\share", "unc": "\\\\srv\\share", "credentialRef": "share", "future": 42 },
              "raid": { "mode": "auto", "level": "RAID1", "createIfAbsent": false, "future": "x" },
              "firmware": { "minHdm": "3.31", "onUnsupported": "gate", "future": true },
              "windows": { "imageName": "Windows Server 2022 SERVERSTANDARD", "future": "y" },
              "hosts": [
                {
                  "ip": "10.0.0.1",
                  "brand": "H3C",
                  "hostname": "node-1",
                  "bmcCredRef": "10.0.0.1",
                  "diskIndex": 0,
                  "allowReinstall": true,
                  "allowed": true,
                  "state": "DONE_UNVERIFIED",
                  "attempts": 1,
                  "reason": "",
                  "startedAt": "2026-12-10T00:00:00+08:00",
                  "finishedAt": "2026-12-10T00:01:00+08:00",
                  "evidence": "MOCK",
                  "imageName": "custom-image",
                  "note": "unknown host field"
                }
              ],
              "futureTopLevel": { "a": 1 }
            }
            """;

        var plan = PlanReader.Parse(json);

        Assert.Equal("p1", plan.PlanId);
        Assert.Single(plan.Hosts);
        Assert.Equal("DONE_UNVERIFIED", plan.Hosts[0].State);
        Assert.Equal("custom-image", plan.Hosts[0].ImageName);
        Assert.Equal("unknown host field", plan.Hosts[0].Note);
        Assert.NotNull(plan.Raw);
        Assert.Equal(42, plan.Raw!["share"]!["future"]!.GetValue<int>());
        Assert.Equal(1, plan.Raw["futureTopLevel"]!["a"]!.GetValue<int>());
    }

    [Fact]
    public void OptionalSectionsAreNullWhenAbsent()
    {
        var plan = PlanReader.Parse("""{"planId":"p1","os":"windows","hosts":[]}""");

        Assert.Null(plan.Share);
        Assert.Null(plan.Raid);
        Assert.Null(plan.Firmware);
        Assert.Null(plan.Windows);
        Assert.Empty(plan.Hosts);
    }

    [Fact]
    public void MissingHostsProducesEmptyList()
    {
        var plan = PlanReader.Parse("""{"planId":"p1","os":"windows"}""");

        Assert.NotNull(plan.Hosts);
        Assert.Empty(plan.Hosts);
    }

    [Fact]
    public void ThrowsForBrokenFile()
    {
        Assert.ThrowsAny<Exception>(() => PlanReader.Parse("{\"planId\":\"p1\",\"hosts\":[}"));
    }

    private static string FixturePath(string name)
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null && !Directory.Exists(Path.Combine(dir.FullName, "Fixtures")))
        {
            dir = dir.Parent;
        }

        Assert.NotNull(dir);
        return Path.Combine(dir!.FullName, "Fixtures", name);
    }
}
