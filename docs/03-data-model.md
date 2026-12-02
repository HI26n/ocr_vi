# 03 – Mô hình dữ liệu

DDL đầy đủ, chạy được: `scaffold/sql/001_init.sql`. Task 2.2 chuyển thành SQLAlchemy models + Alembic migration `0001` (**giữ nguyên tên bảng/cột/enum**). Tài liệu này giải thích ngữ nghĩa và ràng buộc.

## 1. Sơ đồ quan hệ

```
users ─< projects ─< documents ─< pages
                         │           │
                         └─< ocr_runs ─< page_results >─ pages
                                          │
                                          ├─< ocr_lines ─< line_edits >─ users
                                          └── page_metrics (1-1)
benchmark_sets ─< benchmark_runs        export_jobs        engine_configs
```

## 2. Quy ước chung

- Khóa chính UUID (`gen_random_uuid()`); thời gian `timestamptz` (UTC).
- Mọi chuỗi văn bản người dùng/OCR vào DB đã qua `normalize_text()` (NFC).
- Xóa dòng là **xóa mềm** (`line_status='deleted'`); không DELETE vật lý trừ khi xóa cả tài liệu.
- Truy vấn hiển thị/ xuất / chỉ số mặc định **loại** dòng `deleted`; riêng chỉ số phát hiện cần cả dòng `deleted` (xem 06-evaluation).

## 3. Ngữ nghĩa các cột quan trọng

| Cột | Ý nghĩa |
|---|---|
| `ocr_lines.text_original` | Văn bản engine trả về sau hậu xử lý. **Bất biến** (trigger chặn UPDATE). Dòng vẽ tay (`is_manual`) có `text_original` = kết quả `rerecognize` hoặc chuỗi rỗng |
| `ocr_lines.text_corrected` | NULL = chưa sửa. Khác NULL = người dùng đã sửa (kể cả sửa về đúng bằng bản gốc thì đặt NULL và `line_status='confirmed'`) |
| `ocr_lines.line_status` | `unreviewed` (chưa động tới) → `edited` (đã sửa văn bản) / `confirmed` (xác nhận không sửa) / `deleted` |
| `ocr_lines.orig_polygon` | Polygon engine phát hiện, lưu lần đầu khi người dùng chỉnh hình học (cần cho chỉ số phát hiện) |
| `ocr_lines.meta` | `{"suspect_tokens":[...], "alt_text":"...", "char_probs":[...]}` |
| `ocr_lines.version` | Tăng mỗi lần PATCH; dùng cho `If-Match` |
| `pages.version` | Tăng mỗi lần đổi tập dòng (thêm/xóa/gộp/tách/đổi thứ tự) |
| `pages.review_status` | `approved` là điều kiện để tính chỉ số/xuất dữ liệu huấn luyện |
| `page_results.transform` | Ma trận 3x3 biến ảnh trang → ảnh tiền xử lý (để quy đổi tọa độ) |
| `page_metrics.metric_version` | Chuỗi gồm phiên bản mã + cờ cấu hình (vd `v1;case=keep;punct=keep;iou=0.5`) |

## 4. Quy ước tọa độ

- Mọi `polygon`/`bbox` tính theo **pixel của ảnh trang đã render** (`pages.image_key`), gốc góc trên-trái, x sang phải, y xuống dưới.
- `polygon`: danh sách ≥ 4 điểm `[[x,y],...]` theo chiều kim đồng hồ bắt đầu từ góc trên-trái.
- `bbox` = `[x_min, y_min, x_max, y_max]` suy ra từ polygon (service tự tính, client không gửi).
- Nếu tiền xử lý đổi hình học (deskew/crop/upscale), engine phải quy đổi ngược về hệ ảnh trang bằng `transform` **trước khi** trả `Line`.

## 5. Quy tắc nghiệp vụ trên dữ liệu

1. **Sửa văn bản**: `text_corrected = normalize(new)`; nếu `normalize(new) == text_original` → đặt `text_corrected=NULL`, `line_status='confirmed'`; ngược lại `line_status='edited'`. Ghi `line_edits(action='text')`.
2. **Gộp dòng** (chọn 2+ dòng liền kề theo `idx`): tạo dòng mới (giữ `source` của dòng đầu tiên) với polygon = bao lồi các polygon, `text_original` = nối bằng khoảng trắng các `text_original`, `text_corrected` = nối các văn bản hiệu lực (`COALESCE(text_corrected,text_original)`); các dòng cũ đặt `deleted`; ghi `line_edits(action='merge', before=[ids...], after={new_id})` cho từng dòng cũ và dòng mới.
3. **Tách dòng**: dòng gốc → `deleted`; tạo hai dòng mới với polygon chia theo tỷ lệ ký tự tại vị trí tách; ghi `line_edits(action='split')`.
4. **Đổi thứ tự**: cập nhật `idx` trong một transaction (ràng buộc UNIQUE deferrable); ghi `line_edits(action='reorder', before=[{id,idx}], after=[...])`.
5. **Duyệt trang** (`approve`): yêu cầu không còn dòng `unreviewed` hoặc dùng `confirm-all` trước. Đặt `review_status='approved'`, phát task `compute_metrics`.
6. **Sửa trang đã approved**: tự chuyển về `in_review`, xóa/đánh dấu cũ `page_metrics`; duyệt lại thì tính lại.
7. **Hoàn tác/làm lại**: client phát lại ngược `line_edits` bằng chính các API sửa (không có endpoint undo riêng); mỗi thao tác hoàn tác cũng tạo `line_edits` mới.

## 6. Định dạng JSON chuẩn của bộ vàng (`data/gold/*.json`)

Schema: `scaffold/schemas/gold_page.schema.json`.

```json
{
  "image": "scan_0001.png",
  "doc_type": "van_ban_hanh_chinh",
  "width": 2480, "height": 3508,
  "lines": [{"polygon": [[120,200],[980,200],[980,248],[120,248]], "text": "Cộng hòa xã hội chủ nghĩa Việt Nam"}]
}
```
Văn bản bắt buộc NFC; test CI kiểm tra.

## 7. Chính sách lưu giữ

- Ảnh tiền xử lý: xóa sau 30 ngày (cấu hình).
- `line_edits`, `page_metrics`, trang `approved`: không tự xóa.
- File export: xóa sau 7 ngày.
