using System.Globalization;
using System.IO;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using BarcodeScanGui.Assets;
using BarcodeScanGui.Core.Diagnostics;
using BarcodeScanGui.Core.Http;
using BarcodeScanGui.Core.Models;
using BarcodeScanGui.Core.Network;
using BarcodeScanGui.Core.Pipeline;
using BarcodeScanGui.Core.Presentation;
using BarcodeScanGui.Core.Scanning;
using BarcodeScanGui.Core.Server;
using BarcodeScanGui.Core.Storage;
using BarcodeScanGui.Imaging;

namespace BarcodeScanGui.Services;

/// <summary>
/// 一次扫描会话：选端口、起上传服务、跑识别管线、按批次归档结果。
/// <para>线程约定：<see cref="StartAsync"/> 之外的公共成员只允许在界面线程调用；
/// <c>onResult</c> / <c>onStatus</c> 由服务或 worker 线程触发，调用方必须自行切回 <c>Dispatcher</c>。</para>
/// </summary>
public sealed class ScanSession : IAsyncDisposable
{
    private const int DefaultStartPort = 8765;
    private const int PortAttempts = 11;
    private const int DisposeWaitMilliseconds = 3000;
    private const string LogFolderName = "BarcodeScanGui";
    private const string SessionLogFileName = "session.log";

    // 在途像素预算：与 ScanPipeline 默认值一致（64MP≈8 张 8MP 或 2 张 32MP 同时解码）。
    private const long PixelBudget = ScanPipeline.DefaultPixelBudget;

    // 像素成本估算：上传时不做图片头解析，只能按文件字节数粗估（JPEG 压缩比通常 3～10 字节/像素），
    // 再夹到 [4MP, 64MP]，保证小图不会被算成 0、超大图不会独占整份预算。
    private const long BytesPerPixelEstimate = 3;
    private const long MinPixelCost = 4_000_000;
    private const long MaxPixelCost = 64_000_000;

    // 拿不到文件大小时退回的保守估计（12MP 常见手机照片量级）。
    private const long FallbackPixelCost = 12_000_000;

    // 桌面端解码不再额外缩放（v2 口径）：照片按原分辨率转灰度，异常大图由 DecodeOptions.MaxDecodeEdge 兜底。
    private const int DesktopDecodeMaxEdge = 0;

    // 进程启动后只清理一次 %TEMP% 下旧进程遗留的批次临时目录。
    private static int _tempCleanupDone;

    private sealed class Batch
    {
        public Batch(string directory)
        {
            Directory = directory;
            Id = Path.GetFileName(directory);
            ImagesDirectory = Path.Combine(directory, BatchPaths.ImagesFolderName);
            TempDirectory = Path.Combine(
                Path.GetTempPath(),
                BatchPaths.FallbackRootFolderName,
                Path.GetFileName(directory));
        }

        public string Directory { get; }

        /// <summary>批次标识（批次目录名，同一输出根下唯一）：用于丢弃旧批次的在途识别结果。</summary>
        public string Id { get; }

        public string ImagesDirectory { get; }

        /// <summary>关闭「保存原图」时的临时落盘目录（识别完即删）。</summary>
        public string TempDirectory { get; }

        public object Sync { get; } = new();

        public List<ScanResult> Results { get; } = new();

        public int UploadedCount { get; set; }

        public int NextUploadOrder { get; set; }

        public bool Done { get; set; }
    }

    private readonly string _outputRoot;
    private readonly string _token;
    private readonly Action<ScanResult> _onResult;
    private readonly Action<string> _onStatus;
    private readonly ScanPipeline _pipeline;
    private readonly DecodeLogWriter _decodeLog;
    private readonly SemaphoreSlim _serverGate = new(1, 1);

    private volatile Batch _batch;
    private volatile IReadOnlyList<NetworkCandidate> _candidates;
    private volatile UploadServer? _server;
    private volatile UploadServerOptions _options = null!;
    private NetworkCandidate? _selected;
    private int _startPort = DefaultStartPort;
    private int _maxEdge;
    private volatile bool _saveOriginals = true;
    private int _disposed;

