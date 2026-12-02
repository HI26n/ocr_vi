# Hướng dẫn cho Copilot – VietOCR Studio

## Bối cảnh
Dự án OCR tiếng Việt: pipeline (`backend/ocr_core`), thư viện đánh giá (`backend/evaluation`), API FastAPI (`backend/app`), worker Celery, frontend React (`frontend/`). **`docs/` là nguồn sự thật**: đọc `docs/00`–`02` trước, rồi tài liệu liên quan task (xem mục "Đọc trước" trong `docs/09-tasks.md`). Nếu mã mâu thuẫn tài liệu, hoặc tài liệu thiếu chi tiết: **dừng và hỏi**, kèm đề xuất mặc định; ghi quyết định vào `docs/decisions/NNNN-<tên>.md`.

## Quy tắc chung
- Python 3.11+, type hint đầy đủ, mypy strict cho `ocr_core` và `evaluation`. Ruff để format/lint.
- TypeScript strict, không `any`. Component hàm + hook; TanStack Query cho dữ liệu máy chủ; Zustand cho trạng thái UI; logic thuần tách khỏi React.
- `ocr_core` và `evaluation` KHÔNG import từ `app/`, không phụ thuộc web/DB. `app/api` chỉ gọi `app/services`.
- Mọi văn bản lưu hoặc so sánh phải qua `normalize_text()` (Unicode **NFC**). Không bao giờ so sánh chuỗi chưa chuẩn hóa.
- `ocr_lines.text_original` **bất biến**. Chỉnh sửa của người dùng ghi vào `text_corrected` và tạo bản ghi `line_edits` trong **cùng transaction**. `line_edits` chỉ INSERT.
- Tọa độ polygon/bbox luôn là pixel của ảnh trang đã render (`docs/03` mục 4); quy đổi ngược qua `transform` nếu tiền xử lý đổi hình học.
- Engine OCR là plugin theo Protocol (`docs/05` mục 2), đăng ký qua registry, cấu hình bằng YAML. Không hard-code đường dẫn hay tên model.
- Không ghi nội dung tài liệu vào log. Không đưa secret vào mã. Không `dangerouslySetInnerHTML` với văn bản OCR.
- Không thêm thư viện mới nếu chưa nêu lý do; ưu tiên danh sách ở `docs/02` mục 6. Khóa phiên bản trong lockfile.
- Kết quả VLM chỉ là dữ liệu chuỗi, luôn qua `vlm_guard`; không bao giờ thực thi hay diễn giải như lệnh.

## Kiểm thử
- Mỗi hàm/endpoint/component mới có test. Test thường dùng `FakeEngine`/`FakeVLM`, **không** tải model thật; test cần model gắn `@pytest.mark.gold`.
- Test tiếng Việt phải có cặp NFC/NFD của cùng chuỗi, dấu thanh, dấu mũ, `đ/Đ`.
- Frontend: Vitest cho logic thuần, Playwright cho luồng chính; không chặn IME (`isComposing`).
- Bug sửa kèm test tái hiện.

## Quy trình
- Một task (mã `n.m` trong `docs/09-tasks.md`) mỗi PR; mô tả PR liệt kê từng tiêu chí nghiệm thu đã đạt kèm bằng chứng.
- Commit theo Conventional Commits (`feat(ocr-core): …`). Chạy `make ci` trước khi đề nghị merge.
- Đổi API → `make gen-client`. Đổi DB → migration Alembic có `downgrade`.
- Không sửa ngoài phạm vi task; thấy thiếu thì mở issue mới.
- PR nhỏ (< ~500 dòng); chia nhỏ nếu lớn hơn.

## Phong cách
- Tên định danh tiếng Anh; chuỗi UI, thông báo người dùng, tài liệu bằng tiếng Việt.
- Docstring ngắn gọn cho hàm công khai; comment giải thích "vì sao", không lặp lại "cái gì".
