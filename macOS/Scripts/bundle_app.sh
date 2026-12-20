#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Clikey"
BUNDLE_ID="com.clikey.app"
VERSION="1.1.0"
BUILD_CONFIG="release"
UNIVERSAL_BUILD="${CLIKEY_UNIVERSAL:-0}"

for arg in "$@"; do
    case "$arg" in
        --universal) UNIVERSAL_BUILD="1" ;;
        debug|release) BUILD_CONFIG="$arg" ;;
    esac
done

cd "$ROOT_DIR"

SWIFT_FLAGS=()
if [[ -n "${CLIKEY_SWIFT_EXTRA_FLAGS:-}" ]]; then
    read -r -a SWIFT_FLAGS <<< "${CLIKEY_SWIFT_EXTRA_FLAGS}"
fi
if [[ "$UNIVERSAL_BUILD" == "1" ]]; then
    echo "==> 1. 使用 Swift Package Manager 编译 Universal Binary (${BUILD_CONFIG}: arm64 + x86_64)..."
    SWIFT_FLAGS+=(--arch arm64 --arch x86_64)
else
    echo "==> 1. 使用 Swift Package Manager 编译 (${BUILD_CONFIG})..."
fi

swift build -c "$BUILD_CONFIG" "${SWIFT_FLAGS[@]}"

BIN_PATH="$(swift build -c "$BUILD_CONFIG" "${SWIFT_FLAGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "错误：未找到编译产物 $BIN_PATH" >&2
    exit 1
fi

APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> 2. 组装 ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSInputMonitoringUsageDescription</key>
    <string>Clikey 需要输入监控权限以统计每日各按键及鼠标点击的累计次数。Clikey 仅记录聚合次数，绝不记录输入顺序或密码。</string>
</dict>
</plist>
EOF

echo "==> 3. 生成应用图标 AppIcon.icns..."
SHARED_LOGO_PNG="${ROOT_DIR}/../assets/logo/clikey-logo.png"
ICON_SCRIPT="${ROOT_DIR}/build/.gen_icon.swift"
cat > "$ICON_SCRIPT" <<'SWIFT'
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outIcnsURL = URL(fileURLWithPath: CommandLine.arguments[1])
let sharedLogoPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
let sharedMasterImage: CGImage? = {
    guard !sharedLogoPath.isEmpty,
          FileManager.default.fileExists(atPath: sharedLogoPath),
          let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: sharedLogoPath) as CFURL, nil) else {
        return nil
    }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}()
// 标准 Apple ICNS PNG 块映射（Finder/Dock/Spotlight 全尺寸支持）
let entries: [(fourCC: String, px: Int)] = [
    ("icp4", 16),   // 16x16
    ("icp5", 32),   // 32x32
    ("ic11", 32),   // 16x16@2x
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func renderPNG(px: Int) -> Data? {
    let s = CGFloat(px)
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    if let master = sharedMasterImage {
        ctx.draw(master, in: CGRect(x: 0, y: 0, width: s, height: s))
    } else {
        // 回退矢量绘制
        let margin = s * 0.08
        let bgRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
        let bgPath = roundedRectPath(bgRect, radius: s * 0.21)
        ctx.saveGState()
        ctx.addPath(bgPath)
        ctx.clip()
        let colors = [
            CGColor(colorSpace: colorSpace, components: [1.0, 0.56, 0.18, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [0.88, 0.20, 0.24, 1.0])!
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: margin, y: s - margin),
                end: CGPoint(x: s - margin, y: margin),
                options: []
            )
        }
        ctx.restoreGState()

        let keyMargin = s * 0.21
        let keyRect = CGRect(x: keyMargin, y: keyMargin - s * 0.01, width: s - keyMargin * 2, height: s - keyMargin * 2)
        ctx.addPath(roundedRectPath(keyRect, radius: s * 0.12))
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.96])!)
        ctx.fillPath()

        let innerMargin = s * 0.265
        let innerRect = CGRect(x: innerMargin, y: innerMargin + s * 0.015, width: s - innerMargin * 2, height: s - innerMargin * 2)
        ctx.addPath(roundedRectPath(innerRect, radius: s * 0.085))
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.95, 0.90, 1.0])!)
        ctx.fillPath()

        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, s * 0.36, nil)
        let textColor = CGColor(colorSpace: colorSpace, components: [0.88, 0.24, 0.18, 1.0])!
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor
        ]
        let attrStr = NSAttributedString(string: "C", attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, [.useOpticalBounds])
        let textX = (s - bounds.width) / 2.0 - bounds.origin.x
        let textY = (s - bounds.height) / 2.0 - bounds.origin.y + s * 0.015
        ctx.textPosition = CGPoint(x: textX, y: textY)
        CTLineDraw(line, ctx)
    }

    guard let cgImage = ctx.makeImage() else { return nil }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, cgImage, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return data as Data
}

var pngCache: [Int: Data] = [:]
var body = Data()

for entry in entries {
    let png = pngCache[entry.px] ?? renderPNG(px: entry.px)
    guard let png else { continue }
    pngCache[entry.px] = png
    body.append(contentsOf: entry.fourCC.utf8)
    var chunkLen = UInt32(png.count + 8).bigEndian
    withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
    body.append(png)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
var totalLen = UInt32(body.count + 8).bigEndian
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(body)

try icns.write(to: outIcnsURL)
SWIFT

swift -module-cache-path "${CLANG_MODULE_CACHE_PATH:-/tmp/clikey-module-cache}" "$ICON_SCRIPT" "${RESOURCES_DIR}/AppIcon.icns" "$SHARED_LOGO_PNG"
rm -f "$ICON_SCRIPT"

echo "==> 4. 代码签名..."
SIGN_IDENTITY="${CLIKEY_CODESIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    IDENTITIES_OUT="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    if grep -q '"Clikey Local Sign"' <<< "$IDENTITIES_OUT"; then
        SIGN_IDENTITY="Clikey Local Sign"
    else
        SIGN_IDENTITY="$(sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' <<< "$IDENTITIES_OUT" | head -n 1)"
    fi
fi

if [[ -n "$SIGN_IDENTITY" ]]; then
    echo "    使用固定签名证书：${SIGN_IDENTITY}"
    codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
    echo "    未检测到固定代码签名证书，回退为本地 ad-hoc 签名（-）。"
    echo "    提示：ad-hoc 签名每次重新打包都会改变哈希，若更新后键盘不计数，请在"
    echo "    「系统设置 → 隐私与安全性 → 输入监控」中先点「-」移除旧 Clikey 再重新添加并重启。"
    echo "    如需跨构建保留权限，可在「钥匙串访问」创建名为 \"Clikey Local Sign\" 的代码签名证书，或传入 CLIKEY_CODESIGN_IDENTITY。"
    codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
fi

echo "==> 完成！已生成：${APP_BUNDLE}"
