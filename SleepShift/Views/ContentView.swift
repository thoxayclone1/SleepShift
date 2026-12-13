import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    @State private var selectedTab: Int = 0

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0.045, green: 0.058, blue: 0.105, alpha: 0.96)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor(red: 0.035, green: 0.047, blue: 0.086, alpha: 0.96)
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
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

            if let toast = viewModel.toastMessage {
                ToastBanner(message: toast)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }
        }
    }
}

private struct ToastBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(SleepTheme.healthyGreen)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(SleepTheme.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            Capsule()
                .fill(SleepTheme.bgElevated)
                .overlay(
                    Capsule()
                        .strokeBorder(SleepTheme.sleepIndigo.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
        )
    }
}
