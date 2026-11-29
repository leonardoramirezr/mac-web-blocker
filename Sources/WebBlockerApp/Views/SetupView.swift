import SwiftUI

/// First run: explains what the helper does and installs it.
struct SetupView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 0)
            AppBadge()
            VStack(spacing: 6) {
                Text("Welcome to WebBlocker")
                    .font(.largeTitle.bold())
                Text("Block distracting sites in every browser and stay focused.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 14) {
                FeatureRow(
                    symbol: "globe",
                    title: "Works in every browser",
                    text: "Safari, Chrome, Firefox, Edge, Arc… Sites are blocked system-wide."
                )
                FeatureRow(
                    symbol: "calendar.badge.clock",
                    title: "Change your list only at planned times",
                    text: "Add sites whenever you like; edit or remove them only during your edit windows."
                )
                FeatureRow(
                    symbol: "lock.shield",
                    title: "Hard to switch off on impulse",
                    text: "Turning blocking off or quitting the app requires an administrator password."
                )
            }
            .frame(maxWidth: 420, alignment: .leading)

            Button {
                Task { await model.installHelper() }
            } label: {
                Text(model.activity == .installing ? "Installing…" : "Install Helper…")
                    .frame(minWidth: 200)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.activity != .idle)

            Text("WebBlocker installs a small background helper that runs as root, so blocking keeps working even when this app is closed. You will be asked for an administrator password.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Spacer(minLength: 0)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AppBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.36, green: 0.36, blue: 0.86), Color(red: 0.55, green: 0.31, blue: 0.85)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 88, height: 88)
        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
        .accessibilityHidden(true)
    }
}

struct FeatureRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
