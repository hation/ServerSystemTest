using ServerRestore.Core;

namespace ServerRestore.Tests;

public class ResultTests
{
    [Fact]
    public void Ok_exposes_value_and_flags()
    {
        var r = Result<int>.Ok(7);
        Assert.True(r.IsOk);
        Assert.False(r.IsMissing);
        Assert.Equal(7, r.Value);
    }

    [Fact]
    public void Missing_is_not_error()
    {
        var r = Result<int>.Missing("no raid card");
        Assert.False(r.IsOk);
        Assert.True(r.IsMissing);
        Assert.Equal("no raid card", r.Error);
    }

    [Fact]
    public void Fail_carries_error()
    {
        var r = Result<int>.Fail("http 500");
        Assert.False(r.IsOk);
        Assert.False(r.IsMissing);
        Assert.Equal("http 500", r.Error);
    }

    [Fact]
    public void Missing_and_Fail_reject_null_reason()
    {
        Assert.Throws<ArgumentNullException>(() => Result<int>.Missing(null!));
        Assert.Throws<ArgumentNullException>(() => Result<int>.Fail(null!));
    }
}
