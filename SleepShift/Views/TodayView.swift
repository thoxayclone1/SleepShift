import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    let onOpenAIPrompt: () -> Void

    @State private var showAddSheet = false
    @State private var editingSession: SleepSession?
    @State private var showCancelActiveConfirm = false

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
                SleepTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        headerBar
                        heroSleepCard

                        if let candidate = viewModel.recentCheckInCandidate {
                            postWakeCheckInCard(candidate)
                        }

                        quickSummaryRow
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
                    onSave: { viewModel.saveSession($0) }
                )
            }
            .sheet(item: $editingSession) { session in
                SessionEditorSheet(
                    session: session,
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
                Text("Dùng khi bạn lỡ bấm nhầm nút Đi ngủ.")
            }
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greetingText)
                    .font(.title2.bold())
                    .foregroundStyle(SleepTheme.textPrimary)
                Text(SleepFormatting.formatDayHeader(Date()))
                    .font(.subheadline)
                    .foregroundStyle(SleepTheme.textSecondary)
            }
            Spacer()
            Button {
                showAddSheet = true
            } label: {
                Label("Ghi bù", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(SleepTheme.bgElevated)
                            .overlay(Capsule().strokeBorder(SleepTheme.cardStroke, lineWidth: 1))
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
        VStack(spacing: 18) {
            if let active = viewModel.activeSession {
                sleepingHeroContent(active)
            } else {
                awakeHeroContent
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 18)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(SleepTheme.bgSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            viewModel.activeSession != nil
                                ? SleepTheme.wakeAmber.opacity(0.35)
                                : SleepTheme.sleepIndigo.opacity(0.32),
                            lineWidth: 1.2
                        )
                )
        )
    }

    private var awakeHeroContent: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(SleepTheme.healthyGreen)
                        .frame(width: 8, height: 8)
                    Text("ĐANG THỨC")
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(SleepTheme.textSecondary)
                }

                if let latest = viewModel.latestCompletedSession, let end = latest.endTime {
                    Text("Dậy lúc \(SleepFormatting.formatTime(end)) • Ngủ \(SleepFormatting.formatDuration(latest.durationSeconds, compact: true))")
                        .font(.subheadline)
                        .foregroundStyle(SleepTheme.textMuted)
                } else {
                    Text("Chạm 1 lần khi lên giường đi ngủ")
                        .font(.subheadline)
                        .foregroundStyle(SleepTheme.textMuted)
                }
            }

            Button {
                viewModel.startSleep()
            } label: {
                ZStack {
                    Circle()
                        .fill(SleepTheme.sleepIndigo.opacity(0.16))
                        .frame(width: 190, height: 190)

                    Circle()
                        .fill(SleepTheme.sleepGradient)
                        .frame(width: 158, height: 158)
                        .shadow(color: SleepTheme.sleepIndigo.opacity(0.45), radius: 22, y: 10)

                    VStack(spacing: 8) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 38, weight: .semibold))
                        Text("Đi ngủ")
                            .font(.title3.bold())
                        Text(SleepFormatting.formatTime(Date()))
                            .font(.caption.monospacedDigit())
                            .opacity(0.88)
                    }
                    .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                quickPillButton("Từ 15p trước", icon: "clock.arrow.circlepath") {
                    viewModel.startSleep(minutesAgo: 15)
                }
                quickPillButton("Từ 30p trước", icon: "clock.arrow.circlepath") {
                    viewModel.startSleep(minutesAgo: 30)
                }
                quickPillButton("Ngủ trưa", icon: "cloud.moon.fill") {
                    viewModel.startSleep(minutesAgo: 0, kind: .nap)
                }
            }
        }
    }

    private func sleepingHeroContent(_ active: SleepSession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = active.duration(referenceDate: context.date)
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(SleepTheme.sleepViolet)
                            .frame(width: 8, height: 8)
                        Text(active.kind == .nap ? "ĐANG NGỦ PHỤ" : "ĐANG NGỦ")
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(SleepTheme.sleepViolet)
                    }

                    Text(formatStopwatch(elapsed))
                        .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(SleepTheme.textPrimary)

                    Text("Bắt đầu lúc \(SleepFormatting.formatTime(active.startTime)) • \(SleepFormatting.formatFullDate(active.startTime))")
                        .font(.subheadline)
                        .foregroundStyle(SleepTheme.textSecondary)
                }

                Button {
                    viewModel.wakeUp()
                } label: {
                    ZStack {
                        Circle()
                            .fill(SleepTheme.wakeAmber.opacity(0.18))
                            .frame(width: 190, height: 190)

                        Circle()
                            .fill(SleepTheme.wakeGradient)
                            .frame(width: 158, height: 158)
                            .shadow(color: SleepTheme.wakeAmber.opacity(0.45), radius: 22, y: 10)

                        VStack(spacing: 8) {
                            Image(systemName: "sun.horizon.fill")
                                .font(.system(size: 38, weight: .semibold))
                            Text("Đã dậy")
                                .font(.title3.bold())
                            Text(SleepFormatting.formatTime(context.date))
                                .font(.caption.monospacedDigit())
                                .opacity(0.9)
                        }
                        .foregroundStyle(Color(red: 0.12, green: 0.08, blue: 0.02))
                    }
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    quickPillButton("-15p", icon: "gobackward.15") {
                        viewModel.adjustActiveStart(byMinutes: -15)
                    }
                    quickPillButton("-30p", icon: "gobackward.30") {
                        viewModel.adjustActiveStart(byMinutes: -30)
                    }
                    quickPillButton("Đổi giờ", icon: "slider.horizontal.3") {
                        editingSession = active
                    }
                    quickPillButton("Hủy", icon: "xmark") {
                        showCancelActiveConfirm = true
                    }
                }
            }
        }
    }

    private func postWakeCheckInCard(_ session: SleepSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vừa thức dậy thế nào?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.textPrimary)
                    Text("Chạm nhanh (không bắt buộc) để AI đánh giá sức khỏe chuẩn hơn")
                        .font(.caption)
                        .foregroundStyle(SleepTheme.textMuted)
                }
                Spacer()
                Button {
                    withAnimation {
                        viewModel.dismissedCheckInSessionID = session.id
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(SleepTheme.textMuted)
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
                                .foregroundStyle(SleepTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(SleepTheme.bgElevated)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Button {
                    let toggled: SleepKind = session.kind == .main ? .nap : .main
                    viewModel.updateQuickCheckIn(for: session, feeling: nil, kind: toggled)
                } label: {
                    Label(
                        "Đang là: \(session.kind.title) (chạm đổi)",
                        systemImage: session.kind.iconName
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(SleepTheme.napCyan)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Sửa giờ / Ghi chú") {
                    editingSession = session
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(SleepTheme.sleepIndigo)
            }
        }
        .nightCard(cornerRadius: 20, padding: 14)
    }

    private var quickSummaryRow: some View {
        HStack(spacing: 10) {
            summaryTile(
                title: "Giấc gần nhất",
                value: viewModel.latestCompletedSession.map {
                    SleepFormatting.formatDuration($0.durationSeconds, compact: true)
                } ?? "--",
                subtitle: viewModel.latestCompletedSession.map {
                    "\(SleepFormatting.formatTime($0.startTime)) → \($0.endTime.map(SleepFormatting.formatTime) ?? "--")"
                } ?? "Chưa có",
                accent: SleepTheme.sleepIndigo
            )

            summaryTile(
                title: "TB 7 ngày",
                value: weekMetrics.loggedDaysCount > 0
                    ? SleepFormatting.formatHours(weekMetrics.averageDailyHours, compact: true)
                    : "--",
                subtitle: weekMetrics.averageBedtimeMinutes.map {
                    "Ngủ TB \(SleepFormatting.formatMinutesOfDay($0))"
                } ?? "Mục tiêu \(SleepFormatting.formatHours(viewModel.settings.targetSleepHours, compact: true))",
                accent: SleepTheme.healthyGreen
            )

            let debt = weekMetrics.totalSleepDebtHours
            let debtText: String = {
                guard weekMetrics.loggedDaysCount > 0 else { return "--" }
                if debt > 0.25 { return "-\(SleepFormatting.formatHours(debt, compact: true))" }
                if debt < -0.25 { return "+\(SleepFormatting.formatHours(abs(debt), compact: true))" }
                return "Đủ"
            }()

            summaryTile(
                title: "Nợ ngủ 7 ngày",
                value: debtText,
                subtitle: weekMetrics.loggedDaysCount > 0
                    ? "\(weekMetrics.loggedDaysCount)/7 ngày ghi"
                    : "Chưa đủ dữ liệu",
                accent: debt > 2.0 ? SleepTheme.alertRose : (debt > 0.5 ? SleepTheme.warningYellow : SleepTheme.healthyGreen)
            )
        }
    }

    private func summaryTile(title: String, value: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(SleepTheme.textMuted)
                .lineLimit(1)
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(SleepTheme.textSecondary)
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
                            .fill(SleepTheme.sleepGradient)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Sắp đổi lịch làm việc?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.textPrimary)
                    Text("Xuất prompt 7 ngày gần nhất để AI xếp lịch ngủ lại từng ngày")
                        .font(.caption)
                        .foregroundStyle(SleepTheme.textSecondary)
                        .lineLimit(2)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SleepTheme.textMuted)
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
                    .foregroundStyle(SleepTheme.textPrimary)
                Spacer()
                Text("Chạm để sửa")
                    .font(.caption)
                    .foregroundStyle(SleepTheme.textMuted)
            }

            let recent = Array(viewModel.completedSessions.prefix(5))
            if recent.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.title2)
                        .foregroundStyle(SleepTheme.textMuted)
                    Text("Chưa có giấc ngủ nào được ghi")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(SleepTheme.textSecondary)
                    Text("Bấm nút Đi ngủ ở trên, thêm Widget ngoài màn hình chính/khóa, hoặc bấm Ghi bù để nhập lịch sử các hôm trước.")
                        .font(.caption)
                        .foregroundStyle(SleepTheme.textMuted)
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
            .foregroundStyle(SleepTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(SleepTheme.bgElevated)
                    .overlay(Capsule().strokeBorder(SleepTheme.cardStroke, lineWidth: 1))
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
}

