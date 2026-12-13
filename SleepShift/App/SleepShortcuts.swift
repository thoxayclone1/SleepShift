import AppIntents

struct SleepShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSleepIntent(),
            phrases: [
                "Bắt đầu ngủ với \(.applicationName)",
                "Đi ngủ trong \(.applicationName)"
            ],
            shortTitle: "Bắt đầu ngủ",
            systemImageName: "moon.stars.fill"
        )
        AppShortcut(
            intent: WakeUpIntent(),
            phrases: [
                "Đã thức dậy với \(.applicationName)",
                "Thức dậy trong \(.applicationName)"
            ],
            shortTitle: "Đã thức dậy",
            systemImageName: "sun.horizon.fill"
        )
        AppShortcut(
            intent: ToggleSleepIntent(),
            phrases: [
                "Chuyển trạng thái ngủ trong \(.applicationName)"
            ],
            shortTitle: "Ngủ / Thức dậy",
            systemImageName: "bed.double.fill"
        )
    }
}
