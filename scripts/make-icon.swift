// Renders Resources/AppIcon.icns.  Run: swift scripts/make-icon.swift
import AppKit
import SwiftUI

struct Icon: View {
    var body: some View {
        let squircle = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            // Deep night gradient with colour blooming underneath, like light through glass.
            LinearGradient(colors: [Color(red: 0.11, green: 0.1, blue: 0.24), Color(red: 0.02, green: 0.02, blue: 0.05)],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(red: 1, green: 0.35, blue: 0.55)).frame(width: 520).blur(radius: 120).offset(x: -170, y: 230)
            Circle().fill(Color(red: 0.45, green: 0.3, blue: 1)).frame(width: 520).blur(radius: 130).offset(x: 200, y: 170)
            Circle().fill(Color(red: 1, green: 0.65, blue: 0.25)).frame(width: 300).blur(radius: 110).offset(x: 20, y: 360)

            // Frosted pane in the lower half.
            RoundedRectangle(cornerRadius: 70, style: .continuous)
                .fill(.white.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 70, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 3))
                .frame(width: 560, height: 300)
                .offset(y: 170)
            // Progress line + controls hint on the pane.
            VStack(spacing: 34) {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2)).frame(width: 420, height: 14)
                    Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.5, blue: 0.6), Color(red: 0.6, green: 0.45, blue: 1)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: 250, height: 14)
                }
                HStack(spacing: 70) {
                    Image(systemName: "backward.fill").font(.system(size: 54, weight: .bold))
                    Image(systemName: "pause.fill").font(.system(size: 78, weight: .bold))
                    Image(systemName: "forward.fill").font(.system(size: 54, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.92))
            }
            .offset(y: 175)

            // The island, hanging from the top edge.
            VStack {
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.55, blue: 0.35), Color(red: 0.85, green: 0.2, blue: 0.55),
                                                      Color(red: 0.35, green: 0.2, blue: 0.8)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Circle().fill(.white.opacity(0.85)).frame(width: 34).offset(x: 22, y: -22))
                        .frame(width: 124, height: 124)
                    Spacer()
                    HStack(spacing: 12) {
                        ForEach(Array([70.0, 112, 54, 92].enumerated()), id: \.offset) { _, h in
                            Capsule()
                                .fill(LinearGradient(colors: [Color(red: 1, green: 0.6, blue: 0.7), Color(red: 0.65, green: 0.5, blue: 1)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 20, height: h)
                        }
                    }
                }
                .padding(.horizontal, 34)
                .frame(width: 600, height: 196)
                .background(UnevenRoundedRectangle(bottomLeadingRadius: 98, bottomTrailingRadius: 98, style: .continuous)
                    .fill(.black))
                .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 98, bottomTrailingRadius: 98, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.clear, .white.opacity(0.22)], startPoint: .top, endPoint: .bottom),
                                  lineWidth: 3))
                .shadow(color: .black.opacity(0.5), radius: 30, y: 16)
                Spacer()
            }
        }
        .frame(width: 824, height: 824)
        .clipShape(squircle)
        .overlay(squircle.strokeBorder(.white.opacity(0.12), lineWidth: 2))
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func render() throws {
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = 1
    guard let cg = renderer.cgImage else { fatalError("render failed") }
    let rep = NSBitmapImageRep(cgImage: cg)
    let png = rep.representation(using: .png, properties: [:])!
    let dir = URL(fileURLWithPath: "build/AppIcon.iconset")
    try? FileManager.default.removeItem(at: dir)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try png.write(to: URL(fileURLWithPath: "build/icon-1024.png"))
}

try MainActor.assumeIsolated { try render() }

// Downscale into every size macOS wants, then pack.
let sizes = [16, 32, 64, 128, 256, 512, 1024]
let names: [Int: [String]] = [16: ["16x16"], 32: ["16x16@2x", "32x32"], 64: ["32x32@2x"], 128: ["128x128"],
                              256: ["128x128@2x", "256x256"], 512: ["256x256@2x", "512x512"], 1024: ["512x512@2x"]]
for s in sizes {
    for n in names[s]! {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        p.arguments = ["-z", "\(s)", "\(s)", "build/icon-1024.png", "--out", "build/AppIcon.iconset/icon_\(n).png"]
        p.standardOutput = nil
        try p.run(); p.waitUntilExit()
    }
}
let pack = Process()
pack.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", "build/AppIcon.iconset", "-o", "Resources/AppIcon.icns"]
try pack.run(); pack.waitUntilExit()
print("Wrote Resources/AppIcon.icns")
