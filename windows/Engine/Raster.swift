import Foundation
// The shared vision code needs RGBA scaling and cropping only. No Apple APIs.
struct CGImage {
    let width:Int
    let height:Int
    let bytes:[UInt8] // top-down, RGBA8, premultiplied
    func cropping(to rect:CGRect)->CGImage? {
        let x=max(0,Int(rect.minX)), y=max(0,Int(rect.minY))
        let w=min(width-x,Int(rect.width)), h=min(height-y,Int(rect.height))
        guard w>0,h>0 else {return nil}
        var result=[UInt8]();result.reserveCapacity(w*h*4)
        for row in y..<y+h {result.append(contentsOf:bytes[((row*width+x)*4)..<((row*width+x+w)*4)])}
        return CGImage(width:w,height:h,bytes:result)
    }
}
enum CGImageAlphaInfo:UInt32 {case premultipliedLast=1}
func CGColorSpaceCreateDeviceRGB()->Int {0}
enum RasterQuality {case none,low,medium,high}
final class CGContext {
    let data:UnsafeMutableRawPointer;let width:Int;let height:Int;let stride:Int
    var interpolationQuality=RasterQuality.low
    var outputClip:CGRect?
    init?(data:UnsafeMutableRawPointer?,width:Int,height:Int,bitsPerComponent:Int,bytesPerRow:Int,space:Int,bitmapInfo:UInt32) {
        guard let data,width>0,height>0,bitsPerComponent==8,bytesPerRow>=width*4 else {return nil}
        self.data=data;self.width=width;self.height=height;self.stride=bytesPerRow
    }
    func draw(_ image:CGImage,in rect:CGRect) {
        let target=data.assumingMemoryBound(to:UInt8.self)
        let x0=max(0,min(width,Int(outputClip?.minX ?? 0)))
        let x1=max(x0,min(width,Int(ceil(outputClip?.maxX ?? Double(width)))))
        let y0=max(0,min(height,Int(outputClip?.minY ?? 0)))
        let y1=max(y0,min(height,Int(ceil(outputClip?.maxY ?? Double(height)))))
        guard x0<x1,y0<y1 else {return}
        if interpolationQuality != .none {
            func weights(_ source:Int,_ target:Int)->[[(Int,Double)]] {
                let scale=max(1,Double(source)/Double(target))
                func cubic(_ d:Double)->Double {
                    let x=abs(d)
                    if x<1 {return 1.5*x*x*x-2.5*x*x+1}
                    if x<2 {return -0.5*x*x*x+2.5*x*x-4*x+2}
                    return 0
                }
                return (0..<target).map { i in
                    let center=target>1 ? Double(i)*Double(source-1)/Double(target-1):Double(source-1)/2
                    var values=[(Int,Double)]();var sum=0.0
                    for j in Int(ceil(center-2*scale))...Int(floor(center+2*scale)) {
                        let d=(Double(j)-center)/scale
                        let weight=cubic(d)
                        values.append((max(0,min(source-1,j)),weight));sum+=weight
                    }
                    return values.map {($0.0,$0.1/sum)}
                }
            }
            // Quartz aligns the endpoint pixel centers. Center-of-cell scaling
            // shifts a 4x minimap sample by up to 1.5 source pixels at its edges.
            let wx=weights(image.width,width),wy=weights(image.height,height)
            var horizontal=[Double](repeating:0,count:width*image.height*4)
            // Share each tap's index and weight across RGBA. Keep each channel's
            // accumulation order unchanged so the rounded pixels stay identical.
            let sourceRows=wy[y0..<y1].flatMap {$0.map {$0.0}}
            for y in sourceRows.min()!...sourceRows.max()! {for x in x0..<x1 {
                var r=0.0,g=0.0,b=0.0,a=0.0
                let row=y*image.width*4
                for (sx,w) in wx[x] {
                    let i=row+sx*4
                    r+=Double(image.bytes[i])*w;g+=Double(image.bytes[i+1])*w
                    b+=Double(image.bytes[i+2])*w;a+=Double(image.bytes[i+3])*w
                }
                let i=(y*width+x)*4
                horizontal[i]=r;horizontal[i+1]=g;horizontal[i+2]=b;horizontal[i+3]=a
            }}
            for y in y0..<y1 {for x in x0..<x1 {
                var r=0.0,g=0.0,b=0.0,a=0.0
                for (sy,w) in wy[y] {
                    let i=(sy*width+x)*4
                    r+=horizontal[i]*w;g+=horizontal[i+1]*w
                    b+=horizontal[i+2]*w;a+=horizontal[i+3]*w
                }
                let i=y*stride+x*4
                target[i]=UInt8(max(0,min(255,r.rounded())))
                target[i+1]=UInt8(max(0,min(255,g.rounded())))
                target[i+2]=UInt8(max(0,min(255,b.rounded())))
                target[i+3]=UInt8(max(0,min(255,a.rounded())))
            }}
            return
        }
        // Area resampling preserves thin gold rims and tiny minimap glyphs
        // when shrinking a 2x screenshot; point bilinear sampling drops them.
        let scaleX=Double(image.width)/Double(width),scaleY=Double(image.height)/Double(height)
        for y in y0..<y1 {
            let top=Double(y)*scaleY,bottom=Double(y+1)*scaleY
            for x in x0..<x1 {
                let left=Double(x)*scaleX,right=Double(x+1)*scaleX
                var sums=[Double](repeating:0,count:4)
                for sy in Int(top)..<min(image.height,Int(ceil(bottom))) {
                    let wy=min(bottom,Double(sy+1))-max(top,Double(sy))
                    for sx in Int(left)..<min(image.width,Int(ceil(right))) {
                        let weight=wy*(min(right,Double(sx+1))-max(left,Double(sx)))
                        let index=(sy*image.width+sx)*4
                        for c in 0..<4 {sums[c]+=Double(image.bytes[index+c])*weight}
                    }
                }
                for c in 0..<4 {target[y*stride+x*4+c]=UInt8(max(0,min(255,(sums[c]/(scaleX*scaleY)).rounded())))}
            }
        }
    }
}
struct CGPoint {let x:Double;let y:Double}
struct CGRect {
    let minX:Double;let minY:Double;let width:Double;let height:Double
    var maxX:Double {minX+width};var maxY:Double {minY+height}
    init(x:Double,y:Double,width:Double,height:Double) {minX=x;minY=y;self.width=width;self.height=height}
    init(x:Int,y:Int,width:Int,height:Int) {self.init(x:Double(x),y:Double(y),width:Double(width),height:Double(height))}
    func contains(_ p:CGPoint)->Bool {p.x>=minX && p.x<=maxX && p.y>=minY && p.y<=maxY}
    func union(_ r:CGRect)->CGRect {let x=min(minX,r.minX),y=min(minY,r.minY);return CGRect(x:x,y:y,width:max(maxX,r.maxX)-x,height:max(maxY,r.maxY)-y)}
    func insetBy(dx:Double,dy:Double)->CGRect {CGRect(x:minX+dx,y:minY+dy,width:width-2*dx,height:height-2*dy)}
    func intersection(_ r:CGRect)->CGRect {let x=max(minX,r.minX),y=max(minY,r.minY);return CGRect(x:x,y:y,width:max(0,min(maxX,r.maxX)-x),height:max(0,min(maxY,r.maxY)-y))}
}
