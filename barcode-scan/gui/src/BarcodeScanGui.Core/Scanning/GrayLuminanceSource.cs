using ZXing;

namespace BarcodeScanGui.Core.Scanning;

/// <summary>
/// 由 8bit 灰度数组（<c>1 字节/像素</c>，行优先、无行尾填充）构造的 <see cref="LuminanceSource"/>，
/// 直接喂给 ZXing，省掉 BGRA32 的 4 倍内存与逐像素转换。
/// <para>
/// 继承 <see cref="BaseLuminanceSource"/> 而不是直接继承 <see cref="LuminanceSource"/>：ZXing 的
/// <c>GenericMultipleBarcodeReader</c> 找到码后会调用 <c>BinaryBitmap.crop(...)</c> 继续在这一块里找更多码，
/// 而基类 <see cref="LuminanceSource.crop"/> 默认抛 <c>NotSupportedException</c>，会让整次解码直接失败。
/// <c>BaseLuminanceSource</c> 提供 crop / rotate 的通用实现，只需重写 <see cref="CreateLuminanceSource"/> 返回同一类型的灰度源。
/// </para>
/// </summary>
public sealed class GrayLuminanceSource : BaseLuminanceSource
{
    private readonly byte[] _gray;

    public GrayLuminanceSource(byte[] gray, int width, int height)
        : base(Validate(gray, width, height), width, height)
    {
        _gray = gray;
    }

    /// <summary>基类会对传入数组做防御性拷贝，这里仍暴露调用方原始数组，保持"零额外拷贝"的语义。</summary>
    public override byte[] Matrix => _gray;

    /// <summary>crop / rotate 时由基类回调：产出的仍是灰度源，保持 8bit 语义。</summary>
    protected override LuminanceSource CreateLuminanceSource(byte[] luminanceArray, int width, int height) =>
        new GrayLuminanceSource(luminanceArray, width, height);

    private static byte[] Validate(byte[] gray, int width, int height)
    {
        ArgumentNullException.ThrowIfNull(gray);

        if (width <= 0 || height <= 0)
        {
            throw new ArgumentOutOfRangeException(nameof(width), "宽高必须大于 0。");
        }

        if (gray.Length < (long)width * height)
        {
            throw new ArgumentException("灰度缓冲长度不足 width*height。", nameof(gray));
        }

        return gray;
    }
}
