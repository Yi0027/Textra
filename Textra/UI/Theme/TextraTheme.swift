//
//  TextraTheme.swift
//  Textra
//
//  Semantic color tokens and theme presets for Textra's macOS UI.
//

import SwiftUI

public struct TextraThemePalette {
    public let windowBackground: Color
    public let editorBackground: Color
    public let sidebarBackground: Color
    public let cardBackground: Color
    public let alternatingRowBackground: Color
    public let accent: Color
    public let primaryText: Color
    public let secondaryText: Color
    public let syntaxMarker: Color
    public let wikilink: Color
    public let border: Color

    public static func palette(
        for preset: ThemePreset,
        accentPreference: AccentColorPreference = .system,
        colorScheme: ColorScheme
    ) -> TextraThemePalette {
        let base: TextraThemePalette
        switch preset {
        case .system:
            base = adaptiveSystem(colorScheme: colorScheme)
        case .obsidianDark:
            base = obsidianDark
        case .warmPaper:
            base = warmPaper
        case .midnightInk:
            base = midnightInk
        }

        if let customAccent = resolvedAccentColor(for: accentPreference) {
            return TextraThemePalette(
                windowBackground: base.windowBackground,
                editorBackground: base.editorBackground,
                sidebarBackground: base.sidebarBackground,
                cardBackground: base.cardBackground,
                alternatingRowBackground: base.alternatingRowBackground,
                accent: customAccent,
                primaryText: base.primaryText,
                secondaryText: base.secondaryText,
                syntaxMarker: base.syntaxMarker,
                wikilink: customAccent,
                border: base.border
            )
        }
        return base
    }

    private static func resolvedAccentColor(for preference: AccentColorPreference) -> Color? {
        switch preference {
        case .system:
            #if os(macOS)
            return Color(nsColor: .controlAccentColor)
            #else
            return .accentColor
            #endif
        case .purple:
            return Color(red: 0.58, green: 0.44, blue: 0.96)
        case .blue:
            return .blue
        case .teal:
            return .teal
        case .green:
            return .green
        case .orange:
            return .orange
        case .pink:
            return .pink
        case .red:
            return .red
        }
    }

    private static func adaptiveSystem(colorScheme: ColorScheme) -> TextraThemePalette {
        let isDark = colorScheme == .dark
        #if os(macOS)
        let systemAccent = Color(nsColor: .controlAccentColor)
        let windowBg = Color(nsColor: .windowBackgroundColor)
        let editorBg = Color(nsColor: .textBackgroundColor)
        let sidebarBg = Color(nsColor: .underPageBackgroundColor)
        let cardBg = isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.038)
        let primaryTxt = Color(nsColor: .labelColor)
        let secondaryTxt = Color(nsColor: .secondaryLabelColor)
        #elseif os(iOS)
        let systemAccent = Color.accentColor
        let windowBg = isDark
            ? Color(red: 0.085, green: 0.085, blue: 0.095)
            : Color(uiColor: .systemGroupedBackground)
        let editorBg = isDark
            ? Color(uiColor: .secondarySystemGroupedBackground)
            : Color(uiColor: .systemBackground)
        let sidebarBg = isDark
            ? Color(red: 0.098, green: 0.098, blue: 0.110)
            : Color(uiColor: .systemGroupedBackground)
        let cardBg = isDark
            ? Color(uiColor: .tertiarySystemBackground)
            : Color(uiColor: .secondarySystemGroupedBackground)
        let primaryTxt = Color(uiColor: .label)
        let secondaryTxt = Color(uiColor: .secondaryLabel)
        #endif
        return TextraThemePalette(
            windowBackground: windowBg,
            editorBackground: editorBg,
            sidebarBackground: sidebarBg,
            cardBackground: cardBg,
            alternatingRowBackground: isDark ? Color.white.opacity(0.035) : Color.black.opacity(0.038),
            accent: systemAccent,
            primaryText: primaryTxt,
            secondaryText: secondaryTxt,
            syntaxMarker: Color.secondary.opacity(0.5),
            wikilink: systemAccent,
            border: isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
        )
    }

    private static let obsidianDark = TextraThemePalette(
        windowBackground: Color(red: 0.11, green: 0.11, blue: 0.13),
        editorBackground: Color(red: 0.125, green: 0.125, blue: 0.145),
        sidebarBackground: Color(red: 0.095, green: 0.095, blue: 0.11),
        cardBackground: Color.white.opacity(0.05),
        alternatingRowBackground: Color.white.opacity(0.035),
        accent: Color(red: 0.62, green: 0.52, blue: 0.98),
        primaryText: Color(red: 0.92, green: 0.92, blue: 0.94),
        secondaryText: Color(red: 0.62, green: 0.63, blue: 0.68),
        syntaxMarker: Color.white.opacity(0.32),
        wikilink: Color(red: 0.66, green: 0.56, blue: 1.0),
        border: Color.white.opacity(0.09)
    )

    private static let warmPaper = TextraThemePalette(
        windowBackground: Color(red: 0.97, green: 0.95, blue: 0.91),
        editorBackground: Color(red: 0.985, green: 0.97, blue: 0.94),
        sidebarBackground: Color(red: 0.945, green: 0.925, blue: 0.885),
        cardBackground: Color.brown.opacity(0.06),
        alternatingRowBackground: Color.brown.opacity(0.045),
        accent: Color(red: 0.72, green: 0.35, blue: 0.18),
        primaryText: Color(red: 0.18, green: 0.15, blue: 0.12),
        secondaryText: Color(red: 0.45, green: 0.40, blue: 0.35),
        syntaxMarker: Color.brown.opacity(0.45),
        wikilink: Color(red: 0.68, green: 0.32, blue: 0.16),
        border: Color.brown.opacity(0.14)
    )

    private static let midnightInk = TextraThemePalette(
        windowBackground: Color(red: 0.06, green: 0.08, blue: 0.12),
        editorBackground: Color(red: 0.075, green: 0.095, blue: 0.14),
        sidebarBackground: Color(red: 0.05, green: 0.065, blue: 0.10),
        cardBackground: Color.cyan.opacity(0.06),
        alternatingRowBackground: Color.cyan.opacity(0.04),
        accent: Color(red: 0.30, green: 0.78, blue: 0.96),
        primaryText: Color(red: 0.90, green: 0.94, blue: 0.98),
        secondaryText: Color(red: 0.56, green: 0.64, blue: 0.76),
        syntaxMarker: Color.cyan.opacity(0.40),
        wikilink: Color(red: 0.36, green: 0.82, blue: 0.98),
        border: Color.white.opacity(0.08)
    )

    /// Maps a highlight color name or badge color name to a SwiftUI Color.
    public static func semanticColor(named name: String?) -> Color {
        switch name?.lowercased() {
        case "green": return .green
        case "blue": return .blue
        case "pink": return .pink
        case "red": return .red
        case "purple": return .purple
        case "orange": return .orange
        case "cyan": return .cyan
        case "yellow", .none: return .yellow
        default: return .yellow
        }
    }
}