struct SleepSessionRow: View {
    let session: SleepSession
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: session.kind.iconName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(session.kind == .main ? SleepTheme.sleepIndigo : SleepTheme.napCyan)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill((session.kind == .main ? SleepTheme.sleepIndigo : SleepTheme.napCyan).opacity(0.16))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(SleepFormatting.formatFullDate(session.anchorDate))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SleepTheme.textPrimary)
                        if session.kind == .nap {
                            Text("Ngủ phụ")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(SleepTheme.napCyan)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(SleepTheme.napCyan.opacity(0.16)))
                        }
                        if let feeling = session.feeling {
                            Text(feeling.emoji)
                                .font(.caption)
                        }
                    }

                    HStack(spacing: 5) {
                        Text("\(SleepFormatting.formatTime(session.startTime)) → \(session.endTime.map(SleepFormatting.formatTime) ?? "Đang ngủ")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(SleepTheme.textSecondary)
                        if !session.note.isEmpty {
                            Text("• \(session.note)")
                                .font(.caption)
                                .foregroundStyle(SleepTheme.textMuted)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer()

                Text(SleepFormatting.formatDuration(session.durationSeconds, compact: true))
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(durationColor(for: session))
            }
            .nightCard(cornerRadius: 16, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func durationColor(for session: SleepSession) -> Color {
        if session.kind == .nap {
            return SleepTheme.napCyan
        }
        let hours = session.durationHours
        if hours >= 7.0 { return SleepTheme.healthyGreen }
        if hours >= 5.5 { return SleepTheme.warningYellow }
        return SleepTheme.alertRose
    }
}
