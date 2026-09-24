import SwiftUI
import TalkRemindCore

/// Look and feel of the onboarding. Pure rendering of `OnboardingModel`;
/// every action goes back through the model's closures.
struct OnboardingView: View {
    static let size = CGSize(width: 600, height: 560)
    /// Monochrome like the app icon: one ink color for every page.
    private static let ink = Color.primary

    @ObservedObject var model: OnboardingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { Self.ink }

    var body: some View {
        ZStack {
            if model.hasStarted {
                setupFlow.transition(.opacity.combined(with: .offset(y: 16)))
            } else {
                BrandIntroPage(onStart: model.start).transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        // Height follows the window: with a full-size content view the
        // hosting view also spans the (transparent) title bar.
        .frame(width: Self.size.width)
        .frame(maxHeight: .infinity)
        .background(backdrop)
        .ignoresSafeArea()
        .tint(tint)
    }

    private var setupFlow: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                currentPage
                    .id(model.page)
                    .transition(pageTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 44)
            .padding(.top, 52)
            footer
        }
    }

    @ViewBuilder private var currentPage: some View {
        switch model.page {
        case 0: WelcomePage(tint: tint)
        case 1: PermissionPage(model: model, tint: tint)
        case 2: DictationPage(model: model, tint: tint)
        default: StylePage(model: model, tint: tint)
        }
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let shift: CGFloat = model.isMovingForward ? 48 : -48
        return .asymmetric(
            insertion: .offset(x: shift).combined(with: .opacity),
            removal: .offset(x: -shift).combined(with: .opacity)
        )
    }

    private let glow = Color.gray

    private var backdrop: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [glow.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 440)
            RadialGradient(colors: [glow.opacity(0.08), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 360)
        }
    }

    private var footer: some View {
        HStack {
            Button { model.back() } label: {
                Text(L10n.t(.onboardingBack)).frame(minWidth: 84)
            }
            .controlSize(.large)
            .opacity(model.page == 0 ? 0 : 1)
            .disabled(model.page == 0)
            .accessibilityHidden(model.page == 0)

            Spacer()
            PageDots(count: OnboardingModel.pageCount, current: model.page)
            Spacer()

            Button { model.next() } label: {
                Text(model.isLastPage ? L10n.t(.onboardingFinish) : L10n.t(.onboardingNext))
                    .font(.system(size: 13, weight: .semibold))
                    .frame(minWidth: 84)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentTransition(.opacity)
            }
            .buttonStyle(InvertedCapsuleButtonStyle())
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(.bar.opacity(0.5))
        .overlay(alignment: .top) { Divider().opacity(0.6) }
    }
}

// MARK: - Pages

/// TalkRemind as the logo, "an app by didact" beneath it, then the didact
/// statement and the start button.
private struct BrandIntroPage: View {
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 60, height: 60)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
                    .accessibilityHidden(true)
                Text("TalkRemind")
                    .font(.system(size: 46, weight: .black))
                    .tracking(-1.5)
            }
            .reveal(0)

            Text(L10n.t(.onbBrandMadeBy))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.top, 6)
                .reveal(1)

            Text(L10n.t(.onbBrandTagline))
                .font(.system(size: 20, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 36)
                .reveal(2)

            Text(L10n.t(.onbBrandBody))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 450)
                .padding(.top, 14)
                .reveal(3)

            Spacer(minLength: 0)

            Button(action: onStart) {
                HStack(spacing: 8) {
                    Text(L10n.t(.onbBrandStart))
                    Image(systemName: "arrow.right")
                }
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            .buttonStyle(InvertedCapsuleButtonStyle())
            .keyboardShortcut(.defaultAction)
            .reveal(4)
        }
        .padding(.horizontal, 48)
        .padding(.top, 64)
        .padding(.bottom, 36)
    }
}

private struct WelcomePage: View {
    let tint: Color
    @State private var isFloating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 104, height: 104)
                .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                .offset(y: isFloating ? -5 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 2.6).repeatForever(autoreverses: true), value: isFloating)
                .onAppear { isFloating = true }
                .accessibilityHidden(true)
                .reveal(0)

            Text(L10n.t(.onb0Title))
                .font(.system(size: 28, weight: .bold))
                .multilineTextAlignment(.center)
                .reveal(1)

            VStack(alignment: .leading, spacing: 14) {
                FeatureRow(symbol: "keyboard", tint: tint, text: L10n.t(.onb0Body1)).reveal(2)
                FeatureRow(symbol: "lock.shield.fill", tint: tint, text: L10n.t(.onb0Body2)).reveal(3)
                FeatureRow(symbol: "sparkles", tint: tint, text: L10n.t(.onb0Body3)).reveal(4)
            }
            .padding(.top, 8)
        }
    }
}

