namespace ROSurvivors.Windows;

internal static class OcrGeometry {
    internal readonly record struct Box(double X,double Y,double Width,double Height);
    // Windows OCR boxes are in the deskewed image. TextAngle rotates them
    // clockwise around the original image center (screen Y points down).
    // https://learn.microsoft.com/uwp/api/windows.media.ocr.ocrresult.textangle
    public static Box Restore(double x,double y,double width,double height,double imageWidth,double imageHeight,double? angle) {
        if(angle is null or 0)return new(x,y,width,height);
        double radians=angle.Value*Math.PI/180,cos=Math.Cos(radians),sin=Math.Sin(radians);
        var corners=new[]{(x,y),(x+width,y),(x,y+height),(x+width,y+height)};
        var mapped=corners.Select(p=> {
            double dx=p.Item1-imageWidth/2,dy=p.Item2-imageHeight/2;
            return (X:imageWidth/2+dx*cos-dy*sin,Y:imageHeight/2+dx*sin+dy*cos);
        }).ToArray();
        double left=mapped.Min(p=>p.X),top=mapped.Min(p=>p.Y);
        return new(left,top,mapped.Max(p=>p.X)-left,mapped.Max(p=>p.Y)-top);
    }
}
