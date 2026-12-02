# 09 – Danh sách task chi tiết

Mỗi task = một issue = một PR. Cấu trúc: **Phụ thuộc · Đọc trước · Tạo/sửa · Việc cần làm · Nghiệm thu · Test**. Task chỉ xong khi mọi mục nghiệm thu đạt và `make ci` xanh. Không làm ngoài phạm vi task; thấy thiếu thì mở issue mới.

---
# GIAI ĐOẠN 0 – Khảo sát & chuẩn bị (con người chủ đạo, Copilot hỗ trợ script)

### 0.1 Thu thập dữ liệu mẫu
- Việc: 50–100 trang đại diện, ≥ 3 loại tài liệu, có cả ảnh chất lượng xấu; ẩn danh dữ liệu nhạy cảm.
- Tạo: `data/samples/**`, `data/samples/README.md` (nguồn, loại, giấy phép).
- Nghiệm thu: đủ số lượng/loại; không chứa dữ liệu cá nhân thật.

### 0.2 Gán nhãn bộ vàng
- Việc: gán nhãn 20–30 trang (Label Studio/PPOCRLabel), xuất về JSON theo `scaffold/schemas/gold_page.schema.json`; viết `scripts/validate_gold.py` kiểm schema + NFC + polygon hợp lệ.
- Tạo: `data/gold/*.json`, `backend/scripts/validate_gold.py`.
- Nghiệm thu: validate xanh; 20% trang được người thứ hai kiểm chéo (ghi tỷ lệ bất đồng).

### 0.3 Khảo sát engine (script tạm, không vào sản phẩm)
- Việc: chạy Tesseract `vie`; PaddleOCR detect + VietOCR; ≥ 1 VLM trên bộ vàng; đo CER, WER, CER không dấu, giây/trang, VRAM.
- Tạo: `docs/decisions/0001-engine-selection.md` (bảng số liệu + quyết định).
- Nghiệm thu: có bảng so sánh; chọn engine mặc định cho `balanced` và VLM cho `hybrid`.

### 0.4 Chốt NFR theo số đo thật → cập nhật `01-requirements.md`.
### 0.5 Chốt phần cứng triển khai → `docs/decisions/0002-hardware.md`.
### 0.6 Rà soát giấy phép model/thư viện → `docs/licenses.md`.

---
# GIAI ĐOẠN 1 – Nền tảng & lõi OCR

### 1.1 Khởi tạo monorepo & CI
- Phụ thuộc: —. Đọc: `02-architecture` mục 5, 6; `10-deployment`.
- Tạo: cấu trúc thư mục theo `02-architecture` mục 5; chép `scaffold/*` về đúng chỗ (`deploy/`, `Makefile`, `.github/workflows/ci.yml`, `backend/pyproject.toml`); `frontend/` khởi tạo bằng Vite React-TS; pre-commit (ruff, mypy, eslint, prettier); `import-linter` cấu hình (xem mục quy tắc phụ thuộc).
- Việc: `make setup|lint|type|test|ci|dev|gen-client|models` hoạt động; README gốc.
- Nghiệm thu: `make ci` xanh trên repo rỗng; CI chạy trên PR; import-linter fail nếu `ocr_core` import `app`.

### 1.2 Kiểu dữ liệu lõi, registry, cấu hình profile
- Phụ thuộc: 1.1. Đọc: `05` mục 1, 2, 4.
- Tạo: `ocr_core/{types,registry,config,textnorm}.py`, `configs/profiles/*.yaml` (từ scaffold), `tests/unit/ocr_core/test_{registry,config,textnorm}.py`.
- Việc: `Line`, `PageResult`; Protocol `Detector/Recognizer/PageReader`; `registry.register/create/list`; `ProfileConfig` (Pydantic) + `load_profile(name, overrides)` merge sâu + validate; `normalize_text` (NFC, bỏ ký tự điều khiển/zero-width, gộp khoảng trắng); `EngineUnavailable`.
- Nghiệm thu: engine lạ báo lỗi nêu rõ tên + danh sách hợp lệ; profile sai kiểu báo đúng trường; test NFC/NFD, zero-width, `đ`.

### 1.3 Tiền xử lý
- Phụ thuộc: 1.2. Đọc: `05` Bước 1; `03` mục 4.
- Tạo: `ocr_core/preprocess/{render_pdf,deskew,denoise,upscale,binarize,transform}.py`, `preprocess/__init__.py: preprocess_page(image, cfg) -> (image, T)`; `invert_polygon(poly, T)`.
- Việc: render PDF 300 DPI (PyMuPDF), giữ `native_text` nếu có; deskew (|góc|>0.3°); denoise `auto|on|off`; upscale theo DPI; mọi bước đóng góp vào ma trận 3×3.
- Nghiệm thu: ảnh nghiêng 3° thẳng lại sai số ≤ 0.3°; quy đổi ngược tọa độ sai số ≤ 2 px; bước tắt thì không đổi ảnh (so bằng nhau).
- Test: ảnh tổng hợp có chữ xoay góc biết trước; PDF 3 trang mẫu.