private struct PermissionPage: View {
    @ObservedObject var model: OnboardingModel
    let tint: Color

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(symbol: "accessibility", title: L10n.t(.onb1Title), subtitle: L10n.t(.onb1Body1), tint: tint)

            VStack(spacing: 12) {
                Button { model.onRequestPermission() } label: {
                    Label(L10n.t(.onb1GrantButton), systemImage: "lock.open.fill")
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .disabled(model.permissionGranted)

                StatusPill(isGranted: model.permissionGranted)
            }
            .padding(.top, 28)
            .reveal(3)
        }
    }
}

private struct DictationPage: View {
    @ObservedObject var model: OnboardingModel
    let tint: Color

    private var isTestRunning: Bool {
        if case .running = model.test { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(symbol: "mic.fill", title: L10n.t(.onb2Title), subtitle: L10n.t(.onb2Body), tint: tint, isBusy: isTestRunning)
            appCard.padding(.top, 18).reveal(3)
            testCard.padding(.top, 12).reveal(4)
        }
    }

    private var selectedIcon: NSImage? { model.appOptions.first { $0.id == model.selectedAppIndex }?.icon }

    private var appCard: some View {
        HStack(spacing: 12) {
            Group {
                if let icon = selectedIcon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed").resizable().scaledToFit().padding(6).foregroundStyle(.secondary)
                }
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)

            if let name = model.detectedAppName, !model.isAppPickerRevealed {
                Label(String(format: L10n.t(.onb2SingleAppConfirmedFormat), name).withoutCheckmark, systemImage: "checkmark.seal.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .labelStyle(TrailingIconLabelStyle(color: .primary))
                Spacer()
                Button(L10n.t(.onb2ChooseOtherApp)) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { model.isAppPickerRevealed = true }
                }
                .buttonStyle(.plain)
                .underline()
                .foregroundStyle(.secondary)
            } else {
                Picker(L10n.t(.onb2Title), selection: $model.selectedAppIndex) {
                    ForEach(model.appOptions) { Text($0.title).tag($0.id) }
                }
                .labelsHidden()
                .frame(maxWidth: 300)
                .transition(.opacity)
                Spacer()
            }
        }
        .padding(12)
        .onboardingCard()
    }

    private var testCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.variableColor.iterative, isActive: isTestRunning)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(model.test == .idle ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
            }

            if case let .running(_, start, deadline) = model.test {
                ProgressView(timerInterval: start...deadline, countsDown: true)
                    .monospacedDigit()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Button { model.onStartTest() } label: {
                Label(L10n.t(.onb2TestButton), systemImage: "waveform")
            }
            .controlSize(.large)
        }
        .padding(14)
        .onboardingCard()
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.test)
    }

    private var statusSymbol: String {
        switch model.test {
        case .idle: return "info.circle"
        case .running: return "waveform"
        case .success: return "checkmark.seal.fill"
        case .timeout: return "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        switch model.test {
        case .idle: return .secondary
        case .running: return tint
        case .success: return .primary
        case .timeout: return .secondary
        }
    }

    private var statusText: String {
        switch model.test {
        case .idle: return L10n.t(.onb2TestNotConfirmed)
        case let .running(message, _, _): return message
        case let .success(message): return message.withoutCheckmark
        case .timeout: return L10n.t(.onb2TimeoutMessage)
        }
    }
}

private struct StylePage: View {
    @ObservedObject var model: OnboardingModel
    let tint: Color

