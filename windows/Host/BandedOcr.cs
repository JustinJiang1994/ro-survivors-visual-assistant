using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

// Wuying frozen-image diagnostics recovered 169 words in these overlapping
// bands where whole-frame OCR returned none in all three repeated samples.
internal static class BandedOcr {
    public static async Task<(Observation[] observations,OcrPass[] passes)> Read(
        OcrEngine upperEngine,OcrEngine lowerEngine,byte[] pixels,int width,int height) {
        int middle=height/2,overlap=Math.Min(96,middle),lowerTop=middle-overlap;
        async Task<(Observation[] observations,OcrPass pass)> Band(OcrEngine engine,int top,int rows,string name,bool upper) {
            var crop=new byte[checked(width*rows*4)];
            Buffer.BlockCopy(pixels,top*width*4,crop,0,crop.Length);
            using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,width,rows,BitmapAlphaMode.Premultiplied);
            bitmap.CopyFromBuffer(crop.AsBuffer());
            var result=await engine.RecognizeAsync(bitmap);
            var readings=OcrReadings.Read(result,width,rows,width,height,0,top)
                .Where(o=>upper ? (1-o.y-o.height/2)*height<middle : (1-o.y-o.height/2)*height>=middle).ToArray();
            return(readings,new OcrPass(name,result.TextAngle,readings.Length));
        }
        var upper=Band(upperEngine,0,middle+overlap,"upper-band",true);
        var lower=Band(lowerEngine,lowerTop,height-lowerTop,"lower-band",false);
        await Task.WhenAll(upper,lower);
        return(upper.Result.observations.Concat(lower.Result.observations).ToArray(),[upper.Result.pass,lower.Result.pass]);
    }
}
