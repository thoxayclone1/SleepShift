import SwiftUI
import UniformTypeIdentifiers

struct JSONBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct CSVBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let str = String(data: data, encoding: .utf8) {
            self.text = str
        } else {
            self.text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct SettingsView: View {
    @EnvironmentObject private var viewModel: SleepViewModel

    @State private var targetHours: Double = 7.5
    @State private var defaultBedDate: Date = SleepFormatting.dateFromMinutesOfDay(23 * 60)
    @State private var defaultWakeDate: Date = SleepFormatting.dateFromMinutesOfDay(6 * 60 + 30)
    @State private var autoClassifyNap: Bool = true
    @State private var reminderEnabled: Bool = false
    @State private var reminderHours: Double = 10.0
    @State private var healthContext: String = ""

    @State private var isExportingJSON = false
    @State private var isExportingCSV = false
    @State private var isImportingJSON = false
    @State private var jsonDocument = JSONBackupDocument(data: Data())
    @State private var csvDocument = CSVBackupDocument(text: "")

    @State private var showClearConfirm = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ZStack {
                SleepTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        sleepGoalCard
                        healthProfileCard
                        reminderCard
                        widgetAndShortcutsCard
                        backupCard
                        dangerZoneCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !loaded {
                    loaded = true
                    syncLocalStateFromSettings()
                }
            }
            .confirmationDialog(
                "Xóa toàn bộ lịch sử giấc ngủ?",
                isPresented: $showClearConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa toàn bộ", role: .destructive) {
                    viewModel.clearAllSessions()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Hãy xuất file sao lưu JSON trước nếu bạn muốn giữ lại dữ liệu.")
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("Đã hiểu", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }

    private var sleepGoalCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Mục tiêu giấc ngủ", systemImage: "target")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textPrimary)

            Stepper(value: $targetHours, in: 5.0...10.0, step: 0.5) {
                HStack {
                    Text("Ngủ đủ mỗi ngày")
                    Spacer()
                    Text(SleepFormatting.formatHours(targetHours, compact: true))
                        .fontWeight(.semibold)
                        .foregroundStyle(SleepTheme.sleepIndigo)
                }
            }
            .onChange(of: targetHours) { _, newValue in
                viewModel.updateSettings { $0.targetSleepHours = newValue }
            }

            DatePicker("Giờ đi ngủ mặc định", selection: $defaultBedDate, displayedComponents: .hourAndMinute)
                .environment(\.locale, SleepFormatting.vietnameseLocale)
                .onChange(of: defaultBedDate) { _, newValue in
                    viewModel.updateSettings { $0.targetBedtimeMinutes = SleepFormatting.minutesOfDay(from: newValue) }
                }

            DatePicker("Giờ thức dậy mặc định", selection: $defaultWakeDate, displayedComponents: .hourAndMinute)
                .environment(\.locale, SleepFormatting.vietnameseLocale)
                .onChange(of: defaultWakeDate) { _, newValue in
                    viewModel.updateSettings { $0.targetWakeMinutes = SleepFormatting.minutesOfDay(from: newValue) }
                }

            Divider().overlay(SleepTheme.cardStroke)

            Toggle(isOn: $autoClassifyNap) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tự nhận diện giấc ngủ trưa / phụ")
                        .font(.subheadline)
                    Text("Tự đánh dấu Ngủ phụ nếu ngủ ban ngày dưới 3 tiếng")
                        .font(.caption)
                        .foregroundStyle(SleepTheme.textMuted)
                }
            }
            .tint(SleepTheme.sleepIndigo)
            .onChange(of: autoClassifyNap) { _, newValue in
                viewModel.updateSettings { $0.autoClassifyNap = newValue }
            }
        }
        .nightCard()
    }

    private var healthProfileCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Hồ sơ đính kèm Prompt AI", systemImage: "person.text.rectangle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textPrimary)

            Text("Thông tin này sẽ tự động thêm vào Prompt mỗi lần bạn bấm Copy (không bắt buộc).")
                .font(.caption)
                .foregroundStyle(SleepTheme.textMuted)

            TextField(
                "VD: Nam 28 tuổi, hay xoay ca làm, thỉnh thoảng uống cà phê buổi sáng...",
                text: $healthContext,
                axis: .vertical
            )
            .lineLimit(2...4)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(SleepTheme.bgElevated)
            )
            .onChange(of: healthContext) { _, newValue in
                viewModel.updateSettings { $0.userHealthContext = newValue }
            }
        }
        .nightCard()
    }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Nhắc nhở chống quên", systemImage: "bell.badge.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textPrimary)

            Toggle(isOn: $reminderEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nhắc nếu quên bấm Đã dậy")
                        .font(.subheadline)
                    Text("Gửi thông báo sau khi đang ngủ quá ngưỡng giờ chọn")
                        .font(.caption)
                        .foregroundStyle(SleepTheme.textMuted)
                }
            }
            .tint(SleepTheme.sleepIndigo)
            .onChange(of: reminderEnabled) { _, newValue in
                if newValue {
                    Task {
                        let granted = await NotificationHelper.requestPermission()
                        await MainActor.run {
                            if granted {
                                viewModel.updateSettings { $0.forgottenWakeReminderEnabled = true }
                            } else {
                                reminderEnabled = false
                                alertTitle = "Chưa có quyền thông báo"
                                alertMessage = "Hãy vào Cài đặt iPhone → Thông báo → Nhịp Ngủ để bật cho phép thông báo."
                                showAlert = true
                            }
                        }
                    }
                } else {
                    viewModel.updateSettings { $0.forgottenWakeReminderEnabled = false }
                }
            }

            if reminderEnabled {
                Stepper(value: $reminderHours, in: 6.0...14.0, step: 0.5) {
                    HStack {
                        Text("Nhắc sau khi ngủ")
                        Spacer()
                        Text(SleepFormatting.formatHours(reminderHours, compact: true))
                            .fontWeight(.semibold)
                            .foregroundStyle(SleepTheme.wakeAmber)
                    }
                }
                .onChange(of: reminderHours) { _, newValue in
                    viewModel.updateSettings { $0.forgottenWakeReminderHours = newValue }
                }
            }
        }
        .nightCard()
    }

    private var widgetAndShortcutsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Widget 1 chạm & Tự động hóa", systemImage: "rectangle.grid.2x2.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.textPrimary)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(viewModel.isUsingAppGroup ? SleepTheme.healthyGreen : SleepTheme.warningYellow)
                        .frame(width: 8, height: 8)
                    Text(viewModel.isUsingAppGroup ? "App Group OK" : "Local Mode")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(viewModel.isUsingAppGroup ? SleepTheme.healthyGreen : SleepTheme.warningYellow)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(SleepTheme.bgElevated))
            }

            VStack(alignment: .leading, spacing: 8) {
                tipRow(number: "1", text: "Nhấn giữ màn hình chính hoặc màn hình khóa → dấu + → tìm \"Nhịp Ngủ\" để thêm Widget bấm 1 chạm Đi ngủ / Đã dậy.")
                tipRow(number: "2", text: "Nếu mới cài bằng TrollStore mà chưa thấy Widget, mở TrollStore → Settings → bấm \"Reload Icon Cache\".")
                tipRow(number: "3", text: "Mẹo chống quên: mở app Phím tắt (Shortcuts) → Tự động hóa → chọn \"Khi dừng báo thức\" → chạy tác vụ \"Đã thức dậy\" của Nhịp Ngủ.")
            }
        }
        .nightCard()
    }

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sao lưu & Khôi phục", systemImage: "externaldrive.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textPrimary)

            Text("Nên xuất sao lưu JSON trước khi xóa cài lại ứng dụng để giữ toàn bộ lịch sử giấc ngủ.")
                .font(.caption)
                .foregroundStyle(SleepTheme.textMuted)

            HStack(spacing: 10) {
                Button {
                    if let data = viewModel.exportJSONData() {
                        jsonDocument = JSONBackupDocument(data: data)
                        isExportingJSON = true
                    }
                } label: {
                    Label("Xuất JSON", systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(SleepTheme.bgElevated)
                        )
                }
                .buttonStyle(.plain)
                .fileExporter(
                    isPresented: $isExportingJSON,
                    document: jsonDocument,
                    contentType: .json,
                    defaultFilename: "NhipNgu-Backup-\(backupDateStamp())"
                ) { result in
                    if case .success = result {
                        viewModel.showToast("Đã xuất file sao lưu JSON")
                    }
                }

                Button {
                    isImportingJSON = true
                } label: {
                    Label("Nhập JSON", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(SleepTheme.bgElevated)
                        )
                }
                .buttonStyle(.plain)
                .fileImporter(
                    isPresented: $isImportingJSON,
                    allowedContentTypes: [.json]
                ) { result in
                    handleImport(result)
                }
            }

            Button {
                csvDocument = CSVBackupDocument(text: viewModel.exportCSVString())
                isExportingCSV = true
            } label: {
                Label("Xuất bảng CSV (Excel / Numbers)", systemImage: "tablecells")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(SleepTheme.sleepIndigo)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(SleepTheme.sleepIndigo.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .fileExporter(
                isPresented: $isExportingCSV,
                document: csvDocument,
                contentType: .commaSeparatedText,
                defaultFilename: "NhipNgu-Log-\(backupDateStamp())"
            ) { result in
                if case .success = result {
                    viewModel.showToast("Đã xuất file CSV")
                }
            }
        }
        .nightCard()
    }

    private var dangerZoneCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Tiện ích dữ liệu", systemImage: "wrench.and.screwdriver")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textSecondary)

            Button {
                viewModel.seedSampleSevenDays()
            } label: {
                Label("Thêm dữ liệu mẫu 7 ngày (để test biểu đồ & AI)", systemImage: "sparkles.rectangle.stack")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(SleepTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(SleepTheme.bgElevated)
                    )
            }
            .buttonStyle(.plain)

            Button {
                showClearConfirm = true
            } label: {
                Label("Xóa toàn bộ lịch sử giấc ngủ", systemImage: "trash")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(SleepTheme.alertRose)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(SleepTheme.alertRose.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)

            HStack {
                Text("Nhịp Ngủ v1.0 • Thiết kế cho iOS 17")
                Spacer()
                Text("\(viewModel.sessions.count) bản ghi")
            }
            .font(.caption2)
            .foregroundStyle(SleepTheme.textMuted)
            .padding(.top, 4)
        }
        .nightCard()
    }

    private func tipRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(SleepTheme.sleepIndigo.opacity(0.75)))
            Text(text)
                .font(.caption)
                .foregroundStyle(SleepTheme.textSecondary)
        }
    }

    private func syncLocalStateFromSettings() {
        let s = viewModel.settings
        targetHours = s.targetSleepHours
        defaultBedDate = SleepFormatting.dateFromMinutesOfDay(s.targetBedtimeMinutes)
        defaultWakeDate = SleepFormatting.dateFromMinutesOfDay(s.targetWakeMinutes)
        autoClassifyNap = s.autoClassifyNap
        reminderEnabled = s.forgottenWakeReminderEnabled
        reminderHours = s.forgottenWakeReminderHours
        healthContext = s.userHealthContext
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                try viewModel.importJSONData(data)
                syncLocalStateFromSettings()
            } catch {
                alertTitle = "Không đọc được file sao lưu"
                alertMessage = "Vui lòng chọn đúng file .json đã xuất từ Nhịp Ngủ. (\(error.localizedDescription))"
                showAlert = true
            }
        case .failure(let error):
            alertTitle = "Nhập file thất bại"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }

    private func backupDateStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        return f.string(from: Date())
    }
}
