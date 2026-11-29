using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

internal static class HeaderOcr {
    public static async Task<(Observation[] observations,OcrPass[] passes)> Read(OcrEngine engine,byte[] pixels,int width,int height) {
        int rows=(int)Math.Ceiling(height*.24);
        var crop=new byte[width*rows*4];
        Buffer.BlockCopy(pixels,0,crop,0,crop.Length);
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,width,rows,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var result=await engine.RecognizeAsync(bitmap);
        var observations=OcrReadings.Read(result,width,rows,width,height);
        return(observations,[new OcrPass("independent-top",result.TextAngle,observations.Length)]);
    }
}
