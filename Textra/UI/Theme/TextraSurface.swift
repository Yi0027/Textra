//
//  TextraSurface.swift
//  Textra
//
//  Adaptive surface modifier using macOS 26 Liquid Glass when enabled and supported,
//  with automatic fallback to translucent blur material on macOS 15+.
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Applies either native Liquid Glass (macOS 26+) or translucent blur fallback for any `Shape`.
public struct TextraShapeSurfaceModifier<S: Shape>: ViewModifier {
    let settings: AppSettings
    let shape: S
    let tint: Color?
    let interactive: Bool

    public func body(content: Content) -> some View {
        if settings.useLiquidGlass {
            #if os(macOS) || os(iOS)
            if #available(macOS 26.0, iOS 26.0, *) {
                let glass: Glass = {
                    var g = Glass.regular
                    if let tint { g = g.tint(tint) }
                    if interactive { g = g.interactive() }
                    return g
                }()
                content.glassEffect(glass, in: shape)
            } else {
                blurFallback(content: content)
            }
            #else
            blurFallback(content: content)
            #endif
        } else {
            blurFallback(content: content)
        }
    }

    @ViewBuilder
    private func blurFallback(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background {
                if let tint {
                    shape.fill(tint)
                }
            }
            .overlay(
                shape.stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
    }
}

public extension View {
    /// Applies Textra's adaptive Liquid Glass or Standard Blur chrome.
    func textraSurface(
        settings: AppSettings,
        cornerRadius: CGFloat = 12,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            TextraShapeSurfaceModifier(
                settings: settings,
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                tint: tint,
                interactive: interactive
            )
        )
    }

    /// Applies Textra's adaptive Liquid Glass or Standard Blur chrome inside a `Capsule`.
    func textraCapsuleSurface(
        settings: AppSettings,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            TextraShapeSurfaceModifier(
                settings: settings,
                shape: Capsule(),
                tint: tint,
                interactive: interactive
            )
        )
    }

    /// Softly fades the leading and trailing edges of horizontally scrollable toolbars/carousels.
    func textraHorizontalEdgeFade(fadeWidth: CGFloat = 10) -> some View {
        modifier(TextraHorizontalEdgeFadeModifier(fadeWidth: fadeWidth))
    }

    /// Softly fades only the edges of a horizontal ScrollView that actually have off-screen content.
    func textraScrollableEdgeFade(fadeWidth: CGFloat = 20) -> some View {
        modifier(TextraScrollableEdgeFadeModifier(fadeWidth: fadeWidth))
    }
}

/// Horizontal alpha gradient mask creating a smooth fade at carousel edges.
public struct TextraHorizontalEdgeFadeModifier: ViewModifier {
    let fadeWidth: CGFloat

    public func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let edgeFraction = min(0.10, Double(fadeWidth / width))
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: edgeFraction),
                        .init(color: .black, location: max(edgeFraction, 1.0 - edgeFraction)),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
    }
}

private struct HorizontalScrollEdgeState: Equatable, Sendable {
    var fadeLeading: Bool = false
    var fadeTrailing: Bool = false
}

/// Scroll-aware horizontal fade mask that dims only overflowing leading/trailing edges.
public struct TextraScrollableEdgeFadeModifier: ViewModifier {
    let fadeWidth: CGFloat

    @State private var edgeState = HorizontalScrollEdgeState()

    public func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: HorizontalScrollEdgeState.self) { geo in
                let maxOffset = geo.contentSize.width - geo.containerSize.width
                guard maxOffset > 2 else {
                    return HorizontalScrollEdgeState(fadeLeading: false, fadeTrailing: false)
                }
                let offsetX = geo.contentOffset.x + geo.contentInsets.leading
                return HorizontalScrollEdgeState(
                    fadeLeading: offsetX > 2,
                    fadeTrailing: (maxOffset - offsetX) > 2
                )
            } action: { _, newState in
                edgeState = newState
            }
            .mask {
                if !edgeState.fadeLeading && !edgeState.fadeTrailing {
                    Color.black
                } else {
                    GeometryReader { geo in
                        let width = max(1, geo.size.width)
                        let edgeFraction = min(0.14, Double(fadeWidth / width))
                        let stops: [Gradient.Stop] = {
                            var s: [Gradient.Stop] = []
                            if edgeState.fadeLeading {
                                s.append(.init(color: .clear, location: 0))
                                s.append(.init(color: .black, location: edgeFraction))
                            } else {
                                s.append(.init(color: .black, location: 0))
                            }
                            if edgeState.fadeTrailing {
                                s.append(.init(color: .black, location: max(edgeFraction, 1.0 - edgeFraction)))
                                s.append(.init(color: .clear, location: 1))
                            } else {
                                s.append(.init(color: .black, location: 1))
                            }
                            return s
                        }()
                        LinearGradient(
                            stops: stops,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
                }
            }
    }
}

