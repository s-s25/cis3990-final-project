// Draws the app icon: a teal rep ring with a check mark on navy. An abstract mark, with no people in it.
//
//   swift FormCoach/tools/make_app_icon.swift FormCoach/FormCoach/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let navy: UInt32 = 0x1B2A4A
let deepNavy: UInt32 = 0x101A30
let teal: UInt32 = 0x2A9D8F

// Opaque, since iOS app icons can't have transparency.
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
let full = CGFloat(size)
let center = CGPoint(x: full / 2, y: full / 2)

// Background: navy, a little lighter toward the top.
let background = CGGradient(colorsSpace: nil, colors: [color(navy), color(deepNavy)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(background, start: CGPoint(x: 0, y: full), end: CGPoint(x: 0, y: 0), options: [])

// The ring's track, then most of a rep's worth of progress around it.
let radius: CGFloat = 310
let width: CGFloat = 92
context.setLineCap(.round)
context.setLineWidth(width)
context.setStrokeColor(color(teal, 0.18))
context.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
context.strokePath()

// Core Graphics' y axis points up, so clockwise from the top runs from 90° down through 0°.
let start = CGFloat.pi / 2
let end = start - .pi * 2 * 0.78
context.setStrokeColor(color(teal))
context.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
context.strokePath()

// A check mark in the middle.
context.setStrokeColor(color(0xFFFFFF))
context.setLineWidth(84)
context.setLineJoin(.round)
context.move(to: CGPoint(x: center.x - 150, y: center.y + 5))
context.addLine(to: CGPoint(x: center.x - 45, y: center.y - 100))
context.addLine(to: CGPoint(x: center.x + 160, y: center.y + 125))
context.strokePath()

let image = context.makeImage()!
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't write \(output.path)") }
print("Wrote \(output.path)")