### 1.4 Phát hiện dòng
- Phụ thuộc: 1.3. Đọc: `05` Bước 2.
- Tạo: `detect/{paddle_detector,tesseract_detector,postfilter}.py`.
- Việc: adapter PaddleOCR detection (lazy import, `EngineUnavailable` nếu thiếu); fallback Tesseract; postfilter (lọc, hợp nhất IoU>0.5, `block_id`); trả polygon đã quy đổi về hệ ảnh trang.
- Nghiệm thu: trên bộ vàng F1 phát hiện (IoU 0.5) ≥ 0.9 (đo bằng `python -m ocr_core eval`); nếu thấp hơn ghi số thực vào PR và đề xuất tham số.
- Test: postfilter với polygon tổng hợp (chồng lấp, quá nhỏ); engine thật chỉ trong job `gold` (đánh dấu `@pytest.mark.gold`).

### 1.5 Nhận dạng
- Phụ thuộc: 1.2, 1.4. Đọc: `05` Bước 3.
- Tạo: `recognize/{vietocr_engine,tesseract_engine,fake_engine}.py`, `crop.py` (`crop_polygon`).
- Việc: VietOCR batch theo chiều rộng, GPU/CPU, FP16; confidence theo `conf_mode`; Tesseract `--psm 7`; `FakeEngine(seed, mapping)` dùng cho test.
- Nghiệm thu: CPU chạy được; có chế độ GPU; batch nhanh hơn tuần tự ≥ 2× (benchmark script, không bắt buộc trong CI); lỗi một crop không làm hỏng cả trang.

### 1.6 Hậu xử lý & tài nguyên tiếng Việt
- Phụ thuộc: 1.2. Đọc: `05` Bước 5; `14`.
- Tạo: `postprocess/{normalize,syllable_check,reading_order,line_merge}.py`, `resources/vi_rules.py`, `scripts/build_syllables.py`, `resources/vi_syllables.txt`.
- Việc: `is_valid_syllable()` theo `14` mục 2; `syllable_check(mode=mark|autocorrect|off)`; `reading_order` (khối/cột/y/x); `line_merge` gán `para_id`.
- Nghiệm thu: bảng quy tắc `14` mục 2 có test đúng/sai đủ; `autocorrect` chỉ sửa khi duy nhất 1 ứng viên.
- Test: ≥ 60 âm tiết đúng và 40 sai; bố cục hai cột giả lập.

### 1.7 Pipeline đầu-cuối + CLI
- Phụ thuộc: 1.3–1.6. Đọc: `05` mục 3, 5, 6.
- Tạo: `ocr_core/pipeline.py`, `ocr_core/__main__.py`.
- Việc: `run_page(image, profile, *, engines=None) -> PageResult`; đo `timings_ms`; timeout; cache theo khóa trong `05` mục 5; CLI `run|eval|profiles|doctor`.
- Nghiệm thu: chạy hết bộ vàng, JSON đúng schema `05` mục 6; `timings_ms` đủ bước; pipeline chạy hoàn chỉnh với `FakeEngine` trong CI.

### 1.8 Evaluation bản đầu
- Phụ thuộc: 1.2. Đọc: `06` mục 1–3.
- Tạo: `evaluation/{text_metrics,viet_metrics}.py`, tests.
- Việc: CER, WER, CER không dấu, `decompose`, `classify_substitutions` (xem mã tham chiếu `06` 3.2).
- Nghiệm thu: bảng ca `06` mục 9 đạt; CER/WER khớp `jiwer` trên 20 cặp ngẫu nhiên.

### 1.9 Docker worker CPU → `deploy/Dockerfile.worker-cpu` build được; `docker run … python -m ocr_core doctor` OK; OCR một trang mẫu trong container.

**Cổng GĐ1:** xem `08` mục 3.

---
# GIAI ĐOẠN 2 – Backend

### 2.1 FastAPI skeleton
- Phụ thuộc: 1.1. Đọc: `04` mục 1.
- Tạo: `app/{main,config,deps,logging}.py`, `api/v1/system.py` (`/health`,`/ready`,`/metrics`), handler lỗi chuẩn `{"error":{code,message,details}}`.
- Nghiệm thu: chạy trong Docker; `/docs` hiển thị; lỗi validate trả đúng định dạng; log JSON.

