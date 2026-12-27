import SwiftUI

/// Selectable CinaVault iOS themes. The first three port the Windows
/// Phase 7 skin family (which ships in Windows Beta 7 Build 219) to this
/// client at the owner's direction: Aurum Noir is the default, Neon
/// Dynasty and Aurora Royale are selectable in Settings > Appearance.
/// The fourth, Spatial Neon, preserves the app's previous fixed look so
/// no accepted appearance is removed.
enum CVThemeID: String, CaseIterable, Identifiable {
    case aurumNoir
    case neonDynasty
    case auroraRoyale
    case spatialNeon

    var id: String { rawValue }

    /// The theme a fresh install starts with.
    static let defaultID: CVThemeID = .aurumNoir

    var displayName: String {
        switch self {
        case .aurumNoir: return "Aurum Noir"
        case .neonDynasty: return "Neon Dynasty"
        case .auroraRoyale: return "Aurora Royale"
        case .spatialNeon: return "Spatial Neon (previous)"
        }
    }
}

/// One theme's full token set. Token names match the long-standing
/// CVColor names one for one, so every existing call site keeps working;
/// backgroundStops and the two glow colors drive SpatialBackground.
struct CVThemePalette {
    let ink: Color
    let panel: Color
    let panelElevated: Color
    let cyan: Color
    let blue: Color
    let orchid: Color
    let magenta: Color
    let solar: Color
    let emerald: Color
    let text: Color
    let muted: Color
    let backgroundStops: [Color]
    let glowPrimary: Color
    let glowSecondary: Color
}

extension CVThemeID {
    var palette: CVThemePalette {
        switch self {
        case .aurumNoir:
            // Champagne gold #f5c86b on charcoal-black #0b0910.
            return CVThemePalette(
                ink: Color(red: 0.043, green: 0.035, blue: 0.063),
                panel: Color(red: 0.090, green: 0.071, blue: 0.031),
                panelElevated: Color(red: 0.141, green: 0.106, blue: 0.051),
                cyan: Color(red: 0.961, green: 0.784, blue: 0.420),
                blue: Color(red: 0.788, green: 0.576, blue: 0.169),
                orchid: Color(red: 1.0, green: 0.914, blue: 0.659),
                magenta: Color(red: 0.910, green: 0.639, blue: 0.239),
                solar: Color(red: 1.0, green: 0.941, blue: 0.761),
                emerald: Color(red: 0.604, green: 0.651, blue: 0.325),
                text: Color(red: 0.992, green: 0.965, blue: 0.890),
                muted: Color(red: 0.722, green: 0.671, blue: 0.553),
                backgroundStops: [
                    Color(red: 0.043, green: 0.035, blue: 0.063),
                    Color(red: 0.078, green: 0.063, blue: 0.027),
                    Color(red: 0.039, green: 0.039, blue: 0.059),
                ],
                glowPrimary: Color(red: 0.961, green: 0.784, blue: 0.420),
                glowSecondary: Color(red: 0.788, green: 0.576, blue: 0.169)
            )
        case .neonDynasty:
            // Electric violet #e879f9 and cyan #67e8f9 on deep indigo #08071a.
            return CVThemePalette(
                ink: Color(red: 0.031, green: 0.027, blue: 0.102),
                panel: Color(red: 0.094, green: 0.063, blue: 0.212),
                panelElevated: Color(red: 0.141, green: 0.102, blue: 0.302),
                cyan: Color(red: 0.404, green: 0.910, blue: 0.976),
                blue: Color(red: 0.655, green: 0.545, blue: 0.980),
                orchid: Color(red: 0.910, green: 0.475, blue: 0.976),
                magenta: Color(red: 0.941, green: 0.671, blue: 0.988),
                solar: Color(red: 0.769, green: 0.710, blue: 0.992),
                emerald: Color(red: 0.369, green: 0.918, blue: 0.831),
                text: Color(red: 0.957, green: 0.941, blue: 1.0),
                muted: Color(red: 0.663, green: 0.624, blue: 0.839),
                backgroundStops: [
                    Color(red: 0.031, green: 0.027, blue: 0.102),
                    Color(red: 0.082, green: 0.039, blue: 0.180),
                    Color(red: 0.016, green: 0.016, blue: 0.047),
                ],
                glowPrimary: Color(red: 0.910, green: 0.475, blue: 0.976),
                glowSecondary: Color(red: 0.404, green: 0.910, blue: 0.976)
            )
        case .auroraRoyale:
            // Teal #5eead4 and sky #7dd3fc on deep emerald #04120e.
            return CVThemePalette(
                ink: Color(red: 0.016, green: 0.071, blue: 0.055),
                panel: Color(red: 0.024, green: 0.137, blue: 0.106),
                panelElevated: Color(red: 0.043, green: 0.184, blue: 0.141),
                cyan: Color(red: 0.369, green: 0.918, blue: 0.831),
                blue: Color(red: 0.490, green: 0.827, blue: 0.988),
                orchid: Color(red: 0.655, green: 0.953, blue: 0.816),
                magenta: Color(red: 0.769, green: 0.710, blue: 0.992),
                solar: Color(red: 0.600, green: 0.965, blue: 0.894),
                emerald: Color(red: 0.204, green: 0.827, blue: 0.600),
                text: Color(red: 0.925, green: 0.992, blue: 0.961),
                muted: Color(red: 0.576, green: 0.722, blue: 0.659),
                backgroundStops: [
                    Color(red: 0.016, green: 0.071, blue: 0.055),
                    Color(red: 0.024, green: 0.137, blue: 0.106),
                    Color(red: 0.012, green: 0.039, blue: 0.031),
                ],
                glowPrimary: Color(red: 0.369, green: 0.918, blue: 0.831),
                glowSecondary: Color(red: 0.490, green: 0.827, blue: 0.988)
            )
        case .spatialNeon:
            // The pre-skin fixed palette, preserved verbatim.
            return CVThemePalette(
                ink: Color(red: 0.008, green: 0.016, blue: 0.039),
                panel: Color(red: 0.031, green: 0.051, blue: 0.11),
                panelElevated: Color(red: 0.063, green: 0.102, blue: 0.208),
                cyan: Color(red: 0.412, green: 0.969, blue: 1.0),
                blue: Color(red: 0.306, green: 0.486, blue: 1.0),
                orchid: Color(red: 0.722, green: 0.361, blue: 1.0),
                magenta: Color(red: 1.0, green: 0.31, blue: 0.812),
                solar: Color(red: 1.0, green: 0.784, blue: 0.341),
                emerald: Color(red: 0.384, green: 1.0, blue: 0.761),
                text: Color(red: 0.969, green: 0.98, blue: 1.0),
                muted: Color(red: 0.604, green: 0.659, blue: 0.773),
                backgroundStops: [
                    Color(red: 0.008, green: 0.016, blue: 0.039),
                    Color(red: 0.031, green: 0.012, blue: 0.102),
                    Color(red: 0.012, green: 0.082, blue: 0.125),
                ],
                glowPrimary: Color(red: 0.306, green: 0.486, blue: 1.0),
                glowSecondary: Color(red: 1.0, green: 0.31, blue: 0.812)
            )
        }
    }
}

