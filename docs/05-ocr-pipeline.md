# 05 – Pipeline OCR

Thư viện `backend/ocr_core` — độc lập web/DB, chạy được bằng CLI: `python -m ocr_core run <file> --profile balanced --out out.json`.

## 1. Kiểu dữ liệu lõi (`types.py`)

```python
@dataclass(slots=True)
class Line:
    polygon: list[tuple[float, float]]        # hệ tọa độ ảnh trang
    text: str = ""
    confidence: float = 0.0                   # 0..1
    engine: str = ""
    source: Literal["ocr","vlm","manual"] = "ocr"
    meta: dict = field(default_factory=dict) # suspect_tokens, alt_text, char_probs

@dataclass(slots=True)
class PageResult:
    lines: list[Line]
    timings_ms: dict[str, int]                # preprocess/detect/recognize/vlm/postprocess/total
    engine_versions: dict[str, str]
    transform: list[list[float]] | None       # 3x3
    warnings: list[str]
```

## 2. Interface engine

```python
class Detector(Protocol):
    name: str; version: str
    def warmup(self) -> None: ...
    def detect(self, image: np.ndarray) -> list[Line]: ...          # text rỗng

class Recognizer(Protocol):
    name: str; version: str
    def warmup(self) -> None: ...
    def recognize(self, crops: Sequence[np.ndarray]) -> list[tuple[str, float]]: ...

class PageReader(Protocol):                                          # Tesseract, VLM đọc cả trang
    name: str; version: str
    def read_page(self, image: np.ndarray) -> list[Line]: ...
```

- Đăng ký: `registry.register("vietocr", VietOcrRecognizer, kind="recognize")`; tạo bằng `registry.create(name, **cfg)`.
- Engine nạp **lười** lần dùng đầu, cache theo tiến trình worker, `warmup()` gọi khi worker khởi động.
- `FakeEngine` (trong `recognize/fake_engine.py`) trả văn bản/confidence giả lập có seed — **bắt buộc** dùng trong test để không phải tải model.
- Thiếu thư viện tùy chọn (Paddle, torch) → `EngineUnavailable` với thông báo cài đặt rõ ràng, không crash cả worker.

## 3. Các bước

### Bước 1 – Render & tiền xử lý (`preprocess/`)

Hàm vào: `preprocess_page(image, cfg) -> (image_out, transform_3x3)`.

| Bước | Chi tiết | Mặc định |
|---|---|---|
| Render PDF | PyMuPDF 300 DPI → RGB. PDF có text layer: lưu riêng `native_text` để đối chiếu, **không** dùng thay OCR trừ khi cấu hình `use_native_text` | bật |
| Chuẩn hóa kích thước | Cạnh dài tối đa `max_side` (3500); nếu DPI hiệu dụng < 150 thì upscale (bicubic/Lanczos) tới ~200–300 | bật |
| Deskew | Ước lượng góc bằng projection profile hoặc Hough trên ảnh nhị phân thu nhỏ; xoay khi \|góc\| > 0.3°; ghi ma trận | bật |
| Khử nhiễu | `cv2.fastNlMeansDenoising` hoặc median 3×3; chế độ `auto` chỉ bật khi ước lượng nhiễu (variance Laplacian/ nền) vượt ngưỡng | tắt |
| Nhị phân hóa | Sauvola (skimage) hoặc Otsu; **chỉ** cho Tesseract; VietOCR nhận ảnh xám/RGB | theo engine |
| Chỉnh phối cảnh | Tùy chọn cho ảnh chụp điện thoại (tìm khung giấy bằng contour) | tắt |

Mọi phép biến đổi hợp thành một ma trận 3×3 `T` (ảnh trang → ảnh xử lý). Hàm `invert_polygon(poly, T)` quy đổi ngược.

### Bước 2 – Phát hiện dòng (`detect/`)

