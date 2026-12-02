# 07 – Đặc tả giao diện (Frontend)

Stack: React 18 + TypeScript (strict) + Vite + TanStack Query + Zustand + Tailwind. Client API sinh từ OpenAPI (`make gen-client`), **không** viết tay các kiểu đã có trong spec. Ngôn ngữ UI: tiếng Việt, chuỗi nằm trong `src/i18n/vi.json`.

## 1. Bản đồ màn hình

| Màn hình | Route | Nội dung |
|---|---|---|
| Đăng nhập | `/login` | Email, mật khẩu |
| Dự án | `/projects` | Thẻ dự án, tạo mới, tiến độ duyệt |
| Chi tiết dự án | `/projects/:id` | Tài liệu, upload kéo-thả, chạy OCR, trạng thái, chỉ số tóm tắt |
| **Duyệt & chỉnh sửa** | `/review/:pageId` | Màn hình trọng tâm (mục 2) |
| Chỉ số | `/projects/:id/metrics` | Dashboard (06-evaluation mục 8) |
| Benchmark | `/benchmark` | Tạo tập, chọn profile, bảng so sánh |
| Cài đặt | `/settings` | Engine, profile, ngưỡng, từ điển ngoại lệ, người dùng |

Route được bảo vệ theo vai trò; hết hạn token → thử refresh một lần, thất bại → về `/login` và nhớ URL cũ.

## 2. Màn hình Duyệt & chỉnh sửa

### 2.1 Bố cục

```
┌───────────────────────────────────────────────────────────────────┐
│ Thanh trên: tên TL · ◀ ▶ [trang n/N] · run ▾ · chỉ số tạm · [Xác nhận trang] │
├───────────────────────────────┬───────────────────────────────────┤
│  Khung ảnh (zoom/pan)         │  Crop dòng đang chọn (phóng to)   │
│  + lớp polygon                │  ┌─────────────────────────────┐  │
│                               │  │ Danh sách dòng (virtualized)│  │
│                               │  │ #12 ●0.91 [ô soạn thảo]     │  │
│                               │  └─────────────────────────────┘  │
├───────────────────────────────┴───────────────────────────────────┤
│ Dải thumbnail các trang (tô màu theo trạng thái duyệt)            │
└───────────────────────────────────────────────────────────────────┘
```
Tỷ lệ cột kéo chỉnh được và nhớ trong `localStorage`. Có chế độ xếp dọc (ảnh trên, văn bản dưới) cho màn hình hẹp.

### 2.2 Đồng bộ hai chiều (bắt buộc)

1. Bấm polygon trên ảnh → danh sách cuộn tới dòng, focus ô soạn thảo.
2. Focus dòng ở danh sách → ảnh pan/zoom để dòng nằm giữa (≤ 150 ms, animation), polygon nhấn mạnh; panel crop hiển thị đúng vùng dòng **phóng to** (cắt từ ảnh gốc, scale để cao ≥ 48 px).
3. Hover dòng ↔ polygon sáng lên hai chiều.
4. Chọn nhiều dòng: `Shift+click` (khoảng), `Ctrl+click` (rời rạc), ở cả hai phía.

### 2.3 Hiển thị confidence

| Dải | Màu | Biểu tượng/nhãn |
|---|---|---|
| ≥ 0.95 | xanh lục | ✓ |
| 0.85–0.95 | vàng | ~ |
| 0.70–0.85 | cam | ! |
| < 0.70 | đỏ | !! |
| `source=vlm` | huy hiệu "VLM" | |
| `is_manual` | huy hiệu "Tay" | |

Ngưỡng cấu hình được (`settings` + lưu theo người dùng). **Không chỉ dựa vào màu** (WCAG): luôn có biểu tượng/nhãn. Âm tiết nghi ngờ (`meta.suspect_tokens`) gạch chân gợn sóng trong ô soạn thảo.

### 2.4 Chế độ xem

