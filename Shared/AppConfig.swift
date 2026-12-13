import Foundation

enum AppConfig {
    static let appDisplayName = "Nhịp Ngủ"
    static let mainBundleID = "com.sleepshift.nhipngu"
    static let widgetBundleID = "com.sleepshift.nhipngu.widget"
    static let appGroupID = "group.com.sleepshift.nhipngu"
    static let widgetKind = "com.sleepshift.nhipngu.sleepwidget"
    static let dataFileName = "sleep_database_v1.json"
    static let backupFileName = "sleep_database_v1.backup.json"
    static let darwinChangeNotificationName = "com.sleepshift.nhipngu.dataDidChange"
    static let forgottenWakeNotificationID = "com.sleepshift.nhipngu.forgottenWake"
}

extension Notification.Name {
    static let sleepDataDidChangeExternally = Notification.Name("com.sleepshift.nhipngu.externalDataDidChange")
}