    private ScanSession(
        string outputRoot,
        string token,
        Batch batch,
        IReadOnlyList<NetworkCandidate> candidates,
        Action<ScanResult> onResult,
        Action<string> onStatus)
    {
        _outputRoot = outputRoot;
        _token = token;
        _batch = batch;
        _candidates = candidates;
        _selected = candidates.Count > 0 ? candidates[0] : null;
        _onResult = onResult;
        _onStatus = onStatus;
        _decodeLog = new DecodeLogWriter(LogDirectory);
        _pipeline = new ScanPipeline(
            ScanPipeline.DefaultWorkerCount(Environment.ProcessorCount),
            DecodeAsync,
            OnPipelineResult,
            PixelBudget,
            EstimatePixelCost);
    }

    /// <summary>访问链接变化（切换网卡 / 画质 / 端口或批次重启）时触发；可能在非界面线程。</summary>
    public event EventHandler? LinkChanged;

    /// <summary>手机点「完成」时触发；可能在服务线程。</summary>
    public event EventHandler? BatchDone;

    public int Port => _server?.Port ?? 0;

    public string Token => _token;

    public string Url
    {
        get
        {
            var port = Port;
            if (_selected is null || port <= 0)
            {
                return string.Empty;
            }

            return ScanUiLogic.BuildUploadUrl(_selected.Address, port, _token, _maxEdge);
        }
    }

    public int MaxEdge => _maxEdge;

    public string BatchDirectory => _batch.Directory;

    public string ImagesDirectory => _batch.ImagesDirectory;

    /// <summary>当前上传落盘目录：开启「保存原图」为批次 <c>images\</c>，关闭时为 <c>%TEMP%\BarcodeScan\&lt;批次&gt;</c>。</summary>
    public string UploadDirectory => UploadDirectoryFor(_batch);

    /// <summary>是否保存原图（关闭时照片只用于识别，识别完成后立即删除）。</summary>
    public bool SaveOriginals => _saveOriginals;

    public int UploadedCount
    {
        get
        {
            var batch = _batch;
            lock (batch.Sync)
            {
                return batch.UploadedCount;
            }
        }
    }

    public int InFlightCount => _pipeline.PendingCount;

    /// <summary>在途 HTTP 上传请求数（导出前判断「慢速上传是否仍在传输」，避免漏图）。</summary>
    public int ActiveRequestCount => _server?.ActiveRequestCount ?? 0;

    public int CompletedCount
    {
        get
        {
            var batch = _batch;
            lock (batch.Sync)
            {
                return batch.Results.Count;
            }
        }
    }

    public bool IsDone
    {
        get
        {
            var batch = _batch;
            lock (batch.Sync)
            {
                return batch.Done;
            }
        }
    }

    public IReadOnlyList<NetworkCandidate> Candidates => _candidates;

    public NetworkCandidate? SelectedAddress => _selected;

    /// <summary>当前服务参数（Task 11 用 <see cref="UploadServerOptions"/> 做防火墙端口规则）。</summary>
    public UploadServerOptions Options => _options;

    public static async Task<ScanSession> StartAsync(
        string outputRoot,
        Action<ScanResult> onResult,
        Action<string> onStatus)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(outputRoot);
        ArgumentNullException.ThrowIfNull(onResult);
        ArgumentNullException.ThrowIfNull(onStatus);

        if (Interlocked.Exchange(ref _tempCleanupDone, 1) == 0)
        {
            // 进程启动：清掉 %TEMP%\BarcodeScan 下旧进程遗留的批次临时目录（能删的删，失败忽略）。
            BatchPaths.CleanupStaleTempDirectories();
        }

        var candidates = EnumerateCandidates();
        if (candidates.Count == 0)
        {
            throw new InvalidOperationException("未检测到局域网地址，请连接 Wi-Fi 或手机热点后点「重新检测网络」。");
        }

        var session = new ScanSession(
            outputRoot,
            UploadToken.Create(),
            CreateBatch(outputRoot),
            candidates,
            onResult,
            onStatus);