- **Chỉ dòng cần duyệt:** hiện dòng `unreviewed` có confidence < ngưỡng hoặc có `suspect_tokens`; `Tab` nhảy giữa các dòng đó.
- **So sánh gốc/đã sửa:** diff ký tự giữa `text_original` và `text_corrected` (thêm xanh, xóa đỏ gạch ngang).
- **Văn bản liền mạch:** xem/sửa cả trang như đoạn văn (gộp theo `para_id`); khi lưu, ánh xạ ngược về từng dòng bằng căn chỉnh — nếu không ánh xạ được rõ ràng thì chặn và báo người dùng sửa ở chế độ dòng.
- Bật/tắt: polygon, số thứ tự, badge confidence, ảnh tiền xử lý vs ảnh gốc.

### 2.5 Chỉnh sửa hình học

- Kéo cạnh/góc/đỉnh để chỉnh polygon (khi bbox hình chữ nhật thì 8 tay nắm); vẽ mới (`N` rồi kéo); xóa (`Del`); gộp dòng chọn (`Ctrl+M`); tách tại con trỏ (`Ctrl+Enter` trong ô soạn thảo, chia polygon theo tỷ lệ ký tự rồi người dùng tinh chỉnh); đổi thứ tự bằng kéo-thả hoặc `Alt+↑/↓`.
- Dòng mới vẽ tay → tự gọi `rerecognize` để điền văn bản **đề xuất** (hiển thị mờ, người dùng nhấn `Enter` để nhận).
- Chặn polygon tự cắt nhau, diện tích < 16 px² hoặc ra ngoài ảnh (clamp).

### 2.6 Phím tắt

| Phím | Tác dụng |
|---|---|
| `Tab` / `Shift+Tab` | Dòng kế / trước |
| `Enter` | Xác nhận dòng (không sửa → `confirmed`) và sang dòng kế |
| `Esc` | Hủy chỉnh sửa đang gõ (khôi phục giá trị đã lưu) |
| `Ctrl+Z` / `Ctrl+Shift+Z` | Hoàn tác / làm lại (hoạt động trên cả văn bản và hình học, theo phiên) |
| `Ctrl+S` | Lưu ngay |
| `]` / `[` | Trang kế / trước |
| `Ctrl+Shift+A` | Xác nhận trang (hỏi xác nhận nếu còn dòng `unreviewed`) |
| `Ctrl+R` | Đọc lại dòng bằng engine thay thế |
| `N`, `Del`, `Ctrl+M`, `Alt+↑/↓` | Như 2.5 |
| `+` `-` `0` | Zoom vào / ra / vừa khung |
| `?` | Bảng phím tắt |

Phím tắt chữ cái (`N`, `+`, `]`…) **không kích hoạt khi đang gõ** trong ô soạn thảo.

### 2.7 Gõ tiếng Việt (IME)

- Ô soạn thảo dùng `<textarea>`/`contenteditable` đơn dòng tự co giãn; **không** chặn `compositionstart/compositionupdate/compositionend`; chỉ xử lý phím tắt và lưu khi `isComposing === false`.
- Telex, VNI, VIQR đều phải hoạt động; test Playwright mô phỏng chuỗi composition.
- Giá trị gửi server luôn `normalize('NFC')`.
- Dán văn bản: chuẩn hóa NFC, thay xuống dòng bằng khoảng trắng.

### 2.7b Tự lưu & trạng thái

- Lưu sau **600 ms** ngừng gõ (debounce) hoặc khi blur/đổi dòng. Hiển thị: "Đang lưu… / Đã lưu / Lỗi – thử lại".
- Hàng đợi lưu cục bộ (IndexedDB) khi mất mạng; nối lại thì gửi theo thứ tự; xóa khỏi hàng đợi khi server xác nhận.
- Gửi kèm `If-Match: version`; nhận 409 → hiện hộp thoại "Dòng này đã bị người khác sửa": xem khác biệt, chọn *Giữ của tôi* (gửi lại với version mới) hoặc *Lấy của họ*.
- Cảnh báo `beforeunload` khi còn thay đổi chưa gửi.
- Gửi `review-session` heartbeat 15 s/lần khi có hoạt động, để đo thời gian duyệt.

### 2.8 Hiệu năng

