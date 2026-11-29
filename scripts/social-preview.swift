// Genera l'immagine di anteprima per GitHub (1280×640).
// Uso: swift scripts/social-preview.swift Assets/AppIcon.svg docs/screenshots/en/explore.png docs/social-preview.png
import AppKit

let W: CGFloat = 1280, H: CGFloat = 640
let args = CommandLine.arguments
let logo = NSImage(contentsOfFile: args[1])!
let shot = NSImage(contentsOfFile: args[2])!
let out = args[3]

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1)          // origine in alto a sinistra
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

// Sfondo: gradiente scuro con i colori dell'icona.
NSGradient(colors: [color(0x141832), color(0x2B2466), color(0x4A2FA8)])!
    .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -25)

// Screenshot a destra, che esce dal bordo.
let shotW: CGFloat = 760
let shotH = shotW * shot.size.height / shot.size.width
let shotRect = NSRect(x: 600, y: 118, width: shotW, height: shotH)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow(); shadow.shadowBlurRadius = 40; shadow.shadowOffset = NSSize(width: 0, height: -16)
shadow.shadowColor = NSColor.black.withAlphaComponent(0.55); shadow.set()
color(0xFFFFFF).setFill(); NSBezierPath(roundedRect: shotRect, xRadius: 14, yRadius: 14).fill()
NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.saveGraphicsState()
NSBezierPath(roundedRect: shotRect, xRadius: 14, yRadius: 14).addClip()
shot.draw(in: shotRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
NSGraphicsContext.restoreGraphicsState()

// Colonna di sinistra.
let left: CGFloat = 72
logo.draw(in: NSRect(x: left - 10, y: 78, width: 120, height: 120), from: .zero, operation: .sourceOver,
          fraction: 1, respectFlipped: true, hints: nil)

func text(_ s: String, _ font: NSFont, _ c: NSColor, _ rect: NSRect, kern: CGFloat = 0, line: CGFloat = 0) {
    let p = NSMutableParagraphStyle(); p.lineSpacing = line
    NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c, .kern: kern, .paragraphStyle: p])
        .draw(with: rect, options: [.usesLineFragmentOrigin])
}
text("MacSciriat", .systemFont(ofSize: 76, weight: .heavy), .white, NSRect(x: left, y: 206, width: 560, height: 96), kern: -1.5)
text("Find out what's filling up your Mac\nand free space safely.", .systemFont(ofSize: 29, weight: .medium),
     color(0xFFFFFF, 0.88), NSRect(x: left, y: 306, width: 540, height: 90), line: 4)

// Etichette delle funzioni.
let chips = ["Developer caches", "Docker", "Xcode Simulators", "LLM models", "Browser caches", "Time Machine"]
let chipFont = NSFont.systemFont(ofSize: 19, weight: .semibold)
var x = left, y: CGFloat = 418
for chip in chips {
    let w = (chip as NSString).size(withAttributes: [.font: chipFont]).width + 30
    if x + w > 560 { x = left; y += 46 }
    let r = NSRect(x: x, y: y, width: w, height: 36)
    color(0xFFFFFF, 0.13).setFill(); NSBezierPath(roundedRect: r, xRadius: 18, yRadius: 18).fill()
    color(0xFFFFFF, 0.22).setStroke(); let b = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 18, yRadius: 18); b.lineWidth = 1; b.stroke()
    text(chip, chipFont, .white, NSRect(x: x + 15, y: y + 7, width: w, height: 30))
    x += w + 10
}
text("Free & open source  ·  macOS 14+  ·  Apple Silicon & Intel", .systemFont(ofSize: 19, weight: .medium),
     color(0xFFD166), NSRect(x: left, y: 560, width: 600, height: 30))

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
