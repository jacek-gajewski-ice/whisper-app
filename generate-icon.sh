#!/usr/bin/env bash
# Build an AppIcon.icns from a downloaded microphone PNG composited onto a
# blue rounded-square gradient. Run once; build.sh caches the .icns.
set -euo pipefail

cd "$(dirname "$0")"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# Material Design Icons microphone, recolored white via Iconify URL params.
# Iconify's free tier serves SVG; macOS 14+ NSImage loads SVG natively.
ICON_URL="https://api.iconify.design/mdi/microphone.svg?color=%23ffffff"

echo "==> downloading mic SVG"
curl -fsSL "${ICON_URL}" -o "${WORK}/mic.svg"
head -c 200 "${WORK}/mic.svg"; echo

echo "==> rendering master 1024×1024 (blue gradient + centered mic)"
swift - "${WORK}/mic.svg" "${WORK}/master.png" <<'SWIFT'
import AppKit
import Foundation

let micPath = CommandLine.arguments[1]
let outPath = CommandLine.arguments[2]
let size: CGFloat = 1024
let micTargetSize: CGFloat = 600   // mic occupies ~58% of the canvas

let canvas = NSImage(size: NSSize(width: size, height: size))
canvas.lockFocus()

let rect = NSRect(x: 0, y: 0, width: size, height: size)
let radius = size * 0.22
let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

NSGraphicsContext.saveGraphicsState()
bg.addClip()
let gradient = NSGradient(colors: [
    NSColor(red: 0.34, green: 0.62, blue: 1.00, alpha: 1.0),
    NSColor(red: 0.07, green: 0.30, blue: 0.85, alpha: 1.0)
])!
gradient.draw(in: rect, angle: -90)
NSGraphicsContext.restoreGraphicsState()

guard let mic = NSImage(contentsOfFile: micPath) else {
    fputs("error: could not load \(micPath)\n", stderr)
    exit(1)
}
let micRect = NSRect(x: (size - micTargetSize) / 2,
                     y: (size - micTargetSize) / 2,
                     width: micTargetSize,
                     height: micTargetSize)
mic.draw(in: micRect, from: .zero, operation: .sourceOver, fraction: 1.0)

canvas.unlockFocus()

guard let tiff = canvas.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("error: png encoding failed\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
SWIFT

echo "==> producing iconset (10 sizes)"
ICONSET="${WORK}/AppIcon.iconset"
mkdir -p "${ICONSET}"
for spec in "16:16" "32:16@2x" "32:32" "64:32@2x" "128:128" "256:128@2x" "256:256" "512:256@2x" "512:512"; do
    px="${spec%:*}"
    name="${spec#*:}"
    sips -z "${px}" "${px}" "${WORK}/master.png" --out "${ICONSET}/icon_${name}.png" >/dev/null
done
cp "${WORK}/master.png" "${ICONSET}/icon_512x512@2x.png"

echo "==> compiling AppIcon.icns"
iconutil -c icns "${ICONSET}" -o AppIcon.icns

ls -lh AppIcon.icns
echo "Done."
