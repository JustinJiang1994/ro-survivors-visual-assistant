using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

// Read only actual pixels. Narrow, enlarged strips reduce interference from
// numeric table rows; no title, header or pause text is synthesized.
internal static class StatsIdentityOcr {
    public static async Task<(Observation[] observations,OcrPass[] passes)> Read(OcrEngine engine,byte[] pixels,int width,int height) {
        var observations=new List<Observation>();var passes=new List<OcrPass>();
        foreach(var region in new[]{(name:"stats-header-2x",top:.17,bottom:.285),(name:"stats-footer-2x",top:.735,bottom:.825)}) {
            const int scale=2;
            int left=(int)(width*.01),top=(int)(height*region.top);
            int columns=(int)Math.Ceiling(width*.30),rows=(int)Math.Ceiling(height*(region.bottom-region.top));
            int cw=columns*scale,ch=rows*scale;
            if(cw>OcrEngine.MaxImageDimension||ch>OcrEngine.MaxImageDimension)throw new InvalidOperationException("属性补读图片超过 OCR 尺寸限制");
            var crop=new byte[checked(cw*ch*4)];
            // Integer nearest-neighbor enlargement preserves the exact source
            // colors and avoids another blur pass on already normalized text.
            for(int y=0;y<ch;y++)for(int x=0;x<cw;x++)
                Buffer.BlockCopy(pixels,((top+y/scale)*width+left+x/scale)*4,crop,(y*cw+x)*4,4);
            using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,ch,BitmapAlphaMode.Premultiplied);
            bitmap.CopyFromBuffer(crop.AsBuffer());
            var result=await engine.RecognizeAsync(bitmap);
            // Scale both local and full-frame geometry, so normalized boxes
            // retain their original coordinates and remain usable by the engine.
            var found=OcrReadings.Read(result,cw,ch,width*scale,height*scale,left*scale,top*scale);
            observations.AddRange(found);passes.Add(new(region.name,result.TextAngle,found.Length));
        }
        return(observations.ToArray(),passes.ToArray());
    }
}
