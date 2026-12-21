import SwiftUI
import UIKit

// MARK: - iOS 26 Liquid Glass 回退层
// 目标：让 3.1.0 源码在 iOS 17 上编译并运行，API 名与原生 `.glassEffect` 保持一致。

struct DDGlass: Equatable {
    enum Base: Equatable { case regular, clear, identity }
    var base: Base = .regular
    var tintColor: Color?
    var interactiveEnabled = false

    static var regular: DDGlass { DDGlass() }
    static var clear: DDGlass { DDGlass(base: .clear) }
    static var identity: DDGlass { DDGlass(base: .identity) }

    func tint(_ color: Color) -> DDGlass { var g = self; g.tintColor = color; return g }
    func interactive(_ enabled: Bool = true) -> DDGlass { var g = self; g.interactiveEnabled = enabled; return g }
}

struct DDGlassShape {
    let shape: AnyShape
    init(shape: AnyShape) { self.shape = shape }

    static var circle: DDGlassShape { DDGlassShape(shape: AnyShape(Circle())) }
    static var capsule: DDGlassShape { DDGlassShape(shape: AnyShape(Capsule())) }
    static func rect(cornerRadius: CGFloat) -> DDGlassShape {
        DDGlassShape(shape: AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
    }
    static func any(_ shape: AnyShape) -> DDGlassShape { DDGlassShape(shape: shape) }
}

extension View {
    @ViewBuilder
    func ddGlass(_ glass: DDGlass = .regular, in shape: DDGlassShape = .capsule) -> some View {
        if glass.base == .identity {
            self
        } else if #available(iOS 26.0, *) {
            self.glassEffect(glass.native, in: shape.shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape.shape)
                .overlay {
                    if let tint = glass.tintColor {
                        shape.shape.fill(tint.opacity(0.22)).allowsHitTesting(false)
                    }
                }
        }
    }

    // DYSpeechBubble 等自定义 Shape 的重载（玻璃气泡）
    @ViewBuilder
    func ddGlass(_ glass: DDGlass, in shape: DYSpeechBubble) -> some View {
        ddGlass(glass, in: .any(AnyShape(shape)))
    }

    @ViewBuilder
    func ddGlassProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }
}

@available(iOS 26.0, *)
extension DDGlass {
    var native: Glass {
        var g: Glass
        switch base {
        case .clear: g = .clear
        case .regular, .identity: g = .regular
        }
        if let tintColor { g = g.tint(tintColor) }
        if interactiveEnabled { g = g.interactive() }
        return g
    }
}

// MARK: - iOS 26 .scrollEdgeEffectHidden 回退
extension View {
    @ViewBuilder
    func ddScrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectHidden(hidden, for: edges)
        } else {
            self
        }
    }

    @ViewBuilder
    func ddToolbarMinimizationNever() -> some View {
        if #available(iOS 27.0, *) {
            self.toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}

// MARK: - iOS 18 .onGeometryChange 回退
extension View {
    @ViewBuilder
    func ddOnGeometryChange<T: Equatable>(for type: T.Type,
                                          _ transform: @escaping (GeometryProxy) -> T,
                                          action: @escaping (T) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            self.onGeometryChange(for: T.self, of: transform, action: action)
        } else {
            self.background(
                GeometryReader { proxy in
                    Color.clear.preference(key: DDGeometryPreferenceKey<T>.self, value: transform(proxy))
                }
            )
            .onPreferenceChange(DDGeometryPreferenceKey<T>.self) { value in
                if let value { action(value) }
            }
        }
    }
}

struct DDGeometryPreferenceKey<T: Equatable>: PreferenceKey {
    static var defaultValue: T? { nil }
    static func reduce(value: inout T?, nextValue: () -> T?) {
        if let next = nextValue() { value = next }
    }
}

// MARK: - iOS 18 Mutex 回退（NSLock）
final class DDMutex<Value> {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

// MARK: - iOS 18 defaultScrollAnchor(_:for:)
enum DDScrollAnchorBehavior { case initialOffset, sizeChanges }

extension View {
    @ViewBuilder
    func ddDefaultScrollAnchor(_ anchor: UnitPoint, for behavior: DDScrollAnchorBehavior) -> some View {
        if #available(iOS 18.0, *) {
            switch behavior {
            case .initialOffset:
                self.defaultScrollAnchor(anchor, for: .initialOffset)
            case .sizeChanges:
                self.defaultScrollAnchor(anchor, for: .sizeChanges)
            }
        } else if behavior == .initialOffset {
            self.defaultScrollAnchor(anchor)
        } else {
            self
        }
    }
}

// MARK: - iOS 18 Color.mix
extension Color {
    func ddMix(with other: Color, by fraction: Double) -> Color {
        let t = max(0, min(1, fraction))
        let first = UIColor(self)
        let second = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard first.getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              second.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return other }
        return Color(.sRGB,
                     red: Double(r1 + (r2 - r1) * CGFloat(t)),
                     green: Double(g1 + (g2 - g1) * CGFloat(t)),
                     blue: Double(b1 + (b2 - b1) * CGFloat(t)),
                     opacity: Double(a1 + (a2 - a1) * CGFloat(t)))
    }
}
