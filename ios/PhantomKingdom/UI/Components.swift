/*
 * Small building blocks shared by the screens.
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI

/** The PhantomKingdom logo, shown at the top of every screen. */
struct LogoHeader: View {
    var body: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(height: 60)
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityLabel("PhantomKingdom")
    }
}

struct SectionTitle: View {
    @Environment(\.palette) var p
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundColor(p.onSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 20)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PlainCard<Content: View>: View {
    @Environment(\.palette) var p
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(p.surfaceLow))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(p.outlineVariant, lineWidth: 1))
    }
}

struct Dot: View {
    let color: Color
    var size: CGFloat = 10

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

/** A status line: dot, label, value and an optional action. */
struct StatusRow<Action: View>: View {
    @Environment(\.palette) var p
    let label: String
    let value: String
    let color: Color
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 14) {
            Dot(color: color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundColor(p.onSurfaceVariant)
                Text(value).font(.body).foregroundColor(p.onSurface)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label): \(value)")
            action
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

extension StatusRow where Action == EmptyView {
    init(label: String, value: String, color: Color) {
        self.init(label: label, value: value, color: color) { EmptyView() }
    }
}

struct CardDivider: View {
    @Environment(\.palette) var p

    var body: some View {
        Rectangle().fill(p.outlineVariant).frame(height: 1).padding(.horizontal, 18)
    }
}

/** A filled tonal button, like Material's FilledTonalButton. */
struct TonalButtonStyle: ButtonStyle {
    @Environment(\.palette) var p
    @Environment(\.isEnabled) var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundColor(enabled ? p.onPrimaryContainer : p.onSurface.opacity(0.38))
            .background(Capsule().fill(enabled ? p.primaryContainer : p.onSurface.opacity(0.12)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/** An outlined button. */
struct OutlineButtonStyle: ButtonStyle {
    @Environment(\.palette) var p
    @Environment(\.isEnabled) var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundColor(enabled ? p.primary : p.onSurface.opacity(0.38))
            .overlay(Capsule().stroke(enabled ? p.outline : p.onSurface.opacity(0.12), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/** The short message at the bottom of the screen (the Android app's snackbar). */
struct Toast: View {
    @Environment(\.palette) var p
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundColor(p.background)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.onBackground))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.updatesFrequently)
    }
}
