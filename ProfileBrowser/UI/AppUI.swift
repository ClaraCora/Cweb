import SwiftUI

enum AppUI {
    enum Spacing {
        static let tight: CGFloat = 4
        static let related: CGFloat = 8
        static let row: CGFloat = 12
        static let page: CGFloat = 16
    }

    static let workspaceInset: CGFloat = 20
    static let panelRadius: CGFloat = 16
    static let overviewRadius: CGFloat = 18
    static let rowIconSize: CGFloat = 36
    static let minimumTarget: CGFloat = 44
    static let readableWidth: CGFloat = 840
    static let secondaryText = Color("SecondaryText")
    static let success = Color("ProxyLatencyFast")
    static let warning = Color("ProxyLatencyModerate")
    static let danger = Color("ProxyLatencySlow")

    static let actionGradient = LinearGradient(
        colors: [Color.accentColor.mix(with: .cyan, by: 0.12), .accentColor,
                 Color.accentColor.mix(with: .indigo, by: 0.48)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static func latencyColor(_ milliseconds: Int) -> Color {
        switch milliseconds {
        case ...500: success
        case ...2_000: warning
        default: danger
        }
    }
}

extension EnvironmentValues {
    var workspaceMotion: Animation? {
        accessibilityReduceMotion || cwebLowPowerMode ? nil : .smooth(duration: 0.22)
    }
}

private struct ReadableListMargins: ViewModifier {
    let minimum: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content.contentMargins(
                .horizontal,
                max(minimum, (geometry.size.width - AppUI.readableWidth) / 2),
                for: .scrollContent
            )
        }
    }
}

extension View {
    /// Uses the actual window width, including iPad multitasking and rotation.
    func readableListMargins(minimum: CGFloat = 16) -> some View {
        modifier(ReadableListMargins(minimum: minimum))
    }
}

/// The numbers stay inline with their units and read as one sentence in VoiceOver.
struct WorkspaceSummary: View {
    let symbol: String
    let total: Int
    let unit: String
    let detail: Int
    let detailUnit: String

    var body: some View {
        HStack(spacing: AppUI.Spacing.row) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(AppUI.actionGradient)
                .frame(width: AppUI.minimumTarget, height: AppUI.minimumTarget)
                .workspaceIconTile(tint: .accentColor, cornerRadius: 13)
                .accessibilityHidden(true)
            Text("\(number(total)) \(unit)  ·  \(number(detail)) \(detailUnit)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppUI.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(total) \(unit) · \(detail) \(detailUnit)")
        }
    }

    private func number(_ value: Int) -> Text {
        Text(value, format: .number)
            .font(.title2.weight(.bold).monospacedDigit())
            .foregroundStyle(Color.primary)
    }
}

/// A shared visual hierarchy and press state for the two workspace actions.
struct WorkspaceActionStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.workspaceMotion) private var motion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(prominent ? Color(.systemBackground) : Color.accentColor)
            .frame(maxWidth: .infinity, minHeight: AppUI.minimumTarget)
            .background {
                let shape = RoundedRectangle(cornerRadius: 12)
                if prominent && contrast != .increased {
                    shape.fill(AppUI.actionGradient)
                } else {
                    shape.fill(prominent ? Color.accentColor : Color(.quaternarySystemFill))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .scaleEffect(configuration.isPressed && motion != nil ? 0.97 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .animation(motion?.speed(1.5), value: configuration.isPressed)
    }
}

/// Keep custom row content responsive to touch without replacing native gestures.
struct WorkspaceRowButtonStyle: ButtonStyle {
    @Environment(\.workspaceMotion) private var motion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(motion?.speed(1.6), value: configuration.isPressed)
    }
}

struct AppSettingsRow: View {
    let title: String
    let detail: String?
    let icon: String
    let tint: Color
    let status: String?

    init(_ title: String, detail: String? = nil, icon: String, tint: Color = .accentColor, status: String? = nil) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.tint = tint
        self.status = status
    }

    var body: some View {
        HStack(spacing: AppUI.Spacing.row) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: AppUI.rowIconSize, height: AppUI.rowIconSize)
                .workspaceIconTile(tint: tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppUI.Spacing.tight) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(AppUI.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let status {
                Text(status)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppUI.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppUI.Spacing.page)
        .padding(.vertical, AppUI.Spacing.row)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct AppStatusMessage: View {
    enum Tone {
        case neutral, success, warning, error

        var icon: String {
            switch self {
            case .neutral: "info.circle"
            case .success: "checkmark.circle"
            case .warning: "exclamationmark.circle"
            case .error: "exclamationmark.triangle"
            }
        }

        var color: Color {
            switch self {
            case .neutral: AppUI.secondaryText
            case .success: AppUI.success
            case .warning: AppUI.warning
            case .error: AppUI.danger
            }
        }
    }

    let message: String
    let tone: Tone
    var symbol: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppUI.Spacing.related) {
            Image(systemName: symbol ?? tone.icon)
                .foregroundStyle(tone.color)
                .accessibilityHidden(true)
            Text(message).foregroundStyle(.primary)
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
