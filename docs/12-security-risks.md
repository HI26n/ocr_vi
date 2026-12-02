# 12 – Bảo mật, quyền riêng tư, rủi ro

## 1. Biện pháp bảo mật (bắt buộc)

| Chủ đề | Yêu cầu |
|---|---|
| Mật khẩu | argon2id (hoặc bcrypt cost ≥ 12); chính sách độ dài tối thiểu 10 |
| Token | JWT ký HS256/RS256, access ngắn hạn, refresh có thể thu hồi (lưu danh sách trong Redis); `JWT_SECRET` không có mặc định |
| Đăng nhập | Giới hạn tốc độ theo IP+email; thông báo lỗi không lộ email tồn tại |
| Phân quyền | `viewer/operator/reviewer/admin`; kiểm ở **tầng service**; kiểm quyền sở hữu/dự án với mọi truy cập theo ID (chống IDOR) |
| Upload | Kiểm magic bytes; giới hạn kích thước/số trang/kích thước ảnh (chống decompression bomb: `Image.MAX_IMAGE_PIXELS`); tên lưu bằng UUID; PDF: loại bỏ/ từ chối JavaScript và file nhúng; xử lý trong tiến trình worker, không trong API |
| Storage | Bucket riêng tư; truy cập ảnh qua API xác thực hoặc URL ký hết hạn ngắn |
| Đầu vào văn bản | `normalize_text`, giới hạn độ dài dòng (vd 2.000 ký tự), loại ký tự điều khiển |
| XSS | React escape mặc định; **cấm** `dangerouslySetInnerHTML` với văn bản OCR; CSP chặt ở nginx |
| CORS/CSRF | CORS theo danh sách; Bearer token trong bộ nhớ (hạn chế lưu `localStorage` cho refresh token → ưu tiên cookie `HttpOnly; SameSite=Strict` nếu cùng domain) |
| Bí mật | Chỉ qua biến môi trường/secret manager; quét secret trong CI (gitleaks) |
| Log | Không ghi nội dung tài liệu/văn bản OCR; chỉ ID |
| Phụ thuộc | pip-audit, npm audit, Dependabot, Trivy; khóa phiên bản; chỉ lấy model từ nguồn đã kiểm checksum |
| Mạng | Worker không cần Internet khi chạy (model đã có sẵn); chặn egress trừ khi `ALLOW_CLOUD_ENGINES=true` |
| Audit | `line_edits`, đăng nhập, duyệt/xuất ghi `audit_log` (ai, khi nào, đối tượng) |

## 2. VLM & dữ liệu nhạy cảm

- Mặc định chỉ dùng model **chạy cục bộ**. Engine gọi dịch vụ ngoài chỉ chạy khi `ALLOW_CLOUD_ENGINES=true` **và** dự án bật cờ `allow_cloud`; UI cảnh báo rõ dữ liệu sẽ rời hệ thống.
- **Prompt injection qua ảnh:** nội dung ảnh có thể chứa "lệnh". Kết quả VLM luôn là dữ liệu chuỗi, không được thực thi, không dùng để chọn công cụ/đường dẫn/truy vấn; prompt cố định; guard đầu ra (`05` Bước 4).
- Không đưa nội dung tài liệu thật vào prompt/log của dịch vụ giám sát.

## 3. Quyền riêng tư

- Phân tách dữ liệu theo dự án; thành viên dự án mới truy cập được.
- Xóa dự án/tài liệu xóa cả file trong storage (task nền) — kiểm bằng test.
- Tùy chọn ẩn danh khi xuất dữ liệu fine-tune (loại trang gắn cờ `sensitive`).

## 4. Đăng ký rủi ro

| Rủi ro | Mức | Giảm thiểu |
|---|---|---|
| Độ chính xác không đạt trên tài liệu thật | Cao | Đo sớm (GĐ0); hybrid; fine-tune từ dữ liệu đã sửa |
| Xung đột phiên bản Paddle/torch/CUDA | Cao | Image tách theo worker; khóa phiên bản; thử trên máy mục tiêu từ GĐ1 |
| Mất dữ liệu chỉnh sửa | Cao | Transaction, append-only, sao lưu, hàng đợi cục bộ phía client |
| VLM ảo giác | Trung bình | Guard, giới hạn tỷ lệ, giữ `alt_text`, hiển thị nguồn |
| UI chậm với trang lớn | Trung bình | Tile/ảnh thu nhỏ, virtualization, đo ở tuần đầu GĐ3 |
| GT kém (duyệt qua loa) | Trung bình | Chỉ tính trang `approved`; cảnh báo xác nhận hàng loạt; kiểm mẫu ngẫu nhiên |
| Giấy phép model/thư viện | Trung bình | Rà ở GĐ0 và GĐ6; `docs/licenses.md` |
| Model mới ra liên tục | Thấp | Engine là plugin; benchmark chạy lại nhanh |
| Phụ thuộc một người/engine | Thấp | Interface chung, tài liệu `add-engine.md` |
