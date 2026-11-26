using System.IO;
using System.Diagnostics;
using System.Text.Json;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.RegularExpressions;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Web.WebView2.Core;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using BitmapFrame = System.Windows.Media.Imaging.BitmapFrame;
namespace ROSurvivors.Windows;
public sealed record Observation(string text,float confidence,double x,double y,double width,double height);
public sealed record CaptureTimings(double captureMs,double rasterMs,double ocrMs,double persistMs);
public sealed record Frame(string rgbaPath,string pngPath,int width,int height,Observation[] observations,double capturedAt,CaptureTimings timings);
public sealed class ScreenReader {
    private readonly OcrEngine ocr;
    private bool usePreviewFallback;
    public ScreenReader() {
        ocr=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant"))
            ?? throw new InvalidOperationException("缺少繁体中文 OCR。请管理员运行：Add-WindowsCapability -Online -Name Language.OCR~~~zh-TW~0.0.1.0，然后重启助手。");
    }
    public async Task<Frame> Capture(CoreWebView2 web,string directory) {
        var capturedAt=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()/1000.0;
        var timer=Stopwatch.StartNew();
        // Lossless PNG with fast encoding avoids spending the frame budget on compression.
        // This captures only the visible viewport; it does not inspect page/game state.
        byte[] png;
        if(!usePreviewFallback) {
            try {
                var response=await web.CallDevToolsProtocolMethodAsync("Page.captureScreenshot",
                    "{\"format\":\"png\",\"fromSurface\":true,\"captureBeyondViewport\":false,\"optimizeForSpeed\":true}");
                using var document=JsonDocument.Parse(response);
                png=Convert.FromBase64String(document.RootElement.GetProperty("data").GetString()!);
            } catch(COMException) {
                usePreviewFallback=true;
                png=await CapturePreview(web);
            }
        } else png=await CapturePreview(web);
        using var stream=new MemoryStream(png,false);
        var captureMs=timer.Elapsed.TotalMilliseconds;
        stream.Position=0;
        var decoded=BitmapFrame.Create(stream,BitmapCreateOptions.None,BitmapCacheOption.OnLoad);
        // Keep the calibrated 920x617 CSS viewport, normalize its raster to 2x.
        const int width=1840,height=1234;
        if(Math.Abs((double)decoded.PixelWidth/decoded.PixelHeight-(double)width/height)>0.02)
            throw new InvalidOperationException("游戏画面比例改变，已停止。请恢复窗口后重新开始。");
        var resized=new TransformedBitmap(decoded,new ScaleTransform((double)width/decoded.PixelWidth,(double)height/decoded.PixelHeight));
        var bitmap=new FormatConvertedBitmap(resized,PixelFormats.Pbgra32,null,0);
        var pixels=new byte[width*height*4];bitmap.CopyPixels(pixels,width*4,0);
        // OCR does not need the vision engine's calibrated 2x raster. Use 1.5x
        // for text, keeping independent normalized coordinates for both rasters.
        const int ocrWidth=1380,ocrHeight=926;
        var ocrResized=new TransformedBitmap(decoded,new ScaleTransform((double)ocrWidth/decoded.PixelWidth,(double)ocrHeight/decoded.PixelHeight));
        var ocrBitmap=new FormatConvertedBitmap(ocrResized,PixelFormats.Pbgra32,null,0);
        var ocrPixels=new byte[ocrWidth*ocrHeight*4];ocrBitmap.CopyPixels(ocrPixels,ocrWidth*4,0);
        using var software=new SoftwareBitmap(BitmapPixelFormat.Bgra8,ocrWidth,ocrHeight,BitmapAlphaMode.Premultiplied);
        software.CopyFromBuffer(ocrPixels.AsBuffer());
        var rasterEnd=timer.Elapsed.TotalMilliseconds;
        var result=await ocr.RecognizeAsync(software);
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
        var pngPath=Path.Combine(directory,"current.png");var rgbaPath=Path.Combine(directory,"current.rgba");
        // Keep the exact source screenshot for evidence, without a second PNG encode.
        // OCR boxes are normalized, while the vision engine still receives calibrated 2x RGBA.
        await File.WriteAllBytesAsync(pngPath,png);
        for(int i=0;i<pixels.Length;i+=4)(pixels[i],pixels[i+2])=(pixels[i+2],pixels[i]);
        await File.WriteAllBytesAsync(rgbaPath,pixels);
        return new Frame(rgbaPath,pngPath,width,height,observations,capturedAt,
            new CaptureTimings(captureMs,rasterEnd-captureMs,ocrEnd-rasterEnd,timer.Elapsed.TotalMilliseconds-ocrEnd));
    }
    private static async Task<byte[]> CapturePreview(CoreWebView2 web) {
        using var stream=new MemoryStream();
        await web.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png,stream);
        return stream.ToArray();
    }
}
