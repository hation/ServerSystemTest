namespace BarcodeScanGui.Core.Scanning;

public record BarcodeHit(string Text, string Format, int IndexInImage, int X, int Y, int Width, int Height);
