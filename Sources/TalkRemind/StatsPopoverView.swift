import Charts
import SwiftUI
import TalkRemindCore

/// Look of the menu-bar popover: the onboarding's cards, SF Symbols and
/// spring motion, but monochrome like the app icon — the onboarding may be
/// colorful, the always-there popover stays quiet. Structure and information
/// are unchanged — header, today's donut, Übersicht/Erinnert toggle, then
/// either the 7-day trend or the per-app nudge list.
struct StatsPopoverView: View {
    static let size = NSSize(width: 320, height: 540)
    private static let tint = Color.primary

    @ObservedObject var model: StatsPopoverModel

    var body: some View {
        VStack(spacing: 12) {
            header
            ShareCard(model: model, tint: Self.tint)
            CapsuleSegmented(
                options: [
                    .init(value: .overview, title: L10n.t(.statsTabOverview)),
                    .init(value: .reminded, title: L10n.t(.statsTabReminded))
                ],
                selection: $model.tab,
                tint: Self.tint
            )
            ZStack(alignment: .top) {
                switch model.tab {
                case .overview:
                    TrendCard(points: model.trend, tint: Self.tint)
                        .transition(.opacity.combined(with: .offset(x: -16)))
                case .reminded:
                    AppsSection(model: model, tint: Self.tint)
                        .transition(.opacity.combined(with: .offset(x: 16)))
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height)
        .tint(Self.tint)
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.tab)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 28, height: 28)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                .accessibilityHidden(true)
            Text("TalkRemind").font(.system(size: 15, weight: .semibold))
            Spacer()
            pauseControl
            CircleIconButton(symbol: "gearshape.fill", label: L10n.t(.menuSettings)) { model.onOpenSettings() }
        }
    }

    @ViewBuilder private var pauseControl: some View {
        if model.isPaused {
            CircleIconButton(symbol: "play.fill", label: L10n.t(.menuResume), tint: .primary, isHighlighted: true) {
                model.onResume()
            }
            .transition(.scale.combined(with: .opacity))
        } else {
            Menu {
                Button(L10n.t(.menuPause30Min)) { model.onPause(.thirtyMinutes) }
                Button(L10n.t(.menuPause2Hours)) { model.onPause(.twoHours) }
                Button(L10n.t(.menuPauseUntilEvening)) { model.onPause(.untilEvening) }
                Button(L10n.t(.menuPauseUntilTomorrow)) { model.onPause(.untilTomorrow) }
                Button(L10n.t(.menuPauseIndefinitely)) { model.onPause(.indefinitely) }
            } label: {
                Image(systemName: "pause.fill")
            }
            .menuStyle(.button)
            .buttonStyle(CircleIconButtonStyle(tint: .secondary, isHighlighted: false))
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.t(.menuPause))
            .accessibilityLabel(L10n.t(.menuPause))
        }
    }
}

// MARK: - Sections

private struct ShareCard: View {
    private static let ringWidth: CGFloat = 14
    private static let donutSize: CGFloat = 128

    @ObservedObject var model: StatsPopoverModel
    let tint: Color
    @State private var displayedShare: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            Text(L10n.t(.statsShareToday))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            ZStack {
                Circle().stroke(Color.primary.opacity(0.07), lineWidth: Self.ringWidth)
                Circle()
                    .trim(from: 0, to: displayedShare)
                    .stroke(tint, style: StrokeStyle(lineWidth: Self.ringWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(model.shareText)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .padding(Self.ringWidth / 2)
            .frame(width: Self.donutSize, height: Self.donutSize)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.t(.statsShareToday))
            .accessibilityValue(model.shareText)

            Text(model.shareDetail)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .statsCard()
        .onAppear { animateRing() }
        .onChange(of: model.share) { _, _ in animateRing() }
        .onDisappear { displayedShare = 0 }
    }

    private func animateRing() {
        let target = min(1, max(0, model.share))
        guard !reduceMotion else { displayedShare = target; return }
        withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(0.1)) { displayedShare = target }
    }
}

private struct TrendCard: View {
    private static let gridValues: [Double] = [0, 0.25, 0.5, 0.75, 1]

    let points: [StatsPopoverModel.DayPoint]
    let tint: Color

    var body: some View {
        Group {
            if points.count > 1 {
                Chart(points) { point in
                    AreaMark(x: .value("Day", point.label), y: .value("Share", point.share))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [tint.opacity(0.18), tint.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Day", point.label), y: .value("Share", point.share))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Day", point.label), y: .value("Share", point.share))
                        .foregroundStyle(tint)
                        .symbolSize(30)
                }
                .chartYScale(domain: 0...1)
                .chartYAxis {
                    AxisMarks(position: .leading, values: Self.gridValues) { value in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                        AxisValueLabel {
                            if let fraction = value.as(Double.self) {
                                Text("\(Int(fraction * 100))%").font(.system(size: 9))
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().font(.system(size: 10, weight: .medium))
                    }
                }
            } else {
                Color.clear
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .statsCard()
    }
}

private struct AppsSection: View {
    @ObservedObject var model: StatsPopoverModel
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t(.statsAppsCaption))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            // Smaller and lighter than the primary Übersicht/Erinnert toggle on
            // purpose — two identical capsules stacked read as competing
            // controls (V0.9 feedback).
            CapsuleSegmented(
                options: [
                    .init(value: .today, title: L10n.t(.statsAppsRangeToday)),
                    .init(value: .week, title: L10n.t(.statsAppsRangeWeek))
                ],
                selection: $model.appsRange,
                tint: tint,
                isCompact: true
            )
            .frame(width: 150)

            Group {
                if model.appRows.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(L10n.t(.statsAppsEmpty))
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(model.appRows) { row in
                                AppRowView(row: row, tint: tint)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .padding(6)
                    }
                    .scrollIndicators(.automatic)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .statsCard()
        }
    }
}

private struct AppRowView: View {
    let row: StatsPopoverModel.AppRow
    let tint: Color
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: row.icon)
                .resizable()
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text(row.name)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text("\(row.count)x")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.05 : 0))
        )
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Building blocks

/// Capsule segmented control with a sliding selection pill.
private struct CapsuleSegmented<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
    }

    let options: [Option]
    @Binding var selection: Value
    let tint: Color
    var isCompact = false
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: isCompact ? 11 : 12, weight: .semibold))
                        .foregroundStyle(isSelected ? (isCompact ? AnyShapeStyle(.primary) : AnyShapeStyle(.background)) : AnyShapeStyle(.secondary))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, isCompact ? 3 : 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(isCompact ? Color.primary.opacity(0.1) : tint)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

private struct CircleIconButton: View {
    let symbol: String
    let label: String
    var tint: Color = .secondary
    var isHighlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(CircleIconButtonStyle(tint: tint, isHighlighted: isHighlighted))
            .help(label)
            .accessibilityLabel(label)
    }
}

private struct CircleIconButtonStyle: ButtonStyle {
    let tint: Color
    let isHighlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        HoverCircle(configuration: configuration, tint: tint, isHighlighted: isHighlighted)
    }

    private struct HoverCircle: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let isHighlighted: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(isHighlighted ? Color.primary.opacity(0.16) : Color.primary.opacity(isHovered ? 0.1 : 0.05))
                )
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .onHover { isHovered = $0 }
                .animation(.easeOut(duration: 0.15), value: isHovered)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

private extension View {
    func statsCard() -> some View {
        background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07))
        )
    }
}