/// Uniform compact rounded-rect icon pill shared across editor toolbars (highlights only when active/tinted).
public struct TextraToolbarIconLabel: View {
    public let systemName: String
    public var isActive: Bool = false
    public var semanticTint: Color? = nil
    public let palette: TextraThemePalette
    public var width: CGFloat = 30
    public var height: CGFloat = 28

    public init(
        systemName: String,
        isActive: Bool = false,
        semanticTint: Color? = nil,
        palette: TextraThemePalette,
        width: CGFloat = 30,
        height: CGFloat = 28
    ) {
        self.systemName = systemName
        self.isActive = isActive
        self.semanticTint = semanticTint
        self.palette = palette
        self.width = width
        self.height = height
    }

    public var body: some View {
        let activeTint = semanticTint ?? palette.accent
        let fill: Color = isActive
            ? activeTint.opacity(0.18)
            : (semanticTint != nil ? activeTint.opacity(0.12) : palette.cardBackground)
        let stroke: Color = isActive
            ? activeTint.opacity(0.50)
            : (semanticTint != nil ? activeTint.opacity(0.35) : palette.border)
        let iconColor: Color = (isActive || semanticTint != nil) ? activeTint : palette.primaryText

        Image(systemName: systemName)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(iconColor)
            .frame(width: width, height: height)
            .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(stroke, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

#if os(iOS)
@MainActor
public enum TextraKeyboardHelper {
    public static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

@available(iOS 18.0, *)
public struct TextraFocalPinchGesture: UIGestureRecognizerRepresentable {
    public let onBegan: (CGPoint) -> Void
    public let onChanged: (CGFloat, CGPoint) -> Void
    public let onEnded: () -> Void

    public init(
        onBegan: @escaping (CGPoint) -> Void,
        onChanged: @escaping (CGFloat, CGPoint) -> Void,
        onEnded: @escaping () -> Void
    ) {
        self.onBegan = onBegan
        self.onChanged = onChanged
        self.onEnded = onEnded
    }

    public func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    public func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    public func updateUIGestureRecognizer(_ recognizer: UIPinchGestureRecognizer, context: Context) {}

    public func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        let centroid = context.converter.localLocation
        switch recognizer.state {
        case .began:
            onBegan(centroid)
        case .changed:
            if recognizer.numberOfTouches >= 2 {
                onChanged(recognizer.scale, centroid)
            }
        case .ended, .cancelled, .failed:
            onEnded()
        default:
            break
        }
    }

    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

@available(iOS 18.0, *)
public struct TextraTwoFingerPanGesture: UIGestureRecognizerRepresentable {
    public let onBegan: (CGPoint) -> Void
    public let onChanged: (CGPoint) -> Void
    public let onEnded: () -> Void

    public init(
        onBegan: @escaping (CGPoint) -> Void,
        onChanged: @escaping (CGPoint) -> Void,
        onEnded: @escaping () -> Void
    ) {
        self.onBegan = onBegan
        self.onChanged = onChanged
        self.onEnded = onEnded
    }

    public func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    public func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.minimumNumberOfTouches = 2
        recognizer.maximumNumberOfTouches = 2
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    public func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {}

    public func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let centroid = context.converter.localLocation
        switch recognizer.state {
        case .began:
            onBegan(centroid)
        case .changed:
            if recognizer.numberOfTouches >= 2 {
                onChanged(centroid)
            }
        case .ended, .cancelled, .failed:
            onEnded()
        default:
            break
        }
    }

    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
#endif
