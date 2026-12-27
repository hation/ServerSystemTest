using System.Text.Json.Nodes;
using AotoDevOpsGui.Core.Config;
using AotoDevOpsGui.Core.Models;

namespace AotoDevOpsGui.Tests.Config;

public sealed class DeployProfileServiceTests
{
    private const string SampleJson = """
        {
          "share": {
            "path": "D:\\osdeploy\\share",
            "unc": "\\\\192.168.1.50\\OSDEPLOY",
            "credentialRef": "share"
          },
          "raid": {
            "mode": "auto",
            "level": "RAID1",
            "createIfAbsent": true
          },
          "firmware": {
            "minHdm": "3.31",
            "onUnsupported": "gate"
          },
          "windows": {
            "imageName": "Windows Server 2022 SERVERSTANDARD"
          }
        }
        """;

    [Fact]
    public void LoadReadsSampleDefaults()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", SampleJson);

        var profile = new DeployProfileService().Load(path);

        Assert.Equal(@"D:\osdeploy\share", profile.SharePath);
        Assert.Equal(@"\\192.168.1.50\OSDEPLOY", profile.ShareUnc);
        Assert.Equal("share", profile.ShareCredentialRef);
        Assert.Equal("auto", profile.RaidMode);
        Assert.Equal("RAID1", profile.RaidLevel);
        Assert.True(profile.RaidCreateIfAbsent);
        Assert.Equal("3.31", profile.FirmwareMinHdm);
        Assert.Equal("gate", profile.FirmwareOnUnsupported);
        Assert.Equal("Windows Server 2022 SERVERSTANDARD", profile.WindowsImageName);
        Assert.NotNull(profile.Raw);
    }

    [Fact]
    public void LoadAppliesCliDefaultsWhenFieldsMissing()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", "{}");

        var profile = new DeployProfileService().Load(path);

        Assert.Equal(string.Empty, profile.SharePath);
        Assert.Equal("share", profile.ShareCredentialRef);
        Assert.Equal("auto", profile.RaidMode);
        Assert.Equal("RAID1", profile.RaidLevel);
        Assert.True(profile.RaidCreateIfAbsent);
        Assert.Equal("3.31", profile.FirmwareMinHdm);
        Assert.Equal("gate", profile.FirmwareOnUnsupported);
        Assert.Equal("Windows Server 2022 SERVERSTANDARD", profile.WindowsImageName);
    }

    [Fact]
    public void SavePreservesUnknownCallbackAndNestedFields()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText(
            "deploy.json",
            """
            {
              "share": { "path": "D:\\share", "unc": "\\\\srv\\share", "credentialRef": "share", "future": "keep" },
              "raid": { "mode": "auto", "level": "RAID1", "createIfAbsent": true },
              "firmware": { "minHdm": "3.31", "onUnsupported": "gate" },
              "windows": { "imageName": "Windows Server 2022 SERVERSTANDARD" },
              "callback": { "url": "https://example.test/hook", "token": "abc" }
            }
            """);
        var target = Path.Combine(temp.Path, "saved.json");
        var service = new DeployProfileService();
        var profile = service.Load(source);
        profile.SharePath = @"D:\share2";
        profile.WindowsImageName = "Windows Server 2022 DATACENTER";

        service.Save(target, profile);

        var root = JsonNode.Parse(File.ReadAllText(target))!.AsObject();
        Assert.Equal(@"D:\share2", root["share"]!["path"]!.GetValue<string>());
        Assert.Equal("keep", root["share"]!["future"]!.GetValue<string>());
        Assert.Equal("https://example.test/hook", root["callback"]!["url"]!.GetValue<string>());
        Assert.Equal("abc", root["callback"]!["token"]!.GetValue<string>());
        Assert.Equal("Windows Server 2022 DATACENTER", root["windows"]!["imageName"]!.GetValue<string>());
    }

    [Fact]
    public void SavePreservesUnknownRootCallbackValue()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText("deploy.json", """{ "callback": "https://example.test/hook" }""");
        var target = Path.Combine(temp.Path, "saved.json");
        var service = new DeployProfileService();

        service.Save(target, service.Load(source));

        var root = JsonNode.Parse(File.ReadAllText(target))!.AsObject();
        Assert.Equal("https://example.test/hook", root["callback"]!.GetValue<string>());
    }

    [Fact]
    public void ValidatePassesWhenIsoParentEqualsSharePath()
    {
        using var temp = new TempDirectory();
        var share = Path.Combine(temp.Path, "share");
        Directory.CreateDirectory(share);
        var iso = Path.Combine(share, "image.iso");
        var profile = new DeployProfile { SharePath = share };

        var errors = new DeployProfileService().Validate(profile, "kylin", iso);

        Assert.Empty(errors);
    }

    [Fact]
    public void ValidateFailsWhenIsoIsInSubdirectoryOfSharePath()
    {
        using var temp = new TempDirectory();
        var share = Path.Combine(temp.Path, "share");
        var sub = Path.Combine(share, "sub");
        Directory.CreateDirectory(sub);
        var iso = Path.Combine(sub, "image.iso");
        var profile = new DeployProfile { SharePath = share };

        var errors = new DeployProfileService().Validate(profile, "kylin", iso);

        Assert.Contains(errors, e => e.Contains("父目录", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateRejectsRelativeSharePath()
    {
        var profile = new DeployProfile { SharePath = @"relative\share" };

        var errors = new DeployProfileService().Validate(profile, "kylin", string.Empty);

        Assert.Contains(errors, e => e.Contains("绝对路径", StringComparison.Ordinal));
    }

    [Fact]
    public void SaveReplacesAtomicallyAndKeepsBackup()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", """{ "callback": "old-hook" }""");
        var service = new DeployProfileService();

        service.Save(path, new DeployProfile { SharePath = @"D:\share" });

        var backup = path + ".bak";
        Assert.True(File.Exists(backup));
        Assert.Contains("old-hook", File.ReadAllText(backup));
        var root = JsonNode.Parse(File.ReadAllText(path))!.AsObject();
        Assert.Equal(@"D:\share", root["share"]!["path"]!.GetValue<string>());
        Assert.Empty(Directory.GetFiles(temp.Path, "*.tmp-*"));
    }

    [Fact]
    public void LoadThrowsOnEmptyFile()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", "   \r\n");

        Assert.Throws<InvalidDataException>(() => new DeployProfileService().Load(path));
    }

    [Fact]
    public void LoadThrowsWhenRootIsNotJsonObject()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", "[1, 2, 3]");

        Assert.Throws<InvalidDataException>(() => new DeployProfileService().Load(path));
    }

    [Fact]
    public void ValidateReportsSharePathAndIsoPathErrorsSeparately()
    {
        var service = new DeployProfileService();
        var shareErrors = service.Validate(
            new DeployProfile { SharePath = "C:\\bad\0path" },
            "kylin",
            @"C:\share\image.iso");
        var isoErrors = service.Validate(
            new DeployProfile { SharePath = @"C:\share" },
            "kylin",
            "\0bad.iso");

        Assert.Contains(shareErrors, e => e.Contains("share.path", StringComparison.Ordinal));
        Assert.DoesNotContain(shareErrors, e => e.Contains("ISO 路径非法", StringComparison.Ordinal));
        Assert.Contains(isoErrors, e => e.Contains("ISO 路径非法", StringComparison.Ordinal));
    }

    [Fact]
    public void ValidateWindowsRequiresImageName()
    {
        using var temp = new TempDirectory();
        var share = Path.Combine(temp.Path, "share");
        Directory.CreateDirectory(share);
        var iso = Path.Combine(share, "image.iso");
        var profile = new DeployProfile { SharePath = share, WindowsImageName = string.Empty };

        var errors = new DeployProfileService().Validate(profile, "windows", iso);

        Assert.Contains(errors, e => e.Contains("imageName", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void ValidateKylinDoesNotRequireImageName()
    {
        using var temp = new TempDirectory();
        var share = Path.Combine(temp.Path, "share");
        Directory.CreateDirectory(share);
        var iso = Path.Combine(share, "image.iso");
        var profile = new DeployProfile { SharePath = share, WindowsImageName = string.Empty };

        var errors = new DeployProfileService().Validate(profile, "kylin", iso);

        Assert.Empty(errors);
    }

    [Fact]
    public void SaveThenLoadRoundTripsAllKnownFieldsAndKeepsCallback()
    {
        using var temp = new TempDirectory();
        var path = Path.Combine(temp.Path, "deploy.json");
        var service = new DeployProfileService();
        var profile = new DeployProfile
        {
            SharePath = @"\\10.0.0.9\share",
            ShareUnc = @"\\10.0.0.9\share",
            ShareCredentialRef = "share",
            RaidMode = "manual",
            RaidLevel = "RAID5",
            RaidCreateIfAbsent = false,
            FirmwareMinHdm = "3.40",
            FirmwareOnUnsupported = "skip",
            WindowsImageName = "Windows Server 2022 DATACENTER",
            Raw = JsonNode.Parse(
                """
                {
                  "callback": { "url": "http://10.0.0.9/hook", "token": "abc" },
                  "custom": { "keep": true }
                }
                """) as JsonObject,
        };

        service.Save(path, profile);
        var loaded = service.Load(path);

        Assert.Equal(profile.SharePath, loaded.SharePath);
        Assert.Equal(profile.ShareUnc, loaded.ShareUnc);
        Assert.Equal(profile.RaidMode, loaded.RaidMode);
        Assert.Equal(profile.RaidLevel, loaded.RaidLevel);
        Assert.False(loaded.RaidCreateIfAbsent);
        Assert.Equal(profile.FirmwareMinHdm, loaded.FirmwareMinHdm);
        Assert.Equal(profile.FirmwareOnUnsupported, loaded.FirmwareOnUnsupported);
        Assert.Equal(profile.WindowsImageName, loaded.WindowsImageName);

        var root = JsonNode.Parse(File.ReadAllText(path)) as JsonObject;
        Assert.Equal("http://10.0.0.9/hook", root?["callback"]?["url"]?.GetValue<string>());
        Assert.Equal("abc", root?["callback"]?["token"]?.GetValue<string>());
        Assert.True(root?["custom"]?["keep"]?.GetValue<bool>());
    }

    [Fact]
    public void LoadLeavesCallbackEmptyWhenMissing()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", """{ "share": { "path": "D:\\share" } }""");

        var profile = new DeployProfileService().Load(path);

        Assert.True(string.IsNullOrEmpty(profile.CallbackJson));
    }

    [Fact]
    public void SaveThenLoadRoundTripsEditedCallback()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText("deploy.json", """{ "callback": { "url": "https://old.test/hook" } }""");
        var target = Path.Combine(temp.Path, "saved.json");
        var service = new DeployProfileService();
        var profile = service.Load(source);
        Assert.Equal("https://old.test/hook", JsonNode.Parse(profile.CallbackJson!)!["url"]!.GetValue<string>());

        profile.SharePath = @"D:\share";
        profile.CallbackJson = """{ "url": "https://new.test/hook", "retries": 3 }""";
        service.Save(target, profile);

        var root = JsonNode.Parse(File.ReadAllText(target))!.AsObject();
        Assert.Equal("https://new.test/hook", root["callback"]!["url"]!.GetValue<string>());
        Assert.Equal(3, root["callback"]!["retries"]!.GetValue<int>());

        var loaded = service.Load(target);
        Assert.True(JsonNode.DeepEquals(
            JsonNode.Parse(profile.CallbackJson),
            JsonNode.Parse(loaded.CallbackJson!)));
    }

    [Fact]
    public void SaveRemovesCallbackWhenCleared()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText(
            "deploy.json",
            """{ "share": { "path": "D:\\share" }, "callback": { "url": "https://old.test/hook" } }""");
        var target = Path.Combine(temp.Path, "saved.json");
        var service = new DeployProfileService();
        var profile = service.Load(source);

        profile.CallbackJson = "   ";
        service.Save(target, profile);

        var root = JsonNode.Parse(File.ReadAllText(target))!.AsObject();
        Assert.False(root.ContainsKey("callback"));
    }

    [Theory]
    [InlineData("{ not json")]
    [InlineData("null")]
    public void ValidateRejectsInvalidCallbackJson(string callbackJson)
    {
        using var temp = new TempDirectory();
        var share = Path.Combine(temp.Path, "share");
        Directory.CreateDirectory(share);
        var profile = new DeployProfile { SharePath = share, CallbackJson = callbackJson };

        var errors = new DeployProfileService().Validate(profile, "kylin", string.Empty);

        Assert.Contains(errors, e => e.Contains("callback", StringComparison.Ordinal));
    }

    [Fact]
    public void LoadAppliesTemplateDefaultsWhenMissing()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", "{}");

        var profile = new DeployProfileService().Load(path);

        Assert.Equal("kylin-v10sp3-desktop", profile.KylinTemplate);
        Assert.Equal("windows-server2022", profile.WindowsTemplate);
    }

    [Fact]
    public void LoadReadsTemplatesObjectAndFallsBackOnBlank()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText(
            "deploy.json",
            """
            {
              "templates": { "kylin": "kylin-v10sp3-minimal", "windows": "   " }
            }
            """);

        var profile = new DeployProfileService().Load(path);

        Assert.Equal("kylin-v10sp3-minimal", profile.KylinTemplate);
        Assert.Equal("windows-server2022", profile.WindowsTemplate);
    }

    [Fact]
    public void LoadSampleWithoutTemplatesKeepsDefaults()
    {
        using var temp = new TempDirectory();
        var path = temp.WriteText("deploy.json", SampleJson);

        var profile = new DeployProfileService().Load(path);

        Assert.Equal("kylin-v10sp3-desktop", profile.KylinTemplate);
        Assert.Equal("windows-server2022", profile.WindowsTemplate);
    }

    [Fact]
    public void SaveWritesTemplatesObjectAndPreservesUnknownKeys()
    {
        using var temp = new TempDirectory();
        var source = temp.WriteText(
            "deploy.json",
            """
            {
              "templates": { "kylin": "kylin-v10sp3-minimal", "future": "keep-me" },
              "customRoot": { "keep": true }
            }
            """);
        var target = Path.Combine(temp.Path, "saved.json");
        var service = new DeployProfileService();
        var profile = service.Load(source);
        profile.KylinTemplate = "kylin-custom";
        profile.WindowsTemplate = "windows-server2022";

        service.Save(target, profile);

        var root = JsonNode.Parse(File.ReadAllText(target))!.AsObject();
        var templates = root["templates"]!.AsObject();
        Assert.Equal("kylin-custom", templates["kylin"]!.GetValue<string>());
        Assert.Equal("windows-server2022", templates["windows"]!.GetValue<string>());
        Assert.Equal("keep-me", templates["future"]!.GetValue<string>());
        Assert.True(root["customRoot"]!["keep"]!.GetValue<bool>());
    }

    private sealed class TempDirectory : IDisposable
    {
        public TempDirectory()
        {
            Path = System.IO.Path.Combine(
                System.IO.Path.GetTempPath(),
                "AotoDevOpsGuiTests",
                Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(Path);
        }

        public string Path { get; }

        public string WriteText(string name, string content)
        {
            var full = System.IO.Path.Combine(Path, name);
            File.WriteAllText(full, content);
            return full;
        }

        public void Dispose()
        {
            try
            {
                if (Directory.Exists(Path))
                {
                    Directory.Delete(Path, recursive: true);
                }
            }
            catch (IOException)
            {
                // 测试清理失败不掩盖断言结果
            }
        }
    }
}