public extension ThemePreset {
    /// Explicit SwiftUI color scheme for fixed presets; `.system` follows macOS Appearance.
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .warmPaper: return .light
        case .obsidianDark, .midnightInk: return .dark
        }
    }
}

/// Custom-tinted segmented control that respects `TextraThemePalette.accent` across all macOS presets.
public struct TextraSegmentedControl<Selection: Hashable, LabelView: View>: View {
    public struct Segment: Identifiable {
        public let id: Selection
        public let helpKey: LocalizedStringKey?
        public let label: LabelView

        public init(_ id: Selection, help: LocalizedStringKey? = nil, @ViewBuilder label: () -> LabelView) {
            self.id = id
            self.helpKey = help
            self.label = label()
        }
    }

    @Binding public var selection: Selection
    public let segments: [Segment]
    public let palette: TextraThemePalette
    public let settings: AppSettings?
    public let equalWidth: Bool
    public let animated: Bool

    public init(
        selection: Binding<Selection>,
        segments: [Segment],
        palette: TextraThemePalette,
        settings: AppSettings? = nil,
        equalWidth: Bool = false,
        animated: Bool = true
    ) {
        self._selection = selection
        self.segments = segments
        self.palette = palette
        self.settings = settings
        self.equalWidth = equalWidth
        self.animated = animated
    }

    public var body: some View {
        let track = HStack(spacing: 2) {
            ForEach(segments) { segment in
                let isSelected = selection == segment.id
                let button = Button {
                    if animated {
                        withAnimation(.snappy(duration: 0.16)) {
                            selection = segment.id
                        }
                    } else {
                        selection = segment.id
                    }
                } label: {
                    segmentLabel(segment.label, isSelected: isSelected)
                }
                .buttonStyle(.plain)

                if let helpKey = segment.helpKey {
                    button.help(helpKey)
                } else {
                    button
                }
            }
        }
        .padding(3)

        if let settings {
            track
                .textraSurface(settings: settings, cornerRadius: 9, interactive: false)
        } else {
            track
                .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(palette.border, lineWidth: 0.75)
                )
        }
    }

    @ViewBuilder
    private func segmentLabel(_ label: LabelView, isSelected: Bool) -> some View {
        let base = label
            .font(.caption.weight(isSelected ? .semibold : .medium))
            .lineLimit(1)
            .padding(.horizontal, equalWidth ? 6 : 10)
            .padding(.vertical, 5)
            .frame(maxWidth: equalWidth ? .infinity : nil)
            .foregroundStyle(isSelected ? selectedForegroundColor : palette.secondaryText)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

        if isSelected {
            if let settings, settings.useLiquidGlass {
                #if os(macOS) || os(iOS)
                if #available(macOS 26.0, iOS 26.0, *) {
                    base.glassEffect(
                        .regular.tint(palette.accent).interactive(),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                } else {
                    base.background(palette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                #else
                base.background(palette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                #endif
            } else {
                base.background(palette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        } else {
            base
        }
    }

    private var selectedForegroundColor: Color {
        let luminance = TextraColorTools.relativeLuminance(of: palette.accent)
        return luminance > 0.62 ? Color.black.opacity(0.88) : .white
    }
}