        try
        {
            await session.StartServerAsync(session._batch, DefaultStartPort, PortAttempts).ConfigureAwait(false);
        }
        catch
        {
            await session._pipeline.DisposeAsync().ConfigureAwait(false);
            // 服务没起来：删掉刚建出来的空批次目录（含 images\），避免留下一堆空目录。
            TryDeleteEmptyBatch(session._batch);
            throw;
        }

        session.PublishActivity();
        return session;
    }

    public void SetMaxEdge(int maxEdge)
    {
        var normalized = ScanUiLogic.NormalizeMaxEdge(maxEdge);
        if (normalized == _maxEdge)
        {
            return;
        }

        _maxEdge = normalized;
        RaiseLinkChanged();
    }

    /// <summary>
    /// 切换「保存原图」。关闭时新上传落盘到 <c>%TEMP%</c> 且识别完即删；切换需要在后台把上传服务重新绑定到新目录，
    /// 因此返回的 Task 必须被界面 await。
    /// <para>返回 <c>false</c> 表示上传服务重启失败（端口未绑定）：此时开关已被回退，界面必须跟着回退并提示。</para>
    /// </summary>
    public async Task<bool> SetSaveOriginalsAsync(bool saveOriginals)
    {
        ObjectDisposedException.ThrowIf(Volatile.Read(ref _disposed) != 0, this);

        if (_saveOriginals == saveOriginals)
        {
            // 值没变，但要如实反映上传服务是否还在（重启失败过时端口为 0）。
            return Port > 0;
        }

        var previous = _saveOriginals;
        _saveOriginals = saveOriginals;
        if (await RestartServerAsync(_batch).ConfigureAwait(true))
        {
            return true;
        }

        // 重启失败：回退开关，保证 SaveOriginals 与实际落盘目录/服务状态一致。
        _saveOriginals = previous;
        return false;
    }

    /// <summary>指定图片的原始文件是否还在（<c>images\</c> 或关闭保存原图时的临时目录任一存在）。</summary>
    public bool ContainsImage(string imageName)
    {
        if (string.IsNullOrWhiteSpace(imageName))
        {
            return false;
        }

        var batch = _batch;
        return FileExistsInBatch(batch, imageName);
    }

    public bool SelectAddress(string address)
    {
        var candidate = _candidates.FirstOrDefault(c =>
            string.Equals(c.Address, address, StringComparison.OrdinalIgnoreCase));

        if (candidate is null || _selected?.Address == candidate.Address)
        {
            return candidate is not null;
        }

        _selected = candidate;
        RaiseLinkChanged();
        return true;
    }

    /// <summary>重新枚举网卡并保留当前选择（网卡还在时）；没有可用地址返回 <c>false</c>。</summary>
    public bool RefreshNetwork()
    {
        var latest = EnumerateCandidates();
        if (latest.Count == 0)
        {
            return false;
        }

        _candidates = latest;
        _selected = latest.FirstOrDefault(c =>
                string.Equals(c.Address, _selected?.Address, StringComparison.OrdinalIgnoreCase))
            ?? latest[0];
        RaiseLinkChanged();
        return true;
    }

    public IReadOnlyList<ScanResult> SnapshotResults()
    {
        var batch = _batch;
        lock (batch.Sync)
        {
            return batch.Results.ToArray();
        }
    }

    public Task WaitIdleAsync(CancellationToken ct) => _pipeline.WaitIdleAsync(ct);

    /// <summary>把本批次指定图片重新入队识别（结果表由界面按图片名替换旧行）。</summary>
    public Task ReidentifyAsync(IReadOnlyList<string> imageNames)
    {
        ArgumentNullException.ThrowIfNull(imageNames);

        var batch = _batch;
        var enqueued = 0;

        foreach (var name in imageNames)
        {
            if (string.IsNullOrWhiteSpace(name))
            {
                continue;
            }

            var path = Path.Combine(batch.ImagesDirectory, name);
            if (!File.Exists(path))
            {
                path = Path.Combine(batch.TempDirectory, name);
            }

            if (!File.Exists(path))
            {
                continue;
            }

            int order;
            lock (batch.Sync)
            {
                var existing = batch.Results.FirstOrDefault(r =>
                    string.Equals(r.ImageName, name, StringComparison.OrdinalIgnoreCase));
                if (existing is not null)
                {
                    order = existing.UploadOrder;
                    batch.Results.Remove(existing);
                }
                else
                {
                    order = ++batch.NextUploadOrder;
                }
            }

            try
            {
                _pipeline.Enqueue(new UploadJob(path, name, order, batch.Id));
                enqueued++;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
        }

        if (enqueued > 0)
        {
            PublishActivity();
        }

        return Task.CompletedTask;
    }

    /// <summary>开新批次：清队列、清结果、换输出目录，并在后台把上传服务重新绑定到新目录。</summary>
    public void ResetBatch()
    {
        ObjectDisposedException.ThrowIf(Volatile.Read(ref _disposed) != 0, this);

        var previous = _batch;
        _pipeline.CancelPending();
        CleanupTempDirectory(previous);

        var batch = CreateBatch(_outputRoot);
        _batch = batch;
        PublishActivity();
        _ = ResetBatchServerAsync(previous, batch);
    }

    /// <summary>新批次的服务重启：失败时删掉还没收到任何图片的新批次目录，并把批次切回上一批。</summary>
    private async Task ResetBatchServerAsync(Batch previous, Batch batch)
    {
        var started = await RestartServerAsync(batch).ConfigureAwait(false);

        if (started || Volatile.Read(ref _disposed) != 0 || batch != _batch)
        {
            return;
        }

        TryDeleteEmptyBatch(batch);
        _batch = previous;
        PublishActivity();
        RaiseLinkChanged();
    }

    public async ValueTask DisposeAsync()
    {
        if (Interlocked.Exchange(ref _disposed, 1) == 1)
        {
            return;
        }

        UploadServer? server;
        await _serverGate.WaitAsync().ConfigureAwait(false);
        try
        {
            server = _server;
            _server = null;
        }
        finally
        {
            _serverGate.Release();
        }

        if (server is not null)
        {
            await server.DisposeAsync().ConfigureAwait(false);
        }

        _pipeline.CancelPending();
        var abandoned = 0;
        using (var cts = new CancellationTokenSource(DisposeWaitMilliseconds))
        {
            try
            {
                await _pipeline.WaitIdleAsync(cts.Token).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                // 3 秒内没识别完就放弃等待在途解码：取消排队、不阻塞退出（关窗立刻生效）。
                _pipeline.CancelPending();
                abandoned = _pipeline.PendingCount;
            }
        }

        if (abandoned > 0)
        {
            AppendSessionLog(
                string.Format(
                    CultureInfo.InvariantCulture,
                    "放弃 {0} 张在途识别（关窗/停止等待 {1} 毫秒超时），直接释放上传服务与识别管道。",
                    abandoned,
                    DisposeWaitMilliseconds));
        }

        await _pipeline.DisposeAsync(abandonInFlight: abandoned > 0).ConfigureAwait(false);
        _decodeLog.Dispose();
        CleanupTempDirectory(_batch);
    }

    /// <summary>日志目录 <c>%AppData%\BarcodeScanGui</c>（<c>session.log</c> 与 <c>decode.log</c> 共用）。</summary>
    private static string LogDirectory => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        LogFolderName);

    /// <summary>追加一条会话日志到 <c>%AppData%\BarcodeScanGui\session.log</c>（沿用 <c>App</c> 的 LogDir 约定）。</summary>
    private static void AppendSessionLog(string message)
    {
        try
        {
            var directory = LogDirectory;
            Directory.CreateDirectory(directory);
            File.AppendAllText(
                Path.Combine(directory, SessionLogFileName),
                string.Format(
                    CultureInfo.InvariantCulture,
                    "[{0:yyyy-MM-dd HH:mm:ss}] {1}{2}",
                    DateTime.Now,
                    message,
                    Environment.NewLine));
        }
        catch (Exception)
        {
            // 日志写失败不影响关窗。
        }
    }

    private static Batch CreateBatch(string outputRoot) =>
        new(BatchPaths.CreateBatchDirectory(outputRoot, DateTime.Now));

    private async Task StartServerAsync(Batch batch, int startPort, int attempts)
    {
        await _serverGate.WaitAsync().ConfigureAwait(false);
        try
        {
            var options = new UploadServerOptions(
                _token,
                startPort,
                attempts,
                UploadDirectoryFor(batch),
                UploadPage.Create(_token, null),
                UploadLimits.MaxBodyBytes);

            var server = new UploadServer(
                options,
                job => OnUploaded(batch, job),
                () => OnDone(batch));

            try
            {
                await server.StartAsync().ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                await server.DisposeAsync().ConfigureAwait(false);
                throw new InvalidOperationException(
                    string.Format(
                        CultureInfo.InvariantCulture,
                        "上传服务启动失败（端口 {0}~{1} 均被占用？）：{2}。请关闭占用端口的程序或重启电脑后重试。",
                        startPort,
                        startPort + attempts - 1,
                        ex.Message),
                    ex);
            }

            _server = server;
            _options = options;
        }
        finally
        {
            _serverGate.Release();
        }
    }

    /// <returns>重启成功（端口已重新绑定）返回 <c>true</c>；失败返回 <c>false</c>，此时 <see cref="Port"/> 为 0。</returns>
    private async Task<bool> RestartServerAsync(Batch batch)
    {
        UploadServer? old = null;
        UploadServer? created = null;
        var started = false;

        await _serverGate.WaitAsync().ConfigureAwait(false);
        try
        {
            if (Volatile.Read(ref _disposed) != 0)
            {
                return false;
            }

            old = _server;
            _server = null;
            if (old is not null)
            {
                await old.StopAsync().ConfigureAwait(false);
            }

            var options = new UploadServerOptions(
                _token,
                _startPort,
                PortAttempts,
                UploadDirectoryFor(batch),
                UploadPage.Create(_token, null),
                UploadLimits.MaxBodyBytes);

            created = new UploadServer(
                options,
                job => OnUploaded(batch, job),
                () => OnDone(batch));

            await created.StartAsync().ConfigureAwait(false);
            _server = created;
            created = null;
            _options = options;
            started = true;
            RaiseLinkChanged();
        }
        catch (Exception ex)
        {
            if (Volatile.Read(ref _disposed) == 0)
            {
                _onStatus("上传服务重启失败：" + ex.Message + "；请点「新批次」重试（会再次重启服务），或重启程序。");
                RaiseLinkChanged();
            }
        }
        finally
        {
            if (created is not null)
            {
                await created.DisposeAsync().ConfigureAwait(false);
            }

            if (old is not null)
            {
                await old.DisposeAsync().ConfigureAwait(false);
            }

            _serverGate.Release();
        }

        return started;
    }

    private void OnUploaded(Batch batch, UploadJob job)
    {
        if (batch != _batch)
        {
            return;
        }

        lock (batch.Sync)
        {
            batch.UploadedCount++;
            batch.Done = false;
            if (job.UploadOrder > batch.NextUploadOrder)
            {
                batch.NextUploadOrder = job.UploadOrder;
            }
        }

        try
        {
            // 上传回调按「当前批次」补 BatchId：旧批次在途结果不会写进新批次里的同名文件。
            _pipeline.Enqueue(job with { BatchId = batch.Id });
        }
        catch (ObjectDisposedException)
        {
            return;
        }

        PublishActivity();
    }

    private void OnDone(Batch batch)
    {
        if (batch != _batch)
        {
            return;
        }

        lock (batch.Sync)
        {
            batch.Done = true;
        }

        PublishActivity();
        try
        {
            BatchDone?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception)
        {
            // 订阅方异常不得影响上传服务的完成请求。
        }
    }

    private void OnPipelineResult(ScanResult result)
    {
        var batch = _batch;

        // 防串批：旧批次仍在途的识别结果（BatchId 不同）直接丢弃。
        // 只按「当前批次目录里是否有同名文件」判断会被新批次同名上传（IMG_xxx.jpg / image.jpg）骗过。
        if (!string.Equals(result.BatchId, batch.Id, StringComparison.Ordinal))
        {
            AppendSessionLog(
                string.Format(
                    CultureInfo.InvariantCulture,
                    "丢弃旧批次识别结果 {0}（结果批次 {1}，当前批次 {2}），未写入结果表。",
                    result.ImageName,
                    string.IsNullOrEmpty(result.BatchId) ? "<空>" : result.BatchId,
                    batch.Id));
            return;
        }

        // 新批次切换后，旧批次仍在途的识别结果按文件是否存在丢弃，避免串批。
        if (!FileExistsInBatch(batch, result.ImageName))
        {
            return;
        }

        lock (batch.Sync)
        {
            // 同一张图片重复识别（重新识别）时替换旧结果，而不是追加，避免统计与导出重复。
            var index = batch.Results.FindIndex(r =>
                string.Equals(r.ImageName, result.ImageName, StringComparison.OrdinalIgnoreCase));
            if (index >= 0)
            {
                batch.Results[index] = result;
            }
            else
            {
                batch.Results.Add(result);
            }
        }

        if (batch != _batch)
        {
            return;
        }

        _onResult(result);
        PublishActivity();

        // 关闭「保存原图」时，图片只用于识别，识别完即删（只删本批次临时目录里的文件）。
        if (!_saveOriginals)
        {
            TryDeleteTempImage(batch, result.ImageName);
        }
    }

    /// <summary>
    /// 按上传文件字节数估算解码像素成本（供 <see cref="ScanPipeline"/> 的在途像素预算加权）。
    /// 估算偏保守：宁可少并行，不可爆内存。
    /// </summary>
    private static long EstimatePixelCost(UploadJob job)
    {
        try
        {
            var length = new FileInfo(job.FilePath).Length;
            return Math.Clamp(length / BytesPerPixelEstimate, MinPixelCost, MaxPixelCost);
        }
        catch (Exception)
        {
            // 文件读不到大小时（已被删除/权限问题）退回保守估计，最终由解码环节报失败。
            return FallbackPixelCost;
        }
    }

    private Task<DecodeOutcome> DecodeAsync(UploadJob job, CancellationToken cancellationToken)
    {
        var buffer = ImagePixelLoader.LoadForDecode(job.FilePath, DesktopDecodeMaxEdge);
        if (buffer is null)
        {
            var unsupported = new DecodeOutcome(
                ScanStatus.UnsupportedFormat,
                Array.Empty<BarcodeHit>(),
                0,
                false);
            AppendDecodeLog(job, null, unsupported);
            return Task.FromResult(unsupported);
        }

        try
        {
            // 解码异常不吞掉：交给 ScanPipeline 映射成 DecodeError 并带上错误信息（日志仍记一条）。
            var outcome = BarcodeDecoder.Decode(buffer.Gray8, buffer.Width, buffer.Height);
            AppendDecodeLog(job, buffer, outcome);
            return Task.FromResult(outcome);
        }
        catch (Exception)
        {
            AppendDecodeLog(job, buffer, null);
            throw;
        }
    }

    /// <summary>每张图写一条解码诊断日志（不含 token、不含码内容）；写盘失败只计数，不影响识别。</summary>
    private void AppendDecodeLog(UploadJob job, DecodeBuffer? buffer, DecodeOutcome? outcome)
    {
        var diagnostics = outcome?.Diagnostics;
        _decodeLog.Write(new DecodeLogEntry(
            DateTime.Now,
            job.BatchId,
            job.ImageName,
            buffer?.Width ?? 0,
            buffer?.Height ?? 0,
            diagnostics?.DecodeWidth ?? buffer?.Width ?? 0,
            diagnostics?.DecodeHeight ?? buffer?.Height ?? 0,
            diagnostics?.Stages,
            diagnostics?.GridTilesScanned ?? 0,
            outcome?.ElapsedMs ?? 0,
            outcome?.Hits.Count ?? 0));
    }

    private void PublishActivity()
    {
        if (Volatile.Read(ref _disposed) != 0)
        {
            return;
        }

        var batch = _batch;
        bool done;
        lock (batch.Sync)
        {
            done = batch.Done;
        }

        var port = _server?.Port ?? 0;
        var text = ScanUiLogic.DescribeServiceState(port, _pipeline.PendingCount, UploadedCount > 0, done);
        try
        {
            _onStatus(text);
        }
        catch (Exception)
        {
            // 界面调度异常（如窗口关闭）不得影响服务线程。
        }
    }

    private void RaiseLinkChanged()
    {
        try
        {
            LinkChanged?.Invoke(this, EventArgs.Empty);
        }
        catch (Exception)
        {
            // 同上，订阅方异常不得影响服务线程。
        }
    }

    private string UploadDirectoryFor(Batch batch) => _saveOriginals ? batch.ImagesDirectory : batch.TempDirectory;

    private static bool FileExistsInBatch(Batch batch, string imageName) =>
        File.Exists(Path.Combine(batch.ImagesDirectory, imageName))
        || File.Exists(Path.Combine(batch.TempDirectory, imageName));

    private static void TryDeleteTempImage(Batch batch, string imageName)
    {
        try
        {
            var path = Path.Combine(batch.TempDirectory, imageName);
            if (File.Exists(path))
            {
                File.Delete(path);
            }
        }
        catch (Exception)
        {
            // 删除临时原图失败（如刚被重新识别读取）不影响结果与导出。
        }
    }

    private static void CleanupTempDirectory(Batch batch)
    {
        try
        {
            if (Directory.Exists(batch.TempDirectory))
            {
                Directory.Delete(batch.TempDirectory, recursive: true);
            }
        }
        catch (Exception)
        {
            // 仍有 worker 在读文件时删不掉，留到下次启动系统清理即可。
        }
    }

    /// <summary>批次还没收到任何图片（也没有识别结果）时，删掉刚建出来的空目录（含 images 子目录）。</summary>
    private static void TryDeleteEmptyBatch(Batch batch)
    {
        lock (batch.Sync)
        {
            if (batch.UploadedCount > 0 || batch.Results.Count > 0)
            {
                return;
            }
        }

        try
        {
            if (HasEntries(batch.ImagesDirectory))
            {
                return;
            }

            if (Directory.Exists(batch.ImagesDirectory))
            {
                Directory.Delete(batch.ImagesDirectory, recursive: false);
            }

            if (!HasEntries(batch.Directory))
            {
                Directory.Delete(batch.Directory, recursive: true);
            }
        }
        catch (Exception)
        {
            // 目录被资源管理器等占用时删不掉，保留也不影响后续批次（批次名会自动加序号）。
        }
    }

    private static bool HasEntries(string directory) =>
        Directory.Exists(directory) && Directory.EnumerateFileSystemEntries(directory).Any();

    private static IReadOnlyList<NetworkCandidate> EnumerateCandidates()
    {
        var snapshots = new List<NetworkSnapshot>();

        foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (nic.OperationalStatus != OperationalStatus.Up)
            {
                continue;
            }

            List<string> addresses;
            try
            {
                addresses = nic.GetIPProperties().UnicastAddresses
                    .Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork)
                    .Select(a => a.Address.ToString())
                    .ToList();
            }
            catch (NetworkInformationException)
            {
                continue;
            }

            if (addresses.Count == 0)
            {
                continue;
            }

            snapshots.Add(new NetworkSnapshot(nic.Name, nic.Description, MapKind(nic), addresses));
        }

        return NetworkAddresses.Rank(snapshots);
    }

    private static InterfaceKind MapKind(NetworkInterface nic) => nic.NetworkInterfaceType switch
    {
        NetworkInterfaceType.Wireless80211 => InterfaceKind.Wireless,
        NetworkInterfaceType.Ethernet
            or NetworkInterfaceType.GigabitEthernet
            or NetworkInterfaceType.FastEthernetFx
            or NetworkInterfaceType.FastEthernetT => InterfaceKind.Wired,
        NetworkInterfaceType.Loopback => InterfaceKind.Loopback,
        NetworkInterfaceType.Tunnel => InterfaceKind.Virtual,
        _ => LooksVirtual(nic) ? InterfaceKind.Virtual : InterfaceKind.Other,
    };

    private static bool LooksVirtual(NetworkInterface nic) =>
        nic.Name.Contains("vEthernet", StringComparison.OrdinalIgnoreCase)
        || nic.Name.Contains("virtual", StringComparison.OrdinalIgnoreCase)
        || nic.Description.Contains("virtual", StringComparison.OrdinalIgnoreCase);
}
