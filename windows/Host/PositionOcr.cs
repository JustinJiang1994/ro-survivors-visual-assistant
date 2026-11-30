using System.Runtime.InteropServices.WindowsRuntime;
using System.Text.RegularExpressions;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

// A damaged coordinate is not a movement target. Re-read only the rendered
// minimap heading, enlarged with its original pixels; never repair digits.
internal static class PositionOcr {
    internal static bool IsHeading(Observation o)=>o.x>.80&&o.y>.92&&o.height<.06;
    internal static bool IsComplete(Observation o)=>IsHeading(o)&&
        Regex.IsMatch(o.text,@"[（(]\s*\d{1,3}\s*[,，]\s*\d{1,3}\s*[）)]\s*$");
    public static async Task<(Observation[] observations,OcrPass[] passes)> Supplement(OcrEngine engine,byte[] pixels,int width,int height,Observation[] observations) {
        bool battle=observations.Any(o=>o.x>.3&&o.x<.6&&o.y>.90&&Regex.IsMatch(o.text,@"\b\d{2}\s*:\s*\d{2}\b"))&&
            observations.Any(o=>o.x<.25&&o.y>.85&&o.text.Trim().Equals("EXP",StringComparison.OrdinalIgnoreCase));
        if(!battle)return(observations,[]);
        if(observations.Any(IsComplete))return(observations.Where(o=>!IsHeading(o)||IsComplete(o)).ToArray(),[]);
        var focused=await Read(engine,pixels,width,height);
        // Only a complete, actually recognized pair replaces damaged header
        // observations. Failure keeps the existing no-position/release behavior.
        if(!focused.observations.Any(IsComplete))return(observations,focused.passes);
        return(observations.Where(o=>!IsHeading(o)).Concat(focused.observations.Where(IsComplete)).ToArray(),focused.passes);
    }
    public static async Task<(Observation[] observations,OcrPass[] passes)> Read(OcrEngine engine,byte[] pixels,int width,int height) {
        const int scale=2;
        int left=(int)(width*.81),top=(int)(height*.015);
        int columns=Math.Min(width-left,(int)Math.Ceiling(width*.185)),rows=(int)Math.Ceiling(height*.055);
        int cw=columns*scale,ch=rows*scale;
        if(cw>OcrEngine.MaxImageDimension||ch>OcrEngine.MaxImageDimension)throw new InvalidOperationException("坐标补读图片超过 OCR 尺寸限制");
        var crop=new byte[checked(cw*ch*4)];
        for(int y=0;y<ch;y++)for(int x=0;x<cw;x++)
            Buffer.BlockCopy(pixels,((top+y/scale)*width+left+x/scale)*4,crop,(y*cw+x)*4,4);
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,ch,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var result=await engine.RecognizeAsync(bitmap);
        var found=OcrReadings.Read(result,cw,ch,width*scale,height*scale,left*scale,top*scale);
        return(found,[new("position-heading-2x",result.TextAngle,found.Length)]);
    }
}
