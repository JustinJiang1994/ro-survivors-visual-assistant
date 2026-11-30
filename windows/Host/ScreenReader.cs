using System.IO;
using System.Diagnostics;
using System.Text.Json;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using System.Windows;
using Windows.Globalization;
using Windows.Media.Ocr;
using BitmapFrame = System.Windows.Media.Imaging.BitmapFrame;
namespace ROSurvivors.Windows;
public sealed record Observation(string text,float confidence,double x,double y,double width,double height);
// ocrMs measures recognition including supplemental regions; source PNG is reused.
public sealed record CaptureTimings(double captureMs,double rasterMs,double ocrMs,double persistMs,double recognitionMs,double encodingMs);
public sealed record CaptureDetails(string mode,int sourceWidth,int sourceHeight,string? fallbackReason,double? textAngle=null,OcrPass[]? ocrSupplements=null,double? protocolMs=null,double? decodeMs=null);
public sealed record OcrPass(string region,double? textAngle,int observations);
public sealed record Frame(string rgbaPath,string pngPath,int width,int height,Observation[] observations,double capturedAt,CaptureTimings timings,CaptureDetails capture);
public sealed class ScreenReader : IDisposable {
    private readonly OcrEngine ocr;
    private readonly OcrEngine lowerOcr;
    private readonly OcrEngine headerOcr;
    private bool preferStats;
    private readonly Window owner;
    private readonly WebView2 browser;
    private WindowFrames? windowFrames;
    public ScreenReader(Window owner,WebView2 browser) {
        this.owner=owner;this.browser=browser;
        ocr=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant"))
            ?? throw new InvalidOperationException("缺少繁体中文 OCR。请管理员运行：Add-WindowsCapability -Online -Name Language.OCR~~~zh-TW~0.0.1.0，然后重启助手。");
        lowerOcr=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant"))
            ?? throw new InvalidOperationException("无法初始化繁体中文分区 OCR。");
        headerOcr=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant"))
            ?? throw new InvalidOperationException("无法初始化顶部 OCR。");
    }
    public async Task<Frame> Capture(CoreWebView2 web,string directory,CancellationToken token,int captureMode=0) {
        var capturedAt=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0;
        var timer=Stopwatch.StartNew();
        // Capture the rendered surface, not the low-resolution desktop window.
        // Do not silently fall back to a smaller screenshot and upscale lost text.
        byte[]? png=null;BitmapSource decoded;double? protocolMs=null,decodeMs=null;
        string mode;
        if(captureMode==3) {
            windowFrames??=new WindowFrames(owner);
            var native=await windowFrames.Capture(browser,token);
            decoded=native.image;capturedAt=native.capturedAt;
            mode="windows-graphics-capture-native-2x";
        } else {
            var source=await ScreenshotCapture.Read(web,captureMode,token);
            png=source.png;decoded=source.bitmap;protocolMs=source.protocolMs;decodeMs=source.decodeMs;
            mode="cdp-surface-2x-png-"+captureMode;
        }
        token.ThrowIfCancellationRequested();
        var captureMs=timer.Elapsed.TotalMilliseconds;
        decoded.Freeze();
        // Require native detail; a resized low-resolution source is not equivalent.
        const int width=1840,height=1234;
        if(decoded.PixelWidth!=width||decoded.PixelHeight!=height)
            throw new InvalidOperationException($"原始截图尺寸 {decoded.PixelWidth}x{decoded.PixelHeight}，需要1840x1234；已停止，未发送操作。");
        var bitmap=new FormatConvertedBitmap(decoded,PixelFormats.Bgra32,null,0);
        var pixels=new byte[width*height*4];bitmap.CopyPixels(pixels,width*4,0);
        // OCR and vision consume the same native 2x raster.
        var rasterEnd=timer.Elapsed.TotalMilliseconds;
        // Encode the exact native window pixels while OCR reads the same frame.
        // No resize and no fallback to a smaller source are permitted.
        var encodeTimer=Stopwatch.StartNew();
        double encodingMs=0;
        var pngTask=png!=null?Task.FromResult(png):Task.Run(()=> {
            var encoded=FastPng.Encode(pixels,width,height);
            encodingMs=encodeTimer.Elapsed.TotalMilliseconds;return encoded;
        },token);
        var recognitionTimer=Stopwatch.StartNew();
        // Frozen native screenshots on Wuying: both bands can return zero
        // while the top crop reads EXP, timer and position in all three trials.
        // Run independently; never require an EXP reading to recover missing EXP.
        var headerTask=HeaderOcr.Read(headerOcr,pixels,width,height);
        (Observation[] observations,OcrPass[] passes) result;
        if(preferStats) {
            // The prior frame only selects the strategy. The current crop must
            // independently confirm the complete identity before bypassing bands.
            result=await HeaderOcr.ReadStats(ocr,pixels,width,height);
            if(!HudOcr.HasIdentity(result.observations))
                result=await BandedOcr.Read(ocr,lowerOcr,pixels,width,height);
        } else result=await BandedOcr.Read(ocr,lowerOcr,pixels,width,height);
        var header=await headerTask;
        double recognitionMs=recognitionTimer.Elapsed.TotalMilliseconds;
        token.ThrowIfCancellationRequested();
        var observations=result.observations.Concat(header.observations.Where(item=>
            !result.observations.Any(o=>o.text==item.text&&Math.Abs(o.x-item.x)<.01&&Math.Abs(o.y-item.y)<.01))).ToArray();
        var supplementTimer=Stopwatch.StartNew();
        // HeaderOcr already recognized the identical full-width top 24% crop.
        // Keep stats recovery, but do not run that same top crop a second time.
        var supplemental=await HudOcr.Supplement(ocr,pixels,width,height,observations,topAlreadyRead:true);
        observations=supplemental.observations;
        var position=await PositionOcr.Supplement(headerOcr,pixels,width,height,observations);
        observations=position.observations;
        observations=await DifficultyOcr.Supplement(ocr,pixels,width,height,observations);
        var stage=await StageDetailOcr.Supplement(ocr,pixels,width,height,observations);
        observations=stage.observations;
        preferStats=observations.Any(o=>o.text.Contains("本局素質"));
        recognitionMs+=supplementTimer.Elapsed.TotalMilliseconds;
        var ocrEnd=timer.Elapsed.TotalMilliseconds;
        token.ThrowIfCancellationRequested();
        var pngPath=Path.Combine(directory,"current.png");var rgbaPath=Path.Combine(directory,"current.rgba");
        // Keep the exact source screenshot for evidence, without a second PNG encode.
        // OCR boxes are normalized, while the vision engine still receives calibrated 2x RGBA.
        await File.WriteAllBytesAsync(pngPath,await pngTask,token);
        for(int i=0;i<pixels.Length;i+=4)(pixels[i],pixels[i+2])=(pixels[i+2],pixels[i]);
        await File.WriteAllBytesAsync(rgbaPath,pixels);
        return new Frame(rgbaPath,pngPath,width,height,observations,capturedAt,
            new CaptureTimings(captureMs,rasterEnd-captureMs,ocrEnd-rasterEnd,timer.Elapsed.TotalMilliseconds-ocrEnd,recognitionMs,encodingMs),
            new CaptureDetails(mode,decoded.PixelWidth,decoded.PixelHeight,null,null,result.passes.Concat(header.passes).Concat(supplemental.passes).Concat(position.passes).Concat(stage.passes).ToArray(),protocolMs,decodeMs));
    }
    public void Dispose() {windowFrames?.Dispose();}
}
