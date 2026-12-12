import SwiftUI

/// One stationary field per workspace. The glass controls sample it as the list moves.
struct WorkspaceBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let paper = Color(uiColor: .systemGroupedBackground)
        Group {
            if reduceTransparency || contrast == .increased {
                paper
            } else {
                let strength = scheme == .dark ? 0.36 : 0.29
                let cyan = Color(uiColor: .systemCyan)
                let indigo = Color(uiColor: .systemIndigo)
                let blue = Color(uiColor: .systemBlue)
                MeshGradient(
                    width: 3, height: 3,
                    points: [
                        [0, 0], [0.5, 0], [1, 0],
                        [0, 0.4], [0.56, 0.52], [1, 0.62],
                        [0, 1], [0.5, 1], [1, 1]
                    ] as [SIMD2<Float>],
                    colors: [
                        paper.mix(with: cyan, by: strength),
                        paper.mix(with: blue, by: strength * 0.46),
                        paper.mix(with: indigo, by: strength),
                        paper.mix(with: .mint, by: strength * 0.33),
                        paper.mix(with: blue, by: strength * 0.08),
                        paper.mix(with: indigo, by: strength * 0.38),
                        paper.mix(with: indigo, by: strength * 0.32),
                        paper,
                        paper.mix(with: cyan, by: strength * 0.36)
                    ]
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

extension View {
    func workspaceListBackground() -> some View {
        scrollContentBackground(.hidden).background { WorkspaceBackdrop() }
    }

    func workspaceIconTile(tint: Color, cornerRadius: CGFloat = 10) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(LinearGradient(colors: [tint.opacity(0.21), tint.opacity(0.07)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    func workspaceOverview() -> some View {
        background {
            WorkspaceOverviewSurface()
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }

    func workspacePanel(cornerRadius: CGFloat = AppUI.panelRadius, flowingBorder: Bool = false) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
                .fill(WorkspaceMaterial())
                .overlay { WorkspacePanelOutline(cornerRadius: cornerRadius) }
                .overlay {
                    if flowingBorder {
                        VisiblePanelBeam(cornerRadius: cornerRadius, intensity: 0.62)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct WorkspaceOverviewSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let radius = AppUI.overviewRadius
        let outline = RoundedRectangle(cornerRadius: radius, style: .circular)
        outline.fill(WorkspaceMaterial())
            .overlay {
                if reduceTransparency || contrast == .increased {
                    WorkspacePanelOutline(cornerRadius: radius)
                } else {
                    let dark = scheme == .dark
                    outline.fill(LinearGradient(
                        colors: [.cyan.opacity(dark ? 0.13 : 0.09), .white.opacity(dark ? 0.02 : 0.36),
                                 .indigo.opacity(dark ? 0.20 : 0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    outline.strokeBorder(.white.opacity(dark ? 0.14 : 0.7), lineWidth: 1)
                    VisiblePanelBeam(cornerRadius: radius, intensity: 0.69)
                }
            }
    }
}

private struct WorkspaceMaterial: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        if environment.accessibilityReduceTransparency || environment.colorSchemeContrast == .increased {
            AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground))
        } else {
            AnyShapeStyle(.regularMaterial)
        }
    }
}

private struct WorkspacePanelOutline: View {
    let cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
            .strokeBorder(
                Color(uiColor: .separator).opacity(contrast == .increased || reduceTransparency ? 1 : 0.5),
                lineWidth: 1
            )
    }
}

/// A single inexpensive tint per native list row keeps long lists recyclable.
struct WorkspaceListRowSurface: View {
    let first: Bool
    let last: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        UnevenRoundedRectangle(
            topLeadingRadius: first ? AppUI.panelRadius : 0,
            bottomLeadingRadius: last ? AppUI.panelRadius : 0,
            bottomTrailingRadius: last ? AppUI.panelRadius : 0,
            topTrailingRadius: first ? AppUI.panelRadius : 0
        )
        .fill(Color(uiColor: .secondarySystemGroupedBackground)
            .opacity(reduceTransparency || contrast == .increased ? 1 : 0.84))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct ControlGlass: View {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
        if reduceTransparency || contrast == .increased {
            outline.fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay { outline.strokeBorder(Color(uiColor: .separator), lineWidth: 1) }
        } else {
            Color.clear.glassEffect(.regular, in: outline)
        }
    }
}
