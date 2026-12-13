# Nhịp Ngủ (SleepShift v2.0) — iOS 17 / TrollStore

Ứng dụng nhật ký giấc ngủ & nhịp sinh học chuẩn khoa học (**Consensus Sleep Diary + CBT-I + Chronobiology**) cho **iPhone iOS 17.0 (TrollStore)**, tối ưu giao diện phòng tối bảo vệ melatonin và xuất Prompt 1 chạm gửi AI.

## Điểm nổi bật chuẩn Khoa học • Tâm lý • Thiết kế • Kỹ thuật

### 1. Ghi nhận đúng thực tế — Chuẩn Consensus Sleep Diary (Carney et al., 2012)
- **Thời gian vào giấc (SOL — Sleep Onset Latency):** Bấm **Đi ngủ** ngay trước khi tắt điện thoại, ứng dụng tự cộng thời gian vào giấc (mặc định `+20p`, chọn nhanh 1 chạm `0p / +10p / +20p / +25p / +30p`) để tính đúng thời điểm vào giấc thực tế thay vì phải tự nhẩm cộng tay.
- **Tỉnh giấc giữa đêm (WASO)** (tùy chọn, mặc định `0p` để không rườm rà) và tự tính đủ 5 chỉ số chuẩn lâm sàng: **TIB** (Thời gian trên giường), **SOL** (Vào giấc), **WASO** (Tỉnh đêm), **TST** (Thời lượng ngủ thực) và **SE%** (Hiệu suất giấc ngủ = TST/TIB).
- **Hỗ trợ nhiều giấc trong ngày** (giấc chính, ngủ trưa/ngủ phụ, trực ca đêm qua 0h).

### 2. Đồng hồ sinh học & Chu kỳ ngủ 90 phút
- **Tính giờ báo thức & giờ lên giường theo chu kỳ 90p** (đã tự động tính kèm thời gian vào giấc SOL).
- **Mốc nhịp sinh học hằng ngày:** Khung đón ánh sáng tự nhiên sau khi dậy, mốc nên ngừng Caffeine (~9 tiếng trước vào giấc), mốc giảm ánh sáng xanh và giờ tắt máy lên giường.
- **Chỉ số Chronobiology chuyên sâu:** Trung bình tròn (Circular Mean) giờ ngủ/dậy, **Điểm giữa giấc ngủ ($MS$)**, ước tính **đáy thân nhiệt sinh học ($CBT_{min}$)** và **Social Jetlag ($SJL$)** (độ lệch nhịp cuối tuần so với ngày thường).

### 3. Tâm lý học CBT-I & Chống lo âu giấc ngủ (Anti-Orthosomnia)
- Không chấm điểm phán xét màu đỏ gây căng thẳng cho 1 đêm riêng lẻ — tập trung vào xu hướng 7 / 14 / 30 ngày với ngôn ngữ điềm tĩnh, nhân văn.
- **Chế độ Đêm ẩn đồng hồ (Clock-Free Night Shield):** Màn hình đen thuần OLED không hiện số giờ chạy, tránh thói quen nhìn đồng hồ giữa đêm gây khó ngủ lại.
- **Thư giãn trước ngủ (`Thở 4-7-8` / `Êm 5.5s HRV` / `Hộp 4-4`):** Rung nhẹ dẫn nhịp để bạn có thể **nhắm mắt thở theo nhịp rung**, kèm khung **Xả suy nghĩ trước ngủ (Brain Dump)** và **Nguyên tắc 20 phút CBT-I**.
- **2 giao diện phòng tối OLED:** **Đêm Chàm** & **Ánh Đỏ Ấm (Bảo vệ Melatonin — loại bỏ ánh sáng xanh)**.

### 4. Interactive Widget iOS 17 & Xuất Prompt AI 1 chạm
- **Widget màn hình chính & màn hình khóa:** Bấm **Đi ngủ / Đã dậy** trực tiếp không cần mở app; tự chuyển pha từ *Đang vào giấc* sang *Đang ngủ* đúng mốc SOL; có nút `+10p vào giấc` ngay trên Widget cỡ vừa nếu trằn trọc.
- **4 chế độ Prompt gửi AI (ChatGPT / Gemini / Claude):** *Đổi lịch làm (Phase Advance / Phase Delay)*, *Sức khỏe tổng quát*, *Phân tích CBT-I* và *Bảng nhật ký*.
- **Kỹ thuật an toàn dữ liệu:** Tự động lưu bản dự phòng xoay vòng chống hỏng file, **Hoàn tác 1 chạm** khi lỡ xóa/hủy, cảnh báo trùng khung giờ khi ghi bù, tự hủy phiên bấm nhầm dưới 3 phút, xuất/nhập JSON & CSV chuẩn CSD.

---

## Cách build file `.ipa` qua GitHub Actions

1. Tạo một repository mới trên GitHub (khuyến nghị **Public** để dùng `macos-15` miễn phí không giới hạn).
2. Đẩy toàn bộ thư mục `SleepShift` lên nhánh `main` (đảm bảo có thư mục `.github/workflows/build-ipa.yml`).
3. Vào tab **Actions** → **Build TrollStore IPA**:
   - **Tải trực tiếp trên iPhone (khỏi giải nén zip):** Bấm **Run workflow** (giữ tick `Tạo GitHub Release`) → sau 2–4 phút vào mục **Releases** tải thẳng `NhipNgu-TrollStore.ipa` bằng Safari rồi mở bằng **TrollStore**.
   - **Hoặc tải Artifact:** Tải `NhipNgu-TrollStore-IPA` từ lần build tự động khi push, giải nén lấy `.ipa` rồi cài bằng TrollStore.
4. Mở app **Nhịp Ngủ** 1 lần. Nếu chưa thấy Widget, vào **TrollStore → Settings → Reload Icon Cache**.