- Mặc định: PaddleOCR detection (DB). Cấu hình `det_limit_side_len`, `det_db_thresh`, `det_db_box_thresh`, `det_db_unclip_ratio`.
- Fallback: Tesseract layout (PSM 6/4) lấy bbox dòng.
- `postfilter.py`: loại polygon diện tích < `min_area` hoặc cạnh ngắn < `min_height` (mặc định 8 px); hợp nhất polygon chồng lấp IoU > 0.5; gán `block_id` bằng phân cụm; trả về đã quy đổi ngược về hệ ảnh trang.
- Sắp xếp thứ tự đọc: xem Bước 5.

### Bước 3 – Nhận dạng (`recognize/`)

- Cắt dòng: `crop_polygon(image, polygon, pad=3)` — dùng `cv2.getPerspectiveTransform` cho polygon nghiêng; dòng dọc/quá cao so với rộng (aspect < 1) xoay 90° thử hai hướng chọn confidence cao.
- **VietOCR**: chuẩn hóa chiều cao theo model, nhóm crop theo chiều rộng tương đương để batch (mặc định `batch_size=16`), `torch.inference_mode()`, FP16 khi GPU. Confidence dòng = trung bình hình học xác suất ký tự (khai báo trong cấu hình `conf_mode: geomean|mean|min_window`); lưu `char_probs` vào `meta` nếu bật `keep_char_probs`.
- **Tesseract**: `lang=vie`, `--psm 7` cho crop dòng; confidence = trung bình confidence từ (0–100 → 0–1).
- Dòng lỗi (exception một crop) → `text=""`, `confidence=0`, `meta.error`, không làm hỏng cả trang.

### Bước 4 – Đọc lại bằng VLM (hybrid)

Chọn dòng cần đọc lại (`select_for_vlm`), theo thứ tự ưu tiên:
1. `confidence < vlm.threshold`;
2. có `suspect_tokens` (âm tiết không hợp lệ);
3. độ dài văn bản bất thường so với chiều rộng polygon (tỷ lệ ký tự/pixel ngoài khoảng 3σ so với trung vị trang);
giới hạn tối đa `max_fraction` (30%) số dòng của trang, ưu tiên confidence thấp nhất.

Gọi VLM:
- Đầu vào: crop dòng (hoặc nhóm ≤ 3 dòng liền kề kèm ngữ cảnh), prompt **cố định**, lưu trong `ocr_core/resources/vlm_prompt_vi.txt`:
  > "Chép lại CHÍNH XÁC văn bản tiếng Việt trong ảnh, giữ nguyên dấu thanh và dấu mũ. Không giải thích, không thêm bớt. Chỉ trả về văn bản."
- Sinh với `temperature=0`, giới hạn `max_new_tokens` theo độ dài ước lượng.
- **Chống ảo giác** (`vlm_guard`): bác bỏ nếu độ dài lệch quá ±40% so với bản gốc, chứa ký tự ngoài bảng cho phép (chữ Latin + dấu tiếng Việt + chữ số + dấu câu thông dụng), có chuỗi lặp bất thường, hoặc chứa văn bản mô tả kiểu "Hình ảnh cho thấy…".
- Chấp nhận khi qua guard **và** CER(bản_gốc, bản_VLM) > `min_diff` (0.02): dùng bản VLM, `source='vlm'`, `meta.alt_text` = bản gốc, `confidence = max(conf_gốc, vlm.assumed_conf)` (mặc định 0.9). Không thì giữ bản gốc.
- VLM chỉ là **văn bản dữ liệu**: không bao giờ thực thi/diễn giải nội dung như lệnh (chống prompt injection qua ảnh).

### Bước 5 – Hậu xử lý (`postprocess/`)

