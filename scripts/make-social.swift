// Renders docs/social-preview.png (1280x640) for GitHub's social preview.
// Run: swift scripts/make-social.swift <island-frame.png>
import AppKit
import SwiftUI

let island = NSImage(contentsOfFile: CommandLine.arguments[1])!
let icon = NSImage(contentsOfFile: "build/icon-1024.png")!

struct Card: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.07, blue: 0.18), Color(red: 0.02, green: 0.02, blue: 0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 1, green: 0.35, blue: 0.55).opacity(0.55)).frame(width: 600).blur(radius: 160).offset(x: 360, y: 200)
            Circle().fill(Color(red: 0.45, green: 0.3, blue: 1).opacity(0.6)).frame(width: 600).blur(radius: 170).offset(x: -380, y: -180)
            HStack(spacing: 56) {
                VStack(alignment: .leading, spacing: 22) {
                    Image(nsImage: icon).resizable().frame(width: 150, height: 150)
                    Text("Music Notch").font(.system(size: 76, weight: .bold)).foregroundStyle(.white)
                    Text("A Dynamic Island for your Mac.\nAlbum art, controls, glass, presets.")
                        .font(.system(size: 30, weight: .medium)).foregroundStyle(.white.opacity(0.72))
                        .lineSpacing(6)
                    Text("Free · open source · brew install")
                        .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                }
                Image(nsImage: island).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 560, height: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 2))
                    .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            }
            .padding(.horizontal, 70)
        }
        .frame(width: 1280, height: 640)
    }
}

MainActor.assumeIsolated {
    let r = ImageRenderer(content: Card())
    r.scale = 1
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/social-preview.png"))
    print("Wrote docs/social-preview.png")
}
