using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

// The November 30 native Windows fixture reads the stage list and departure
// button but loses the selected map's white title in every full/banded pass.
internal static class StageDetailOcr {
    private static readonly string[] Names=["普隆德拉原野","普隆德拉地下水道","失事輪","柏伊亞嵐島","斐揚森林","斐揚洞穴","普隆德拉城"];
    private static bool HasName(string text)=>Names.Any(text.Contains);
    internal static bool NeedsSupplement(Observation[] observations) {
        var text=string.Join("",observations.Select(o=>o.text));
        return text.Contains("裝備分數")&&text.Contains("頭目")&&
            observations.Count(o=>o.x<.34&&HasName(o.text))>=2&&
            !observations.Any(o=>o.x>.34&&o.y>.55&&HasName(o.text));
    }
    internal static async Task<(Observation[] observations,OcrPass[] passes)> Read(OcrEngine engine,byte[] pixels,int width,int height,bool invert=false) {
        int left=(int)(width*.36),top=(int)(height*.30),cw=(int)(width*.60),ch=(int)(height*.14);
        var crop=new byte[cw*ch*4];
        for(int y=0;y<ch;y++)Buffer.BlockCopy(pixels,((top+y)*width+left)*4,crop,y*cw*4,cw*4);
        if(invert)for(int i=0;i<crop.Length;i+=4) {
            // Render dark text on light background without inventing characters.
            byte gray=(byte)(255-(crop[i]*29+crop[i+1]*150+crop[i+2]*77)/256);
            crop[i]=crop[i+1]=crop[i+2]=gray;crop[i+3]=255;
        }
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,ch,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var result=await engine.RecognizeAsync(bitmap);
        var observations=OcrReadings.Read(result,cw,ch,width,height,left,top);
        return(observations,[new OcrPass(invert?"stage-detail-inverted":"stage-detail",result.TextAngle,observations.Length)]);
    }
    internal static async Task<(Observation[] observations,OcrPass[] passes)> Supplement(OcrEngine engine,byte[] pixels,int width,int height,Observation[] observations) {
        if(!NeedsSupplement(observations))return(observations,[]);
        var focused=await Read(engine,pixels,width,height);
        var passes=focused.passes;
        if(!focused.observations.Any(o=>HasName(o.text))) {
            var inverted=await Read(engine,pixels,width,height,true);
            focused=(focused.observations.Concat(inverted.observations).ToArray(),focused.passes);
            passes=passes.Concat(inverted.passes).ToArray();
        }
        // Keep the actual recognized boxes; the existing controller still has
        // to confirm the requested map independently before clicking departure.
        return(observations.Concat(focused.observations).ToArray(),passes);
    }
}
