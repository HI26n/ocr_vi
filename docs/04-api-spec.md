# 04 – Đặc tả API

Tiền tố `/api/v1`. JSON UTF-8. OpenAPI tự sinh tại `/docs` và `/openapi.json`; client TypeScript sinh từ đó (`make gen-client`). Thời gian ISO-8601 UTC.

## 1. Quy ước

- **Xác thực:** `Authorization: Bearer <access_token>` (JWT). Access token ngắn hạn (mặc định 30 phút), refresh token 7 ngày.
- **Phân trang:** `?limit=` (mặc định 50, tối đa 200) + `?cursor=`; phản hồi `{items:[...], next_cursor:string|null}`.
- **Lỗi:** HTTP status phù hợp + body
  ```json
  {"error": {"code": "LINE_VERSION_CONFLICT", "message": "…", "details": {}}}
  ```
- **Idempotency:** `POST` tạo run/export hỗ trợ header `Idempotency-Key`.
- **Khóa lạc quan:** `PATCH /lines/{id}` yêu cầu `If-Match: <version>`; sai → 409.
- **Quyền:** `viewer` đọc; `operator` upload/chạy OCR/xuất; `reviewer` sửa/duyệt; `admin` mọi thứ + cấu hình/người dùng.

## 2. Mã lỗi

| Code | HTTP | Ý nghĩa |
|---|---|---|
| `UNAUTHENTICATED` | 401 | Thiếu/hết hạn token |
| `FORBIDDEN` | 403 | Không đủ quyền |
| `NOT_FOUND` | 404 | Không tồn tại |
| `INVALID_FILE_TYPE` | 415 | Magic bytes không khớp loại cho phép |
| `FILE_TOO_LARGE` | 413 | Vượt `MAX_UPLOAD_MB` |
| `TOO_MANY_PAGES` | 422 | Vượt `MAX_PAGES_PER_DOC` |
| `VALIDATION_ERROR` | 422 | Dữ liệu sai (kèm `details`) |
| `LINE_VERSION_CONFLICT` | 409 | `If-Match` không khớp |
| `PAGE_NOT_APPROVABLE` | 409 | Còn dòng `unreviewed` khi duyệt |
| `RUN_NOT_CANCELLABLE` | 409 | Run đã kết thúc |
| `PROFILE_UNKNOWN` | 422 | Profile không tồn tại |
| `ENGINE_UNAVAILABLE` | 503 | Engine/GPU không sẵn sàng |
| `EXPORT_FAILED` | 500 | Lỗi tạo file xuất |

## 3. Endpoint

### 3.1 Auth
| Method & path | Body → Response |
|---|---|
| `POST /auth/login` | `{email,password}` → `{access_token,refresh_token,token_type,user}` |
| `POST /auth/refresh` | `{refresh_token}` → `{access_token}` |
| `GET /auth/me` | → `User` |
| `POST /users` (admin) | `{email,password,display_name,role}` → `User` |
| `GET /users`, `PATCH /users/{id}` (admin) | quản lý người dùng |

### 3.2 Dự án & tài liệu
| Method & path | Mô tả |
|---|---|
| `GET /projects` / `POST /projects` | Danh sách (kèm thống kê tiến độ duyệt) / tạo `{name,description?,default_profile?}` |
| `GET/PATCH/DELETE /projects/{id}` | Chi tiết/sửa/xóa (xóa cascade, cần xác nhận phía UI) |
| `POST /projects/{id}/documents` | multipart `files[]` → `Document[]`; mỗi file: kiểm tra magic bytes, kích thước; PDF render trang ở task nền (document `status=processing` đến khi xong) |
| `GET /projects/{id}/documents` | Danh sách phân trang |
| `GET /documents/{id}` / `DELETE /documents/{id}` | Chi tiết / xóa |
| `PATCH /documents/{id}` | `{doc_type?}` |
| `GET /documents/{id}/pages` | `Page[]` kèm `review_status`, số dòng, `n_unreviewed` |
| `GET /pages/{id}/image?variant=original\|preprocessed&max_side=` | Ảnh; `ETag`/`Cache-Control`; `max_side` để lấy bản thu nhỏ |
| `GET /pages/{id}/tiles/{z}/{x}/{y}.jpg` | (Tùy chọn) tile DeepZoom |

