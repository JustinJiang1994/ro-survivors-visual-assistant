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
    public static async Task<Observation[]> Supplement(OcrEngine engine,byte[] pixels,int width,int height,Observation[] observations) {
        var labels=new List<Observation>();
        foreach(var name in Names) {
            var matches=observations.Where(o=>o.text==name).ToArray();
            if(matches.Length!=1)return observations;
            labels.Add(matches[0]);
        }
        for(int i=1;i<labels.Count;i++) {
            var gap=labels[i-1].y-labels[i].y;
            if(Math.Abs(labels[i].x-labels[0].x)>.015||gap<.025||gap>.065)return observations;
        }
        bool HasValue(Observation row)=>observations.Any(o=>o.x>row.x+row.width&&Math.Abs(o.y+o.height/2-row.y-row.height/2)<.012&&o.text.Contains('%'));
        if(labels.All(HasValue))return observations;
        // Prefer a percentage anchor. Wuying's frozen difficulty image can
        // omit every percent sign, so the five aligned, observed row labels
        // may also anchor the numeric column in the calibrated panel layout.
        // This selects pixels only; values still must be recognized and validated.
        var anchors=observations.Where(o=>Regex.IsMatch(o.text,@"^\s*\d{3}\s*%\s*$")&&
            labels.Any(row=>o.x>row.x+.25&&o.x<row.x+.5&&Math.Abs(o.y+o.height/2-row.y-row.height/2)<.012)).ToArray();
        if(anchors.Length==0&&!observations.Any(o=>o.text.Contains("前往野外")||o.text.Contains("難度")))return observations;
        var left=Math.Max(0,(int)((anchors.Length>0?anchors.Min(o=>o.x)-.012:labels[0].x+.35)*width));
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
        var additions=new List<Observation>();
        foreach(var line in recognized.Lines) {
            var text=string.Concat(line.Words.Select(w=>w.Text));
            if(!Regex.IsMatch(text,@"^\d{3}%$")||!int.TryParse(text.TrimEnd('%'),out var value))continue;
            var x=line.Words.Min(w=>w.BoundingRect.X);var y=line.Words.Min(w=>w.BoundingRect.Y);
            var r=line.Words.Max(w=>w.BoundingRect.Right);var b=line.Words.Max(w=>w.BoundingRect.Bottom);
            var box=OcrGeometry.Restore(x,y,r-x,b-y,cw,ch,recognized.TextAngle);
            var item=new Observation(text,1,(left+box.X/scale)/width,1-(top+(box.Y+box.Height)/scale)/height,box.Width/scale/width,box.Height/scale/height);
            var rows=labels.Select((row,i)=>(row,i)).Where(p=>Math.Abs(item.y+item.height/2-p.row.y-p.row.height/2)<.012).ToArray();
            if(rows.Length!=1||HasValue(rows[0].row)||value<100||value>Maxima[rows[0].i]||value%5!=0)continue;
            additions.Add(item);
        }
        // Ambiguous duplicates are retained: the controller rejects the row.
        return observations.Concat(additions).ToArray();
    }
}
