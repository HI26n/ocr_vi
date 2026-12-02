# 02 – Kiến trúc

## 1. Sơ đồ

```
React SPA (Vite, TS) ──HTTPS/WS──► FastAPI ──enqueue──► Redis (broker + pub/sub)
                                      │                      │ consume
                                      ▼                      ▼
                                 PostgreSQL           Celery workers (cpu / gpu)
                                      ▲                      │
                                      └──── Object storage (MinIO / disk) ◄──┘
```

## 2. Thành phần

| Thành phần | Trách nhiệm |
|---|---|
| Frontend | Upload, đối chiếu & sửa, dashboard, benchmark, quản trị |
| API (FastAPI) | REST, WebSocket tiến độ, xác thực, điều phối job, ghi chỉnh sửa |
| Worker (Celery) | Chạy pipeline OCR; hai hàng đợi `ocr_cpu`, `ocr_gpu`; hàng `default` cho tác vụ nhẹ (metrics, export) |
| PostgreSQL | Dữ liệu quan hệ + JSONB |
| Redis | Broker, pub/sub tiến độ, cache |
| Object storage | Ảnh gốc, ảnh trang, ảnh tiền xử lý, file xuất |
| `ocr_core` | Thư viện pipeline OCR, độc lập web/DB |
| `evaluation` | Thư viện chỉ số, độc lập web/DB |

## 3. Luồng xử lý

1. Upload: API kiểm tra file, lưu storage, tạo `document` + `pages` (PDF render ở worker `default`), trả ngay.
2. Chạy OCR: `POST /documents/{id}/runs` tạo `ocr_run`, mỗi trang một task vào hàng đợi theo profile (có VLM → `ocr_gpu`).
3. Worker: preprocess → detect → recognize → (VLM) → postprocess → ghi `page_results` + `ocr_lines`; phát sự kiện Redis.
4. API đẩy sự kiện qua WebSocket tới client.
5. Người dùng sửa: mỗi `PATCH` ghi `ocr_lines` + `line_edits` trong một transaction.
6. Duyệt trang: task `compute_metrics` (hàng `default`) tính và ghi `page_metrics`.
7. Dashboard tổng hợp từ `page_metrics`.

## 4. Quyết định kiến trúc (ADR)

| ADR | Quyết định | Lý do | Đánh đổi |
|---|---|---|---|
| ADR-01 | Celery + Redis | OCR chạy lâu, cần retry, scale ngang | Thêm hạ tầng |
| ADR-02 | Dòng chữ ở bảng riêng, polygon JSONB | Truy vấn/sửa theo dòng | JSONB khó index hình học |
| ADR-03 | Engine là plugin qua Protocol + registry | Thay/so sánh engine dễ | Phải duy trì adapter |
| ADR-04 | Hybrid: engine nhanh + VLM cho dòng yếu | Cân bằng chính xác/thời gian | Cần calibration |
| ADR-05 | Chỉ số tính từ bản người dùng duyệt | Không gán nhãn riêng | Phụ thuộc chất lượng duyệt |
| ADR-06 | Tách worker CPU/GPU | VLM cần GPU, phần còn lại chạy CPU | Hai image |
| ADR-07 | NFC là chuẩn lưu trữ | Tránh sai lệch so sánh | Phải chuẩn hóa ở mọi cửa vào |
| ADR-08 | Xóa mềm dòng (`deleted`) | Cần cho chỉ số phát hiện | Lọc ở mọi truy vấn |

## 5. Cấu trúc repository

