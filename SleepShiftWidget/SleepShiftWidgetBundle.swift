import SwiftUI
import WidgetKit

struct SleepShiftWidget: Widget {
    let kind: String = AppConfig.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SleepWidgetProvider()) { entry in
            SleepWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Nhịp Ngủ • 1 Chạm")
        .description("Bấm Đi ngủ / Đã thức dậy ngay trên màn hình chính hoặc màn hình khóa.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

@main
struct SleepShiftWidgetBundle: WidgetBundle {
    var body: some Widget {
        SleepShiftWidget()
    }
}