- Ảnh lớn: dùng ảnh thu nhỏ theo mức zoom (`max_side`) hoặc tile DeepZoom; giải mã bằng `createImageBitmap`.
- Danh sách dòng virtualized (`@tanstack/react-virtual`) khi > 100 dòng.
- Lớp polygon: SVG (≤ 500 polygon) hoặc canvas; chỉ vẽ lại polygon thay đổi; dùng `requestAnimationFrame` cho pan/zoom.
- Trạng thái chọn/hover trong Zustand dạng slice nhỏ, tránh re-render toàn bộ danh sách (selector + `memo`).
- Tiền tải ảnh và kết quả của trang kế.
- Mục tiêu: chuyển trang ≤ 300 ms (đã tải sẵn), 60 fps khi pan/zoom với 2480×3508 px và 300 dòng.

### 2.9 Khả năng tiếp cận

Điều hướng đủ bằng bàn phím; `aria-label`/`aria-live` cho trạng thái lưu; tương phản AA; focus ring rõ ràng; kích thước chạm ≥ 32 px.

## 3. Màn hình Dự án / Chạy OCR

- Upload kéo-thả nhiều file; tiến độ tải lên từng file; kiểm tra phía client (đuôi, kích thước) rồi server kiểm tra lại.
- Hộp thoại **Chạy OCR**: chọn profile (mô tả mỗi profile + ước lượng thời gian từ số liệu thực), chọn trang, tham số nâng cao (collapsible, validate theo schema profile).
- Tiến độ run qua WebSocket: thanh tổng + bảng từng trang (trạng thái, số dòng, thời gian); nút *Hủy*, *Thử lại trang lỗi*.
- Mở nhanh sang màn duyệt từ từng trang; hiển thị `n_unreviewed`.
- **So sánh hai run:** chọn hai run, diff theo dòng (gần nhau theo IoU) hiển thị cạnh nhau.

## 4. Dashboard chỉ số, Benchmark, Cài đặt

- Dashboard: 9 khối ở `06-evaluation.md` mục 8; biểu đồ bằng Recharts/ECharts; bộ lọc đồng bộ URL (`?engine=&from=`); trạng thái tải/lỗi/rỗng cho mọi khối; cảnh báo "mẫu nhỏ" khi `n` thấp.
- Benchmark: chọn trang đã `approved` → tạo tập (đóng băng) → chọn profile → chạy → bảng kết quả + kiểm định thống kê, xuất Markdown/CSV.
- Cài đặt (admin): bật/tắt engine, đổi ngưỡng confidence mặc định, quản lý từ điển ngoại lệ âm tiết, quản lý người dùng.

## 5. Kiến trúc mã frontend

```
src/
  api/            # client sinh tự động + wrapper (interceptor token, lỗi chuẩn)
  features/review/
    ImageCanvas.tsx  PolygonLayer.tsx  GeometryTools.tsx
    LineList.tsx  LineEditor.tsx  LineCropPanel.tsx
    DiffView.tsx  FlowTextView.tsx  PageThumbnails.tsx  TopBar.tsx
    store.ts         # Zustand: selection, hover, viewport, mode, undoStack
    useAutosave.ts   # debounce + hàng đợi IndexedDB + If-Match
    useHotkeys.ts    useRunSocket.ts
    geometry.ts      # polygon ops, hit-test, clamp (thuần, có unit test)
    textdiff.ts      # diff ký tự (thuần, có unit test)
  lib/ nfc.ts  confidence.ts  idb.ts
  components/ ...    # Button, Dialog, Toast, Table (thiết kế nhất quán, dùng Tailwind)
```
Logic thuần (`geometry`, `textdiff`, `confidence`, `nfc`) tách khỏi React để test đơn vị dễ.

## 6. Tiêu chí hoàn thành frontend

- Mọi phím tắt mục 2.6 có test Playwright.
- IME Telex/VNI không mất ký tự (kịch bản mô phỏng).
- Ngắt mạng 30 s không mất chỉnh sửa.
- Lighthouse a11y ≥ 90 trên màn Duyệt.
- Không có `any`, ESLint/tsc sạch.
