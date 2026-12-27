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
    @Environment(\.sleepPalette) private var palette

    @State private var targetHours: Double = 7.5
    @State private var defaultSOL: Int = 20
    @State private var napSOL: Int = 10
    @State private var defaultBedDate: Date = SleepFormatting.dateFromMinutesOfDay(23 * 60)
    @State private var defaultWakeDate: Date = SleepFormatting.dateFromMinutesOfDay(6 * 60 + 30)
    @State private var autoClassifyNap: Bool = true
    @State private var autoDetectForgottenSleep: Bool = true
    @State private var nightShieldDefault: Bool = false
    @State private var paletteStyle: NightPaletteStyle = .midnightIndigo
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
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        onsetAndGoalsCard
                        autoDetectCard
                        nightErgonomicsCard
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
            .toolbarBackground(palette.bgPrimary, for: .navigationBar)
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

    private var onsetAndGoalsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Thời gian vào giấc (SOL) & Mục tiêu", systemImage: "hourglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)

            Stepper(value: $defaultSOL, in: 0...60, step: 5) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Vào giấc mặc định (giấc chính)")
                            .font(.subheadline)
                        Text("Tự cộng khi bấm Đi ngủ & tắt điện thoại")
                            .font(.caption2)
                            .foregroundStyle(palette.textMuted)
                    }
                    Spacer()
                    Text("+\(defaultSOL)p")
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundStyle(palette.sleepPrimary)
                }
            }
            .onChange(of: defaultSOL) { _, newValue in
                viewModel.updateSettings { $0.defaultOnsetDelayMinutes = newValue }
            }

            Stepper(value: $napSOL, in: 0...30, step: 5) {
                HStack {
                    Text("Vào giấc khi ngủ trưa / phụ")
                        .font(.subheadline)
                    Spacer()
                    Text("+\(napSOL)p")
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.napAccent)
                }
            }
            .onChange(of: napSOL) { _, newValue in
                viewModel.updateSettings { $0.napOnsetDelayMinutes = newValue }
            }

            Divider().overlay(palette.cardStroke)

            Stepper(value: $targetHours, in: 5.0...10.0, step: 0.5) {
                HStack {
                    Text("Ngủ thực mục tiêu / ngày")
                        .font(.subheadline)
                    Spacer()
                    Text(SleepFormatting.formatHours(targetHours, compact: true))
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.sleepPrimary)
                }
            }
            .onChange(of: targetHours) { _, newValue in
                viewModel.updateSettings { $0.targetSleepHours = newValue }
            }

            DatePicker("Giờ vào giấc mục tiêu", selection: $defaultBedDate, displayedComponents: .hourAndMinute)
                .environment(\.locale, SleepFormatting.vietnameseLocale)
                .onChange(of: defaultBedDate) { _, newValue in
                    viewModel.updateSettings { $0.targetBedtimeMinutes = SleepFormatting.minutesOfDay(from: newValue) }
                }

            DatePicker("Giờ thức dậy mục tiêu", selection: $defaultWakeDate, displayedComponents: .hourAndMinute)
                .environment(\.locale, SleepFormatting.vietnameseLocale)
                .onChange(of: defaultWakeDate) { _, newValue in
                    viewModel.updateSettings { $0.targetWakeMinutes = SleepFormatting.minutesOfDay(from: newValue) }
                }

            Divider().overlay(palette.cardStroke)

            Toggle(isOn: $autoClassifyNap) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tự nhận diện giấc ngủ trưa / phụ")
                        .font(.subheadline)
                    Text("Tự gắn nhãn Ngủ phụ nếu ngủ ban ngày dưới 3 tiếng")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                }
            }
            .tint(palette.sleepPrimary)
            .onChange(of: autoClassifyNap) { _, newValue in
                viewModel.updateSettings { $0.autoClassifyNap = newValue }
            }
        }
        .nightCard()
    }

    private var autoDetectCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Tự phát hiện ngủ quên (TrollStore)", systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Button {
                    Task {
                        await viewModel.runAutoSleepScan(requestMotionPermission: true)
                    }
                } label: {
                    if viewModel.isScanningAutoSleep {
                        ProgressView().scaleEffect(0.75)
                    } else {
                        Text("Quét thử")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.sleepPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(palette.sleepPrimary.opacity(0.15)))
                    }
                }
                .buttonStyle(.plain)
            }

            Toggle(isOn: $autoDetectForgottenSleep) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tự gợi ý khi mở app buổi sáng")
                        .font(.subheadline)
                    Text("Tự dò qua Pin 24h, Thời gian sử dụng & Biome (chỉ-đọc, đặt SOL = 0p)")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                }
            }
            .tint(palette.sleepPrimary)
            .onChange(of: autoDetectForgottenSleep) { _, newValue in
                viewModel.updateSettings { $0.autoDetectForgottenSleepEnabled = newValue }
            }

            if !viewModel.autoDetectDiagnostics.isEmpty {
                Divider().overlay(palette.cardStroke)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Trạng thái nguồn dò trên máy này:")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)

                    ForEach(viewModel.autoDetectDiagnostics) { diag in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(diag.available && diag.eventCount > 0
                                      ? palette.healthy
                                      : (diag.available ? palette.warning : palette.textMuted))
                                .frame(width: 7, height: 7)
                                .padding(.top, 5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(diag.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(diag.summary)
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                            }
                        }
                    }

                    if let top = viewModel.autoDetectedCandidates.first {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(palette.healthy)
                            Text("Phát hiện gần nhất: \(SleepFormatting.formatTime(top.inBedTime)) → \(SleepFormatting.formatTime(top.wakeTime)) (\(SleepFormatting.formatDuration(top.durationSeconds, compact: true)))")
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.bgElevated)
                        )
                    }
                }
            }
        }
        .nightCard()
    }

    private var nightErgonomicsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Bảo vệ mắt & Tâm lý ban đêm", systemImage: "moon.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)

            VStack(spacing: 8) {
                ForEach(NightPaletteStyle.allCases) { style in
                    let isSelected = paletteStyle == style
                    Button {
                        paletteStyle = style
                        viewModel.updateSettings { $0.paletteStyle = style }
                        Haptics.impact(.light)
                    } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(AppPalette.forStyle(style).sleepGradient)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(style.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text(style.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(palette.sleepPrimary)
                            }
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(isSelected ? palette.sleepPrimary.opacity(0.14) : palette.bgElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .strokeBorder(isSelected ? palette.sleepPrimary : palette.cardStroke, lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Toggle(isOn: $nightShieldDefault) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tự bật màn hình đen ẩn giờ khi ngủ")
                        .font(.subheadline)
                    Text("Nguyên tắc CBT-I: tránh nhìn đồng hồ giữa đêm gây lo âu khó ngủ lại")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                }
            }
            .tint(palette.sleepPrimary)
            .onChange(of: nightShieldDefault) { _, newValue in
                viewModel.updateSettings { $0.clockFreeNightShieldDefault = newValue }
            }
        }
        .nightCard()
    }

    private var healthProfileCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Hồ sơ đính kèm Prompt AI", systemImage: "person.text.rectangle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)

            Text("Tự động thêm vào Prompt mỗi lần bấm Copy (không bắt buộc).")
                .font(.caption)
                .foregroundStyle(palette.textMuted)

            TextField(
                "VD: Nam 28 tuổi, hay xoay ca làm, hay uống cà phê sáng...",
                text: $healthContext,
                axis: .vertical
            )
            .lineLimit(2...4)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.bgElevated)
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
                .foregroundStyle(palette.textPrimary)

            Toggle(isOn: $reminderEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nhắc nếu quên bấm Đã dậy")
                        .font(.subheadline)
                    Text("Gửi thông báo nhẹ nếu phiên ngủ chạy quá ngưỡng chọn")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                }
            }
            .tint(palette.sleepPrimary)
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
                        Text("Nhắc sau khi vào giấc")
                        Spacer()
                        Text(SleepFormatting.formatHours(reminderHours, compact: true))
                            .fontWeight(.semibold)
                            .foregroundStyle(palette.wakePrimary)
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
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(viewModel.isUsingAppGroup ? palette.healthy : palette.warning)
                        .frame(width: 8, height: 8)
                    Text(viewModel.isUsingAppGroup ? "App Group OK" : "Local Mode")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(viewModel.isUsingAppGroup ? palette.healthy : palette.warning)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(palette.bgElevated))
            }

            VStack(alignment: .leading, spacing: 8) {
                tipRow(number: "1", text: "Nhấn giữ màn hình chính hoặc màn hình khóa → dấu + → tìm \"Nhịp Ngủ\" để thêm Widget bấm 1 chạm (tự áp dụng thời gian vào giấc mặc định +\(defaultSOL)p).")
                tipRow(number: "2", text: "Nếu mới cài bằng TrollStore mà chưa thấy Widget, mở TrollStore → Settings → bấm \"Reload Icon Cache\".")
                tipRow(number: "3", text: "Mẹo chống quên tuyệt đối: mở app Phím tắt (Shortcuts) → Tự động hóa → \"Khi dừng báo thức\" → chạy tác vụ \"Đã thức dậy\" của Nhịp Ngủ.")
            }
        }
        .nightCard()
    }

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sao lưu & Khôi phục", systemImage: "externaldrive.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)

            Text("Ứng dụng luôn giữ thêm bản sao dự phòng tự động chống lỗi ghi file. Bạn vẫn nên xuất JSON định kỳ trước khi gỡ cài lại.")
                .font(.caption)
                .foregroundStyle(palette.textMuted)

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
                                .fill(palette.bgElevated)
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
                                .fill(palette.bgElevated)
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
                Label("Xuất bảng CSV chuẩn CSD (Excel / Numbers)", systemImage: "tablecells")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.sleepPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.sleepPrimary.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .fileExporter(
                isPresented: $isExportingCSV,
                document: csvDocument,
                contentType: .commaSeparatedText,
                defaultFilename: "NhipNgu-CSD-\(backupDateStamp())"
            ) { result in
                if case .success = result {
                    viewModel.showToast("Đã xuất file CSV chuẩn CSD")
                }
            }
        }
        .nightCard()
    }

    private var dangerZoneCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Tiện ích dữ liệu", systemImage: "wrench.and.screwdriver")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textSecondary)

            Button {
                viewModel.seedSampleSevenDays()
            } label: {
                Label("Thêm dữ liệu mẫu 7 ngày (để test biểu đồ & AI)", systemImage: "sparkles.rectangle.stack")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.bgElevated)
                    )
            }
            .buttonStyle(.plain)

            Button {
                showClearConfirm = true
            } label: {
                Label("Xóa toàn bộ lịch sử giấc ngủ", systemImage: "trash")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.gentleAlert)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.gentleAlert.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)

            HStack {
                Text("Nhịp Ngủ v2.2 • Pin Powerlog, Screen Time & CBT-I")
                Spacer()
                Text("\(viewModel.sessions.count) bản ghi")
            }
            .font(.caption2)
            .foregroundStyle(palette.textMuted)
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
                .background(Circle().fill(palette.sleepPrimary.opacity(0.78)))
            Text(text)
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func syncLocalStateFromSettings() {
        let s = viewModel.settings
        targetHours = s.targetSleepHours
        defaultSOL = s.defaultOnsetDelayMinutes
        napSOL = s.napOnsetDelayMinutes
        defaultBedDate = SleepFormatting.dateFromMinutesOfDay(s.targetBedtimeMinutes)
        defaultWakeDate = SleepFormatting.dateFromMinutesOfDay(s.targetWakeMinutes)
        autoClassifyNap = s.autoClassifyNap
        autoDetectForgottenSleep = s.autoDetectForgottenSleepEnabled
        nightShieldDefault = s.clockFreeNightShieldDefault
        paletteStyle = s.paletteStyle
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