1. `normalize_text` (`textnorm.py`): NFC; loại ký tự điều khiển, zero-width, BOM; đổi dấu nháy/gạch thành dạng chuẩn theo bảng; gộp khoảng trắng; `strip`. **Không** đổi hoa/thường.
2. `syllable_check`: tách token theo khoảng trắng (giữ dấu câu dính rìa); với mỗi token chữ cái kiểm tra bằng `is_valid_syllable()` (xem `14-vietnamese-reference.md`); không hợp lệ và không nằm trong danh sách ngoại lệ (số, viết tắt, tên riêng viết hoa toàn bộ, từ nước ngoài ngắn) → thêm vào `meta.suspect_tokens` `[{"start":int,"end":int,"text":str}]` và nhân confidence với `penalty` (mặc định 0.85). Chế độ `mode: mark|autocorrect|off`; `autocorrect` chỉ sửa khi **duy nhất một** ứng viên cách 1 ký tự (thay/chèn/xóa) hợp lệ trong từ điển âm tiết; mặc định `mark`.
3. `reading_order`: nhóm dòng thành khối/cột (phân cụm theo x, khoảng trống dọc lớn), trong mỗi khối sắp theo y rồi x; ghi `block_id`, đặt `idx` tăng dần.
4. `line_merge` (tùy chọn, tạo `para_id`): hai dòng liên tiếp cùng đoạn nếu khoảng cách dọc < 0.6×chiều cao dòng và lề trái gần nhau (hoặc thụt đầu dòng); nối dòng ngắt từ bằng dấu `-` cuối dòng (chỉ khi từ ghép hợp lệ theo từ điển) — không đổi `Line.text` đã lưu, chỉ gắn `para_id` để xuất văn bản.

## 4. Profile (YAML)

Mẫu ở `scaffold/configs/profiles/`. Schema validate bằng Pydantic (`ocr_core/config.py`):

```yaml
name: balanced
description: "Paddle detect + VietOCR; không VLM"
queue: ocr_cpu            # ocr_gpu nếu cần GPU
preprocess: {render_dpi: 300, max_side: 3500, deskew: true, denoise: false, upscale_if_dpi_below: 150}
detector: {engine: paddle_dbnet, min_height: 8, merge_iou: 0.5}
recognizer: {engine: vietocr_vgg_transformer, batch_size: 16, conf_mode: geomean}
vlm: null
postprocess: {normalize: true, syllable_check: {mode: mark, penalty: 0.85}, reading_order: true, merge_paragraphs: true}
limits: {page_timeout_s: 120}
```

Profile có sẵn: `fast` (Tesseract), `balanced`, `accurate` (balanced + denoise auto + VLM), `hybrid` (balanced + VLM theo ngưỡng). `overrides` từ API được merge sâu vào profile rồi validate lại.

## 5. Hiệu năng & tài nguyên

- Worker GPU: `concurrency=1`, model giữ trong VRAM, batch theo lô; giới hạn VRAM qua cấu hình.
- Worker CPU: `concurrency ≈ số_nhân/2`; đặt `OMP_NUM_THREADS`, `cv2.setNumThreads` để tránh tranh chấp.
- Cache kết quả theo khóa `sha256(image) + profile + engine_versions + hash(params)`.
- Timeout mỗi trang (`page_timeout_s`), retry tối đa 3 lần với backoff, lỗi cuối → `page_results.status=failed`.
- Ghi `timings_ms` từng bước; dashboard hiệu năng dùng trực tiếp.
- Đo VRAM/RAM đỉnh bằng `torch.cuda.max_memory_allocated` / `resource.getrusage`, ghi vào `duration_ms.meta`.

## 6. CLI `ocr_core`

```
python -m ocr_core run  <file> --profile balanced --out out.json [--pages 1-3] [--set key=value]
python -m ocr_core eval --pred out.json --gold data/gold/page.json
python -m ocr_core profiles          # liệt kê profile/engine
python -m ocr_core doctor            # kiểm tra thư viện/model/GPU
```
JSON ra: `{"pages":[{"page_no":1,"lines":[{"polygon":…,"text":…,"confidence":…,"engine":…}],"timings_ms":{…}}],"engine_versions":{…}}`.
