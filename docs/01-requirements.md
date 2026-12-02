# 01 – Yêu cầu

## 1. Yêu cầu chức năng (FR)

| Mã | Yêu cầu | Ưu tiên | Task |
|---|---|---|---|
| FR-01 | Tải lên ảnh (JPG, PNG, TIFF, WebP) và PDF nhiều trang, ≤ 50 MB/file, kéo-thả nhiều file | Must | 2.5, 3.2 |
| FR-02 | Dự án chứa tài liệu; tài liệu chứa nhiều trang | Must | 2.5 |
| FR-03 | OCR bất đồng bộ qua hàng đợi, tiến độ thời gian thực | Must | 2.6, 2.7, 3.2 |
| FR-04 | Chọn profile (fast/balanced/accurate/hybrid) cho từng lần chạy | Must | 1.2, 2.6 |
| FR-05 | Tiền xử lý: render PDF, deskew, khử nhiễu, upscale; bật/tắt từng bước | Must | 1.3 |
| FR-06 | Phát hiện dòng, trả polygon + thứ tự đọc | Must | 1.4 |
| FR-07 | Nhận dạng từng dòng kèm confidence | Must | 1.5 |
| FR-08 | Hậu xử lý: NFC, kiểm tra âm tiết, gom đoạn | Must | 1.6 |
| FR-09 | Hybrid: dòng yếu đọc lại bằng VLM | Should | 5.1, 5.2 |
| FR-10 | UI đối chiếu hai cột, đồng bộ hai chiều | Must | 3.3, 3.4 |
| FR-11 | Sửa văn bản, sửa/vẽ/xóa/gộp/tách bbox, đổi thứ tự | Must | 3.4, 3.7 |
| FR-12 | Tô màu theo confidence, lọc dòng cần duyệt, phím tắt | Must | 3.5, 3.8 |
| FR-13 | Trạng thái duyệt theo dòng và trang | Must | 2.8, 2.9 |
| FR-14 | Lịch sử chỉnh sửa, hoàn tác/làm lại | Should | 2.8, 3.7 |
| FR-15 | Tự tính chỉ số từ bản gốc vs bản đã duyệt | Must | 4.1–4.4 |
| FR-16 | Dashboard chỉ số theo trang/tài liệu/dự án/engine/thời gian | Must | 4.5 |
| FR-17 | Trang Benchmark so sánh nhiều engine | Should | 5.3 |
| FR-18 | Biểu đồ calibration và gợi ý ngưỡng | Should | 4.3, 4.5 |
| FR-19 | Xuất TXT, DOCX, searchable PDF, JSON, hOCR/ALTO | Must | 5.4 |
| FR-20 | Xuất dữ liệu fine-tune (VietOCR, Paddle) | Should | 5.5 |
| FR-21 | Xác thực và phân quyền theo vai trò | Should | 2.4 |
| FR-22 | API công khai với OpenAPI | Must | 2.1 |

## 2. Yêu cầu phi chức năng (NFR)

| Mã | Yêu cầu | Chỉ tiêu ban đầu (hiệu chỉnh ở Giai đoạn 0) |
|---|---|---|
| NFR-01 | Độ chính xác bản in sạch, profile accurate | CER ≤ 2%, WER ≤ 6% trên bộ vàng |
| NFR-02 | Tốc độ profile balanced, A4 300 DPI | ≤ 8 s/trang (GPU), ≤ 25 s/trang (CPU 8 nhân) |
| NFR-03 | Tốc độ profile fast | ≤ 3 s/trang (CPU) |
| NFR-04 | UI | Chuyển trang ≤ 300 ms; gõ không giật với 200 dòng/trang; zoom/pan ~60 fps |
| NFR-05 | Mở rộng | Tăng replica worker không đổi code |
| NFR-06 | Độ tin cậy | Job lỗi retry ≤ 3 lần; không mất dữ liệu đã sửa |
| NFR-07 | Bảo mật | Xem `12-security-risks.md` |
| NFR-08 | Bảo trì | Phủ test backend ≥ 80%, `ocr_core`/`evaluation` ≥ 90%; lint + type-check bắt buộc |
| NFR-09 | Triển khai | `docker compose up` chạy toàn bộ; profile CPU và GPU |
| NFR-10 | Quan sát | Log JSON có cấu trúc; metric Prometheus |

## 3. User story và tiêu chí chấp nhận

**US-1 Upload & OCR.** Là operator, tôi kéo-thả 5 PDF, chọn profile balanced, thấy tiến độ từng trang, khi xong mở được kết quả.
- File hợp lệ hiện trong dự án ≤ 2 s, trạng thái `uploaded`.
- File giả mạo (đuôi .pdf nhưng không phải PDF) bị từ chối với mã `INVALID_FILE_TYPE`.
- Trang lỗi không chặn trang khác; có nút "Thử lại trang lỗi".

**US-2 Đối chiếu & sửa.** Là reviewer, tôi bấm một dòng thì thấy vùng ảnh tương ứng phóng to cạnh ô sửa; gõ tiếng Việt (Telex/VNI) bình thường; mọi thứ tự lưu.
- Focus dòng → ảnh pan/zoom tới dòng trong ≤ 150 ms.
- Ngắt mạng 30 s rồi nối lại → không mất chỉnh sửa.
- `Tab/Enter` duyệt hết 100 dòng không cần chuột.

**US-3 Ưu tiên dòng yếu.** Bật "chỉ dòng cần duyệt" để chỉ thấy dòng confidence thấp hoặc có âm tiết nghi ngờ.

**US-4 Chỉ số.** Sau khi duyệt trang, ML engineer thấy CER/WER/CER không dấu/lỗi dấu thanh/F1 phát hiện của trang trong ≤ 5 s, và tổng hợp ở dashboard dự án.
- Số liệu khớp tính tay trên 3 trang mẫu.
- Sửa lại trang đã duyệt → tính lại chỉ số, ghi `metric_version`.

**US-5 So sánh engine.** Chọn tập trang đã duyệt, chọn 3 profile, nhận bảng CER/WER/thời gian + kiểm định thống kê.

**US-6 Xuất dữ liệu.** Xuất ảnh dòng + nhãn theo định dạng VietOCR, chia train/val, chỉ lấy trang `approved`.

## 4. Ràng buộc

- Python 3.11+, Node 20+; Docker bắt buộc cho triển khai.
- Chỉ dùng thư viện/model có giấy phép phù hợp; ghi vào `docs/licenses.md` (task 0.6, 6.1).
- Toàn bộ UI bằng tiếng Việt, có sẵn cơ chế i18n để thêm tiếng Anh.