### 3.3 Chạy OCR
| Method & path | Mô tả |
|---|---|
| `POST /documents/{id}/runs` | Body `RunCreate{profile, page_ids?, overrides?}` → `Run`. `overrides` là dict ghi đè tham số profile (validate theo schema profile) |
| `GET /documents/{id}/runs` | Danh sách run |
| `GET /runs/{id}` | `Run` + thống kê `{queued,running,done,failed}` |
| `POST /runs/{id}/cancel` | Hủy các task chưa chạy |
| `POST /runs/{id}/retry-failed` | Chạy lại trang lỗi |
| `GET /runs/{a}/diff/{b}?page_id=` | So sánh hai run (diff theo dòng) |

### 3.4 Kết quả & chỉnh sửa
| Method & path | Mô tả |
|---|---|
| `GET /pages/{id}/result?run_id=` | `PageResultOut` (mặc định run `done` mới nhất); chỉ dòng không `deleted`, trừ khi `include_deleted=true` |
| `PATCH /lines/{id}` | `LinePatch{text_corrected?, polygon?, line_status?}` + `If-Match`. Trả `Line` mới (kèm `version`). Một PATCH có thể đổi nhiều trường → ghi nhiều `line_edits` |
| `POST /pages/{id}/lines` | Thêm dòng thủ công `{polygon, text?}`; nếu `text` rỗng, worker `rerecognize` điền sau (trả ngay dòng, `meta.pending=true`) |
| `POST /pages/{id}/lines/merge` | `{line_ids:[...]}` (liền kề) → dòng mới |
| `POST /lines/{id}/split` | `{char_offset}` → hai dòng |
| `POST /pages/{id}/lines/reorder` | `{order:[line_id,...]}` (đủ mọi dòng hiện hữu) |
| `DELETE /lines/{id}` / `POST /lines/{id}/restore` | Xóa mềm / khôi phục |
| `POST /lines/{id}/rerecognize` | `{engine}` → đọc lại dòng (đồng bộ nếu engine nhẹ, hoặc `202` + task) → trả đề xuất `{text,confidence}`; **không tự ghi** vào dòng (client quyết định PATCH) |
| `GET /lines/{id}/history` | `line_edits` của dòng |

### 3.5 Duyệt
| Method & path | Mô tả |
|---|---|
| `POST /pages/{id}/confirm-all` | Đặt mọi dòng `unreviewed` thành `confirmed` (ghi `line_edits`) |
| `POST /pages/{id}/approve` | `review_status=approved`, kích hoạt `compute_metrics`; 409 `PAGE_NOT_APPROVABLE` nếu còn `unreviewed` |
| `POST /pages/{id}/unapprove` | Về `in_review` |
| `POST /pages/{id}/review-session` | `{event:"open"\|"heartbeat"\|"close"}` → ghi thời gian duyệt |

### 3.6 Chỉ số
| Method & path | Mô tả |
|---|---|
| `GET /pages/{id}/metrics` | `PageMetrics` (tạm tính nếu chưa approved, kèm cờ `provisional:true`; tính nhanh trong request) |
| `GET /documents/{id}/metrics` | Tổng hợp theo tài liệu |
| `GET /projects/{id}/metrics?group_by=engine\|profile\|doc_type\|day\|week&from=&to=&engine=&profile=` | Chuỗi/nhóm tổng hợp (trọng số theo số ký tự GT) kèm `n` và CI bootstrap |
| `GET /projects/{id}/metrics/errors?top=20` | Top ký tự/âm tiết hay nhầm; ma trận nhầm dấu |
| `GET /projects/{id}/metrics/worst-pages?limit=20` | Trang CER cao nhất |
| `GET /projects/{id}/metrics/calibration?engine=` | Bin reliability, ECE, AUROC, ngưỡng gợi ý |
| `GET /projects/{id}/metrics/performance` | s/trang, p50/p95, phân rã bước, tỷ lệ dòng VLM |
| `GET /projects/{id}/metrics/export?format=csv\|json` | Tải chỉ số |

### 3.7 Benchmark
| Method & path | Mô tả |
|---|---|
| `POST /benchmarks/sets` | `{name, page_ids}` → đóng băng snapshot GT |
| `GET /benchmarks/sets`, `GET /benchmarks/sets/{id}` | |
| `POST /benchmarks/runs` | `{set_id, profiles:[...]}` → `BenchmarkRun` |
| `GET /benchmarks/runs/{id}` | Trạng thái + `summary` (bảng chỉ số theo profile, kiểm định thống kê) |
| `GET /benchmarks/runs/{id}/report?format=md\|csv` | Báo cáo |

