import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    @Environment(\.sleepPalette) private var palette
    @State private var selectedTab: Int = 0

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                Group {
                    TodayView(onOpenAIPrompt: { selectedTab = 2 })
                        .tabItem {
                            Label("Hôm nay", systemImage: "moon.stars.fill")
                        }
                        .tag(0)

                    StatsHistoryView()
                        .tabItem {
                            Label("Thống kê", systemImage: "chart.bar.xaxis")
                        }
                        .tag(1)

                    AIPromptView()
                        .tabItem {
                            Label("Gửi AI", systemImage: "sparkles")
                        }
                        .tag(2)

                    SettingsView()
                        .tabItem {
                            Label("Cài đặt", systemImage: "gearshape.fill")
                        }
                        .tag(3)
                }
                .toolbarBackground(palette.bgPrimary, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
            }

            if let toast = viewModel.toast {
                ToastBanner(
                    notice: toast,
                    onUndo: { viewModel.undoLastAction() }
                )
                .padding(.top, 8)
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(100)
            }

            if viewModel.isNightShieldActive, let active = viewModel.activeSession {
                NightShieldOverlay(
                    session: active,
                    onWakeUp: { viewModel.wakeUp() },
                    onDismissShield: {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            viewModel.isNightShieldActive = false
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(200)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.isNightShieldActive)
    }
}

private struct ToastBanner: View {
    @Environment(\.sleepPalette) private var palette
    let notice: ToastNotice
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(palette.healthy)
            Text(notice.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)

            if notice.canUndo {
                Button("Hoàn tác") {
                    onUndo()
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(palette.wakePrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(palette.wakePrimary.opacity(0.16)))
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            Capsule()
                .fill(palette.bgElevated)
                .overlay(
                    Capsule()
                        .strokeBorder(palette.sleepPrimary.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
        )
    }
}

/// CBT-I Clock-Free Night Shield: pure OLED black, zero ticking clock digits to prevent 3 AM clock-watching anxiety.
private struct NightShieldOverlay: View {
    @Environment(\.sleepPalette) private var palette
    let session: SleepSession
    let onWakeUp: () -> Void
    let onDismissShield: () -> Void

    @State private var pulse = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(palette.sleepPrimary.opacity(pulse ? 0.14 : 0.06))
                        .frame(width: 170, height: 170)
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(palette.sleepPrimary.opacity(0.45))
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 4.0).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }

                VStack(spacing: 8) {
                    Text("Chế độ Đêm • Không nhìn đồng hồ")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textMuted.opacity(0.85))
                    Text("Giấc ngủ đang được ghi nhận êm ái.\nHãy đặt máy xuống và thả lỏng cơ thể.")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted.opacity(0.65))
                        .multilineTextAlignment(.center)
                }

                Spacer()

                VStack(spacing: 14) {
                    Button {
                        onWakeUp()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sun.horizon.fill")
                            Text("Tôi đã thức dậy")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(palette.wakePrimary.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(palette.wakePrimary.opacity(0.10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(palette.wakePrimary.opacity(0.24), lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)

                    Button("Mở lại màn hình chi tiết") {
                        onDismissShield()
                    }
                    .font(.caption)
                    .foregroundStyle(palette.textMuted.opacity(0.65))
                    .padding(.bottom, 16)
                }
                .padding(.horizontal, 28)
            }
        }
        .statusBarHidden(true)
    }
}
