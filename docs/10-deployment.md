# 10 – Triển khai & vận hành

Các file mẫu thật nằm ở `scaffold/` (task 1.1 chép về `deploy/`, `Makefile`, `.github/`). **Kiểm tra phiên bản image/thư viện thực tế khi dựng**; mọi phiên bản phải khóa trong lockfile/tag cụ thể.

## 1. Môi trường

| Môi trường | Mục đích | Cách chạy |
|---|---|---|
| dev | Lập trình | `make dev` (Compose + hot reload API, `vite dev`) |
| ci | Kiểm thử | GitHub Actions + dịch vụ Postgres/Redis |
| staging | Thử với dữ liệu ẩn danh | Compose trên một máy chủ |
| prod | Vận hành | Compose (v1.0); Kubernetes là hướng mở rộng |

## 2. Dịch vụ Compose

| Service | Image/Build | Ghi chú |
|---|---|---|
| `postgres` | `postgres:15` | volume `pgdata`, healthcheck `pg_isready` |
| `redis` | `redis:7` | `appendonly yes` cho broker bền |
| `minio` | `minio/minio` | volume `miniodata`; job `minio-init` tạo bucket |
| `api` | `Dockerfile.api` | chạy `alembic upgrade head` rồi `uvicorn`; healthcheck `/ready` |
| `worker-cpu` | `Dockerfile.worker-cpu` | `-Q ocr_cpu,default`, `-c ${CPU_CONCURRENCY}` |
| `worker-gpu` | `Dockerfile.worker-gpu` (override GPU) | `-Q ocr_gpu -c 1` |
| `frontend` | `Dockerfile.frontend` | build tĩnh phục vụ bằng nginx; proxy `/api` và `/ws` tới `api` |

Chạy CPU: `docker compose -f deploy/docker-compose.yml up -d`.
Chạy GPU: thêm `-f deploy/docker-compose.gpu.yml` (cần NVIDIA Container Toolkit).

## 3. Biến môi trường (`deploy/.env.example`)

| Biến | Ý nghĩa | Mặc định |
|---|---|---|
| `DATABASE_URL` | Postgres (asyncpg) | — |
| `REDIS_URL` | Broker, pub/sub, cache | `redis://redis:6379/0` |
| `STORAGE_BACKEND` | `local` \| `s3` | `s3` |
| `S3_ENDPOINT`, `S3_BUCKET`, `S3_ACCESS_KEY`, `S3_SECRET_KEY`, `S3_REGION` | MinIO/S3 | — |
| `LOCAL_STORAGE_DIR` | Khi `local` | `/data/storage` |
| `JWT_SECRET` | **Bắt buộc đặt**, ≥ 32 ký tự ngẫu nhiên | — |
| `JWT_ACCESS_MIN`, `JWT_REFRESH_DAYS` | Hạn token | `30`, `7` |
| `CORS_ORIGINS` | Danh sách nguồn | URL frontend |
| `MODEL_DIR` | Trọng số model | `/models` |
| `DEFAULT_PROFILE` | | `balanced` |
| `MAX_UPLOAD_MB`, `MAX_PAGES_PER_DOC` | Giới hạn upload | `50`, `300` |
| `CPU_CONCURRENCY` | Tiến trình worker CPU | `4` |
| `PAGE_TIMEOUT_S` | Timeout mỗi trang | `120` |
| `ENABLE_VLM` | Bật hybrid | `false` |
| `ALLOW_CLOUD_ENGINES` | Cho phép engine gọi dịch vụ ngoài | `false` |
| `LOG_LEVEL` | | `INFO` |
| `RETENTION_PREPROCESSED_DAYS`, `RETENTION_EXPORT_DAYS` | Dọn dẹp | `30`, `7` |

App **fail fast** khi thiếu biến bắt buộc hoặc `JWT_SECRET` là giá trị mẫu.

## 4. Quản lý model