### 2.2 Models + migration
- Phụ thuộc: 2.1. Đọc: `03`; `scaffold/sql/001_init.sql`.
- Tạo: `app/models/*`, `alembic/versions/0001_init.py` (có trigger bất biến + append-only).
- Nghiệm thu: `upgrade head` và `downgrade base` sạch; test chặn UPDATE `text_original`; test chặn UPDATE/DELETE `line_edits`; ORM khớp DDL.

### 2.3 Storage abstraction
- Phụ thuộc: 2.1. Tạo: `app/storage/{base,local,s3}.py` (`put/get/delete/presign/exists`).
- Nghiệm thu: cùng bộ test tham số hóa cho local và S3 (MinIO qua testcontainers); key an toàn (không path traversal).

### 2.4 Auth & phân quyền
- Phụ thuộc: 2.2. Đọc: `04` 3.1; `12`.
- Tạo: `api/v1/auth.py`, `services/auth.py`, `deps.require_role()`.
- Việc: argon2/bcrypt; JWT access+refresh; giới hạn tốc độ đăng nhập (Redis); kiểm quyền ở tầng service.
- Nghiệm thu: test phân quyền cho từng nhóm endpoint (ma trận vai trò × endpoint); token hết hạn → 401.

### 2.5 Dự án & upload
- Phụ thuộc: 2.3, 2.4. Đọc: `04` 3.2.
- Tạo: `api/v1/{projects,documents,pages}.py`, `services/{projects,documents}.py`, `tasks/ocr_tasks.render_document`.
- Việc: kiểm magic bytes (`python-magic`/`filetype`), kích thước, số trang; lưu file; task nền render PDF → ảnh trang → tạo `pages`; document `processing`→`ready`; `GET /pages/{id}/image` có ETag và `max_side`.
- Nghiệm thu: PDF 20 trang tạo đủ 20 `pages`; file giả mạo → 415 `INVALID_FILE_TYPE`; file quá lớn → 413.

### 2.6 Celery & chạy OCR
- Phụ thuộc: 1.7, 2.5. Đọc: `02` mục 3; `05` mục 5; `04` 3.3.
- Tạo: `tasks/{celery_app,ocr_tasks}.py`, `api/v1/runs.py`, `services/runs.py`.
- Việc: tạo `ocr_run` + `page_results`; mỗi trang một task vào hàng `ocr_cpu|ocr_gpu` theo `profile.queue`; worker gọi `ocr_core.run_page`, ghi `ocr_lines` (`normalize_text`), `timings_ms`, `engine_versions`; retry ≤ 3 (backoff), timeout; hủy run; `retry-failed`; idempotency key.
- Nghiệm thu: kill worker giữa chừng → task được chạy lại; hủy run dừng task chưa chạy; tải trọng 50 trang với `FakeEngine` không mất trang.

### 2.7 WebSocket tiến độ
- Phụ thuộc: 2.6. Tạo: `app/ws/*`; worker publish Redis `run:{id}`.
- Nghiệm thu: test E2E nhận đủ chuỗi `page_started→progress→page_done→run_done`; token sai → đóng kết nối.

### 2.8 Kết quả & chỉnh sửa dòng
- Phụ thuộc: 2.6. Đọc: `03` mục 5; `04` 3.4.
- Tạo: `api/v1/lines.py`, `services/lines.py`.
- Việc: `GET result`; `PATCH` (If-Match, normalize NFC, quy tắc trạng thái `03` 5.1, `line_edits` cùng transaction); thêm/gộp/tách/đổi thứ tự/xóa mềm/khôi phục; `rerecognize` (không ghi); `history`; sửa trang approved → `in_review`.
- Nghiệm thu: hai PATCH xung đột → 409 `LINE_VERSION_CONFLICT`; mọi thao tác có `line_edits` đúng `before/after`; đổi thứ tự không vi phạm UNIQUE; `text_original` không bao giờ đổi (test property-based bằng Hypothesis).

### 2.9 Duyệt trang & kích hoạt chỉ số
- Phụ thuộc: 2.8, 1.8. Tạo: `api/v1/pages.py` (approve/unapprove/confirm-all/review-session), `tasks/metric_tasks.compute_metrics` (gọi hàm `evaluation`, ghi `page_metrics`).
- Nghiệm thu: duyệt trang tạo `page_metrics` ≤ 5 s; còn `unreviewed` → 409 `PAGE_NOT_APPROVABLE`; unapprove xóa/đánh dấu chỉ số.

