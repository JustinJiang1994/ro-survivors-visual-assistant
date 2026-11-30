using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using Microsoft.Web.WebView2.Wpf;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace ROSurvivors.Windows;

internal static class ScreenshotCapture {
    internal const int Width=1840,Height=1234;
    internal static readonly string[] Modes=["快速无损","紧凑无损","区域无损","原生窗口"];
    internal sealed record Sample(byte[] png,BitmapSource bitmap,double protocolMs,double decodeMs);
    internal static async Task<Sample> Read(CoreWebView2 web,int mode,CancellationToken token) {
        var timer=Stopwatch.StartNew();
        string parameters=mode switch {
            0=>"{\"format\":\"png\",\"fromSurface\":true,\"captureBeyondViewport\":false,\"optimizeForSpeed\":true}",
            1=>"{\"format\":\"png\",\"fromSurface\":true,\"captureBeyondViewport\":false,\"optimizeForSpeed\":false}",
            2=>"{\"format\":\"png\",\"fromSurface\":true,\"captureBeyondViewport\":false,\"optimizeForSpeed\":true,\"clip\":{\"x\":0,\"y\":0,\"width\":920,\"height\":617,\"scale\":1}}",
            _=>throw new ArgumentOutOfRangeException(nameof(mode))
        };
        var response=await web.CallDevToolsProtocolMethodAsync("Page.captureScreenshot",parameters);
        var protocolMs=timer.Elapsed.TotalMilliseconds;
        token.ThrowIfCancellationRequested();
        using var document=JsonDocument.Parse(response);
        var png=Convert.FromBase64String(document.RootElement.GetProperty("data").GetString()!);
        using var stream=new MemoryStream(png,false);
        BitmapSource bitmap=BitmapFrame.Create(stream,BitmapCreateOptions.None,BitmapCacheOption.OnLoad);
        bitmap.Freeze();
        // Never silently accept a cropped or lower-resolution capture.
        if(bitmap.PixelWidth!=Width||bitmap.PixelHeight!=Height)
            throw new InvalidOperationException($"原始截图尺寸 {bitmap.PixelWidth}x{bitmap.PixelHeight}，需要1840x1234；已停止，未发送操作。");
        return new Sample(png,bitmap,protocolMs,timer.Elapsed.TotalMilliseconds-protocolMs);
    }

    private sealed record Measurement(int round,string mode,double? protocolMs,double? decodeMs,int? bytes,string? pixelSha256,string? error);
    internal static async Task<string> Compare(CoreWebView2 web,string root,string version,CancellationToken token,Window? owner=null,WebView2? browser=null) {
        var directory=Path.Combine(root,"capture-diagnostics",DateTime.Now.ToString("yyyyMMdd-HHmmss-fff"));
        Directory.CreateDirectory(directory);
        var measurements=new List<Measurement>();
        using var frames=owner!=null?new WindowFrames(owner):null;
        int count=frames==null?3:4;
        for(int round=0;round<3;round++)for(int step=0;step<count;step++) {
            token.ThrowIfCancellationRequested();
            int mode=(step+round)%count;
            try {
                Sample sample;
                if(mode==3) {
                    var watch=Stopwatch.StartNew();
                    var native=await frames!.Capture(browser!,token);
                    var elapsed=watch.Elapsed.TotalMilliseconds;
                    if(native.image.PixelWidth!=Width||native.image.PixelHeight!=Height)
                        throw new InvalidOperationException($"原生窗口尺寸 {native.image.PixelWidth}x{native.image.PixelHeight}，需要1840x1234；未放大。");
                    var converted=new FormatConvertedBitmap(native.image,PixelFormats.Bgra32,null,0);
                    var raw=new byte[Width*Height*4];converted.CopyPixels(raw,Width*4,0);
                    var png=await Task.Run(()=>FastPng.Encode(raw,Width,Height),token);
                    sample=new Sample(png,native.image,elapsed,watch.Elapsed.TotalMilliseconds-elapsed);
                } else sample=await Read(web,mode,token);
                var bitmap=new FormatConvertedBitmap(sample.bitmap,PixelFormats.Bgra32,null,0);
                var pixels=new byte[Width*Height*4];bitmap.CopyPixels(pixels,Width*4,0);
                var digest=Convert.ToHexString(SHA256.HashData(pixels)).ToLowerInvariant();
                await File.WriteAllBytesAsync(Path.Combine(directory,$"round-{round+1}-mode-{mode}.png"),sample.png,token);
                measurements.Add(new(round+1,Modes[mode],sample.protocolMs,sample.decodeMs,sample.png.Length,digest,null));
            }catch(Exception e) when(e is not OperationCanceledException) {
                measurements.Add(new(round+1,Modes[mode],null,null,null,null,e.Message));
            }
            // Save each completed sample. Cancellation must not erase earlier evidence.
            await File.WriteAllTextAsync(Path.Combine(directory,"capture-comparison.json"),
                JsonSerializer.Serialize(new {version,width=Width,height=Height,measurements}),CancellationToken.None);
            var summary=$"Version: {version.Trim()}\nNative PNG {Width}x{Height}. No OCR or input during this comparison.\n"+
                "For native window samples protocol means capture and decode means PNG evidence encoding.\nPixel hashes may differ when the game animates; timing alone does not establish image equivalence.\n\n"+
                string.Join("\n",measurements.Select(m=>$"Round {m.round} {m.mode}: protocol={m.protocolMs:F1} ms; decode={m.decodeMs:F1} ms; bytes={m.bytes}; pixels={m.pixelSha256}; error={m.error}"));
            await File.WriteAllTextAsync(Path.Combine(directory,"capture-comparison.txt"),summary,CancellationToken.None);
        }
        return directory;
    }
}
