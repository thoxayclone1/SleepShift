import SwiftUI

struct SessionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sleepPalette) private var palette
    @EnvironmentObject private var viewModel: SleepViewModel

    let existingSession: SleepSession?
    let onSave: (SleepSession) -> Void
    let onDelete: ((SleepSession) -> Void)?

    @State private var inBedTime: Date
    @State private var wakeTime: Date
    @State private var onsetDelayMinutes: Int
    @State private var awakeDuringNightMinutes: Int
    @State private var isStillSleeping: Bool
    @State private var kind: SleepKind
    @State private var feeling: WakeFeeling?
    @State private var note: String
    @State private var showDeleteConfirm = false

    private let solChips = [0, 10, 15, 20, 25, 30, 45]
    private let wasoChips = [0, 10, 15, 30, 45]
    private let quickNotes = [
        "Ngủ sâu",
        "Khó vào giấc",
        "Cà phê chiều",
        "Tỉnh giữa đêm",
        "Trực ca đêm",
        "Ngủ bù"
    ]

    init(
        session: SleepSession? = nil,
        defaultSOL: Int = 20,
        onSave: @escaping (SleepSession) -> Void,
        onDelete: ((SleepSession) -> Void)? = nil
    ) {
        self.existingSession = session
        self.onSave = onSave
        self.onDelete = onDelete

        let now = Date()
        if let s = session {
            _inBedTime = State(initialValue: s.inBedTime)
            _wakeTime = State(initialValue: s.wakeTime ?? now)
            _onsetDelayMinutes = State(initialValue: s.onsetDelayMinutes)
            _awakeDuringNightMinutes = State(initialValue: s.awakeDuringNightMinutes)
            _isStillSleeping = State(initialValue: s.isActive)
            _kind = State(initialValue: s.kind)
            _feeling = State(initialValue: s.feeling)
            _note = State(initialValue: s.note)
        } else {
            let defaultEnd = now
            let defaultStart = defaultEnd.addingTimeInterval(-(7.5 * 3600 + Double(defaultSOL * 60)))
            _inBedTime = State(initialValue: defaultStart)
            _wakeTime = State(initialValue: defaultEnd)
            _onsetDelayMinutes = State(initialValue: defaultSOL)
            _awakeDuringNightMinutes = State(initialValue: 0)
            _isStillSleeping = State(initialValue: false)
            _kind = State(initialValue: .main)
            _feeling = State(initialValue: nil)
            _note = State(initialValue: "")
        }
    }

    private var previewSession: SleepSession {
        SleepSession(
            id: existingSession?.id ?? UUID(),
            inBedTime: inBedTime,
            wakeTime: isStillSleeping ? nil : wakeTime,
            onsetDelayMinutes: onsetDelayMinutes,
            awakeDuringNightMinutes: awakeDuringNightMinutes,
            kind: kind,
            feeling: isStillSleeping ? nil : feeling,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var overlappingSession: SleepSession? {
        viewModel.findOverlappingSession(for: previewSession)
    }

    private var isValidTimeRange: Bool {
        if isStillSleeping {
            return inBedTime <= Date().addingTimeInterval(60)
        }
        return wakeTime > inBedTime
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        clinicalSummaryBanner

                        if let overlap = overlappingSession {
                            overlapWarningCard(overlap)
                        }

                        timeSection
                        latencyAndWasoSection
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
                                            .fill(palette.gentleAlert.opacity(0.14))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .strokeBorder(palette.gentleAlert.opacity(0.35), lineWidth: 1)
                                            )
                                    )
                            }
                            .foregroundStyle(palette.gentleAlert)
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
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(palette.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { saveAndClose() }
                        .fontWeight(.semibold)
                        .disabled(!isValidTimeRange)
                }
            }
            .confirmationDialog(
                "Xóa giấc ngủ này?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Xóa (có thể Hoàn tác)", role: .destructive) {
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

    private var clinicalSummaryBanner: some View {
        let preview = previewSession
        return VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isStillSleeping ? "Thời lượng ngủ thực ước tính" : "Thời lượng ngủ thực (TST)")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                    Text(isValidTimeRange ? SleepFormatting.formatDuration(preview.actualSleepSeconds()) : "Giờ dậy phải sau giờ lên giường")
                        .font(.title2.bold().monospacedDigit())
                        .foregroundStyle(isValidTimeRange ? palette.textPrimary : palette.gentleAlert)
                }
                Spacer()
                Image(systemName: kind.iconName)
                    .font(.title2)
                    .foregroundStyle(kind == .main ? palette.sleepPrimary : palette.napAccent)
                    .padding(12)
                    .background(Circle().fill(palette.bgElevated))
            }

            if isValidTimeRange {
                HStack(spacing: 12) {
                    miniStat("Trên giường (TIB)", value: SleepFormatting.formatDuration(preview.timeInBedSeconds(), compact: true))
                    Divider().frame(height: 16).overlay(palette.cardStroke)
                    miniStat("Vào giấc", value: SleepFormatting.formatTime(preview.estimatedSleepOnset))
                    if let se = preview.sleepEfficiencyPercent() {
                        Divider().frame(height: 16).overlay(palette.cardStroke)
                        miniStat("Hiệu suất (SE)", value: "\(Int(se.rounded()))%")
                    }
                }
                .padding(.top, 2)
            }
        }
        .nightCard()
    }

    private func miniStat(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(palette.textMuted)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func overlapWarningCard(_ other: SleepSession) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warning)
            Text("Khung giờ đang trùng với giấc đã ghi lúc \(SleepFormatting.formatTime(other.inBedTime)) ngày \(SleepFormatting.formatShortDay(other.anchorDate)). Vui lòng kiểm tra lại.")
                .font(.caption)
                .foregroundStyle(palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.warning.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(palette.warning.opacity(0.38), lineWidth: 1)
                )
        )
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Mốc thời gian", systemImage: "clock.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textSecondary)

            DatePicker(
                "Lên giường tắt máy",
                selection: $inBedTime,
                displayedComponents: [.date, .hourAndMinute]
            )
            .environment(\.locale, SleepFormatting.vietnameseLocale)

            if existingSession?.isActive == true {
                Divider().overlay(palette.cardStroke)
                Toggle("Vẫn đang ngủ (chưa thức dậy)", isOn: $isStillSleeping)
                    .tint(palette.sleepPrimary)
            }

            if !isStillSleeping {
                Divider().overlay(palette.cardStroke)
                DatePicker(
                    "Thức dậy",
                    selection: $wakeTime,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .environment(\.locale, SleepFormatting.vietnameseLocale)
            }
        }
        .nightCard()
    }

    private var latencyAndWasoSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Chất lượng vào giấc & duy trì (CSD)", systemImage: "hourglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textSecondary)

            VStack(alignment: .leading, spacing: 8) {
                Stepper(value: $onsetDelayMinutes, in: 0...180, step: 5) {
                    HStack {
                        Text("Thời gian vào giấc (SOL)")
                            .font(.subheadline)
                        Spacer()
                        Text("+\(onsetDelayMinutes)p")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(palette.sleepPrimary)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(solChips, id: \.self) { m in
                            let selected = onsetDelayMinutes == m
                            Button {
                                onsetDelayMinutes = m
                                Haptics.impact(.light)
                            } label: {
                                Text(m == 0 ? "0p" : "+\(m)p")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(selected ? .white : palette.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(selected ? palette.sleepPrimary : palette.bgElevated))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider().overlay(palette.cardStroke)

            VStack(alignment: .leading, spacing: 8) {
                Stepper(value: $awakeDuringNightMinutes, in: 0...300, step: 5) {
                    HStack {
                        Text("Tỉnh giấc giữa đêm (WASO)")
                            .font(.subheadline)
                        Spacer()
                        Text("\(awakeDuringNightMinutes)p")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(awakeDuringNightMinutes > 0 ? palette.warning : palette.textMuted)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(wasoChips, id: \.self) { m in
                            let selected = awakeDuringNightMinutes == m
                            Button {
                                awakeDuringNightMinutes = m
                                Haptics.impact(.light)
                            } label: {
                                Text(m == 0 ? "Không" : "\(m)p")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(selected ? .white : palette.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(selected ? palette.warning : palette.bgElevated))
                            }
                            .buttonStyle(.plain)
                        }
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
                .foregroundStyle(palette.textSecondary)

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
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                if feeling != nil {
                    Button("Bỏ chọn") { feeling = nil }
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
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
                                .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isSelected ? palette.sleepPrimary.opacity(0.28) : palette.bgElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(isSelected ? palette.sleepPrimary : palette.cardStroke, lineWidth: 1)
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
                .foregroundStyle(palette.textSecondary)

            TextField("VD: uống cà phê chiều, đau đầu, trực ca đêm...", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.bgElevated)
                )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickNotes, id: \.self) { tag in
                        Button {
                            appendQuickTag(tag)
                        } label: {
                            Text("+ \(tag)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(palette.bgElevated)
                                        .overlay(Capsule().strokeBorder(palette.cardStroke, lineWidth: 1))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .nightCard()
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
        onSave(previewSession)
        dismiss()
    }
}