### 2.10 Sinh client TypeScript từ OpenAPI
- Tạo: `make gen-client` (openapi-typescript hoặc orval) → `frontend/src/api`; CI kiểm không lệch spec (`git diff --exit-code` sau khi sinh).

**Cổng GĐ2:** kịch bản integration `httpx` đầy đủ upload→OCR→sửa→duyệt→metrics.

---
# GIAI ĐOẠN 3 – Frontend

(Đọc `07-frontend.md` toàn bộ trước khi bắt đầu.)

### 3.1 Khung ứng dụng
- Vite, router, TanStack Query, Zustand, Tailwind, i18n, đăng nhập, route bảo vệ, refresh token, toast/error boundary.
- Nghiệm thu: đăng nhập/xuất; hết hạn token tự refresh; route theo vai trò.

### 3.2 Dự án, upload, chạy OCR, tiến độ
- Việc: danh sách/tạo dự án; upload kéo-thả; hộp thoại chạy; `useRunSocket` (kết nối lại backoff + đồng bộ `GET /runs/{id}`); nút hủy/thử lại.
- Nghiệm thu: tải 5 file, thấy tiến độ thời gian thực, thử lại trang lỗi.

### 3.3 Khung ảnh
- `ImageCanvas`, `PolygonLayer`: zoom (chuột/phím), pan, vừa khung, chọn polygon, hover.
- Nghiệm thu: 60 fps với 2480×3508 và 300 polygon (đo bằng Playwright trace/Performance); click chọn đúng dòng.

### 3.4 Danh sách dòng & đồng bộ
- `LineList` (virtualized), `LineEditor`, `LineCropPanel`; đồng bộ hai chiều mục 2.2.
- Nghiệm thu: focus dòng → ảnh tới đúng vị trí ≤ 150 ms; 300 dòng cuộn mượt.

### 3.5 Confidence & lọc
- Màu/biểu tượng, ngưỡng cấu hình, "chỉ dòng cần duyệt", gạch chân `suspect_tokens`.
- Nghiệm thu: đổi ngưỡng cập nhật tức thì; test `confidence.ts`.

### 3.6 Tự lưu, ngoại tuyến, xung đột
- `useAutosave`, hàng đợi IndexedDB, hộp thoại 409.
- Nghiệm thu: ngắt mạng 30 s không mất dữ liệu; thứ tự gửi đúng; dedupe.

### 3.7 Chỉnh hình học & hoàn tác
- `GeometryTools`: kéo, vẽ, xóa, gộp, tách, đổi thứ tự; undo/redo toàn phiên.
- Nghiệm thu: mỗi thao tác tạo đúng `line_edits` (kiểm bằng API history); undo/redo đối xứng.

### 3.8 Phím tắt → bảng ở `07` 2.6; Playwright mô phỏng đủ.
### 3.9 IME tiếng Việt → `07` 2.7; test composition.
### 3.10 Diff & văn bản liền mạch → `DiffView`, `FlowTextView`; test `textdiff.ts` 10 ca.
### 3.11 Xác nhận trang, thumbnail, so sánh run.
### 3.12 E2E toàn luồng: Playwright upload→OCR(FakeEngine)→sửa→duyệt→thấy chỉ số; chạy trong CI.

**Cổng GĐ3:** xem `08` mục 3.

---
# GIAI ĐOẠN 4 – Đánh giá & dashboard

### 4.1 Hoàn thiện chỉ số tiếng Việt
- Phụ thuộc: 1.8. Đọc: `06` mục 3.
- Việc: `tone_error_rate`, `accent_error_rate`, `confusions`, `confusable_pairs`, `error_breakdown` thô (để cộng được).
- Nghiệm thu: bảng ca `06` mục 9 (`classify`) đạt đủ.

### 4.2 Căn chỉnh & chỉ số phát hiện
- Tạo: `evaluation/{alignment,detection_metrics}.py`. Đọc: `06` mục 2, 4.
- Việc: phân loại dòng (thường/xóa/vẽ tay) → ref/hyp; Hungarian trên ma trận IoU; P/R/F1 ở 0.5 và 0.75.
- Nghiệm thu: test: khớp hoàn hảo, dòng xóa (FP), dòng vẽ tay (FN), gộp, tách, IoU biên 0.5; mẫu số 0 → `None`.

### 4.3 Calibration
- Tạo: `evaluation/calibration.py`. Việc: ECE, bins, AUROC, gợi ý `threshold_review`/`threshold_vlm`, cảnh báo mẫu nhỏ.
- Nghiệm thu: ECE dữ liệu tổng hợp sai số ≤ 0.01; gợi ý ngưỡng đúng trên dữ liệu có đáp án biết trước.

