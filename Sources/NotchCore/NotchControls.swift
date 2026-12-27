import SwiftUI

// Controls shared by the modules' open views, so they all press and look the same.

/// Buttons shrink a touch while pressed (dim instead with Reduce Motion).
public struct PressableStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        Pressable(label: configuration.label, isPressed: configuration.isPressed)
    }

    private struct Pressable: View {
        let label: Configuration.Label
        let isPressed: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            label
                .scaleEffect(isPressed && !reduceMotion ? 0.9 : 1)
                .opacity(isPressed && reduceMotion ? 0.6 : 1)
                .animation(reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.2, dampingFraction: 0.6), value: isPressed)
        }
    }
}

/// A capsule button for the notch: white with black text when it's the main action.
public struct NotchPill: View {
    let title: String
    var symbol: String?
    var prominent = false
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.hasFrostedSurfaces) private var frosted

    public init(title: String, symbol: String? = nil, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.prominent = prominent
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9.5, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? .black : .white)
            .padding(.horizontal, 11)
            .frame(height: 24)
            .background(prominent ? AnyShapeStyle(.white.opacity(isHovered ? 0.88 : 1))
                        : AnyShapeStyle(.white.opacity(isHovered ? 0.2 : 0.13)), in: Capsule())
            .overlay { if frosted, !prominent { Capsule().strokeBorder(.white.opacity(0.12)) } }
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
    }
}

/// A round control: white with a black sign for the main one, a soft grey circle otherwise.
public struct NotchRoundButton: View {
    let symbol: String
    let label: String
    var prominent = false
    var size: CGFloat = 36
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.hasFrostedSurfaces) private var frosted

    public init(symbol: String, label: String, prominent: Bool = false, size: CGFloat = 36, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.prominent = prominent
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ChangingSymbol(symbol)
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(prominent ? .black : .white)
                .frame(width: size, height: size)
                .background(prominent ? AnyShapeStyle(.white.opacity(isHovered ? 0.88 : 1))
                        : AnyShapeStyle(.white.opacity(isHovered ? 0.2 : 0.13)), in: Circle())
            .overlay { if frosted, !prominent { Circle().strokeBorder(.white.opacity(0.12)) } }
                .contentShape(Circle())
                .animation(.easeOut(duration: 0.15), value: isHovered)
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}

/// Swaps the glyph without starting the symbol effect's graphics renderer (#310).
public struct ChangingSymbol: View {
    private let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ name: String) {
        self.name = name
    }

    public var body: some View {
        ZStack {
            Image(systemName: name)
                .id(name)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.75)))
        }
        .animation(.easeInOut(duration: 0.18), value: name)
    }
}
