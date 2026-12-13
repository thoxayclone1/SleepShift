import SwiftUI

struct SessionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existingSession: SleepSession?
    let onSave: (SleepSession) -> Void
    let onDelete: ((SleepSession) -> Void)?

    @State private var startTime: Date
    @State private var endTime: Date
    @State private var isStillSleeping: Bool
    @State private var kind: SleepKind
    @State private var feeling: WakeFeeling?
    @State private var note: String
    @State private var showDeleteConfirm = false

    private let quickNotes = [
        "Ngủ sâu",
        "Khó ngủ",
        "Cà phê muộn",
        "Tỉnh giữa đêm",
        "Trực ca đêm",
        "Ngủ bù"
    ]

    init(
        session: SleepSession? = nil,
        onSave: @escaping (SleepSession) -> Void,
        onDelete: ((SleepSession) -> Void)? = nil
    ) {
        self.existingSession = session
        self.onSave = onSave
        self.onDelete = onDelete

        let now = Date()
        if let s = session {
            _startTime = State(initialValue: s.startTime)
            _endTime = State(initialValue: s.endTime ?? now)
            _isStillSleeping = State(initialValue: s.isActive)
            _kind = State(initialValue: s.kind)
            _feeling = State(initialValue: s.feeling)
            _note = State(initialValue: s.note)
        } else {
            // Sensible default for backfilling a missed night's sleep: ~7.5h ending now
            let defaultEnd = now
            let defaultStart = defaultEnd.addingTimeInterval(-7.5 * 3600)
            _startTime = State(initialValue: defaultStart)
            _endTime = State(initialValue: defaultEnd)
            _isStillSleeping = State(initialValue: false)
            _kind = State(initialValue: .main)
            _feeling = State(initialValue: nil)
            _note = State(initialValue: "")
        }
    }

    private var computedDurationSeconds: TimeInterval {
        let end = isStillSleeping ? Date() : endTime
        return max(0, end.timeIntervalSince(startTime))
    }

    private var isValidTimeRange: Bool {
        if isStillSleeping {
            return startTime <= Date().addingTimeInterval(60)
        }
        return endTime > startTime
    }

    var body: some View {
        NavigationStack {
            ZStack {
                SleepTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        durationBanner
                        timeSection
                        kindSection
                        if !isStillSleeping {
                            feelingSection
                        }
                        noteSection

                        if let existing = existingSession, onDelete != nil {
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label("Xóa giấc ngủ này", systemImage: "trash")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(SleepTheme.alertRose.opacity(0.14))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .strokeBorder(SleepTheme.alertRose.opacity(0.35), lineWidth: 1)
                                            )
                                    )
                            }
                            .foregroundStyle(SleepTheme.alertRose)
                            .padding(.top, 4)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(existingSession == nil ? "Ghi bù giấc ngủ" : "Sửa giấc ngủ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        dismiss()
                    }
                    .foregroundStyle(SleepTheme.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        saveAndClose()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValidTimeRange)
                }
            }
            .confirmationDialog(
                "Xóa giấc ngủ này?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa vĩnh viễn", role: .destructive) {
                    if let existing = existingSession {
                        onDelete?(existing)
                    }
                    dismiss()
                }
                Button("Hủy", role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
    }

    private var durationBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(isStillSleeping ? "Đang ngủ được" : "Tổng thời lượng")
                    .font(.caption)
                    .foregroundStyle(SleepTheme.textSecondary)
                Text(isValidTimeRange ? SleepFormatting.formatDuration(computedDurationSeconds) : "Giờ dậy phải sau giờ ngủ")
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(isValidTimeRange ? SleepTheme.textPrimary : SleepTheme.alertRose)
            }
            Spacer()
            Image(systemName: kind.iconName)
                .font(.title2)
                .foregroundStyle(kind == .main ? SleepTheme.sleepIndigo : SleepTheme.napCyan)
                .padding(12)
                .background(
                    Circle().fill(SleepTheme.bgElevated)
                )
        }
        .nightCard()
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Thời gian", systemImage: "clock.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textSecondary)

            VStack(spacing: 10) {
                DatePicker(
                    "Đi ngủ",
                    selection: $startTime,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .environment(\.locale, SleepFormatting.vietnameseLocale)

                HStack(spacing: 8) {
                    Text("Chỉnh nhanh giờ ngủ:")
                        .font(.caption)
                        .foregroundStyle(SleepTheme.textMuted)
                    Spacer()
                    nudgeChip("-30p") { startTime = startTime.addingTimeInterval(-30 * 60) }
                    nudgeChip("-15p") { startTime = startTime.addingTimeInterval(-15 * 60) }
                    nudgeChip("+15p") { startTime = startTime.addingTimeInterval(15 * 60) }
                }
            }

            Divider().overlay(SleepTheme.cardStroke)

            if existingSession?.isActive == true {
                Toggle("Vẫn đang ngủ (chưa thức dậy)", isOn: $isStillSleeping)
                    .tint(SleepTheme.sleepIndigo)
            }

            if !isStillSleeping {
                VStack(spacing: 10) {
                    DatePicker(
                        "Thức dậy",
                        selection: $endTime,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .environment(\.locale, SleepFormatting.vietnameseLocale)

                    HStack(spacing: 8) {
                        Text("Chỉnh nhanh giờ dậy:")
                            .font(.caption)
                            .foregroundStyle(SleepTheme.textMuted)
                        Spacer()
                        nudgeChip("-30p") { endTime = endTime.addingTimeInterval(-30 * 60) }
                        nudgeChip("-15p") { endTime = endTime.addingTimeInterval(-15 * 60) }
                        nudgeChip("+15p") { endTime = endTime.addingTimeInterval(15 * 60) }
                    }
                }
            }
        }
        .nightCard()
    }

    private var kindSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Phân loại giấc ngủ", systemImage: "bed.double.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textSecondary)

            Picker("Loại", selection: $kind) {
                ForEach(SleepKind.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .nightCard()
    }

    private var feelingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Cảm giác khi thức dậy", systemImage: "face.smiling")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.textSecondary)
                Spacer()
                if feeling != nil {
                    Button("Bỏ chọn") {
                        feeling = nil
                    }
                    .font(.caption)
                    .foregroundStyle(SleepTheme.textMuted)
                }
            }

            HStack(spacing: 8) {
                ForEach(WakeFeeling.allCases) { item in
                    let isSelected = feeling == item
                    Button {
                        feeling = isSelected ? nil : item
                        Haptics.impact(.light)
                    } label: {
                        VStack(spacing: 4) {
                            Text(item.emoji)
                                .font(.title2)
                            Text(item.shortLabel)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(isSelected ? SleepTheme.textPrimary : SleepTheme.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? SleepTheme.sleepIndigo.opacity(0.28) : SleepTheme.bgElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(isSelected ? SleepTheme.sleepIndigo : SleepTheme.cardStroke, lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .nightCard()
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Ghi chú sức khỏe (tùy chọn)", systemImage: "note.text")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(SleepTheme.textSecondary)

            TextField("VD: uống cà phê chiều, đau đầu, trực ca đêm...", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SleepTheme.bgElevated)
                )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickNotes, id: \.self) { tag in
                        Button {
                            appendQuickTag(tag)
                        } label: {
                            Text("+ \(tag)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(SleepTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(SleepTheme.bgElevated)
                                        .overlay(Capsule().strokeBorder(SleepTheme.cardStroke, lineWidth: 1))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .nightCard()
    }

    private func nudgeChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.impact(.light)
        } label: {
            Text(title)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(SleepTheme.sleepIndigo)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(SleepTheme.sleepIndigo.opacity(0.16))
                )
        }
        .buttonStyle(.plain)
    }

    private func appendQuickTag(_ tag: String) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            note = tag
        } else if !trimmed.localizedCaseInsensitiveContains(tag) {
            note = "\(trimmed), \(tag)"
        }
        Haptics.impact(.light)
    }

    private func saveAndClose() {
        let session = SleepSession(
            id: existingSession?.id ?? UUID(),
            startTime: startTime,
            endTime: isStillSleeping ? nil : endTime,
            kind: kind,
            feeling: isStillSleeping ? nil : feeling,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        onSave(session)
        dismiss()
    }
}
