import AppKit
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let ink = NSColor(srgbRed:0.06,green:0.13,blue:0.25,alpha:1)
let blue = NSColor(srgbRed:0.04,green:0.35,blue:0.83,alpha:1)

// Finder draws the two real icons. Only the website needs them baked in.
func draw(_ filename:String, scale:Int, guide:Bool = false) {
    let context = CGContext(data:nil,width:660*scale,height:330*scale,bitsPerComponent:8,bytesPerRow:0,
                            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:false)
    defer { NSGraphicsContext.restoreGraphicsState() }
    let rect = CGRect(x:0,y:0,width:660,height:330)
    NSGradient(starting:NSColor(srgbRed:0.87,green:0.93,blue:1,alpha:1),ending:.white)!.draw(in:rect,angle:90)

    func label(_ line:String, x:CGFloat = 330, top:CGFloat, size:CGFloat, weight:NSFont.Weight, color:NSColor) {
        let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color]
        let text = line as NSString
        let bounds = text.size(withAttributes:attrs)
        text.draw(at:NSPoint(x:(x-bounds.width/2).rounded(),y:(330-top-bounds.height).rounded()),withAttributes:attrs)
    }
    label("将 Phinder 拖到「应用程序」",top:30,size:26,weight:.bold,color:ink)
    label("Drag Phinder to Applications",top:73,size:18,weight:.medium,color:ink)
    let arrow = NSBezierPath()
    arrow.move(to:NSPoint(x:273,y:136))
    arrow.line(to:NSPoint(x:387,y:136))
    arrow.move(to:NSPoint(x:364,y:159))
    arrow.line(to:NSPoint(x:387,y:136))
    arrow.line(to:NSPoint(x:364,y:113))
    arrow.lineWidth=7
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    blue.setStroke()
    arrow.stroke()
    if guide {
        NSImage(contentsOfFile:"Assets/Phinder.png")!.draw(in:CGRect(x:94,y:90,width:92,height:92))
        NSColor(srgbRed:0.12,green:0.59,blue:0.98,alpha:1).setFill()
        NSBezierPath(roundedRect:CGRect(x:475,y:101,width:90,height:65),xRadius:8,yRadius:8).fill()
        NSBezierPath(roundedRect:CGRect(x:475,y:145,width:40,height:29),xRadius:6,yRadius:6).fill()
        for (name,x) in [("Phinder",140.0),("Applications",520.0)] {
            label(name,x:x,top:250,size:16,weight:.medium,color:ink)
        }
    }
    let type = guide ? UTType.png : UTType.tiff
    let target = CGImageDestinationCreateWithURL(root.appendingPathComponent(filename) as CFURL,type.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(target,context.makeImage()!,[kCGImagePropertyDPIWidth:72*scale,kCGImagePropertyDPIHeight:72*scale] as CFDictionary)
    precondition(CGImageDestinationFinalize(target))
}

draw("background.tiff",scale:1)
draw("background@2x.tiff",scale:2)
draw("Install.png",scale:2,guide:true)
