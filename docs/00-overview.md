# 00 – Tổng quan dự án

## 1. Mục tiêu

Xây dựng **VietOCR Studio**:

1. Pipeline OCR tiếng Việt (có dấu) độ chính xác cao, thời gian xử lý vừa phải, ghép từ công cụ mã nguồn mở.
2. Giao diện web **xem ảnh gốc đối chiếu trực tiếp với văn bản OCR và chỉnh sửa**.
3. **Tự động tổng hợp chỉ số đánh giá** (CER, WER, chỉ số riêng cho dấu tiếng Việt, phát hiện chữ, hiệu năng, calibration) từ các chỉnh sửa của người dùng.
4. Thay/so sánh engine qua interface chung (plugin).
5. Xuất dữ liệu đã sửa để fine-tune model nhận dạng.

## 2. Nguyên tắc thiết kế (bắt buộc)

| # | Nguyên tắc | Hệ quả khi code |
|---|---|---|
| P1 | Mô-đun hóa: mỗi bước pipeline và mỗi engine là plugin | Dùng Protocol + registry, không import engine cụ thể ngoài `registry` |
| P2 | Ground truth đến từ người dùng | Lưu cả `text_original` (bất biến) và `text_corrected` |
| P3 | Chạy được không cần GPU | Mọi profile trừ VLM phải chạy CPU |
| P4 | Unicode NFC là chuẩn duy nhất | Mọi chuỗi vào DB/so sánh đi qua `normalize_text()` |
| P5 | Tái lập được | Mọi run ghi phiên bản engine, tham số, hash ảnh |
| P6 | Thư viện lõi độc lập | `ocr_core`, `evaluation` không import `app/`; chạy được bằng CLI |
| P7 | Triển khai một lệnh | `docker compose up` |
| P8 | Không mất dữ liệu người dùng | Transaction, `line_edits` append-only, lưu cục bộ khi mất mạng |

## 3. Đối tượng sử dụng

| Vai trò | Nhu cầu |
|---|---|
| Operator | Tải tài liệu, chạy OCR, xuất kết quả |
| Reviewer | Duyệt/sửa từng dòng, ưu tiên dòng confidence thấp |
| ML engineer | So sánh engine, xem chỉ số, xuất dữ liệu fine-tune |
| Admin | Cấu hình engine, người dùng, giám sát |

## 4. Ngoài phạm vi v1.0

- Chữ viết tay chất lượng cao (chỉ ở mức engine cung cấp).
- Nhận dạng cấu trúc bảng nâng cao (chỉ phát hiện vùng bảng + xuất văn bản thô).
- Ứng dụng di động riêng.
- Tự động huấn luyện trong hệ thống (chỉ xuất dữ liệu + script fine-tune tách rời).

## 5. Thuật ngữ

| Thuật ngữ | Nghĩa |
|---|---|
| Line | Một dòng chữ: polygon + văn bản + confidence |
| Page / Document / Project | Trang / tài liệu (nhiều trang) / nhóm tài liệu |
| Run | Một lần chạy OCR một tài liệu với một profile |
| Profile | Bộ cấu hình pipeline (fast, balanced, accurate, hybrid) |
| GT (ground truth) | Văn bản đã được người dùng duyệt |
| Approved | Trang được reviewer xác nhận, đủ điều kiện tính chỉ số |
| Hybrid | Engine nhanh đọc trước, dòng confidence thấp gửi VLM đọc lại |
| VLM-OCR | Mô hình ngôn ngữ-thị giác dùng để đọc văn bản |
| CER / WER | Tỷ lệ lỗi ký tự / từ (âm tiết) |
| NFC / NFD | Dạng Unicode dựng sẵn / tổ hợp |

## 6. Giả định cần xác nhận (ghi vào `docs/decisions/` khi chốt)

1. Loại tài liệu chính chưa biết → Giai đoạn 0 đo để chọn engine mặc định.
2. Phần cứng chưa biết → thiết kế CPU-first, GPU tùy chọn.
3. Dữ liệu có thể nhạy cảm → mặc định mọi engine chạy cục bộ, không gọi dịch vụ ngoài.
4. Quy mô ban đầu: vài chục người dùng, ≤ vài nghìn trang/ngày, một máy chủ.
