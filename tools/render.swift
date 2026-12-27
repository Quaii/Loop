// Draws SVG files as flat pictures of 1024 pixels without transparency, or with it when the first word is --clear. Usage: swift render.swift <in.svg> <out.png> ...
import AppKit
var a = Array(CommandLine.arguments.dropFirst())
let isClear = a.first == "--clear"
if isClear { a.removeFirst() }
for i in stride(from: 0, to: a.count - 1, by: 2) {
    guard let image = NSImage(contentsOfFile: a[i]), let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (isClear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { exit(1) }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[i + 1]))
}
