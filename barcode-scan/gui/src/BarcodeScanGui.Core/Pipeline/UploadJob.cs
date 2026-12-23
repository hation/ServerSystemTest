namespace BarcodeScanGui.Core.Pipeline;

public sealed record UploadJob(string FilePath, string ImageName, int UploadOrder);
