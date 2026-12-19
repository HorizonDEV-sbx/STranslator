import AppKit
// Genera l'icona: swift icon.swift <cartella.iconset>
// Una S formata da due frecce opposte: da Windows a Mac.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
func color(_ hex: Int) -> CGColor {
    CGColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
func gradient(_ a: Int, _ b: Int) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(a), color(b)] as CFArray, locations: [0, 1])!
}
/// Metà superiore della S su una tela 1024×1024: freccia verso destra, curva a sinistra, fino al centro.
func arrow() -> CGPath {
    let line = CGMutablePath()
    line.move(to: CGPoint(x: 625, y: 682))
    line.addLine(to: CGPoint(x: 427, y: 682))
    line.addArc(center: CGPoint(x: 427, y: 597), radius: 85, startAngle: .pi / 2, endAngle: .pi * 1.5, clockwise: false)
    line.addLine(to: CGPoint(x: 512, y: 512))
    let head = CGMutablePath()
    head.addLines(between: [CGPoint(x: 618, y: 768), CGPoint(x: 618, y: 596), CGPoint(x: 728, y: 682)])
    head.closeSubpath()
    let shape = line.copy(strokingWithWidth: 88, lineCap: .butt, lineJoin: .round, miterLimit: 4)
        .union(head).union(head.copy(strokingWithWidth: 28, lineCap: .round, lineJoin: .round, miterLimit: 4))
    return shape
}
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = points * scale
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    c.saveGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(gradient(0x2B2F77, 0x0D1030), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()
    for (turn, light, dark) in [(CGFloat.pi, 0xFF9D5C, 0xFF4F7B), (0, 0x6FF3D6, 0x2BA8FF)] {
        c.saveGState()
        c.translateBy(x: 512, y: 512); c.rotate(by: turn); c.scaleBy(x: 1.2, y: 1.2); c.translateBy(x: -512, y: -512)
        c.addPath(arrow()); c.clip()
        c.drawLinearGradient(gradient(light, dark), start: CGPoint(x: 728, y: 768), end: CGPoint(x: 342, y: 468), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
