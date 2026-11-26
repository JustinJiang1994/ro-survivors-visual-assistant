using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.Json;
namespace ROSurvivors.Windows;
public sealed record ActionMessage(string kind,int? key,double? x,double? y,double? fromX,double? fromY);
public sealed record Reply(bool active,string status,string scene,ActionMessage[] actions,int[] keys,double leaseSeconds,string reason);
public sealed class EngineClient : IDisposable {
    private readonly Process process;
    private readonly SemaphoreSlim gate=new(1);
    public EngineClient(string logDirectory) {
        var executable=Path.Combine(AppContext.BaseDirectory,"engine","ro-engine.exe");
        if(!File.Exists(executable)) throw new FileNotFoundException("缺少视觉引擎，请使用完整的 Windows 压缩包。",executable);
        process=new Process {StartInfo=new ProcessStartInfo(executable) {
            UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true,RedirectStandardOutput=true,RedirectStandardError=true,
            StandardOutputEncoding=Encoding.UTF8,StandardErrorEncoding=Encoding.UTF8,StandardInputEncoding=new UTF8Encoding(false),
            WorkingDirectory=Path.GetDirectoryName(executable)!
        }};
        process.Start();
        // Drain stderr continuously so a diagnostic cannot block the IPC pipe.
        _=Task.Run(async()=> {try {var error=await process.StandardError.ReadToEndAsync();if(error.Length>0)await File.WriteAllTextAsync(Path.Combine(logDirectory,"engine-stderr.log"),error);} catch(ObjectDisposedException) {}});
    }
    public async Task<Reply> SendAsync(object request) {
        await gate.WaitAsync();
        try {
            if(process.HasExited)throw new IOException("视觉引擎已退出。");
            await process.StandardInput.WriteLineAsync(JsonSerializer.Serialize(request));
            await process.StandardInput.FlushAsync();
            var line=await process.StandardOutput.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(10));
            return JsonSerializer.Deserialize<Reply>(line ?? throw new IOException("视觉引擎管道已关闭。")) ?? throw new IOException("无效引擎响应。");
        } finally {gate.Release();}
    }
    public void Dispose() {try {if(!process.HasExited)process.Kill(true);}catch(InvalidOperationException){}process.Dispose();}
}
