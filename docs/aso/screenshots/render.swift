// Mac App Store 用。実際のウィンドウの縦横比を維持し、背景・ロゴ・文案を合成する。
import AppKit
import Foundation

struct Scene: Decodable {
    let id: String
    let accent: String
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let width = 2880
let height = 1800
let board = NSRect(x: 0, y: 0, width: width, height: height)

func color(_ hex: String) -> NSColor {
    let rgb = Int(hex, radix: 16) ?? 0
    return NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

func caption(
    _ text: String, rect: NSRect, size: CGFloat, weight: NSFont.Weight, ink: NSColor,
    locale: String, tracking: CGFloat = 0, fixed: Bool = false
) throws {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byWordWrapping
    paragraph.lineSpacing = weight == .bold ? 0 : 12
    for step in 0...18 {
        let pointSize = size - CGFloat(step) * 2
        let font: NSFont =
            fixed
            ? .monospacedSystemFont(ofSize: pointSize, weight: weight)
            : .systemFont(ofSize: pointSize, weight: weight)
        let string = NSAttributedString(
            string: text,
            attributes: [
                .font: font, .foregroundColor: ink, .paragraphStyle: paragraph, .kern: tracking,
                NSAttributedString.Key(kCTLanguageAttributeName as String): locale,
            ])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let bounds = string.boundingRect(with: NSSize(width: rect.width, height: 4000), options: options)
        let required = string.boundingRect(with: NSSize(width: 6000, height: 4000), options: options)
        if bounds.height <= rect.height && (weight != .bold || required.width <= rect.width) {
            string.draw(with: rect, options: options)
            return
        }
    }
    throw Problem("文案が収まりません \(text)")
}

func background(_ accent: NSColor, index: Int) {
    let base = color("08121F")
    base.setFill()
    board.fill()
    NSGradient(starting: color("0C1C30"), ending: color("040911"))?.draw(in: board, angle: 62)
    let glow = NSGradient(starting: accent.withAlphaComponent(0.32), ending: accent.withAlphaComponent(0))
    glow?.draw(fromCenter: NSPoint(x: 2170, y: 810), radius: 0, toCenter: NSPoint(x: 2170, y: 810), radius: 1390)
    // 波形は背景の下部だけに配置し、実測グラフや操作部品と重ねない。
    for i in 0..<35 {
        let offset = CGFloat(i)
        let y = 1435 + offset * 10
        let path = NSBezierPath()
        path.move(to: NSPoint(x: -10, y: y))
        path.curve(
            to: NSPoint(x: 1220, y: y + 25 - offset * 5),
            controlPoint1: NSPoint(x: 470, y: y + 280 - offset * 7),
            controlPoint2: NSPoint(x: 740, y: y - 290 + offset * 6))
        path.curve(
            to: NSPoint(x: 2930, y: 1170 + offset * 14),
            controlPoint1: NSPoint(x: 1930, y: y + 380 - offset * 4),
            controlPoint2: NSPoint(x: 2180, y: 490 + offset * 24 + CGFloat(index * 30)))
        accent.withAlphaComponent(0.32 - offset * 0.007).setStroke()
        path.lineWidth = 1.8
        path.stroke()
    }
}

func render(_ scene: Scene, index: Int, copy: [String], locale: String, icon: NSImage, input: URL, output: URL) throws {
    let file = input.appendingPathComponent(scene.id + ".png")
    guard let screen = NSImage(contentsOf: file), screen.size.width > 0, screen.size.height > 0 else {
        throw Problem("実画面がありません \(file.path)")
    }
    let ratio = screen.size.width / screen.size.height
    let settings = scene.id == "06-display"
    guard (settings ? 0.95...1.95 : 0.74...0.86).contains(ratio) else {
        throw Problem("画面の縦横比を確認してください \(file.path)")
    }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let canvas = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else {
        throw Problem("描画領域を作成できません。")
    }
    let accent = color(scene.accent)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    canvas.translateBy(x: 0, y: CGFloat(height))
    canvas.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: true)
    NSGraphicsContext.current?.imageInterpolation = .high
    background(accent, index: index)
    icon.draw(
        in: NSRect(x: 146, y: 144, width: 140, height: 140), from: .zero, operation: .sourceOver,
        fraction: 1, respectFlipped: true, hints: nil)
    try caption(
        "Pulse", rect: NSRect(x: 303, y: 166, width: 640, height: 130),
        size: 76, weight: .semibold, ink: .white, locale: locale, tracking: -2)
    let textWidth: CGFloat = settings ? 1090 : 1180
    let lines = copy[0].components(separatedBy: "\n")
    guard lines.count == 2 else { throw Problem("見出しを2行に分けてください。") }
    // 見出しの2行で同じ文字サイズを使う。
    var size: CGFloat = ["ja", "zh-Hant", "ko"].contains(locale) ? 150 : 158
    while lines.contains(where: {
        ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]).width > textWidth
            - 8
    }) {
        size -= 2
        if size < 100 { throw Problem("見出しが長すぎます \(lines)") }
    }
    for (number, line) in lines.enumerated() {
        try caption(
            line, rect: NSRect(x: 156, y: 478 + CGFloat(number) * size * 1.18, width: textWidth, height: 240),
            size: size, weight: .bold, ink: number == 0 ? .white : accent, locale: locale, tracking: -2)
    }
    try caption(
        copy[1], rect: NSRect(x: 164, y: 548 + size * 2.36, width: textWidth - 64, height: 336),
        size: 59, weight: .medium, ink: color("D8E5F3"), locale: locale)
    try caption(
        String(format: "%02d / 06", index + 1), rect: NSRect(x: 164, y: 1610, width: 500, height: 90),
        size: 40, weight: .medium, ink: color("BCCDE1"), locale: locale, tracking: 2, fixed: true)
    let shotHeight = min(1550, (settings ? 1430 : 1310) / ratio)
    let shotWidth = shotHeight * ratio
    let box = NSRect(
        x: (settings ? 2032 : 2104) - shotWidth / 2, y: (1800 - shotHeight) / 2,
        width: shotWidth, height: shotHeight)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.62)
    shadow.shadowBlurRadius = 65
    shadow.shadowOffset = NSSize(width: 0, height: -28)
    shadow.set()
    screen.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    guard let image = canvas.makeImage(),
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw Problem("PNG 出力に失敗しました。") }
    try data.write(to: output.appendingPathComponent(scene.id + ".png"), options: .atomic)
}

