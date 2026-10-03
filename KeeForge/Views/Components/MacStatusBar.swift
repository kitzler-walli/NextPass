#if os(macOS)
import SwiftUI

/// The strip along the bottom of the Mac window. It shows how long the last
/// copied value stays on the clipboard before NextPass clears it.
struct MacStatusBar: View {
    private let countdown = ClipboardService.pendingClearCountdown

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if let interval = countdown.interval {
                clipboardCountdown(interval)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 22)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .animation(.easeInOut(duration: 0.2), value: countdown.interval)
    }

    private func clipboardCountdown(_ interval: DateInterval) -> some View {
        let range = interval.start...interval.end
        return HStack(spacing: 6) {
            Image(systemName: "doc.on.clipboard")
            Text(timerInterval: range, countsDown: true)
                .monospacedDigit()
            CountdownBar(interval: interval)
                .id(interval)
                .frame(width: 160, height: 4)
        }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .macHelp(String(localized: "Time until the copied value is cleared from the clipboard"))
        .accessibilityIdentifier("status-bar.clipboard-countdown")
    }
}

/// Drains from the remaining fraction to empty in one linear animation.
/// `ProgressView(timerInterval:)` redraws in steps, which flickers on macOS.
private struct CountdownBar: View {
    let interval: DateInterval
    @State private var remainingFraction: CGFloat

    init(interval: DateInterval) {
        self.interval = interval
        _remainingFraction = State(initialValue: Self.fraction(of: interval))
    }

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(.tint)
                    .scaleEffect(x: remainingFraction, anchor: .leading)
            }
            .clipShape(Capsule())
            .onAppear {
                remainingFraction = Self.fraction(of: interval)
                withAnimation(.linear(duration: max(0, interval.end.timeIntervalSinceNow))) {
                    remainingFraction = 0
                }
            }
    }

    private static func fraction(of interval: DateInterval) -> CGFloat {
        guard interval.duration > 0 else { return 0 }
        return min(1, max(0, interval.end.timeIntervalSinceNow / interval.duration))
    }
}
#endif
