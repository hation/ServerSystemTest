namespace BarcodeScanGui.Core.Pipeline;

/// <param name="BatchId">来源批次标识：由 <c>ScanSession</c> 在收到上传时按当前批次填写，随识别结果透传以便防串批。</param>
public sealed record UploadJob(string FilePath, string ImageName, int UploadOrder, string BatchId = "");