/// Owns the user's theme choice. Persisted in UserDefaults; the app
/// root observes the shared store and re-renders the shell on a switch.
final class CVThemeStore: ObservableObject {
    static let shared = CVThemeStore()

    private static let storageKey = "cinavault_ios_theme_id"

    @Published var themeID: CVThemeID {
        didSet {
            UserDefaults.standard.set(themeID.rawValue, forKey: Self.storageKey)
        }
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: Self.storageKey)
        themeID = stored.flatMap(CVThemeID.init(rawValue:)) ?? CVThemeID.defaultID
    }

    var palette: CVThemePalette { themeID.palette }
}

/// Facade over the active theme's palette. Every view keeps reading
/// CVColor tokens exactly as before; the values now follow the theme
/// chosen in Settings > Appearance.
enum CVColor {
    private static var palette: CVThemePalette { CVThemeStore.shared.palette }

    static var ink: Color { palette.ink }
    static var panel: Color { palette.panel }
    static var panelElevated: Color { palette.panelElevated }
    static var cyan: Color { palette.cyan }
    static var blue: Color { palette.blue }
    static var orchid: Color { palette.orchid }
    static var magenta: Color { palette.magenta }
    static var solar: Color { palette.solar }
    static var emerald: Color { palette.emerald }
    static var text: Color { palette.text }
    static var muted: Color { palette.muted }
}

struct SpatialBackground: View {
    let motionEnabled: Bool
    @State private var phase = false

    private var palette: CVThemePalette { CVThemeStore.shared.palette }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: palette.backgroundStops,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(RadialGradient(colors: [palette.glowPrimary.opacity(0.32), .clear], center: .center, startRadius: 0, endRadius: 300))
                .frame(width: 620, height: 620)
                .offset(x: phase ? -170 : -230, y: phase ? -300 : -230)

            Circle()
                .fill(RadialGradient(colors: [palette.glowSecondary.opacity(0.23), .clear], center: .center, startRadius: 0, endRadius: 260))
                .frame(width: 540, height: 540)
                .offset(x: phase ? 230 : 170, y: phase ? -180 : -250)

            Canvas { context, size in
                let spacing: CGFloat = 46
                var x: CGFloat = 0
                while x <= size.width {
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height * 0.38))
                    path.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(path, with: .color(CVColor.cyan.opacity(0.055)), lineWidth: 1)
                    x += spacing
                }
                var y = size.height * 0.38
                while y <= size.height {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(path, with: .color(CVColor.orchid.opacity(0.05)), lineWidth: 1)
                    y += spacing
                }
            }
        }
        .ignoresSafeArea()
        .background(CVColor.ink)
        .onAppear {
            guard motionEnabled else { return }
            withAnimation(.linear(duration: 18).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
        .onChange(of: motionEnabled) { _, enabled in
            if enabled {
                withAnimation(.linear(duration: 18).repeatForever(autoreverses: true)) {
                    phase.toggle()
                }
            } else {
                withAnimation(.none) { phase = false }
            }
        }
    }
}

struct GlassPanelModifier: ViewModifier {
    var accent: Color = CVColor.cyan
    var radius: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .background(CVColor.panel.opacity(0.96), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [accent.opacity(0.38), accent.opacity(0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: accent.opacity(0.12), radius: 18, y: 10)
            .shadow(color: Color.black.opacity(0.25), radius: 18, y: 10)
    }
}

extension View {
    func cvPanel(accent: Color = CVColor.cyan, radius: CGFloat = 24) -> some View {
        modifier(GlassPanelModifier(accent: accent, radius: radius))
    }
}

struct StatusChip: View {
    let value: String
    let label: String
    let accent: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.caption.weight(.black))
                .foregroundStyle(CVColor.text)
                .lineLimit(1)
            Text(label.uppercased())
                .font(.system(size: 7, weight: .bold))
                .tracking(1)
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(CVColor.ink.opacity(0.72), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}
