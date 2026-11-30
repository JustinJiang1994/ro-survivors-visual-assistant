using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.Json;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using BitmapFrame = System.Windows.Media.Imaging.BitmapFrame;

namespace ROSurvivors.Windows;

// Read-only comparison on one frozen screenshot; never used to drive inputs.
internal static class OcrDiagnostic {
    private const int Width=1840,Height=1234;
    private sealed record Word(string text,double x,double y,double width,double height,double? textAngle);
    private sealed record Sample(string mode,int round,double milliseconds,Word[] words,string? error,string[] trace);
    public static async Task<string> Run(string source,string version,CancellationToken token) {
        var output=Path.Combine(Path.GetDirectoryName(source)!,"ocr-diagnostic-"+DateTime.Now.ToString("yyyyMMdd-HHmmss-fff")+".json");
        var samples=new List<Sample>();
        var bytes=await File.ReadAllBytesAsync(source,token);
        var pixels=await Task.Run(()=> {
            using var stream=new MemoryStream(bytes,false);
            var decoded=BitmapFrame.Create(stream,BitmapCreateOptions.None,BitmapCacheOption.OnLoad);
            var resized=new TransformedBitmap(decoded,new ScaleTransform((double)Width/decoded.PixelWidth,(double)Height/decoded.PixelHeight));
            var converted=new FormatConvertedBitmap(resized,PixelFormats.Pbgra32,null,0);
            var result=new byte[Width*Height*4];converted.CopyPixels(result,Width*4,0);return result;
        },token);
        string[] modes=["full-bgra","full-gray","two-bands","top-hud","position-heading-2x","stats-panel","stats-identity-2x","stage-detail","stage-detail-inverted","difficulty-supplement"];
        for(int round=0;round<3;round++) {
            for(int step=0;step<modes.Length;step++) {
                token.ThrowIfCancellationRequested();
                var mode=modes[(round+step)%modes.Length];
                var timer=Stopwatch.StartNew();
                var trace=new List<string>();
                try {
                    var words=await Task.Run(async()=> {
                        if(mode=="difficulty-supplement") {
                            var upper=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant")) ?? throw new InvalidOperationException("缺少繁体中文 OCR。");
                            var lower=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant")) ?? throw new InvalidOperationException("缺少繁体中文 OCR。");
                            var bands=await BandedOcr.Read(upper,lower,pixels,Width,Height);
                            var complete=await DifficultyOcr.Supplement(upper,pixels,Width,Height,bands.observations,trace.Add);
                            return complete.Select(o=>new Word(o.text,o.x*Width,(1-o.y-o.height)*Height,o.width*Width,o.height*Height,null)).ToArray();
                        }
                        if(mode.StartsWith("stage-detail")) {
                            var engine=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant")) ?? throw new InvalidOperationException("缺少繁体中文 OCR。");
                            var focused=await StageDetailOcr.Read(engine,pixels,Width,Height,mode.EndsWith("inverted"));
                            return focused.observations.Select(o=>new Word(o.text,o.x*Width,(1-o.y-o.height)*Height,o.width*Width,o.height*Height,null)).ToArray();
                        }
                        if(mode=="stats-identity-2x") {
                            var engine=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant")) ?? throw new InvalidOperationException("缺少繁体中文 OCR。");
                            var focused=await StatsIdentityOcr.Read(engine,pixels,Width,Height);
                            return focused.observations.Select(o=>new Word(o.text,o.x*Width,(1-o.y-o.height)*Height,o.width*Width,o.height*Height,null)).ToArray();
                        }
                        if(mode=="position-heading-2x") {
                            var engine=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant")) ?? throw new InvalidOperationException("缺少繁体中文 OCR。");
                            var focused=await PositionOcr.Read(engine,pixels,Width,Height);
                            return focused.observations.Select(o=>new Word(o.text,o.x*Width,(1-o.y-o.height)*Height,o.width*Width,o.height*Height,null)).ToArray();
                        }
                        if(mode=="top-hud")return await Recognize(pixels,0,(int)Math.Ceiling(Height*.24),false);
                        if(mode=="stats-panel")return await Recognize(pixels,(int)(Height*.17),(int)Math.Ceiling(Height*.67),false,(int)Math.Ceiling(Width*.32));
                        if(mode!="two-bands")return await Recognize(pixels,0,Height,mode=="full-gray");
                        const int middle=Height/2,overlap=96;
                        var top=Recognize(pixels,0,middle+overlap,false);
                        var bottom=Recognize(pixels,middle-overlap,Height-(middle-overlap),false);
                        await Task.WhenAll(top,bottom);
                        // Overlap is retained for recognition; ownership by center
                        // avoids recording duplicates in the comparison output.
                        return (await top).Where(w=>w.y+w.height/2<middle)
                            .Concat((await bottom).Where(w=>w.y+w.height/2>=middle)).ToArray();
                    },token);
                    samples.Add(new(mode,round,timer.Elapsed.TotalMilliseconds,words,null,trace.ToArray()));
                } catch(Exception e) when(e is not OperationCanceledException) {
                    samples.Add(new(mode,round,timer.Elapsed.TotalMilliseconds,[],e.GetType().Name+": "+e.Message,trace.ToArray()));
                }
                // Preserve completed samples even if a later round is cancelled.
                await File.WriteAllTextAsync(output,JsonSerializer.Serialize(new {version,source,width=Width,height=Height,samples}),CancellationToken.None);
                var summary="Version: "+version.Trim()+"\nSource: "+source+"\nFrozen 1840x1234 image; no PNG encoding during these samples.\n"+
                    string.Join("\n",samples.Select(s=>$"{s.mode} round {s.round+1}: {s.milliseconds:F1} ms, {s.words.Length} words, angles=[{string.Join(",",s.words.Select(w=>w.textAngle).Distinct())}]"+(s.error==null?"":" ERROR "+s.error)))+
                    "\n\n"+string.Join("\n\n",samples.Where(s=>s.trace.Length>0).Select(s=>$"{s.mode} round {s.round+1} trace:\n"+string.Join("\n",s.trace)))+
                    "\n\n"+string.Join("\n\n",samples.GroupBy(s=>s.mode).Select(g=>g.Key+" latest text:\n"+string.Join(" ",g.Last().words.Select(w=>w.text))));
                await File.WriteAllTextAsync(Path.ChangeExtension(output,".txt"),summary,CancellationToken.None);
            }
        }
        return output;
    }
    private static async Task<Word[]> Recognize(byte[] pixels,int top,int height,bool gray,int width=Width) {
        var engine=OcrEngine.TryCreateFromLanguage(new Language("zh-Hant"))
            ?? throw new InvalidOperationException("缺少繁体中文 OCR。");
        var crop=new byte[width*height*4];
        for(int y=0;y<height;y++)Buffer.BlockCopy(pixels,(top+y)*Width*4,crop,y*width*4,width*4);
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,width,height,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        using var converted=gray?SoftwareBitmap.Convert(bitmap,BitmapPixelFormat.Gray8,BitmapAlphaMode.Ignore):null;
        var result=await engine.RecognizeAsync(converted??bitmap);
        return result.Lines.SelectMany(l=>l.Words).Select(w=> {
            var b=OcrGeometry.Restore(w.BoundingRect.X,w.BoundingRect.Y,w.BoundingRect.Width,w.BoundingRect.Height,width,height,result.TextAngle);
            return new Word(w.Text,b.X,b.Y+top,b.Width,b.Height,result.TextAngle);
        }).ToArray();
    }
}
