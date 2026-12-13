import SwiftUI

enum BreathingPattern: String, CaseIterable, Identifiable {
    case fourSevenEight
    case coherent
    case box

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fourSevenEight: return "4-7-8"
        case .coherent: return "Êm 5.5s"
        case .box: return "Hộp 4-4"
        }
    }

    var subtitle: String {
        switch self {
        case .fourSevenEight: return "Hạ nhịp tim, kích hoạt thần kinh phó giao cảm trước ngủ"
        case .coherent: return "Hít 5.5s • Thở 5.5s — tối ưu biến thiên nhịp tim (HRV)"
        case .box: return "Hít 4s • Giữ 4s • Thở 4s • Nghỉ 4s — làm dịu đầu óc căng thẳng"
        }
    }

    struct Phase {
        let label: String
        let seconds: Double
        let targetScale: CGFloat
    }

    var phases: [Phase] {
        switch self {
        case .fourSevenEight:
            return [
                Phase(label: "Hít vào nhẹ", seconds: 4.0, targetScale: 1.0),
                Phase(label: "Giữ nhẹ", seconds: 7.0, targetScale: 1.0),
                Phase(label: "Thở ra chậm", seconds: 8.0, targetScale: 0.42)
            ]
        case .coherent:
            return [
                Phase(label: "Hít vào chậm", seconds: 5.5, targetScale: 1.0),
                Phase(label: "Thở ra êm", seconds: 5.5, targetScale: 0.42)
            ]
        case .box:
            return [
                Phase(label: "Hít vào", seconds: 4.0, targetScale: 1.0),
                Phase(label: "Giữ", seconds: 4.0, targetScale: 1.0),
                Phase(label: "Thở ra", seconds: 4.0, targetScale: 0.42),
                Phase(label: "Thả lỏng", seconds: 4.0, targetScale: 0.42)
            ]
        }
    }
}

