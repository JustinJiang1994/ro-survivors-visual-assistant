using System.Runtime.InteropServices.WindowsRuntime;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;

namespace ROSurvivors.Windows;

internal static class HeaderOcr {
    public static async Task<(Observation[] observations,OcrPass[] passes)> Read(OcrEngine engine,byte[] pixels,int width,int height) {
        return await Region(engine,pixels,width,height,0,width,(int)Math.Ceiling(height*.24),"independent-top");
    }
    public static Task<(Observation[] observations,OcrPass[] passes)> ReadStats(OcrEngine engine,byte[] pixels,int width,int height)=>
        Region(engine,pixels,width,height,(int)(height*.17),(int)Math.Ceiling(width*.32),(int)Math.Ceiling(height*.67),"focused-stats-first");
    private static async Task<(Observation[] observations,OcrPass[] passes)> Region(OcrEngine engine,byte[] pixels,int width,int height,int top,int cw,int rows,string name) {
        var crop=new byte[cw*rows*4];
        for(int y=0;y<rows;y++)Buffer.BlockCopy(pixels,(top+y)*width*4,crop,y*cw*4,cw*4);
        using var bitmap=new SoftwareBitmap(BitmapPixelFormat.Bgra8,cw,rows,BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(crop.AsBuffer());
        var result=await engine.RecognizeAsync(bitmap);
        var observations=OcrReadings.Read(result,cw,rows,width,height,0,top);
        return(observations,[new OcrPass(name,result.TextAngle,observations.Length)]);
    }
}