### 4.4 Job metrics & tổng hợp
- Tạo: `evaluation/{aggregate,stats}.py`, API `/…/metrics*` (xem `04` 3.6), `metric_version`, lệnh `recompute`.
- Nghiệm thu: số liệu khớp tính tay trên 3 trang (bảng đối chiếu trong PR); micro ≠ macro đúng; sửa trang đã duyệt → tính lại.

### 4.5 Dashboard
- `features/metrics` (9 khối `06` mục 8), bộ lọc URL, trạng thái rỗng/lỗi/mẫu nhỏ, link từ trang tệ nhất tới màn duyệt.
- Nghiệm thu: lọc/nhóm hoạt động; Playwright kiểm các khối hiển thị với dữ liệu seed.

### 4.6 Xuất CSV/JSON chỉ số (UTF-8 BOM; mở đúng bằng Excel).

---
# GIAI ĐOẠN 5 – Hybrid, Benchmark, Xuất, Tối ưu

### 5.1 Engine VLM
- Phụ thuộc: 1.7. Đọc: `05` Bước 4.
- Tạo: `recognize/vlm_engine.py`, `resources/vlm_prompt_vi.txt`, `postprocess/vlm_guard.py`.
- Việc: nạp qua `transformers`/vLLM theo YAML; prompt cố định; `temperature=0`; guard chống ảo giác; `FakeVLM` cho test.
- Nghiệm thu: trên bộ vàng, hybrid giảm CER ≥ 20% tương đối so với `balanced` (ghi số liệu thật; nếu không đạt, mở ADR đề xuất).

### 5.2 Định tuyến hybrid
- Việc: `select_for_vlm` (confidence, suspect_tokens, độ dài bất thường, giới hạn `max_fraction`); lưu `alt_text`; hiển thị nguồn `vlm` ở UI.
- Nghiệm thu: tỷ lệ dòng VLM ≤ giới hạn; thời gian/trang đạt NFR-02.

### 5.3 Benchmark
- Tạo: `api/v1/benchmark.py`, `tasks/benchmark_tasks.py`, `scripts/benchmark_cli.py`, trang `/benchmark`.
- Việc: tập đóng băng; chạy nhiều profile không ghi đè chỉnh sửa; báo cáo Markdown/CSV; Wilcoxon + bootstrap.
- Nghiệm thu: chạy lặp lại với cùng seed cho kết quả giống nhau.

### 5.4 Xuất tài liệu
- Tạo: `tasks/export_tasks.py`, `services/exporters/{txt,docx,pdf,json,hocr,alto}.py`.
- Việc: `only_approved`; searchable PDF (ảnh + lớp text vô hình đúng vị trí, hỗ trợ font Unicode tiếng Việt); DOCX giữ đoạn theo `para_id`; hOCR/ALTO hợp lệ schema.
- Nghiệm thu: mở được bằng Word/Acrobat; tìm kiếm tiếng Việt có dấu trong PDF hoạt động; hOCR validate.

### 5.5 Xuất dữ liệu fine-tune
- Tạo: `scripts/export_finetune.py` + endpoint; `finetune/train_vietocr.py`, `finetune/README.md`.
- Việc: cắt ảnh dòng theo polygon cuối cùng, nhãn = văn bản hiệu lực NFC; chia train/val theo **trang** (không rò rỉ), seed cố định; định dạng VietOCR (`img/…` + file annotation `đường_dẫn\tnhãn`) và PaddleOCR rec (`label.txt`).
- Nghiệm thu: script huấn luyện chạy được trên tập xuất nhỏ; không có trang nào xuất hiện ở cả train và val.

### 5.6 Tối ưu hiệu năng
- Cache, batch, giới hạn thread, nạp model lười, profiling; đạt NFR-02/03 trên phần cứng đã chốt.

---
# GIAI ĐOẠN 6 – Hoàn thiện & phát hành

### 6.1 Rà soát bảo mật theo `12-security-risks.md` (bandit, pip-audit, npm audit, Trivy); sửa lỗi cao/trung bình.
### 6.2 Kiểm thử tải: 200 trang xếp hàng, 3 worker; k6/Locust cho API; báo cáo.
### 6.3 Tài liệu người dùng & vận hành: README, `docs/user-guide.md`, `docs/add-engine.md`, `docs/runbook.md`.
### 6.4 Dữ liệu demo: `scripts/seed_demo.py` tạo dự án, tài liệu, kết quả, chỉnh sửa, chỉ số.
### 6.5 Phát hành v1.0: tag, image lên registry, CHANGELOG, release notes.
