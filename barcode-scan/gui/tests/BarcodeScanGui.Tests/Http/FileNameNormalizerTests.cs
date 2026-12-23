using BarcodeScanGui.Core.Http;

namespace BarcodeScanGui.Tests.Http;

public class FileNameNormalizerTests
{
    [Fact]
    public void Normalize_TraversalPathWithSpacesAndAngleBrackets_Flattened()
    {
        Assert.Equal("etc_pa_ss_a_b_c.jpg", FileNameNormalizer.Normalize(@"..\..\etc\pa ss\a<b>c.jpg"));
    }

    [Fact]
    public void Normalize_ForwardAndBackSeparators_Flattened()
    {
        Assert.Equal("etc_pa_ss_a.jpg", FileNameNormalizer.Normalize("etc/pa ss\\a.jpg"));
    }

    [Fact]
    public void Normalize_UpperExtension_ForcedToLowerJpg()
    {
        Assert.Equal("IMG_0001.jpg", FileNameNormalizer.Normalize("IMG_0001.JPG"));
    }

    [Fact]
    public void Normalize_OtherExtension_ReplacedByJpg()
    {
        Assert.Equal("photo.jpg", FileNameNormalizer.Normalize("photo.png"));
    }

    [Fact]
    public void Normalize_NoExtension_GetsJpg()
    {
        Assert.Equal("capture.jpg", FileNameNormalizer.Normalize("capture"));
    }

    [Fact]
    public void Normalize_ChineseName_Preserved()
    {
        Assert.Equal("拍照_001.jpg", FileNameNormalizer.Normalize("拍照 001.PNG"));
    }

    [Fact]
    public void Normalize_ControlChars_Removed()
    {
        Assert.Equal("IMG_0002.jpg", FileNameNormalizer.Normalize("IMG\u0001_0002.jpg"));
    }

    [Fact]
    public void Normalize_RunsOfIllegalChars_BecomeSingleUnderscore()
    {
        Assert.Equal("a_b.jpg", FileNameNormalizer.Normalize("a?*:\"<>|b.jpg"));
    }

    [Fact]
    public void Normalize_TrailingSpacesDotsUnderscores_Trimmed()
    {
        Assert.Equal("scan.jpg", FileNameNormalizer.Normalize("scan  .jpg"));
        Assert.Equal("scan.jpg", FileNameNormalizer.Normalize("__scan__.jpg"));
    }

    [Fact]
    public void Normalize_BodyLongerThanSixty_Truncated()
    {
        var result = FileNameNormalizer.Normalize(new string('a', 100) + ".jpg");

        Assert.Equal(new string('a', 60) + ".jpg", result);
        Assert.Equal(64, result.Length);
    }

    [Fact]
    public void Normalize_DriveLetterPath_Flattened()
    {
        Assert.Equal("C_temp_photo.jpg", FileNameNormalizer.Normalize(@"C:\temp\photo.png"));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(@"..\..\")]
    [InlineData(".jpg")]
    [InlineData("..")]
    public void Normalize_EmptyOrOnlyTraversal_FallsBackToImageJpg(string rawName)
    {
        Assert.Equal("image.jpg", FileNameNormalizer.Normalize(rawName));
    }

    [Fact]
    public void Normalize_Null_FallsBackToImageJpg()
    {
        Assert.Equal("image.jpg", FileNameNormalizer.Normalize(null!));
    }

    [Fact]
    public void Normalize_WindowsReservedDeviceNames_PrefixedWithUnderscore()
    {
        Assert.Equal("_con.jpg", FileNameNormalizer.Normalize("con"));
        Assert.Equal("_NUL.jpg", FileNameNormalizer.Normalize("NUL.jpg"));
        Assert.Equal("_com3.jpg", FileNameNormalizer.Normalize("com3"));
    }

    [Fact]
    public void MakeUnique_NoCollision_ReturnsSameName()
    {
        Assert.Equal("a.jpg", FileNameNormalizer.MakeUnique("a.jpg", Array.Empty<string>()));
        Assert.Equal("a.jpg", FileNameNormalizer.MakeUnique("a.jpg", new[] { "b.jpg" }));
    }

    [Fact]
    public void MakeUnique_BaseCollision_AppendsTwo()
    {
        Assert.Equal("a (2).jpg", FileNameNormalizer.MakeUnique("a.jpg", new[] { "a.jpg" }));
    }

    [Fact]
    public void MakeUnique_SecondCollision_AppendsThree()
    {
        Assert.Equal(
            "a (3).jpg",
            FileNameNormalizer.MakeUnique("a.jpg", new[] { "a.jpg", "a (2).jpg" }));
    }

    [Fact]
    public void MakeUnique_ThirdCollision_AppendsFour()
    {
        Assert.Equal(
            "IMG_0001 (4).jpg",
            FileNameNormalizer.MakeUnique(
                "IMG_0001.jpg",
                new[] { "IMG_0001.jpg", "IMG_0001 (2).jpg", "IMG_0001 (3).jpg" }));
    }

    [Fact]
    public void MakeUnique_CaseInsensitive_CollisionDetected()
    {
        Assert.Equal("a (2).jpg", FileNameNormalizer.MakeUnique("a.jpg", new[] { "A.JPG" }));
    }

    [Fact]
    public void MakeUnique_OnlyNumberedNameExists_KeepsBaseName()
    {
        Assert.Equal("a.jpg", FileNameNormalizer.MakeUnique("a.jpg", new[] { "a (2).jpg" }));
    }

    [Fact]
    public void MakeUnique_NullExistingNames_Throws()
    {
        Assert.Throws<ArgumentNullException>(() => FileNameNormalizer.MakeUnique("a.jpg", null!));
    }

    [Fact]
    public void MakeUnique_NullNormalized_Throws()
    {
        Assert.Throws<ArgumentNullException>(() => FileNameNormalizer.MakeUnique(null!, Array.Empty<string>()));
    }
}
