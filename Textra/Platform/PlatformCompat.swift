//
//  PlatformCompat.swift
//  Textra
//
//  Thin cross-platform compatibility layer abstracting AppKit (macOS) and UIKit (iOS/iPadOS)
//  primitives for images, colors, fonts, pasteboard, URL opening, and luminance math.
//

import Foundation
import SwiftUI
import ImageIO

#if os(macOS)
import AppKit
public typealias TextraPlatformImage = NSImage
public typealias TextraPlatformColor = NSColor
public typealias TextraPlatformFont = NSFont
public typealias TextraPlatformFontWeight = NSFont.Weight
#elseif os(iOS)
import UIKit
public typealias TextraPlatformImage = UIImage
public typealias TextraPlatformColor = UIColor
public typealias TextraPlatformFont = UIFont
public typealias TextraPlatformFontWeight = UIFont.Weight
#endif

public extension SwiftUI.Image {
    /// Creates a SwiftUI Image from a cross-platform `TextraPlatformImage`.
    init(textraPlatformImage: TextraPlatformImage) {
        #if os(macOS)
        self.init(nsImage: textraPlatformImage)
        #elseif os(iOS)
        self.init(uiImage: textraPlatformImage)
        #endif
    }
}

/// Cross-platform system pasteboard access.
public enum TextraPasteboard {
    public static func copyString(_ string: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = string
        #endif
    }

    public static func readString() -> String? {
        #if os(macOS)
        NSPasteboard.general.string(forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string
        #endif
    }
}

/// Cross-platform external URL, privacy settings, and file-browser actions.
public enum TextraPlatformActions {
    public static var isRevealInFileBrowserSupported: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    public static func openExternalURL(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(iOS)
        UIApplication.shared.open(url)
        #endif
    }

    public static func openAppPrivacySettings() {
        #if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
        #elseif os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #endif
    }

    public static func revealInFileBrowser(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([url])
        #else
        _ = url
        #endif
    }
}

/// Efficient downsampled image decoder and size inspector backed by ImageIO.
public enum TextraImageLoader {
    public static func decodeImage(at url: URL, maxPixelSize: Int? = nil) -> TextraPlatformImage? {
        if let maxPixelSize, maxPixelSize > 0,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                #if os(macOS)
                return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                #elseif os(iOS)
                return UIImage(cgImage: cgImage)
                #endif
            }
        }
        #if os(macOS)
        return NSImage(contentsOf: url)
        #elseif os(iOS)
        return UIImage(contentsOfFile: url.path)
        #endif
    }

    public static func pixelSize(of image: TextraPlatformImage) -> CGSize {
        #if os(macOS)
        return image.size
        #elseif os(iOS)
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        #endif
    }
}

/// Cross-platform sRGB luminance and hex formatting utilities.
public enum TextraColorTools {
    public static func platformColor(from color: Color) -> TextraPlatformColor {
        TextraPlatformColor(color)
    }

    public static func sRGBComponents(of color: Color) -> (r: Double, g: Double, b: Double, a: Double)? {
        #if os(macOS)
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return (Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent), Double(rgb.alphaComponent))
        #elseif os(iOS)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return nil
        }
        return (Double(r), Double(g), Double(b), Double(a))
        #endif
    }

    public static func relativeLuminance(of color: Color) -> Double {
        guard let c = sRGBComponents(of: color) else { return 0.0 }
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    }

    public static func hexString(of color: Color, fallback: String = "#000000") -> String {
        guard let c = sRGBComponents(of: color) else { return fallback }
        let r = Int(max(0, min(255, round(c.r * 255.0))))
        let g = Int(max(0, min(255, round(c.g * 255.0))))
        let b = Int(max(0, min(255, round(c.b * 255.0))))
        return String(format: "#%02x%02x%02x", r, g, b)
    }
}

/// Cross-platform font factory supporting system, serif, rounded, and monospaced designs.
public enum TextraFontFactory {
    public static func systemFont(
        size: CGFloat,
        weight: TextraPlatformFontWeight = .regular,
        family: EditorFontFamily = .system
    ) -> TextraPlatformFont {
        let base = TextraPlatformFont.systemFont(ofSize: size, weight: weight)
        #if os(macOS)
        let design: NSFontDescriptor.SystemDesign
        switch family {
        case .system: design = .default
        case .serif: design = .serif
        case .rounded: design = .rounded
        case .monospaced: design = .monospaced
        }
        if let descriptor = base.fontDescriptor.withDesign(design),
           let designed = NSFont(descriptor: descriptor, size: size) {
            return designed
        }
        return base
        #elseif os(iOS)
        let design: UIFontDescriptor.SystemDesign
        switch family {
        case .system: design = .default
        case .serif: design = .serif
        case .rounded: design = .rounded
        case .monospaced: design = .monospaced
        }
        if let descriptor = base.fontDescriptor.withDesign(design) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
        #endif
    }

    public static func monospacedFont(
        size: CGFloat,
        weight: TextraPlatformFontWeight = .regular
    ) -> TextraPlatformFont {
        TextraPlatformFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    public static func withTraits(
        bold: Bool,
        italic: Bool,
        base: TextraPlatformFont
    ) -> TextraPlatformFont {
        #if os(macOS)
        let manager = NSFontManager.shared
        var current = base
        if bold {
            current = manager.convert(current, toHaveTrait: .boldFontMask)
        }
        if italic {
            current = manager.convert(current, toHaveTrait: .italicFontMask)
        }
        return current
        #elseif os(iOS)
        var traits = base.fontDescriptor.symbolicTraits
        if bold {
            traits.insert(.traitBold)
        }
        if italic {
            traits.insert(.traitItalic)
        }
        if let descriptor = base.fontDescriptor.withSymbolicTraits(traits) {
            return UIFont(descriptor: descriptor, size: base.pointSize)
        }
        return base
        #endif
    }
}

public extension View {
    /// Applies `.checkbox` toggle style on macOS and `.switch` on iOS/iPadOS.
    @ViewBuilder
    func textraCheckboxToggleStyle() -> some View {
        #if os(macOS)
        self.toggleStyle(.checkbox)
        #else
        self.toggleStyle(.switch)
        #endif
    }

    /// Applies `.borderlessButton` menu style on macOS and `.automatic` on iOS/iPadOS.
    @ViewBuilder
    func textraBorderlessMenuStyle() -> some View {
        #if os(macOS)
        self.menuStyle(.borderlessButton)
        #else
        self.menuStyle(.automatic)
        #endif
    }

    /// Handles Escape exit commands cleanly on macOS while compiling safely on iOS.
    @ViewBuilder
    func textraOnExitCommand(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        self.onExitCommand(perform: action)
        #else
        self
        #endif
    }
}
