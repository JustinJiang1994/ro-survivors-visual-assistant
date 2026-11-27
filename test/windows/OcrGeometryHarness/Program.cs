using ROSurvivors.Windows;

void Equal(OcrGeometry.Box actual,OcrGeometry.Box expected) {
    if(Math.Abs(actual.X-expected.X)>1e-8||Math.Abs(actual.Y-expected.Y)>1e-8||
       Math.Abs(actual.Width-expected.Width)>1e-8||Math.Abs(actual.Height-expected.Height)>1e-8)
        throw new Exception($"OCR coordinate mismatch: {actual}, expected {expected}");
}
// Non-square source: rotating around (100,50), not the crop's upper-left.
Equal(OcrGeometry.Restore(20,10,30,5,200,100,null),new(20,10,30,5));
Equal(OcrGeometry.Restore(20,10,30,5,200,100,0),new(20,10,30,5));
Equal(OcrGeometry.Restore(20,10,30,5,200,100,90),new(135,-30,5,30));
Equal(OcrGeometry.Restore(20,10,30,5,200,100,-90),new(60,100,5,30));
Equal(OcrGeometry.Restore(20,10,30,5,200,100,180),new(150,85,30,5));
// A 45-degree square centered on the image stays centered; bounding all four
// corners is necessary, not just mapping its upper-left and lower-right.
double side=20*Math.Sqrt(2);
Equal(OcrGeometry.Restore(90,40,20,20,200,100,45),new(100-side/2,50-side/2,side,side));
Console.WriteLine("OCR geometry: null/zero, clockwise/counterclockwise, non-square center and four-corner bounds passed");
