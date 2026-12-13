# Nhịp Ngủ (SleepShift) — iOS 17 / TrollStore

Ứng dụng ghi nhận giờ đi ngủ & thức dậy siêu nhanh cho **iPhone iOS 17.0 (TrollStore)**, thiết kế Dark Mode dịu mắt buổi tối và tối ưu cho quy trình gửi dữ liệu giấc ngủ cho AI để sắp xếp lại lịch ngủ khi đổi lịch làm việc.

## Tính năng chính

- **Ghi giờ 1 chạm (Zero-friction):**
  - Mở app bấm 1 nút lớn **Đi ngủ** / **Đã dậy** (có đồng hồ đếm thời gian ngủ trực tiếp).
  - Nút chỉnh nhanh khi quên bấm (`Từ 15p trước`, `Từ 30p trước`, `-15p`, `-30p`, `Ghi bù`).
  - Hỗ trợ **ngủ nhiều giấc trong ngày** (giấc chính, ngủ trưa/giấc phụ, trực ca đêm qua 0h).
- **Interactive Widget iOS 17 (Màn hình chính & Màn hình khóa):**
  - Bấm thẳng **Đi ngủ / Đã dậy** ngay ngoài màn hình chính (`Small`, `Medium`) hoặc màn hình khóa (`Circular`, `Rectangular`) mà không cần mở app.
  - Hỗ trợ sẵn tác vụ trong app **Phím tắt (Shortcuts)** để tạo tự động hóa (VD: *Khi dừng báo thức sáng → tự chạy "Đã thức dậy"*).
- **Thống kê & Theo dõi sức khỏe:**
  - Biểu đồ thời lượng ngủ 7 / 14 / 30 ngày so với mục tiêu.
  - Biểu đồ **Khung giờ đi ngủ → thức dậy** trực quan để thấy độ lệch nhịp sinh học.
  - Tính giờ ngủ/dậy trung bình bằng **trung bình tròn (circular mean)** (23:30 và 00:30 cho ra 00:00 chính xác), ước tính **Nợ ngủ (Sleep Debt)** và độ ổn định giờ ngủ (`±phút`).
- **Tạo Prompt gửi AI 1 chạm:**
  - Chọn 7 / 14 / 30 ngày gần nhất + nhập giờ làm/giờ dậy mới + ngày bắt đầu chuyển đổi.
  - Bấm **Copy Prompt cho AI** để dán thẳng sang ChatGPT / Gemini / Claude (không cần API key).
- **An toàn dữ liệu:**
  - Lưu cục bộ trong App Group (đồng bộ trực tiếp với Widget).
  - Hỗ trợ **Xuất / Nhập file sao lưu JSON** và **Xuất CSV**.

---

## Cách build file `.ipa` qua GitHub Actions

1. Tạo một repository mới trên GitHub (khuyến nghị **Public** để dùng phút build `macos-15` miễn phí không giới hạn, hoặc **Private** nếu còn hạn mức GitHub Actions).
2. Đẩy toàn bộ thư mục `SleepShift` này lên nhánh `main` của repository đó.
3. Mở tab **Actions** trên GitHub → workflow **Build TrollStore IPA** sẽ tự động chạy (mất khoảng 2–4 phút).
4. **Cách tải `.ipa` về iPhone:**
   - **Cách nhanh nhất (tải trực tiếp không cần giải nén):** Vào tab **Actions** → chọn **Build TrollStore IPA** → bấm **Run workflow** (giữ tick `Tạo GitHub Release`) → xong vào mục **Releases** trên repo, tải thẳng file `NhipNgu-TrollStore.ipa` bằng Safari trên iPhone.
   - **Hoặc tải từ Artifact:** Mở lần chạy thành công trong **Actions** → tải artifact `NhipNgu-TrollStore-IPA` (file `.zip`), giải nén trong app **Tệp (Files)** để lấy `NhipNgu-TrollStore.ipa`.
5. Chia sẻ / mở file `NhipNgu-TrollStore.ipa` bằng **TrollStore** → bấm **Install**.

## Lưu ý sau khi cài bằng TrollStore (để Widget hoạt động mượt)

- Mở app **Nhịp Ngủ** ít nhất 1 lần trước khi thêm Widget.
- Nếu vào menu thêm Widget trên màn hình chính/khóa mà chưa thấy **Nhịp Ngủ**: mở **TrollStore** → **Settings** → bấm **Reload Icon Cache** (chờ vài giây hoặc Respring nhẹ).
- Kiểm tra trong tab **Cài đặt** của app có dòng xanh lá **`App Group OK`** — nghĩa là Widget và App đang đồng bộ dữ liệu trực tiếp với nhau.
- **Mẹo chống quên cực hiệu quả:** Mở app **Phím tắt (Shortcuts)** có sẵn trên iPhone → tab **Tự động hóa** → `+` → **Báo thức** → *Khi dừng* → chọn tác vụ **Đã thức dậy** của **Nhịp Ngủ** → bật *Chạy ngay lập tức*.
