import AppKit
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let icon = NSImage(contentsOfFile:"Assets/Phinder.png")!
let blue = NSColor(srgbRed:0.06,green:0.38,blue:0.87,alpha:1)
let ink = NSColor(srgbRed:0.09,green:0.17,blue:0.30,alpha:1)

func artwork(progress:Double?) -> CGImage {
    let height:CGFloat = progress == nil ? 490 : 280
    let context = CGContext(data:nil,width:660,height:Int(height),bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
    defer { NSGraphicsContext.restoreGraphicsState() }
    let rect = CGRect(x:0,y:0,width:660,height:height)
    NSGradient(starting:NSColor(srgbRed:0.86,green:0.93,blue:1,alpha:1),ending:.white)!.draw(in:rect,angle:90)
    func title(_ line:String,_ top:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ color:NSColor) {
        let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color]
        let s=line as NSString
        s.draw(at:NSPoint(x:(660-s.size(withAttributes:attrs).width)/2,y:height-top-size),withAttributes:attrs)
    }
    title("Phinder",23,30,.bold,ink)
    title("拖动到应用程序   /   Drag to Applications",69,15,.medium,ink)
    let y=height-165
    for i in 0..<3 {
        let path=NSBezierPath()
        let x=CGFloat(288+32*i)
        path.move(to:NSPoint(x:x,y:y+16))
        path.line(to:NSPoint(x:x+16,y:y))
        path.line(to:NSPoint(x:x,y:y-16))
        path.lineWidth=7
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        blue.withAlphaComponent(0.26+Double(i)*0.32).setStroke()
        path.stroke()
    }
    if let p=progress {
        let x=CGFloat(140+380*p)
        let box=CGRect(x:90,y:y-50,width:100,height:100)
        icon.draw(in:box,from:.zero,operation:.sourceOver,fraction:0.35)
        blue.setFill()
        NSBezierPath(roundedRect:CGRect(x:470,y:y-37,width:100,height:70),xRadius:9,yRadius:9).fill()
        NSBezierPath(roundedRect:CGRect(x:470,y:y+16,width:45,height:30),xRadius:6,yRadius:6).fill()
        for (name,center) in [("Phinder",140.0),("Applications",520.0)] {
            let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:15,weight:.medium),.foregroundColor:ink]
            let label = name as NSString
            label.draw(at:NSPoint(x:center-label.size(withAttributes:attrs).width/2,y:36),withAttributes:attrs)
        }
        icon.draw(in:box.offsetBy(dx:x-140,dy:sin(p * .pi)*20),from:.zero,operation:.sourceOver,fraction:1)
        let cursor = NSBezierPath()
        let tip = NSPoint(x:x+18,y:y+sin(p * .pi)*20-12)
        cursor.move(to:tip)
        for point in [(0,-25),(6,-19),(11,-29),(16,-26),(11,-17),(20,-17)] {
            cursor.line(to:NSPoint(x:tip.x+CGFloat(point.0),y:tip.y+CGFloat(point.1)))
        }
        cursor.close()
        cursor.lineWidth=3
        NSColor.white.setStroke()
        cursor.stroke()
        ink.setFill()
        cursor.fill()
    } else {
        title("选中下方演示后按空格   /   Select the guide and press Space",268,13,.medium,ink)
    }
    return context.makeImage()!
}

let png=CGImageDestinationCreateWithURL(root.appendingPathComponent("background.png") as CFURL,UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(png,artwork(progress:nil),nil)
precondition(CGImageDestinationFinalize(png))
let url=root.appendingPathComponent("Install.gif")
let count=30
let gif=CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,count,nil)!
CGImageDestinationSetProperties(gif,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
for frame in 0..<count {
    let t=min(1,max(0,Double(frame-4)/19))
    CGImageDestinationAddImage(gif,artwork(progress:t*t*(3-2*t)),
        [kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.08]] as CFDictionary)
}
precondition(CGImageDestinationFinalize(gif))
precondition(CGImageSourceGetCount(CGImageSourceCreateWithURL(url as CFURL,nil)!) == count)
