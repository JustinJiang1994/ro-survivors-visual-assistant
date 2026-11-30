using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.RegularExpressions;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

// Full-screen Chinese OCR can omit isolated slider percentages. Re-read only
// the numeric column of an observed, aligned difficulty panel; never infer a value.
internal static class DifficultyOcr {
    private static readonly string[] Names=["敵人數量","敵人傷害","敵人血量","敵人速度","事件數量"];
    private static readonly int[] Maxima=[350,175,250,175,250];
    public static async Task<Observation[]> Supplement(OcrEngine engine,byte[] pixels,int width,int height,Observation[] observations,Action<string>? trace=null) {
        observations=await RecoverLabels(engine,pixels,width,height,observations);
        var labels=new List<Observation>();
        foreach(var name in Names) {
            var matches=observations.Where(o=>o.text==name).ToArray();
            if(matches.Length!=1){trace?.Invoke($"label {name}: {matches.Length} matches");return observations;}
            labels.Add(matches[0]);
        }
        for(int i=1;i<labels.Count;i++) {
            var gap=labels[i-1].y-labels[i].y;
            if(Math.Abs(labels[i].x-labels[0].x)>.015||gap<.025||gap>.065){trace?.Invoke($"unaligned label {Names[i]}: gap={gap:F5}");return observations;}
        }
        bool HasValue(Observation row)=>observations.Any(o=>o.x>row.x+row.width&&Math.Abs(o.y+o.height/2-row.y-row.height/2)<.012&&o.text.Contains('%'));
        if(labels.All(HasValue)){trace?.Invoke("all rows already have percentages");return observations;}
        // Prefer a percentage anchor. Wuying's frozen difficulty image can
        // omit every percent sign, so the five aligned, observed row labels
        // may also anchor the numeric column in the calibrated panel layout.
        // This selects pixels only; values still must be recognized and validated.
        var anchors=observations.Where(o=>Regex.IsMatch(o.text,@"^\s*\d{3}\s*%\s*$")&&
            labels.Any(row=>o.x>row.x+.25&&o.x<row.x+.5&&Math.Abs(o.y+o.height/2-row.y-row.height/2)<.012)).ToArray();
        if(anchors.Length==0&&!observations.Any(o=>o.text.Contains("前往野外")||o.text.Contains("難度"))){trace?.Invoke("no difficulty heading or percent anchor");return observations;}
        // Frozen Wuying frame: labels x~.286, slider ends x~.660,
        // numbers x~.679. Exclude slider knobs from the text column.
        var left=Math.Max(0,(int)((anchors.Length>0?anchors.Min(o=>o.x)-.012:labels[0].x+.38)*width));
        var right=Math.Min(width,(int)Math.Ceiling((anchors.Length>0?anchors.Max(o=>o.x+o.width)+.018:labels[0].x+.46)*width));
        var top=Math.Max(0,(int)((1-labels[0].y-labels[0].height-.018)*height));
        var bottom=Math.Min(height,(int)Math.Ceiling((1-labels[^1].y+.018)*height));
        const int scale=2;
        int cw=(right-left)*scale,ch=(bottom-top)*scale;
        if(cw<=0||ch<=0)return observations;
        var crop=new byte[cw*ch*4];
        for(int y=0;y<ch;y++)for(int x=0;x<cw;x++) {
            int src=((top+y/scale)*width+left+x/scale)*4,dst=(y*cw+x)*4;
            // Preserve the screenshot's antialiasing and contrast; only magnify.
            Buffer.BlockCopy(pixels,src,crop,dst,4);
        }
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,ch,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var recognized=await engine.RecognizeAsync(bitmap);
        trace?.Invoke($"crop=({left},{top})-({right},{bottom}), scale={scale}, angle={recognized.TextAngle}; raw={recognized.Text}");
        var additions=new List<Observation>();
        foreach(var line in recognized.Lines) {
            var text=string.Concat(line.Words.Select(w=>w.Text)).Normalize(System.Text.NormalizationForm.FormKC);
            if(!Regex.IsMatch(text,@"^[0-9]{3}%$")||!int.TryParse(text.TrimEnd('%'),out var value)){trace?.Invoke("reject syntax: "+text);continue;}
            var x=line.Words.Min(w=>w.BoundingRect.X);var y=line.Words.Min(w=>w.BoundingRect.Y);
            var r=line.Words.Max(w=>w.BoundingRect.Right);var b=line.Words.Max(w=>w.BoundingRect.Bottom);
            var box=OcrGeometry.Restore(x,y,r-x,b-y,cw,ch,recognized.TextAngle);
            var item=new Observation(text,1,(left+box.X/scale)/width,1-(top+(box.Y+box.Height)/scale)/height,box.Width/scale/width,box.Height/scale/height);
            var rows=labels.Select((row,i)=>(row,i)).Where(p=>Math.Abs(item.y+item.height/2-p.row.y-p.row.height/2)<.012).ToArray();
            if(rows.Length!=1||HasValue(rows[0].row)||value<100||value>Maxima[rows[0].i]||value%5!=0){trace?.Invoke($"reject row/value: {text}, centerY={item.y+item.height/2:F5}, matches={rows.Length}");continue;}
            additions.Add(item);
            trace?.Invoke($"accepted {Names[rows[0].i]}={text}");
        }
        // Ambiguous duplicates are retained: the controller rejects the row.
        return observations.Concat(additions).ToArray();
    }

