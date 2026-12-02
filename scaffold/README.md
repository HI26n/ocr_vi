# scaffold/

File cấu hình khởi đầu; task 1.1 chép về đúng vị trí trong repo:

| Từ | Đến |
|---|---|
| `deploy/*` | `deploy/` |
| `Makefile` | `Makefile` (gốc) |
| `.github-ci.yml` | `.github/workflows/ci.yml` |
| `backend/pyproject.toml` | `backend/pyproject.toml` |
| `configs/profiles/*.yaml`, `configs/models.yaml` | `backend/ocr_core/configs/` |
| `sql/001_init.sql` | tham chiếu cho Alembic `0001` (task 2.2) |
| `schemas/gold_page.schema.json` | `backend/ocr_core/schemas/` (dùng bởi `validate_gold.py`) |

Lưu ý: tên extra (`api`, `worker`, `ocr-cpu`, `ocr-gpu`, `vlm`) và phiên bản base image CUDA chỉ là điểm khởi đầu — kiểm tra tương thích thực tế giữa paddlepaddle, torch và CUDA khi dựng (task 1.9, 5.6).
