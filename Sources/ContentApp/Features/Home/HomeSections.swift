import SwiftUI

/// Small pieces of Home: the section title with a link on the right, and the
/// "Post for me every day" card at the bottom. The rest is in HomeFeed.

// MARK: - Section header

/// "Trending today" (with its live red dot), and so on: 22 pt bold, and a
/// small purple link at the right when there is somewhere to go.
struct HomeHeader: View {
    let title: String
    var live = false
    var trailing: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.3)
                if live { LiveDot() }
            }
            Spacer(minLength: 8)
            if let trailing {
                Button(action: action) {
                    Text(trailing)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 28)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The small red dot that breathes beside "Trending today".
private struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(Color(red: 1, green: 0.27, blue: 0.23))
            .frame(width: 7, height: 7)
            .scaleEffect(pulse ? 1.7 : 1)
            .opacity(pulse ? 0.35 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
            .accessibilityHidden(true)
    }
}

// MARK: - Post for me

/// "Post for me every day", with Start, in its own calm card (27 Nov 2026):
/// the calendar on a tile, two lines, a small pill.
struct PostForMeRow: View {
    let start: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Color.track, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Post for me every day")
                    .font(.system(size: 16, weight: .semibold))
                Text("A new video daily. You see it first.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: start) {
                Text("Start")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Color.track, in: Capsule())
            }
            .buttonStyle(SoftPressStyle())
            .fixedSize()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raisedCard(radius: Style.bigCard)
    }
}