do {
    let args = CommandLine.arguments
    guard args.count >= 3 else { throw Problem("render.swift 入力先 出力先 [ja en-US zh-Hant ko es-MX pt-BR]") }
    let source = URL(fileURLWithPath: args[1]).standardizedFileURL
    let destination = URL(fileURLWithPath: args[2]).standardizedFileURL
    guard source.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath() else {
        throw Problem("入力先と出力先を分けてください。")
    }
    let scenes = try JSONDecoder().decode(
        [Scene].self, from: Data(contentsOf: here.appendingPathComponent("scenes.json")))
    let text = try JSONDecoder().decode(
        [String: [[String]]].self, from: Data(contentsOf: here.appendingPathComponent("copy.json")))
    let iconPath = "../../../Pulse/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-128@2x.png"
    guard let icon = NSImage(contentsOf: here.appendingPathComponent(iconPath)) else { throw Problem("アイコンがありません。") }
    for lang in args.count > 3 ? Array(args.dropFirst(3)) : text.keys.sorted() {
        guard let copy = text[lang], copy.count == scenes.count, copy.allSatisfy({ $0.count == 2 }) else {
            throw Problem("文案が不足しています \(lang)")
        }
        let out = destination.appendingPathComponent(lang)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (index, scene) in scenes.enumerated() {
            try autoreleasepool {
                try render(
                    scene, index: index, copy: copy[index], locale: lang, icon: icon,
                    input: source.appendingPathComponent(lang), output: out)
            }
        }
        NSLog("%@ %d 枚", lang, scenes.count)
    }
} catch {
    NSLog("%@", error.localizedDescription)
    exit(1)
}