```
vietocr-studio/
├── .github/{copilot-instructions.md, workflows/ci.yml, workflows/release.yml}
├── docs/                         # bộ tài liệu này
├── backend/
│   ├── pyproject.toml
│   ├── alembic/ (+ alembic.ini)
│   ├── app/
│   │   ├── main.py  config.py  deps.py  logging.py
│   │   ├── api/v1/{auth,projects,documents,pages,runs,lines,metrics,benchmark,exports,engines,system}.py
│   │   ├── models/   schemas/   services/   storage/{base,local,s3}.py
│   │   ├── ws/       tasks/{celery_app,ocr_tasks,metric_tasks,export_tasks}.py
│   ├── ocr_core/
│   │   ├── types.py  registry.py  pipeline.py  textnorm.py  config.py
│   │   ├── preprocess/{render_pdf,deskew,denoise,upscale,binarize,transform}.py
│   │   ├── detect/{paddle_detector,tesseract_detector,postfilter}.py
│   │   ├── recognize/{vietocr_engine,tesseract_engine,vlm_engine,fake_engine}.py
│   │   ├── postprocess/{normalize,syllable_check,reading_order,line_merge}.py
│   │   ├── resources/{vi_syllables.txt,vi_rules.py}
│   │   ├── configs/profiles/*.yaml
│   │   └── __main__.py           # CLI: python -m ocr_core run ...
│   ├── evaluation/
│   │   ├── text_metrics.py  viet_metrics.py  detection_metrics.py
│   │   ├── alignment.py  calibration.py  aggregate.py  stats.py
│   ├── scripts/{download_models.py,benchmark_cli.py,export_finetune.py,seed_demo.py}
│   └── tests/{unit,integration,fixtures,gold_baseline.json}
├── frontend/
│   ├── package.json  vite.config.ts  tsconfig.json  tailwind.config.ts
│   └── src/{api,features/{auth,projects,upload,runs,review,metrics,benchmark,settings},components,hooks,store,lib,i18n}  + e2e/
├── finetune/{train_vietocr.py,README.md}
├── deploy/{docker-compose.yml,docker-compose.gpu.yml,Dockerfile.*,nginx.conf,.env.example}
├── data/{samples,gold}/
├── Makefile
└── README.md
```

**Quy tắc phụ thuộc (kiểm bằng `import-linter` trong CI):**
- `ocr_core` và `evaluation` KHÔNG import `app`.
- `app/api` chỉ gọi `app/services`; `services` gọi `models`, `storage`, `ocr_core`, `evaluation`.
- `app/tasks` gọi `services` và `ocr_core`; không gọi `api`.

## 6. Công nghệ

Khóa phiên bản bằng lockfile; dùng bản ổn định mới nhất lúc bắt đầu.

| Lớp | Công nghệ |
|---|---|
| Backend | Python 3.11+, FastAPI, Pydantic v2, Uvicorn, SQLAlchemy 2 (async), Alembic, Celery, Redis, structlog, prometheus-client |
| CSDL / lưu trữ | PostgreSQL 15+, MinIO (S3) hoặc đĩa cục bộ |
| Ảnh | OpenCV, Pillow, scikit-image, PyMuPDF |
| Phát hiện | PaddleOCR (detection DB) ; fallback Tesseract layout |
| Nhận dạng | VietOCR; Tesseract 5 `vie` |
| VLM (tùy chọn) | Model VLM mã nguồn mở qua `transformers`/vLLM, cấu hình YAML |
| Đánh giá | jiwer, rapidfuzz, numpy, scipy, scikit-learn |
| Xuất | python-docx, PyMuPDF/reportlab (searchable PDF), lxml (hOCR/ALTO) |
| Frontend | React 18, TypeScript, Vite, TanStack Query, Zustand, Tailwind, react-konva (hoặc SVG overlay + OpenSeadragon), Recharts/ECharts, react-hotkeys-hook |
| Test | pytest, pytest-asyncio, httpx, testcontainers, Vitest, RTL, Playwright |
| Chất lượng | Ruff, mypy, import-linter, ESLint, Prettier, pre-commit |
| Đóng gói | Docker, Docker Compose, GitHub Actions |

## 7. Cấu hình ứng dụng

Tất cả qua biến môi trường (Pydantic Settings) — xem `10-deployment.md`. Cấu hình engine/profile qua YAML trong `ocr_core/configs`, có validate bằng Pydantic khi khởi động; sai thì **fail fast**.
