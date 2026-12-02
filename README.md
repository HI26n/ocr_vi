# VietOCR Studio – Bộ tài liệu đặc tả để triển khai bằng GitHub Copilot

Hệ thống OCR tiếng Việt ghép từ công cụ mã nguồn mở: pipeline OCR độ chính xác cao, giao diện đối chiếu & chỉnh sửa trực tiếp, tự tổng hợp chỉ số đánh giá từ chỉnh sửa của người dùng.

## Cách dùng bộ tài liệu này

1. Tạo repo `vietocr-studio`. Chép **toàn bộ** thư mục `docs/`, `.github/`, `scaffold/` vào repo.
2. `scaffold/` chứa các file cấu hình thật (Docker, Makefile, CI, SQL, YAML). Task 1.1 sẽ di chuyển chúng về đúng vị trí theo `docs/02-architecture.md` mục 5.
3. Tạo issue cho từng task trong `docs/09-tasks.md` (mỗi task một issue, dán nguyên nội dung task). Giao Copilot theo thứ tự phụ thuộc.
4. Copilot đọc `.github/copilot-instructions.md` tự động. Quy trình làm việc chi tiết: `docs/13-copilot-workflow.md`.

## Thứ tự đọc (và là thứ tự Copilot nên đọc)

| File | Nội dung | Đọc khi |
|---|---|---|
| `docs/00-overview.md` | Mục tiêu, phạm vi, nguyên tắc, thuật ngữ | Luôn đọc đầu tiên |
| `docs/01-requirements.md` | FR/NFR có mã, user story, tiêu chí | Mọi task |
| `docs/02-architecture.md` | Kiến trúc, ADR, công nghệ, cấu trúc repo | Mọi task |
| `docs/03-data-model.md` | Bảng CSDL, ràng buộc, quy ước tọa độ | Task backend, đánh giá |
| `docs/04-api-spec.md` | Endpoint, schema, lỗi, WebSocket | Task API, frontend |
| `docs/05-ocr-pipeline.md` | Engine, từng bước pipeline, hybrid, profile | Task `ocr_core` |
| `docs/06-evaluation.md` | Định nghĩa chỉ số, thuật toán, mã tham chiếu | Task `evaluation`, dashboard |
| `docs/07-frontend.md` | Màn hình, tương tác, phím tắt, trạng thái | Task frontend |
| `docs/08-implementation-plan.md` | Giai đoạn, cổng nghiệm thu, thứ tự | Lập kế hoạch |
| `docs/09-tasks.md` | **Danh sách task chi tiết** (file, hàm, nghiệm thu) | Giao việc |
| `docs/10-deployment.md` | Docker, môi trường, CI/CD, vận hành | Task hạ tầng |
| `docs/11-testing.md` | Chiến lược và dữ liệu kiểm thử | Mọi task |
| `docs/12-security-risks.md` | Bảo mật, quyền riêng tư, rủi ro | Task auth, upload, VLM |
| `docs/13-copilot-workflow.md` | Quy trình giao việc, mẫu prompt | Người điều phối |
| `docs/14-vietnamese-reference.md` | Chính tả, Unicode, luật âm tiết tiếng Việt | Task hậu xử lý, đánh giá |

## Quy ước tài liệu

- **MUST / SHOULD / MAY** theo nghĩa RFC 2119.
- Mã `FR-xx`, `NFR-xx`, `ADR-xx`, task `n.m` được dùng chéo giữa các tài liệu.
- Phiên bản thư viện/model **không** cố định trong tài liệu: dùng bản ổn định mới nhất tại thời điểm làm, khóa trong lockfile; model khai báo qua YAML. Các file trong `scaffold/` là điểm khởi đầu, cần kiểm tra phiên bản thực tế khi dựng.
- Khi tài liệu mâu thuẫn với mã hoặc thiếu thông tin: **hỏi lại, không tự đoán**, và ghi quyết định vào `docs/decisions/` (ADR mới).
