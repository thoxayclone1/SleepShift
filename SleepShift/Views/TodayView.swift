import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    @Environment(\.sleepPalette) private var palette
    let onOpenAIPrompt: () -> Void

    @State private var showAddSheet = false
    @State private var showWindDownSheet = false
    @State private var showCycleSheet = false
    @State private var showAutoDetectSheet = false
    @State private var autoDetectPreselected: DetectedSleepCandidate?
    @State private var editingSession: SleepSession?
    @State private var showCancelActiveConfirm = false

    private let quickSOLOptions = [0, 10, 20, 25, 30]

    private var weekMetrics: SleepSummaryMetrics {
        SleepAnalytics.summaryMetrics(
            from: viewModel.sessions,
            lastDays: 7,
            targetSleepHours: viewModel.settings.targetSleepHours
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        headerBar

                        if let forgotten = viewModel.suggestedForgottenSleep {
                            forgottenSleepBanner(forgotten)
                        }

                        heroSleepCard

                        if let candidate = viewModel.recentCheckInCandidate {
                            postWakeCheckInCard(candidate)
                        }

                        if viewModel.activeSession == nil {
                            cycleQuickStrip
                        }

                        rollingTrendRow
                        aiShortcutBanner
                        recentSessionsSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showAddSheet) {
                SessionEditorSheet(
                    session: nil,
                    defaultSOL: viewModel.settings.defaultOnsetDelayMinutes,
                    onSave: { viewModel.saveSession($0) }
                )
            }
            .sheet(isPresented: $showWindDownSheet) {
                WindDownSheet()
            }
            .sheet(isPresented: $showCycleSheet) {
                SleepCycleSheet()
            }
            .sheet(isPresented: $showAutoDetectSheet) {
                AutoDetectSleepSheet(preselectedCandidate: autoDetectPreselected)
            }
            .sheet(item: $editingSession) { session in
                SessionEditorSheet(
                    session: session,
                    defaultSOL: viewModel.settings.defaultOnsetDelayMinutes,
                    onSave: { viewModel.saveSession($0) },
                    onDelete: { viewModel.deleteSession($0) }
                )
            }
            .confirmationDialog(
                "Hủy phiên ngủ đang chạy?",
                isPresented: $showCancelActiveConfirm,
                titleVisibility: .visible
            ) {
                Button("Hủy phiên ngủ", role: .destructive) {
                    viewModel.cancelActiveSleep()
                }
                Button("Giữ lại", role: .cancel) {}
            } message: {
                Text("Bạn có thể bấm Hoàn tác ngay sau đó nếu đổi ý.")
            }
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greetingText)
                    .font(.title2.bold())
                    .foregroundStyle(palette.textPrimary)
                Text(SleepFormatting.formatDayHeader(Date()))
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer()
            Button {
                showAddSheet = true
            } label: {
                Label("Ghi bù", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(palette.bgElevated)
                            .overlay(Capsule().strokeBorder(palette.cardStroke, lineWidth: 1))
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "Chào buổi sáng"
        case 11..<14: return "Chào buổi trưa"
        case 14..<18: return "Chào buổi chiều"
        case 18..<22: return "Chào buổi tối"
        default: return "Đêm đã khuya"
        }
    }

    private var heroSleepCard: some View {
        VStack(spacing: 16) {
            if let active = viewModel.activeSession {
                sleepingHeroContent(active)
            } else {
                awakeHeroContent
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(palette.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            viewModel.activeSession != nil
                                ? palette.wakePrimary.opacity(0.32)
                                : palette.sleepPrimary.opacity(0.30),
                            lineWidth: 1.2
                        )
                )
        )
    }

    private var awakeHeroContent: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let sol = viewModel.selectedOnsetDelayMinutes
            let estimatedOnset = context.date.addingTimeInterval(TimeInterval(sol * 60))

            VStack(spacing: 16) {
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(palette.healthy)
                            .frame(width: 8, height: 8)
                        Text("ĐANG THỨC")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(palette.textSecondary)
                    }

                    if let latest = viewModel.latestCompletedSession, let wake = latest.wakeTime {
                        Text("Dậy lúc \(SleepFormatting.formatTime(wake)) • Ngủ thực \(SleepFormatting.formatDuration(latest.actualSleepSeconds(), compact: true))")
                            .font(.caption)
                            .foregroundStyle(palette.textMuted)
                    } else {
                        Text("Bấm 1 lần ngay trước khi tắt điện thoại đi ngủ")
                            .font(.caption)
                            .foregroundStyle(palette.textMuted)
                    }
                }

                Button {
                    viewModel.startSleep()
                } label: {
                    ZStack {
                        Circle()
                            .fill(palette.sleepPrimary.opacity(0.15))
                            .frame(width: 186, height: 186)

                        Circle()
                            .fill(palette.sleepGradient)
                            .frame(width: 154, height: 154)
                            .shadow(color: palette.sleepPrimary.opacity(0.40), radius: 22, y: 10)

                        VStack(spacing: 6) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 36, weight: .semibold))
                            Text("Đi ngủ")
                                .font(.title3.bold())
                            Text(sol > 0 ? "\(SleepFormatting.formatTime(context.date)) (+\(sol)p)" : SleepFormatting.formatTime(context.date))
                                .font(.caption.monospacedDigit())
                                .opacity(0.90)
                        }
                        .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)

                // Clinical Sleep Onset Latency (SOL) quick selector
                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "hourglass")
                            .font(.caption2)
                            .foregroundStyle(palette.sleepPrimary)
                        Text(sol > 0
                             ? "Trừ \(sol)p vào giấc → dự kiến ngủ lúc \(SleepFormatting.formatTime(estimatedOnset))"
                             : "Tính vào giấc ngay lập tức (0p)")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }

                    HStack(spacing: 7) {
                        ForEach(quickSOLOptions, id: \.self) { mins in
                            let selected = sol == mins
                            Button {
                                viewModel.selectedOnsetDelayMinutes = mins
                                Haptics.impact(.light)
                            } label: {
                                Text(mins == 0 ? "0p" : "+\(mins)p")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(selected ? .white : palette.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule()
                                            .fill(selected ? palette.sleepPrimary : palette.bgElevated)
                                            .overlay(
                                                Capsule().strokeBorder(
                                                    selected ? palette.sleepPrimary : palette.cardStroke,
                                                    lineWidth: 1
                                                )
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(palette.cardStroke)

                // Genuine pre-sleep & forgotten-sleep companion actions (2x2 generous tap grid)
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        quickPillButton("Ngủ quên?", icon: "sparkle.magnifyingglass") {
                            autoDetectPreselected = nil
                            showAutoDetectSheet = true
                        }
                        quickPillButton("Ngủ trưa", icon: "cloud.moon.fill") {
                            viewModel.startSleep(kind: .nap)
                        }
                    }
                    HStack(spacing: 8) {
                        quickPillButton("Thở 4-7-8", icon: "wind") {
                            showWindDownSheet = true
                        }
                        quickPillButton("Chu kỳ 90p", icon: "alarm") {
                            showCycleSheet = true
                        }
                    }
                }
            }
        }
    }

    private func sleepingHeroContent(_ active: SleepSession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let fallingAsleep = active.isFallingAsleep(at: now)
            let remainingToOnset = max(0, active.estimatedSleepOnset.timeIntervalSince(now))
            let actualSleep = active.actualSleepSeconds(referenceDate: now)

            VStack(spacing: 16) {
                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(fallingAsleep ? palette.napAccent : palette.sleepSecondary)
                            .frame(width: 8, height: 8)
                        Text(fallingAsleep
                             ? "ĐANG THẢ LỎNG VÀO GIẤC"
                             : (active.kind == .nap ? "ĐANG NGỦ PHỤ" : "ĐANG NGỦ"))
                            .font(.caption.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(fallingAsleep ? palette.napAccent : palette.sleepSecondary)
                    }

                    if fallingAsleep {
                        Text("-\(formatShortCountdown(remainingToOnset))")
                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(palette.textPrimary)
                        Text("Lên giường \(SleepFormatting.formatTime(active.inBedTime)) • Dự kiến vào giấc ~\(SleepFormatting.formatTime(active.estimatedSleepOnset)) (+\(active.onsetDelayMinutes)p)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    } else {
                        Text(formatStopwatch(actualSleep))
                            .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(palette.textPrimary)

                        let wasoNote = active.awakeDuringNightMinutes > 0 ? " • Tỉnh đêm \(active.awakeDuringNightMinutes)p" : ""
                        Text("Lên giường \(SleepFormatting.formatTime(active.inBedTime)) → Vào giấc ~\(SleepFormatting.formatTime(active.estimatedSleepOnset))\(wasoNote)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                }

                Button {
                    viewModel.wakeUp()
                } label: {
                    ZStack {
                        Circle()
                            .fill(palette.wakePrimary.opacity(0.16))
                            .frame(width: 186, height: 186)

                        Circle()
                            .fill(palette.wakeGradient)
                            .frame(width: 154, height: 154)
                            .shadow(color: palette.wakePrimary.opacity(0.40), radius: 22, y: 10)

                        VStack(spacing: 6) {
                            Image(systemName: "sun.horizon.fill")
                                .font(.system(size: 36, weight: .semibold))
                            Text("Đã dậy")
                                .font(.title3.bold())
                            Text(SleepFormatting.formatTime(now))
                                .font(.caption.monospacedDigit())
                                .opacity(0.88)
                        }
                        .foregroundStyle(palette.wakeButtonText)
                    }
                }
                .buttonStyle(.plain)

                // Contextual, meaningful in-sleep actions
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        if fallingAsleep {
                            quickPillButton("+10p vào giấc", icon: "plus.circle") {
                                viewModel.adjustActiveOnsetDelay(byMinutes: 10)
                            }
                            quickPillButton("Thở 4-7-8", icon: "wind") {
                                showWindDownSheet = true
                            }
                        } else {
                            quickPillButton("+15p tỉnh đêm", icon: "eye") {
                                viewModel.addActiveWASO(minutes: 15)
                            }
                        }
                        quickPillButton("Ẩn giờ đêm", icon: "eye.slash") {
                            Haptics.softTap()
                            viewModel.isNightShieldActive = true
                        }
                    }

                    HStack(spacing: 14) {
                        Button {
                            editingSession = active
                        } label: {
                            Label("Chỉnh giờ / SOL", systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.textMuted)
                        }
                        .buttonStyle(.plain)

                        Text("•").foregroundStyle(palette.textMuted)

                        Button {
                            showCancelActiveConfirm = true
                        } label: {
                            Label("Hủy phiên", systemImage: "xmark")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func forgottenSleepBanner(_ cand: DetectedSleepCandidate) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                HStack(spacing: 8) {
                    Image(systemName: cand.source.iconName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.wakePrimary)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.wakePrimary.opacity(0.16))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Phát hiện bạn vừa ngủ quên?")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                        Text(cand.source.shortBadge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(cand.source.priority >= 2 ? palette.healthy : palette.warning)
                    }
                }

                Spacer()

                Button {
                    withAnimation {
                        viewModel.dismissDetectedCandidate(cand)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(palette.textMuted)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .firstTextBaseline) {
                Text("\(SleepFormatting.formatTime(cand.inBedTime)) → \(SleepFormatting.formatTime(cand.wakeTime))")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(SleepFormatting.formatDuration(cand.durationSeconds, compact: true)) • SOL 0p")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.sleepPrimary)
            }

            Text(cand.detailSummary)
                .font(.caption2)
                .foregroundStyle(palette.textSecondary)

            HStack(spacing: 10) {
                Button {
                    viewModel.acceptDetectedCandidate(cand)
                } label: {
                    Label("Lưu ngay", systemImage: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.sleepGradient)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    autoDetectPreselected = cand
                    showAutoDetectSheet = true
                } label: {
                    Text("Chỉnh giờ")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.bgElevated)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.cardStroke, lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(palette.wakePrimary.opacity(0.38), lineWidth: 1.2)
                )
        )
    }

    private var cycleQuickStrip: some View {
        let sol = viewModel.selectedOnsetDelayMinutes
        let options = SleepAnalytics.suggestedWakeOptions(from: Date(), onsetDelayMinutes: sol)
        let rec = options.first(where: { $0.isRecommended }) ?? options.first

        return Button {
            showCycleSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "alarm.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.wakePrimary)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.wakePrimary.opacity(0.15)))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Nếu lên giường bây giờ (+\(sol)p vào giấc)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                    if let rec {
                        Text("Dậy cuối 5 chu kỳ (7g30): \(SleepFormatting.formatTime(rec.wakeTime))")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.textPrimary)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(palette.textMuted)
            }
            .nightCard(cornerRadius: 16, padding: 12)
        }
        .buttonStyle(.plain)
    }

    /// CBT-I Subjective-First Post-Wake Check-in Card (with SOL & WASO refinement + anti-orthosomnia tone).
    private func postWakeCheckInCard(_ session: SleepSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sáng nay bạn cảm thấy thế nào?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Cảm nhận của cơ thể luôn quan trọng hơn con số")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                }
                Spacer()
                Button {
                    withAnimation {
                        viewModel.dismissedCheckInSessionID = session.id
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(palette.textMuted)
                        .padding(6)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                ForEach(WakeFeeling.allCases) { feeling in
                    Button {
                        viewModel.updateQuickCheckIn(for: session, feeling: feeling)
                    } label: {
                        VStack(spacing: 3) {
                            Text(feeling.emoji)
                                .font(.title3)
                            Text(feeling.shortLabel)
                                .font(.caption2)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.bgElevated)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Tối qua vào giấc thực tế mất khoảng:")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(palette.textSecondary)
                HStack(spacing: 6) {
                    solConfirmChip(session: session, label: "Nhanh 10p", minutes: 10)
                    solConfirmChip(session: session, label: "Vừa 20p", minutes: 20)
                    solConfirmChip(session: session, label: "Lâu 35p", minutes: 35)
                    solConfirmChip(session: session, label: "Trằn trọc 60p", minutes: 60)
                }
            }

            if session.kind == .main && session.durationHours < 6.0 {
                Text("Một đêm ngủ ngắn là bình thường — áp lực ngủ tự nhiên tối nay sẽ giúp cơ thể ngủ sâu bù lại.")
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(palette.sleepPrimary.opacity(0.10))
                    )
            }

            HStack {
                Button {
                    let toggled: SleepKind = session.kind == .main ? .nap : .main
                    viewModel.updateQuickCheckIn(for: session, kind: toggled)
                } label: {
                    Label("\(session.kind.title) (đổi)", systemImage: session.kind.iconName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.napAccent)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Tỉnh giữa đêm / Ghi chú") {
                    editingSession = session
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.sleepPrimary)
            }
        }
        .nightCard(cornerRadius: 20, padding: 14)
    }

    private func solConfirmChip(session: SleepSession, label: String, minutes: Int) -> some View {
        let isSelected = abs(session.onsetDelayMinutes - minutes) <= 3
        return Button {
            viewModel.updateQuickCheckIn(for: session, onsetDelayMinutes: minutes)
        } label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? .white : palette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isSelected ? palette.sleepPrimary : palette.bgElevated)
                )
        }
        .buttonStyle(.plain)
    }

    /// Anti-orthosomnia rolling 7-day trend summary (never harsh single-night grades).
    private var rollingTrendRow: some View {
        HStack(spacing: 10) {
            summaryTile(
                title: "TB 7 ngày (TST)",
                value: weekMetrics.loggedDaysCount > 0
                    ? SleepFormatting.formatHours(weekMetrics.averageDailyHours, compact: true)
                    : "--",
                subtitle: weekMetrics.averageSleepOnsetMinutes.map {
                    "Vào giấc ~\(SleepFormatting.formatMinutesOfDay($0))"
                } ?? "Mục tiêu \(SleepFormatting.formatHours(viewModel.settings.targetSleepHours, compact: true))",
                accent: palette.sleepPrimary
            )

            summaryTile(
                title: "Hiệu suất (SE)",
                value: weekMetrics.averageSleepEfficiency.map { "\(Int($0.rounded()))%" } ?? "--",
                subtitle: weekMetrics.averageOnsetLatencyMinutes.map { "SOL TB \($0)p" } ?? "Chuẩn ≥ 85%",
                accent: (weekMetrics.averageSleepEfficiency ?? 90) >= 85 ? palette.healthy : palette.warning
            )

            let debt = weekMetrics.totalSleepDebtHours
            let debtText: String = {
                guard weekMetrics.loggedDaysCount > 0 else { return "--" }
                if debt > 0.25 { return "-\(SleepFormatting.formatHours(debt, compact: true))" }
                if debt < -0.25 { return "+\(SleepFormatting.formatHours(abs(debt), compact: true))" }
                return "Cân bằng"
            }()

            summaryTile(
                title: "Quỹ ngủ 7n",
                value: debtText,
                subtitle: "\(weekMetrics.loggedDaysCount)/7 ngày ghi",
                accent: debt > 3.0 ? palette.gentleAlert : (debt > 0.75 ? palette.warning : palette.healthy)
            )
        }
    }

    private func summaryTile(title: String, value: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(palette.textMuted)
                .lineLimit(1)
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .nightCard(cornerRadius: 16, padding: 12)
    }

    private var aiShortcutBanner: some View {
        Button {
            Haptics.impact(.light)
            onOpenAIPrompt()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.sleepGradient)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Đổi lịch làm việc hoặc kiểm tra sức khỏe?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Xuất nhật ký chuẩn khoa học (TST, SOL, SE%, CBTmin) 1 chạm gửi AI")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(palette.textMuted)
            }
            .nightCard(cornerRadius: 18, padding: 14)
        }
        .buttonStyle(.plain)
    }

    private var recentSessionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Gần đây")
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("Chạm để sửa")
                    .font(.caption)
                    .foregroundStyle(palette.textMuted)
            }

            let recent = Array(viewModel.completedSessions.prefix(5))
            if recent.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.title2)
                        .foregroundStyle(palette.textMuted)
                    Text("Chưa có giấc ngủ nào được ghi")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                    Text("Bấm Đi ngủ ngay trước khi tắt máy — app sẽ tự cộng thời gian vào giấc cho bạn.")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .nightCard()
            } else {
                VStack(spacing: 10) {
                    ForEach(recent) { session in
                        SleepSessionRow(session: session) {
                            editingSession = session
                        }
                    }
                }
            }
        }
    }

    private func quickPillButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2)
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 9)
            .background(
                Capsule()
                    .fill(palette.bgElevated)
                    .overlay(Capsule().strokeBorder(palette.cardStroke, lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
    }

    private func formatStopwatch(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    private func formatShortCountdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}

struct SleepSessionRow: View {
    @Environment(\.sleepPalette) private var palette
    let session: SleepSession
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: session.kind.iconName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(session.kind == .main ? palette.sleepPrimary : palette.napAccent)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill((session.kind == .main ? palette.sleepPrimary : palette.napAccent).opacity(0.16))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(SleepFormatting.formatFullDate(session.anchorDate))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                        if session.kind == .nap {
                            Text("Ngủ phụ")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.napAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(palette.napAccent.opacity(0.16)))
                        }
                        if let feeling = session.feeling {
                            Text(feeling.emoji)
                                .font(.caption)
                        }
                    }

                    HStack(spacing: 5) {
                        Text("\(SleepFormatting.formatTime(session.inBedTime)) (+\(session.onsetDelayMinutes)p) → \(session.wakeTime.map(SleepFormatting.formatTime) ?? "Đang ngủ")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }

                    if !session.note.isEmpty || session.awakeDuringNightMinutes > 0 {
                        HStack(spacing: 5) {
                            if session.awakeDuringNightMinutes > 0 {
                                Text("Tỉnh đêm \(session.awakeDuringNightMinutes)p")
                                    .font(.caption2)
                                    .foregroundStyle(palette.warning)
                            }
                            if !session.note.isEmpty {
                                Text(session.awakeDuringNightMinutes > 0 ? "• \(session.note)" : session.note)
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(SleepFormatting.formatDuration(session.actualSleepSeconds(), compact: true))
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(durationColor(for: session))
                    if let se = session.sleepEfficiencyPercent() {
                        Text("SE \(Int(se.rounded()))%")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.textMuted)
                    }
                }
            }
            .nightCard(cornerRadius: 16, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func durationColor(for session: SleepSession) -> Color {
        if session.kind == .nap {
            return palette.napAccent
        }
        let hours = session.durationHours
        if hours >= 7.0 { return palette.healthy }
        if hours >= 5.5 { return palette.warning }
        return palette.gentleAlert
    }
}
