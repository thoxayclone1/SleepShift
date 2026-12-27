import SwiftUI

struct AutoDetectSleepSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sleepPalette) private var palette
    @EnvironmentObject private var viewModel: SleepViewModel

    let preselectedCandidate: DetectedSleepCandidate?

    @State private var selectedCandidateID: String?
    @State private var inBedTime: Date
    @State private var wakeTime: Date
    @State private var onsetDelayMinutes: Int = 0
    @State private var wasoMinutes: Int = 0
    @State private var kind: SleepKind = .main
    @State private var feeling: WakeFeeling?
    @State private var note: String = ""
    @State private var didApplyInitialCandidate = false

    private let solOptions = [0, 5, 10, 20]
    private let quickDurationsHours: [(label: String, hours: Double)] = [
        ("5g", 5.0),
        ("6g", 6.0),
        ("7g", 7.0),
        ("7g30", 7.5),
        ("8g", 8.0),
        ("9g", 9.0)
    ]

    init(preselectedCandidate: DetectedSleepCandidate? = nil) {
        self.preselectedCandidate = preselectedCandidate
        let now = Date()
        if let cand = preselectedCandidate {
            _selectedCandidateID = State(initialValue: cand.id)
            _inBedTime = State(initialValue: cand.inBedTime)
            _wakeTime = State(initialValue: cand.wakeTime)
            _onsetDelayMinutes = State(initialValue: cand.suggestedOnsetDelayMinutes)
            _wasoMinutes = State(initialValue: cand.estimatedBriefWakeMinutes)
            _kind = State(initialValue: cand.suggestedKind)
            _didApplyInitialCandidate = State(initialValue: true)
        } else {
            _inBedTime = State(initialValue: now.addingTimeInterval(-7.5 * 3600))
            _wakeTime = State(initialValue: now)
        }
    }

    private var previewSession: SleepSession {
        let selectedSourceText: String = {
            if let sid = selectedCandidateID,
               let cand = viewModel.autoDetectedCandidates.first(where: { $0.id == sid }) {
                return "Ngủ quên (tự dò: \(cand.source.title))"
            }
            return "Ngủ quên (ghi lại khi thức dậy)"
        }()
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return SleepSession(
            inBedTime: inBedTime,
            wakeTime: wakeTime,
            onsetDelayMinutes: onsetDelayMinutes,
            awakeDuringNightMinutes: wasoMinutes,
            kind: kind,
            feeling: feeling,
            note: trimmedNote.isEmpty ? selectedSourceText : trimmedNote
        )
    }

    private var isValidRange: Bool {
        wakeTime > inBedTime.addingTimeInterval(60)
    }

    private var overlapSession: SleepSession? {
        viewModel.findOverlappingSession(for: previewSession)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        detectedCandidatesSection
                        if let overlap = overlapSession {
                            overlapWarning(overlap)
                        }
                        fineTuneCard
                        feelingCard
                        saveButton
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Dò giờ ngủ quên")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(palette.bgPrimary, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(palette.textSecondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await viewModel.runAutoSleepScan(requestMotionPermission: true)
                            applyFirstCandidateIfNeeded()
                        }
                    } label: {
                        if viewModel.isScanningAutoSleep {
                            ProgressView().scaleEffect(0.8)
                        } else {
                            Label("Quét lại", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
            }
            .task {
                await viewModel.runAutoSleepScan(requestMotionPermission: true)
                applyFirstCandidateIfNeeded()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var detectedCandidatesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Khoảng tắt máy / bất động phát hiện được", systemImage: "sparkle.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
            }

            if viewModel.isScanningAutoSleep && viewModel.unloggedDetectedCandidates.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Đang dò Pin 24h, Thời gian sử dụng, Biome & cảm biến 30 giờ qua...")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            } else if viewModel.unloggedDetectedCandidates.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Chưa tìm thấy khoảng tắt máy dài nào chưa được ghi trong 28 giờ qua.")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                    Text("Bạn có thể chọn nhanh thời lượng bên dưới hoặc xem biểu đồ Màn hình bật/tắt trong Cài đặt iPhone → Pin rồi nhập mốc giờ bên dưới.")
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.bgElevated)
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(viewModel.unloggedDetectedCandidates.prefix(4)) { cand in
                        candidateRow(cand)
                    }
                }
            }
        }
        .nightCard()
    }

    private func candidateRow(_ cand: DetectedSleepCandidate) -> some View {
        let isSelected = selectedCandidateID == cand.id
        let badgeColor = cand.source.priority >= 2 ? palette.healthy : palette.warning

        return Button {
            applyCandidate(cand)
            Haptics.impact(.light)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: cand.source.iconName)
                            .font(.caption2.weight(.semibold))
                        Text(cand.source.shortBadge)
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(badgeColor)

                    Spacer()

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(palette.sleepPrimary)
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("\(SleepFormatting.formatTime(cand.inBedTime)) → \(SleepFormatting.formatTime(cand.wakeTime))")
                        .font(.headline.bold().monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text(SleepFormatting.formatDuration(cand.durationSeconds, compact: true))
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(palette.sleepPrimary)
                }

                Text(cand.detailSummary)
                    .font(.caption2)
                    .foregroundStyle(palette.textMuted)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? palette.sleepPrimary.opacity(0.16) : palette.bgElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? palette.sleepPrimary : palette.cardStroke, lineWidth: 1.2)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func overlapWarning(_ other: SleepSession) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warning)
            Text("Khung giờ đang trùng với giấc đã ghi lúc \(SleepFormatting.formatTime(other.inBedTime)) ngày \(SleepFormatting.formatShortDay(other.anchorDate)).")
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
                        .strokeBorder(palette.warning.opacity(0.36), lineWidth: 1)
                )
        )
    }

    private var fineTuneCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Xác nhận giờ ngủ & thức dậy", systemImage: "clock.arrow.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text(isValidRange ? SleepFormatting.formatDuration(previewSession.actualSleepSeconds(), compact: true) : "Sai mốc giờ")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(isValidRange ? palette.healthy : palette.gentleAlert)
            }

            DatePicker("Giờ tắt máy / bắt đầu ngủ", selection: $inBedTime, displayedComponents: [.date, .hourAndMinute])
                .environment(\.locale, SleepFormatting.vietnameseLocale)

            // Quick duration pills backward from wakeTime (super handy when estimating manually)
            VStack(alignment: .leading, spacing: 6) {
                Text("Đặt nhanh từ giờ dậy lùi về trước:")
                    .font(.caption2)
                    .foregroundStyle(palette.textMuted)
                HStack(spacing: 6) {
                    ForEach(quickDurationsHours, id: \.hours) { item in
                        Button {
                            selectedCandidateID = nil
                            inBedTime = wakeTime.addingTimeInterval(-item.hours * 3600.0)
                            Haptics.impact(.light)
                        } label: {
                            Text(item.label)
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(palette.bgElevated))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider().overlay(palette.cardStroke)

            HStack {
                DatePicker("Giờ thức dậy", selection: $wakeTime, displayedComponents: [.date, .hourAndMinute])
                    .environment(\.locale, SleepFormatting.vietnameseLocale)
            }

            Divider().overlay(palette.cardStroke)

            // Sleep Onset Latency defaults to 0m when passing out immediately
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Thời gian vào giấc (SOL)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text("Mặc định 0p vì tắt màn hình là ngủ luôn")
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }

                HStack(spacing: 8) {
                    ForEach(solOptions, id: \.self) { m in
                        let selected = onsetDelayMinutes == m
                        Button {
                            onsetDelayMinutes = m
                            Haptics.impact(.light)
                        } label: {
                            Text(m == 0 ? "0p (ngay)" : "+\(m)p")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(selected ? .white : palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(selected ? palette.sleepPrimary : palette.bgElevated))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Picker("Loại giấc", selection: $kind) {
                ForEach(SleepKind.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .nightCard()
    }

    private var feelingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cảm giác khi dậy & ghi chú (tùy chọn)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)

            HStack(spacing: 8) {
                ForEach(WakeFeeling.allCases) { item in
                    let selected = feeling == item
                    Button {
                        feeling = selected ? nil : item
                        Haptics.impact(.light)
                    } label: {
                        VStack(spacing: 3) {
                            Text(item.emoji).font(.title3)
                            Text(item.shortLabel)
                                .font(.caption2)
                                .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(selected ? palette.sleepPrimary.opacity(0.25) : palette.bgElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(selected ? palette.sleepPrimary : palette.cardStroke, lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField("VD: lướt điện thoại ngủ quên lúc khuya...", text: $note)
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.bgElevated))
        }
        .nightCard()
    }

    private var saveButton: some View {
        Button {
            if let sid = selectedCandidateID,
               let cand = viewModel.autoDetectedCandidates.first(where: { $0.id == sid }) {
                viewModel.acceptDetectedCandidate(
                    cand,
                    inBedTime: inBedTime,
                    wakeTime: wakeTime,
                    onsetDelayMinutes: onsetDelayMinutes,
                    wasoMinutes: wasoMinutes,
                    kind: kind,
                    feeling: feeling,
                    note: note
                )
            } else {
                viewModel.saveSession(previewSession)
            }
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                Text("Lưu giấc ngủ này")
                    .fontWeight(.bold)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.sleepGradient)
            )
        }
        .disabled(!isValidRange)
        .opacity(isValidRange ? 1.0 : 0.45)
        .buttonStyle(.plain)
    }

    private func applyFirstCandidateIfNeeded() {
        guard !didApplyInitialCandidate else { return }
        if let first = viewModel.unloggedDetectedCandidates.first {
            didApplyInitialCandidate = true
            applyCandidate(first)
        } else {
            didApplyInitialCandidate = true
            // Smart fallback using personal average duration or target sleep hours
            let metrics = SleepAnalytics.summaryMetrics(
                from: viewModel.sessions,
                lastDays: 7,
                targetSleepHours: viewModel.settings.targetSleepHours
            )
            let estHours = metrics.loggedDaysCount >= 2 ? metrics.averageDailyHours : viewModel.settings.targetSleepHours
            wakeTime = Date()
            inBedTime = wakeTime.addingTimeInterval(-estHours * 3600.0)
            onsetDelayMinutes = 0
        }
    }

    private func applyCandidate(_ cand: DetectedSleepCandidate) {
        selectedCandidateID = cand.id
        inBedTime = cand.inBedTime
        wakeTime = cand.wakeTime
        onsetDelayMinutes = cand.suggestedOnsetDelayMinutes
        wasoMinutes = cand.estimatedBriefWakeMinutes
        kind = cand.suggestedKind
    }
}