    private static async Task<Observation[]> RecoverLabels(OcrEngine engine,byte[] pixels,int width,int height,Observation[] observations) {
        // On the frozen 20261130-112604-137 frame, band OCR omits 敵人速度.
        // Requiring all five labels before reading any crop deadlocked the
        // numeric fallback. Use aligned observed labels to locate pixels only;
        // every missing label still has to be read from that same image.
        var known=Names.Select((name,index)=>(index,items:observations.Where(o=>o.text==name).ToArray()))
            .Where(p=>p.items.Length==1).Select(p=>(p.index,item:p.items[0])).ToArray();
        if(known.Length<3||known.Length==5||!observations.Any(o=>o.text.Contains("難度")||o.text.Contains("前往野外")))return observations;
        if(known.Any(p=>Math.Abs(p.item.x-known[0].item.x)>.015))return observations;
        var gaps=known.Zip(known.Skip(1),(a,b)=>(a.item.y+a.item.height/2-b.item.y-b.item.height/2)/(b.index-a.index)).ToArray();
        if(gaps.Any(g=>g<.025||g>.065)||gaps.Max()-gaps.Min()>.008)return observations;
        var gap=gaps.Average();
        var firstCenter=known.Average(p=>p.item.y+p.item.height/2+p.index*gap);
        var halfHeight=known.Max(p=>p.item.height)/2;
        int left=Math.Max(0,(int)((known.Min(p=>p.item.x)-.01)*width));
        int right=Math.Min(width,(int)Math.Ceiling((known.Max(p=>p.item.x+p.item.width)+.02)*width));
        int top=Math.Max(0,(int)((1-firstCenter-halfHeight-.015)*height));
        int bottom=Math.Min(height,(int)Math.Ceiling((1-firstCenter+4*gap+halfHeight+.015)*height));
        int cw=right-left,ch=bottom-top;
        if(cw<=0||ch<=0)return observations;
        var crop=new byte[cw*ch*4];
        for(int y=0;y<ch;y++)Buffer.BlockCopy(pixels,((top+y)*width+left)*4,crop,y*cw*4,cw*4);
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,ch,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var recognized=await engine.RecognizeAsync(bitmap);
        var additions=OcrReadings.Read(recognized,cw,ch,width,height,left,top).Where(o=> {
            int index=Array.IndexOf(Names,o.text);
            return index>=0&&!observations.Any(old=>old.text==o.text)
                &&Math.Abs(o.x-known[0].item.x)<.015
                &&Math.Abs(o.y+o.height/2-(firstCenter-index*gap))<.012;
        });
        return observations.Concat(additions).ToArray();
    }
}