    private static let options: [(style: NudgeStyle, symbol: String, name: L10n.Key, detail: L10n.Key)] = [
        (.subtle, "menubar.rectangle", .styleSubtleName, .styleSubtleDesc),
        (.notable, "bell.badge.fill", .styleNotableName, .styleNotableDesc),
        (.textfield, "character.cursor.ibeam", .styleTextfieldName, .styleTextfieldDesc),
        (.screenBlock, "rectangle.inset.filled", .styleScreenBlockName, .styleScreenBlockDesc)
    ]

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(symbol: "bell.and.waves.left.and.right.fill", title: L10n.t(.onb3Title), subtitle: nil, tint: tint)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(Self.options.enumerated()), id: \.offset) { index, option in
                    StyleCard(
                        symbol: option.symbol,
                        name: L10n.t(option.name),
                        detail: L10n.t(option.detail),
                        isSelected: model.style == option.style,
                        tint: tint
                    ) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.style = option.style }
                    }
                    .reveal(3 + index)
                }
            }
            .padding(.top, 20)

            launchAtLoginRow.padding(.top, 14).reveal(7)
        }
    }

    private var launchAtLoginRow: some View {
        let title = model.launchAtLoginAvailable ? L10n.t(.generalLaunchAtLogin) : L10n.t(.generalLaunchAtLoginUnavailableTitle)
        return HStack(spacing: 12) {
            Image(systemName: "power")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityHidden(true)
            Text(title).font(.system(size: 13))
            Spacer()
            Toggle(title, isOn: $model.launchAtLogin)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(.gray)
                .disabled(!model.launchAtLoginAvailable)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .onboardingCard()
    }
}

// MARK: - Building blocks

private struct PageHeader: View {
    let symbol: String
    let title: String
    let subtitle: String?
    let tint: Color
    var isBusy = false

    var body: some View {
        VStack(spacing: 14) {
            HeroIcon(symbol: symbol, tint: tint, isBusy: isBusy).reveal(0)
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .multilineTextAlignment(.center)
                .reveal(1)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .reveal(2)
            }
        }
    }
}

/// Gradient tile with an SF Symbol that bounces once on arrival and loops a
/// variable-color effect while `isBusy`.
private struct HeroIcon: View {
    private static let cornerRadius: CGFloat = 20
    let symbol: String
    let tint: Color
    var isBusy = false
    @State private var bounceTrigger = 0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .fill(tint.gradient)
                .overlay {
                    RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.2), radius: 14, y: 7)
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.background)
                .symbolEffect(.bounce, value: bounceTrigger)
                .symbolEffect(.variableColor.iterative, isActive: isBusy)
        }
        .frame(width: 72, height: 72)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { bounceTrigger += 1 }
        }
        .accessibilityHidden(true)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let tint: Color
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }
    }
}

private struct StatusPill: View {
    let isGranted: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isGranted ? "checkmark.circle.fill" : "circle.dashed")
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isGranted)
            Text(isGranted ? L10n.t(.onb1StatusGranted).withoutCheckmark : L10n.t(.onb1StatusNotGranted))
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(isGranted ? Color.primary : Color.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(isGranted ? 0.1 : 0.05), in: Capsule())
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: isGranted)
        .accessibilityElement(children: .combine)
    }
}

private struct StyleCard: View {
    // Concentric radii: card = icon tile (8) + padding (10).
    private static let padding: CGFloat = 10
    private static let tileRadius: CGFloat = 8
    private static let cardRadius: CGFloat = tileRadius + padding

    let symbol: String
    let name: String
    let detail: String
    let isSelected: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.background) : AnyShapeStyle(tint))
                    .frame(width: 34, height: 34)
                    .background(
                        isSelected ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.12)),
                        in: RoundedRectangle(cornerRadius: Self.tileRadius, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.system(size: 13, weight: .semibold))
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.trailing, 14)
                Spacer(minLength: 0)
            }
            .padding(Self.padding)
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.10) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                    .strokeBorder(isSelected ? tint : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(tint)
                        .padding(8)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.15)))
                    .frame(width: index == current ? 22 : 6, height: 6)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: current)
        .accessibilityElement()
        .accessibilityLabel("\(current + 1) / \(count)")
    }
}

/// Solid primary-colored capsule with the window background as text color —
/// black on white in light mode, white on black in dark mode.
private struct InvertedCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.background)
            .background(Capsule().fill(.primary))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.foregroundStyle(color)
        }
    }
}

/// Staggered entrance: fade, rise and un-blur, ordered by `order`.
private struct Reveal: ViewModifier {
    let order: Int
    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || reduceMotion ? 0 : 10)
            .blur(radius: isVisible || reduceMotion ? 0 : 4)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85).delay(0.08 + Double(order) * 0.06)) {
                    isVisible = true
                }
            }
    }
}

private extension View {
    func reveal(_ order: Int) -> some View { modifier(Reveal(order: order)) }

    func onboardingCard() -> some View {
        background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08))
        )
    }
}

private extension String {
    /// Several status strings carry a leading "✓ " for the old text-only UI;
    /// the redesign shows a real icon instead.
    var withoutCheckmark: String { hasPrefix("✓ ") ? String(dropFirst(2)) : self }
}
