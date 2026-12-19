# Khoi Chat — app vỏ ChatGPT cho iPhone bypass

App iOS vỏ native (Swift/UIKit + một WKWebView) mở trực tiếp
`https://chatgpt.com/`. Đăng nhập tài khoản ChatGPT Plus ngay trong app,
dùng tab **Trò chuyện** như trên web (không qua API, không trừ hạn mức
Công việc/Codex cho chat thường), tab **Công việc** vẫn tốn hạn mức như
bình thường. Lịch sử và tính năng Plus giữ nguyên vì đây là web chính thức.

App **không** lấy cookie/token, **không** gọi API nội bộ của ChatGPT,
**không** tự gửi tin. Script chế độ nhẹ (`LightMode.js`) chỉ chỉnh hiển
thị trên máy: gập tin cũ, giảm hiệu ứng nặng, báo bản nháp/vị trí cuộn
cho vỏ native để khôi phục khi iOS đóng trang vì thiếu bộ nhớ.

## Tính năng 0.3.0

- Toàn màn hình, không thanh Safari; giữ đăng nhập, mở lại đúng cuộc
  trò chuyện gần nhất, chuyển app quay lại không tự reload.
- Chế độ nhẹ mặc định: hiện 12 lượt tin gần nhất (chỉnh được 8/12/18 trong Cài đặt; mặc định 12 vì máy đích iPhone 11 Pro Max 4GB RAM, log Jetsam 2026-12-18 cho thấy chỉ còn ~35MB trống khi áp lực bộ nhớ), nút "Hiện thêm tin cũ",
  tắt backdrop-blur/bóng nặng, ảnh cũ tải lười.
- Nút kính nổi góc phải dưới: về trang chủ, tải lại, bật/tắt chế độ nhẹ,
  cỡ chữ Nhỏ/Vừa/Lớn, mở bằng Safari, xóa cache giữ đăng nhập,
  đăng xuất/xóa dữ liệu web.
- Vuốt cạnh quay lại, kéo xuống làm mới, kéo đóng bàn phím, thanh tiến
  trình mảnh, màn hình lỗi mạng có nút Thử lại.
- Đính kèm ảnh/file, camera, micro (giọng nói), tải file xuống rồi mở
  bảng chia sẻ; liên kết ngoài mở bằng Safari.
- Tự lưu bản nháp + vị trí cuộn; nếu iOS giết tiến trình web ở thread
  dài, app tự khôi phục đúng cuộc trò chuyện và bản nháp.
- Cảnh báo bộ nhớ: xả cache ảnh/disk trước, không xóa đăng nhập.
- Chế độ hiển thị: **Giả PC, giao diện mobile** (mặc định) dùng
  user-agent Mac Safari để mở tính năng chỉ có trên PC nhưng giữ bố cục
  mobile dễ dùng như app ChatGPT gốc; **Mobile** thường; **PC toàn
  cảnh** hiện nguyên giao diện máy tính thu nhỏ. Đổi trong menu nổi
  hoặc Cài đặt, trang tự tải lại.
- Màn hình chào lần đầu, màn hình Cài đặt đầy đủ (chế độ nhẹ, cỡ chữ,
  giữ màn hình sáng), khóa app bằng Face ID/mật mã (tùy chọn, mặc định tắt).
- Quản lý file đã tải xuống (xem, chia sẻ, xóa), tìm trong trang,
  chia sẻ/sao chép liên kết cuộc trò chuyện.
- Hướng dẫn sử dụng và màn hình Chẩn đoán trong app: nhật ký lỗi ghi
  trên máy (tải trang, lỗi mạng/JS, cảnh báo bộ nhớ, số lần iOS đóng
  trang vì nặng), xuất file gửi kiểm tra, không chứa mật khẩu/cookie/
  token/nội dung chat, mã cuộc trò chuyện đã được che.

Giới hạn đã biết: vẫn dùng nhân WebKit như Safari nên thread cực dài
không thể mượt bằng app native gốc; không có thông báo đẩy của ChatGPT;
đăng nhập bằng Google/Apple trong WebView có thể bị chặn — đây là cửa
kiểm chứng đầu tiên trên máy thật.

## Build IPA chưa ký

### Cách 1 — GitHub Actions (khuyên dùng, không cần Codemagic)

1. Đưa **nội dung bên trong** thư mục này lên gốc một repo GitHub
   (gốc repo phải có `codemagic.yaml`, `project.yml` và thư mục
   `.github/`).
2. Push lên nhánh `main` là workflow
   **Khoi Chat - iOS IPA unsigned (ESign)** tự chạy; hoặc vào tab
   **Actions** → chọn workflow → **Run workflow** để chạy tay.
3. Build xanh xong, mở lần chạy đó → mục **Artifacts** → tải
   `KhoiChat-unsigned-ipa`, giải nén lấy `KhoiChat-unsigned.ipa`.
4. Ký bằng ESign với chứng chỉ của anh rồi cài lên iPhone (iOS 16+).
   IPA chưa ký không cài trực tiếp được.

Lưu ý phút build: repo công khai thì Actions miễn phí; repo riêng
dùng hạn mức phút miễn phí của tài khoản, máy macOS tính hệ số cao
hơn nên chỉ build khi cần.

### Cách 2 — Codemagic (dự phòng)

1. Codemagic → Add application → chọn repo đó.
2. Start new build → chọn workflow
   **Khoi Chat - iOS IPA unsigned (ESign)** (chỉ chạy thủ công).
3. Tải artifact `build/KhoiChat-unsigned.ipa`, ký ESign và cài như trên.

Bundle ID: `com.anhkhoi.khoichat` · Tên hiển thị: **Khoi Chat** ·
Phiên bản 0.3.0 (5).

## Kiểm chứng trên iPhone (theo thứ tự)

1. Mở app, đăng nhập Plus. Ghi lại đăng nhập bằng email/Google/Apple
   có qua được không.
2. Mở đúng thread dài từng bị trắng/reload trên Safari, cuộn lên/xuống.
3. Gửi một tin ở tab Trò chuyện, chờ stream xong; kiểm tra hạn mức
   Công việc không bị trừ cho tin chat thường.
4. Đính kèm một ảnh, thử micro/giọng nói, tải một file xuống.
5. Chuyển sang app khác vài phút rồi quay lại: còn đúng cuộc trò chuyện,
   không reload trắng.
6. Gõ dở một bản nháp, đóng hẳn app, mở lại: bản nháp còn không.

Nếu Codemagic build lỗi, gửi lại toàn bộ log bước lỗi (hoặc file
`build/xcodebuild.log`) để sửa đúng nguyên nhân, không đoán.