- Trọng số **không** nằm trong image. `make models` chạy `scripts/download_models.py` tải về volume `models`, kiểm checksum, ghi `models/manifest.json` (tên, nguồn, phiên bản, sha256, giấy phép).
- Danh sách model khai báo trong `ocr_core/configs/models.yaml` (nguồn tải, checksum). Phiên bản model được ghi vào `ocr_runs.engine_versions`.
- Khởi động worker: `warmup()` các engine của profile hàng đợi tương ứng; log thời gian nạp.

## 5. CI/CD (GitHub Actions)

`ci.yml` (mọi PR/push):
1. Backend: ruff, mypy (strict cho `ocr_core`, `evaluation`), import-linter, pytest + coverage (Postgres/Redis service).
2. Frontend: eslint, tsc, vitest, build.
3. Kiểm client OpenAPI không lệch (sinh lại rồi `git diff --exit-code`).
4. E2E Playwright (dùng `FakeEngine`).
5. Bảo mật: pip-audit, npm audit, Trivy quét image.

`gold.yml` (đêm hoặc nhãn `run-gold`): tải model + bộ vàng, chạy hồi quy chất lượng; **fail nếu** CER/WER/F1 xấu hơn `tests/gold_baseline.json` quá 0.5 điểm %.

`release.yml` (tag `v*`): build/đẩy image, tạo release notes từ CHANGELOG.

Quy ước: `main` luôn triển khai được; nhánh `feat/*`, `fix/*`; squash merge; Conventional Commits; bảo vệ nhánh (PR + CI xanh + 1 review).

## 6. Quy trình triển khai (prod, một máy chủ)

1. Chuẩn bị máy: Docker + Compose (+ NVIDIA Container Toolkit nếu GPU), mở cổng 443 (qua reverse proxy TLS).
2. `cp deploy/.env.example deploy/.env` và điền bí mật.
3. `make models` (một lần, hoặc khi đổi model).
4. `docker compose -f deploy/docker-compose.yml [-f deploy/docker-compose.gpu.yml] up -d`.
5. Tạo admin: `docker compose exec api python -m app.cli create-admin --email … `.
6. Kiểm: `/ready` 200; chạy `scripts/smoke_test.py` (upload 1 trang mẫu, OCR, kiểm kết quả).
7. Bật TLS bằng reverse proxy (Caddy/Traefik/nginx) phía trước.

**Nâng cấp:** `git pull` → build image → `docker compose up -d` (API tự chạy migration). Migration phải tương thích ngược một phiên bản để rolling được. **Rollback:** đổi tag image về bản cũ; migration `downgrade` chỉ dùng khi cần và đã sao lưu.

## 7. Sao lưu & khôi phục

- `pg_dump` hằng ngày (giữ 14 ngày) + đồng bộ bucket (`mc mirror`); kiểm tra khôi phục mỗi quý (kịch bản ghi ở `docs/runbook.md`).
- Dọn dẹp định kỳ (Celery beat): ảnh tiền xử lý > 30 ngày, file export > 7 ngày. **Không** xóa dữ liệu đã duyệt và `line_edits`.

## 8. Giám sát

- Log JSON (structlog) có `request_id`, `run_id`, `page_id`; không ghi nội dung tài liệu.
- Prometheus `/metrics`: độ dài hàng đợi, thời gian từng bước OCR (histogram), tỷ lệ lỗi/retry, số WebSocket, thời gian tính metrics; dashboard Grafana mẫu `deploy/grafana/`.
- Cảnh báo: hàng đợi tồn > 15 phút, worker chết, tỷ lệ trang lỗi > 5%, đĩa > 85%, `/ready` fail.

## 9. Kích thước tài nguyên gợi ý (hiệu chỉnh sau GĐ0)

| Quy mô | CPU | RAM | GPU | Ghi chú |
|---|---|---|---|---|
| Thử nghiệm | 8 nhân | 16 GB | — | profile fast/balanced |
| Nhóm nhỏ | 16 nhân | 32 GB | 1×(≥ 12 GB VRAM) | cả hybrid |
| Lớn hơn | nhiều máy | | nhiều GPU | tăng replica worker, tách DB/Redis |
