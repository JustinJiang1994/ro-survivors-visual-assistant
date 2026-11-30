using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.RegularExpressions;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

// Re-read only an observed, incomplete UI region. Crops use original pixels;
// the classifier still requires actual text, never inferred labels or values.
internal static class HudOcr {
    public static async Task<(Observation[] observations,OcrPass[] passes)> Supplement(OcrEngine engine,byte[] pixels,int width,int height,Observation[] observations,bool topAlreadyRead=false) {
        // The panel can open on the derived-stat list, with no STR/AGI rows.
        // Wuying's upper band can be empty while the lower band still reads
        // DEF/armor/critical rows. Those observed labels must also trigger the
        // focused crop; they do not by themselves classify the panel as open.
        string[] statsNames=["STR","AGI","VIT","INT","DEX","LUK",
            "HP","近戰 ATK","遠程 ATK","MATK","傷害","冷卻縮減","速度",
            "DEF","護甲","受到傷害","爆擊","貫穿","普攻貫穿","爆擊傷害","迴避","尋寶率"];
        int statLabels=observations.Where(o=>o.x<.30&&o.y>.15&&o.y<.85&&statsNames.Contains(o.text.Trim())).Select(o=>o.text.Trim()).Distinct().Count();
        bool experience=observations.Any(o=>o.text.Trim().Equals("EXP",StringComparison.OrdinalIgnoreCase)&&o.x<.25&&o.y>.85&&o.height<.04);
        bool timer=observations.Any(o=>o.x>.30&&o.x<.60&&o.y>.90&&o.height<.06&&Regex.IsMatch(o.text,@"\b\d{2}\s*:\s*\d{2}\b"));
        bool position=observations.Any(o=>o.x>.78&&o.y>.90&&Regex.IsMatch(o.text,@"[（(]\s*\d+\s*[,，]\s*\d+"));
        bool completeStats=HasIdentity(observations);
        bool stats=statLabels>=3&&!completeStats;
        if(!stats&&(topAlreadyRead||!experience||!timer||position))return(observations,[]);
        int left=0,top=stats?(int)(height*.17):0;
        int cw=stats?(int)Math.Ceiling(width*.32):width,ch=(int)Math.Ceiling(height*(stats ? .67 : .24));
        var crop=new byte[cw*ch*4];
        for(int y=0;y<ch;y++)Buffer.BlockCopy(pixels,((top+y)*width+left)*4,crop,y*cw*4,cw*4);
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,ch,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var result=await engine.RecognizeAsync(bitmap);
        var additions=OcrReadings.Read(result,cw,ch,width,height,left,top);
        // When a complete stats panel is recovered, its focused readings own
        // this rectangle. Avoid mixing contradictory full/crop numeric rows.
        if(stats&&additions.Any(o=>o.text.Contains("本局素質"))&&additions.Any(o=>o.text.Contains("總計")))
            observations=observations.Where(o=>!(o.x+o.width/2<.32&&o.y+o.height/2>.16&&o.y+o.height/2<.83)).ToArray();
        var merged=observations.Concat(additions.Where(item=>!observations.Any(o=>o.text==item.text&&Math.Abs(o.x-item.x)<.01&&Math.Abs(o.y-item.y)<.01))).ToArray();
        var passes=new List<OcrPass>{new(stats?"stats-panel":"top-hud",result.TextAngle,additions.Length)};
        if(stats&&!HasIdentity(merged)) {
            var focused=await StatsIdentityOcr.Read(engine,pixels,width,height);
            merged=merged.Concat(focused.observations.Where(item=>!merged.Any(o=>o.text==item.text&&Math.Abs(o.x-item.x)<.01&&Math.Abs(o.y-item.y)<.01))).ToArray();
            passes.AddRange(focused.passes);
        }
        return(merged,passes.ToArray());
    }
    internal static bool HasIdentity(Observation[] observations)=>observations.Any(o=>o.text.Contains("本局素質"))&&
        ((observations.Any(o=>o.text.Contains("總計"))&&observations.Any(o=>o.text.Contains("基礎")))||observations.Any(o=>o.text.Contains("遊戲已暫停")));
}