struct WindDownSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sleepPalette) private var palette
    @EnvironmentObject private var viewModel: SleepViewModel

    @State private var pattern: BreathingPattern = .fourSevenEight
    @State private var isBreathing = false
    @State private var phaseIndex = 0
    @State private var orbScale: CGFloat = 0.48
    @State private var completedCycles = 0
    @State private var hapticsEnabled = true
    @State private var phaseTask: Task<Void, Never>?

    @State private var brainDumpText: String = ""
    @State private var showCBTITip = false

    private var currentPhaseLabel: String {
        guard isBreathing else { return "Chạm để bắt đầu" }
        let phases = pattern.phases
        return phases[phaseIndex % phases.count].label
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        breathingCard
                        brainDumpCard
                        cbtiCard

                        if viewModel.activeSession == nil {
                            Button {
                                stopBreathing()
                                viewModel.startSleep()
                                dismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "moon.stars.fill")
                                    Text("Xong rồi — Lên giường ngủ (+\(viewModel.selectedOnsetDelayMinutes)p)")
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
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Thư giãn trước ngủ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        stopBreathing()
                        dismiss()
                    }
                    .foregroundStyle(palette.textSecondary)
                }
            }
            .onAppear {
                brainDumpText = viewModel.settings.pendingBrainDump
            }
            .onDisappear {
                stopBreathing()
            }
        }
        .preferredColorScheme(.dark)
    }

    private var breathingCard: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Nhịp thở hạ căng thẳng", systemImage: "wind")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Button {
                    hapticsEnabled.toggle()
                    if hapticsEnabled { Haptics.softTap() }
                } label: {
                    Label(hapticsEnabled ? "Rung dẫn nhịp" : "Tắt rung", systemImage: hapticsEnabled ? "iphone.radiowaves.left.and.right" : "iphone.slash")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(hapticsEnabled ? palette.sleepPrimary : palette.textMuted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(palette.bgElevated))
                }
                .buttonStyle(.plain)
            }

            Picker("Kiểu thở", selection: $pattern) {
                ForEach(BreathingPattern.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: pattern) { _, _ in
                if isBreathing {
                    stopBreathing()
                    startBreathing()
                }
            }

            Text(pattern.subtitle)
                .font(.caption)
                .foregroundStyle(palette.textMuted)
                .multilineTextAlignment(.center)

            Button {
                if isBreathing {
                    stopBreathing()
                } else {
                    startBreathing()
                }
            } label: {
                ZStack {
                    Circle()
                        .stroke(palette.sleepPrimary.opacity(0.18), lineWidth: 1.5)
                        .frame(width: 176, height: 176)

                    Circle()
                        .fill(palette.sleepGradient)
                        .opacity(0.28)
                        .frame(width: 170, height: 170)
                        .scaleEffect(orbScale)

                    Circle()
                        .fill(palette.sleepGradient)
                        .opacity(0.72)
                        .frame(width: 112, height: 112)
                        .scaleEffect(orbScale)

                    VStack(spacing: 4) {
                        Text(currentPhaseLabel)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(palette.textPrimary)
                        if isBreathing {
                            Text("Chu kỳ \(completedCycles + 1) • Chạm để dừng")
                                .font(.caption2)
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            Text("Có thể nhắm mắt thở theo nhịp rung")
                                .font(.caption2)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
                .frame(height: 186)
            }
            .buttonStyle(.plain)
        }
        .nightCard()
    }

    private var brainDumpCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Xả suy nghĩ trước khi ngủ", systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if !brainDumpText.isEmpty {
                    Button("Xóa") {
                        brainDumpText = ""
                        viewModel.updateSettings { $0.pendingBrainDump = "" }
                    }
                    .font(.caption)
                    .foregroundStyle(palette.textMuted)
                }
            }

            Text("Nghiên cứu tâm lý giấc ngủ cho thấy viết nhanh 1–2 việc ngày mai trước khi tắt máy giúp não ngừng lặp suy nghĩ và vào giấc nhanh hơn.")
                .font(.caption)
                .foregroundStyle(palette.textMuted)

            TextField(
                "VD: Sáng mai gửi báo cáo 9h, mua thuốc cảm...",
                text: $brainDumpText,
                axis: .vertical
            )
            .lineLimit(2...4)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.bgElevated)
            )
            .onChange(of: brainDumpText) { _, newValue in
                viewModel.updateSettings { $0.pendingBrainDump = newValue }
            }
        }
        .nightCard()
    }

    private var cbtiCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showCBTITip.toggle()
                }
            } label: {
                HStack {
                    Label("Nguyên tắc 20 phút khi trằn trọc (CBT-I)", systemImage: "brain.head.profile")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Image(systemName: showCBTITip ? "chevron.up" : "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(palette.textMuted)
                }
            }
            .buttonStyle(.plain)

            if showCBTITip {
                VStack(alignment: .leading, spacing: 8) {
                    Text("• Đừng nhìn đồng hồ liên tục — việc đếm còn mấy tiếng nữa phải dậy sẽ tăng cortisol và làm khó ngủ hơn.")
                    Text("• Nếu nằm quá ~20–25 phút mà vẫn tỉnh táo, hãy rời giường ra ánh sáng dịu, đọc vài trang sách nhẹ, chỉ quay lại khi mí mắt thực sự nặng.")
                    Text("• Một đêm ngủ ít là chuyện bình thường của cơ thể; áp lực ngủ tự nhiên (sleep drive) đêm sau sẽ giúp bạn ngủ sâu bù lại.")
                }
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .padding(.top, 2)
            }
        }
        .nightCard()
    }

    private func startBreathing() {
        phaseTask?.cancel()
        isBreathing = true
        phaseIndex = 0
        completedCycles = 0

        let activePattern = pattern
        phaseTask = Task {
            let phases = activePattern.phases
            var idx = 0
            while !Task.isCancelled {
                let phase = phases[idx % phases.count]
                await MainActor.run {
                    phaseIndex = idx % phases.count
                    if hapticsEnabled {
                        Haptics.softTap()
                    }
                    withAnimation(.easeInOut(duration: phase.seconds)) {
                        orbScale = phase.targetScale
                    }
                }
                let nanos = UInt64(phase.seconds * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                if Task.isCancelled { break }
                idx += 1
                if idx % phases.count == 0 {
                    await MainActor.run {
                        completedCycles += 1
                    }
                }
            }
        }
    }

    private func stopBreathing() {
        phaseTask?.cancel()
        phaseTask = nil
        isBreathing = false
        withAnimation(.easeOut(duration: 0.4)) {
            orbScale = 0.48
        }
    }
}
