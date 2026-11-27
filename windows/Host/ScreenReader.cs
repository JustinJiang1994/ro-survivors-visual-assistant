using System.IO;
using System.Diagnostics;
using System.Text.Json;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.RegularExpressions;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using System.Windows;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using BitmapFrame = System.Windows.Media.Imaging.BitmapFrame;
namespace ROSurvivors.Windows;
public sealed record Observation(string text,float confidence,double x,double y,double width,double height);
// ocrMs measures the parallel OCR + lossless evidence encoding stage.
public sealed record CaptureTimings(double captureMs,double rasterMs,double ocrMs,double persistMs,double recognitionMs,double encodingMs);
public sealed record CaptureDetails(string mode,int sourceWidth,int sourceHeight,string? fallbackReason);
public sealed record Frame(string rgbaPath,string pngPath,int width,int height,Observation[] observations,double capturedAt,CaptureTimings timings,CaptureDetails capture);
public sealed class ScreenReader : IDisposable {
    private WindowFrames? windowFrames;
    private readonly WebView2 browser;
    private string? fallbackReason;
    private readonly OcrEngine ocr;
    private bool usePreviewFallback;
    public ScreenReader(Window owner,WebView2 browser) {
        this.browser=browser;
        ocr=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant"))
            ?? throw new InvalidOperationException("缺少繁体中文 OCR。请管理员运行：Add-WindowsCapability -Online -Name Language.OCR~~~zh-TW~0.0.1.0，然后重启助手。");
        try {windowFrames=new WindowFrames(owner);}
        catch(Exception e){fallbackReason=e.GetType().Name+": "+e.Message;}
    }
    public async Task<Frame> Capture(CoreWebView2 web,string directory,CancellationToken token) {
        var capturedAt=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0;
        var timer=Stopwatch.StartNew();
        BitmapSource? decoded=null;
        byte[]? png=null;
        var mode="windows-graphics-capture";
        if(windowFrames!=null) {
            try {(decoded,capturedAt)=await windowFrames.Capture(browser,token);}
            catch(OperationCanceledException) when(token.IsCancellationRequested){throw;}
            catch(Exception e) {
                fallbackReason=e.GetType().Name+": "+e.Message;
                windowFrames.Dispose();windowFrames=null;
            }
        }
        if(decoded==null) {
            // Start a fresh age budget only for a genuinely new fallback screenshot.
            capturedAt=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0;
            if(!usePreviewFallback) {
                try {
                    var response=await web.CallDevToolsProtocolMethodAsync("Page.captureScreenshot",
                        "{\"format\":\"png\",\"fromSurface\":false,\"captureBeyondViewport\":false,\"optimizeForSpeed\":true}");
                    using var document=JsonDocument.Parse(response);
                    png=Convert.FromBase64String(document.RootElement.GetProperty("data").GetString()!);
                }catch(COMException){usePreviewFallback=true;}
            }
            if(usePreviewFallback)png=await CapturePreview(web);
            mode=usePreviewFallback ? "webview-preview-png":"cdp-view-png";
            using var stream=new MemoryStream(png!,false);
            decoded=BitmapFrame.Create(stream,BitmapCreateOptions.None,BitmapCacheOption.OnLoad);
        }
        token.ThrowIfCancellationRequested();
        var captureMs=timer.Elapsed.TotalMilliseconds;
        decoded.Freeze();
        // Keep the calibrated 920x617 CSS viewport, normalize its raster to 2x.
        const int width=1840,height=1234;
        if(Math.Abs((double)decoded.PixelWidth/decoded.PixelHeight-(double)width/height)>0.02)
            throw new InvalidOperationException("游戏画面比例改变，已停止。请恢复窗口后重新开始。");
        var resized=new TransformedBitmap(decoded,new ScaleTransform((double)width/decoded.PixelWidth,(double)height/decoded.PixelHeight));
        var bitmap=new FormatConvertedBitmap(resized,PixelFormats.Pbgra32,null,0);
        var pixels=new byte[width*height*4];bitmap.CopyPixels(pixels,width*4,0);
        // Retain 2x text sampling: 1.5x missed navigation labels in Wuying.
        // Rendering stays at 1x; OCR and vision share the calibrated raster size.
        const int ocrWidth=width,ocrHeight=height;
        using var software=new SoftwareBitmap(BitmapPixelFormat.Bgra8,ocrWidth,ocrHeight,BitmapAlphaMode.Premultiplied);
        software.CopyFromBuffer(pixels.AsBuffer());
        var rasterEnd=timer.Elapsed.TotalMilliseconds;
        // Encode evidence concurrently with OCR; recognition uses untouched BGRA.
        // Both tasks finish before publishing the frame, including on failure.
        double recognitionMs=0,encodingMs=0;
        var pngTask=png!=null ? Task.FromResult(png):Task.Run(()=>{
            var encodingTimer=Stopwatch.StartNew();
            var encoded=EncodePng(decoded);encodingMs=encodingTimer.Elapsed.TotalMilliseconds;
            return encoded;
        });
        async Task<OcrResult> Recognize() {
            var recognitionTimer=Stopwatch.StartNew();
            var recognized=await ocr.RecognizeAsync(software);
            recognitionMs=recognitionTimer.Elapsed.TotalMilliseconds;return recognized;
        }
        var ocrTask=Recognize();
        await Task.WhenAll(pngTask,ocrTask);
        token.ThrowIfCancellationRequested();
        png=await pngTask;
        var result=await ocrTask;
        var ocrEnd=timer.Elapsed.TotalMilliseconds;
        var groups=new List<List<OcrWord>>();
        foreach(var line in result.Lines) {
            List<OcrWord> group=[];
            foreach(var word in line.Words.OrderBy(w=>w.BoundingRect.X)) {
                // OCR can merge three horizontally aligned cards into one line.
                // Preserve visual columns using a gap in rendered word boxes.
                if(group.Count>0 && word.BoundingRect.X-group[^1].BoundingRect.Right>ocrWidth*0.035) {groups.Add(group);group=[];}
                group.Add(word);
            }
            if(group.Count>0)groups.Add(group);
        }
        var observations=groups.Select(words=> {
            var x=words.Min(w=>w.BoundingRect.X);var y=words.Min(w=>w.BoundingRect.Y);
            var right=words.Max(w=>w.BoundingRect.Right);var bottom=words.Max(w=>w.BoundingRect.Bottom);
            var text=Regex.Replace(string.Join(" ",words.Select(w=>w.Text)),@"(?<=[\p{IsCJKUnifiedIdeographs}])\s+(?=[\p{IsCJKUnifiedIdeographs}])","");
            return new Observation(text,1,(double)x/ocrWidth,1-(double)bottom/ocrHeight,(double)(right-x)/ocrWidth,(double)(bottom-y)/ocrHeight);
        }).ToArray();
        var supplementTimer=Stopwatch.StartNew();
        observations=await DifficultyOcr.Supplement(ocr,pixels,width,height,observations);
        recognitionMs+=supplementTimer.Elapsed.TotalMilliseconds;
        ocrEnd=timer.Elapsed.TotalMilliseconds;
        token.ThrowIfCancellationRequested();
        var pngPath=Path.Combine(directory,"current.png");var rgbaPath=Path.Combine(directory,"current.rgba");
        // Keep the exact source screenshot for evidence, without a second PNG encode.
        // OCR boxes are normalized, while the vision engine still receives calibrated 2x RGBA.
        await File.WriteAllBytesAsync(pngPath,png);
        for(int i=0;i<pixels.Length;i+=4)(pixels[i],pixels[i+2])=(pixels[i+2],pixels[i]);
        await File.WriteAllBytesAsync(rgbaPath,pixels);
        return new Frame(rgbaPath,pngPath,width,height,observations,capturedAt,
            new CaptureTimings(captureMs,rasterEnd-captureMs,ocrEnd-rasterEnd,timer.Elapsed.TotalMilliseconds-ocrEnd,recognitionMs,encodingMs),
            new CaptureDetails(mode,decoded.PixelWidth,decoded.PixelHeight,fallbackReason));
    }
    public void Dispose()=>windowFrames?.Dispose();
    private static byte[] EncodePng(BitmapSource source) {
        var straight=new FormatConvertedBitmap(source,PixelFormats.Bgra32,null,0);
        var bgra=new byte[checked(source.PixelWidth*source.PixelHeight*4)];
        straight.CopyPixels(bgra,source.PixelWidth*4,0);
        return FastPng.Encode(bgra,source.PixelWidth,source.PixelHeight);
    }
    private static async Task<byte[]> CapturePreview(CoreWebView2 web) {
        using var stream=new MemoryStream();
        await web.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png,stream);
        return stream.ToArray();
    }
}