### 3.8 Xuất
| Method & path | Mô tả |
|---|---|
| `POST /documents/{id}/exports` | `{format: txt\|docx\|pdf\|json\|hocr\|alto, run_id?, only_approved?:bool}` → `ExportJob` |
| `POST /projects/{id}/finetune-exports` | `{format: vietocr\|paddle, only_approved:true, val_ratio:0.1, seed:42}` → `ExportJob` |
| `GET /exports/{id}` / `GET /exports/{id}/download` | Trạng thái / tải (URL ký hoặc stream) |

### 3.9 Hệ thống
| Method & path | Mô tả |
|---|---|
| `GET /engines`, `GET /profiles` | Engine/profile khả dụng (kèm trạng thái GPU) |
| `PATCH /engines/{name}` (admin) | Bật/tắt, đổi cấu hình |
| `GET /health` | Liveness; `GET /ready` kiểm DB/Redis/storage |
| `GET /metrics` | Prometheus |

## 4. Schema chính (Pydantic)

```python
class Point(BaseModel): ...            # tuple[float, float]
Polygon = list[tuple[float, float]]    # >= 4 điểm

class LineOut(BaseModel):
    id: UUID; idx: int; polygon: Polygon; bbox: tuple[float,float,float,float]
    text_original: str; text_corrected: str | None
    text: str                          # hiệu lực = text_corrected ?? text_original
    confidence: float | None; engine: str; source: Literal["ocr","vlm","manual"]
    line_status: Literal["unreviewed","edited","confirmed","deleted"]
    is_manual: bool; meta: dict; version: int

class LinePatch(BaseModel):
    text_corrected: str | None = None  # None = không đổi; "" hợp lệ
    polygon: Polygon | None = None
    line_status: Literal["confirmed","unreviewed"] | None = None

class PageOut(BaseModel):
    id: UUID; page_no: int; width: int; height: int
    review_status: Literal["unreviewed","in_review","approved"]; version: int

class PageResultOut(BaseModel):
    page: PageOut; run: RunOut; lines: list[LineOut]

class RunCreate(BaseModel):
    profile: str; page_ids: list[UUID] | None = None; overrides: dict | None = None

class PageMetrics(BaseModel):
    cer: float; wer: float; cer_no_diacritics: float
    tone_error_rate: float | None; accent_error_rate: float | None
    exact_line_rate: float; edited_line_rate: float
    det_precision: float; det_recall: float; det_f1: float
    n_chars_gt: int; n_words_gt: int; n_lines_gt: int
    error_breakdown: dict; confusions: dict
    provisional: bool; metric_version: str
```

Để phân biệt "không gửi" với "đặt null" trong `LinePatch`, dùng `model_fields_set`.

## 5. WebSocket

`WS /ws/runs/{run_id}?token=<access_token>` — server chỉ gửi:

```json
{"type":"page_started","run_id":"…","page_id":"…"}
{"type":"page_progress","run_id":"…","page_id":"…","stage":"detect|recognize|vlm|postprocess","percent":60}
{"type":"page_done","run_id":"…","page_id":"…","n_lines":42,"duration_ms":6400}
{"type":"page_failed","run_id":"…","page_id":"…","error":"…","will_retry":true}
{"type":"run_done","run_id":"…","stats":{"done":12,"failed":0,"cancelled":0}}
{"type":"metrics_ready","page_id":"…"}
```
Kênh Redis: `run:{run_id}`. Client tự kết nối lại (backoff) và khi nối lại gọi `GET /runs/{id}` để đồng bộ. Ngoài ra `WS /ws/projects/{id}` phát `document_ready`, `metrics_ready`.

## 6. Hợp đồng hành vi quan trọng

1. `PATCH /lines/{id}` ghi `ocr_lines` + `line_edits` + tăng `version` trong **một transaction**; không chờ tính chỉ số.
2. Mọi chuỗi nhận vào được `normalize_text()`; client gửi gì cũng lưu NFC.
3. Sửa dòng của trang `approved` → trang tự về `in_review`.
4. Đọc `result` luôn trả `lines` theo `idx` tăng dần.
5. Không endpoint nào ghi đè `text_original`.
6. Upload: kiểm tra **magic bytes** (không tin `Content-Type`/đuôi file); PDF có JavaScript/embedded file → từ chối hoặc loại bỏ theo cấu hình.
