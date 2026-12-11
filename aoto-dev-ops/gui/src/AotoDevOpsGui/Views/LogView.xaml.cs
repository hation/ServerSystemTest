using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using AotoDevOpsGui.Core.Logging;
using ServerTools.Gui.Core;

namespace AotoDevOpsGui.Views;

public partial class LogView : UserControl
{
    private const int MaxLines = 2000;
    private const long MaxInitialBytes = 512 * 1024;

    private static readonly Regex LevelPattern = new(
        @"^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\]\s*\[(INFO|WARN|ERROR)\]",
        RegexOptions.Compiled);

    private readonly List<LogLine> _lines = new();
    private readonly ObservableCollection<string> _visible = new();

    private DispatcherTimer? _timer;
    private long _offset;

    public LogView()
    {
        InitializeComponent();
        LogList.ItemsSource = _visible;
        LevelCombo.ItemsSource = new[] { "全部", "INFO", "WARN", "ERROR" };
        LevelCombo.SelectedIndex = 0;
    }

    internal void Initialize(AppState state)
    {
        StartTimer();
        Refresh();
    }

    internal void Refresh()
    {
        StartTimer();
        if (Poll())
        {
            ApplyFilter();
        }
    }

    private void StartTimer()
    {
        if (_timer is not null)
        {
            return;
        }

        _timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _timer.Tick += OnTick;
        _timer.Start();
    }

    private void OnTick(object? sender, EventArgs e)
    {
        if (Poll())
        {
            ApplyFilter();
        }
    }

    private bool Poll()
    {
        var path = AppLogger.FilePath;
        try
        {
            if (!File.Exists(path))
            {
                StatusText.Text = $"暂无日志文件：{LogRedactor.Redact(path)}";
                return false;
            }

            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            var length = stream.Length;
            if (length < _offset)
            {
                _offset = 0;
                _lines.Clear();
            }

            var skipPartial = false;
            if (_offset == 0 && length > MaxInitialBytes)
            {
                _offset = length - MaxInitialBytes;
                skipPartial = true;
            }

            if (length <= _offset)
            {
                StatusText.Text = $"{LogRedactor.Redact(path)}（{_lines.Count} 行）";
                return false;
            }

            stream.Position = _offset;
            var buffer = new byte[length - _offset];
            var read = 0;
            while (read < buffer.Length)
            {
                var count = stream.Read(buffer, read, buffer.Length - read);
                if (count == 0)
                {
                    break;
                }

                read += count;
            }

            if (read == 0)
            {
                return false;
            }

            var start = 0;
            if (skipPartial)
            {
                var firstNewline = Array.IndexOf(buffer, (byte)'\n', 0, read);
                if (firstNewline < 0)
                {
                    return false;
                }

                start = firstNewline + 1;
            }

            var lastNewline = Array.LastIndexOf(buffer, (byte)'\n', read - 1);
            if (lastNewline < start)
            {
                return false;
            }

            var consumed = lastNewline + 1;
            _offset += consumed;

            var text = Encoding.UTF8.GetString(buffer, start, consumed - start);
            foreach (var raw in text.Split('\n'))
            {
                var line = raw.TrimEnd('\r');
                if (line.Length == 0)
                {
                    continue;
                }

                _lines.Add(ParseLine(line));
            }

            if (_lines.Count > MaxLines)
            {
                _lines.RemoveRange(0, _lines.Count - MaxLines);
            }

            StatusText.Text = $"{LogRedactor.Redact(path)}（{_lines.Count} 行，最多显示 {MaxLines} 行）";
            return true;
        }
        catch (IOException)
        {
            return false;
        }
        catch (UnauthorizedAccessException)
        {
            StatusText.Text = "日志文件无法读取（权限不足）。";
            return false;
        }
    }

    private static LogLine ParseLine(string raw)
    {
        var text = LogRedactor.Redact(raw);
        var match = LevelPattern.Match(text);
        var level = match.Success ? match.Groups[1].Value : "INFO";
        return new LogLine(level, text);
    }

    private void OnFilterChanged(object sender, RoutedEventArgs e) => ApplyFilter();

    private void ApplyFilter()
    {
        if (LevelCombo is null || SearchBox is null)
        {
            return;
        }

        var level = LevelCombo.SelectedItem as string ?? "全部";
        var keyword = SearchBox.Text.Trim();

        _visible.Clear();
        foreach (var line in _lines)
        {
            if (level != "全部" && !string.Equals(line.Level, level, StringComparison.Ordinal))
            {
                continue;
            }

            if (keyword.Length > 0 && !line.Text.Contains(keyword, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            _visible.Add(line.Text);
        }
    }

    private void OnCopyClick(object sender, RoutedEventArgs e)
    {
        var text = LogList.SelectedItem as string;
        if (string.IsNullOrEmpty(text))
        {
            text = string.Join(Environment.NewLine, _visible);
        }

        if (string.IsNullOrEmpty(text))
        {
            return;
        }

        try
        {
            Clipboard.SetText(text);
            StatusText.Text = "已复制所选日志。";
        }
        catch (Exception ex) when (ex is System.Runtime.InteropServices.COMException or ExternalException)
        {
            StatusText.Text = "复制失败：剪贴板暂不可用。";
        }
    }

    private void OnOpenDirectoryClick(object sender, RoutedEventArgs e)
    {
        try
        {
            Directory.CreateDirectory(AppLogger.DirectoryPath);
            Process.Start(new ProcessStartInfo(AppLogger.DirectoryPath) { UseShellExecute = true });
        }
        catch (Exception ex) when (ex is Win32Exception or IOException or UnauthorizedAccessException)
        {
            StatusText.Text = $"无法打开日志目录：{LogRedactor.Redact(ex.Message)}";
        }
    }

    private sealed record LogLine(string Level, string Text);
}
