# 11 – Chiến lược kiểm thử

## 1. Tháp kiểm thử

| Tầng | Công cụ | Nội dung | Mục tiêu |
|---|---|---|---|
| Unit `ocr_core`, `evaluation` | pytest, Hypothesis | Hàm thuần; ca biên tiếng Việt (NFC/NFD, dấu, `đ`, ký tự lạ) | ≥ 90% dòng |
| Unit/integration backend | pytest, httpx, testcontainers | API, transaction `line_edits`, ràng buộc DB, 409, phân quyền | ≥ 80% |
| Pipeline với engine giả | pytest | Điều phối, retry, timeout, định tuyến hybrid (FakeEngine/FakeVLM với confidence giả lập) | mọi nhánh |
| Hồi quy chất lượng OCR | script + bộ vàng (`@pytest.mark.gold`) | CER/WER/F1 so với baseline | không xấu quá 0.5 điểm % |
| Frontend unit | Vitest, RTL | Logic thuần (`geometry`, `textdiff`, `confidence`, `nfc`), store, `useAutosave` | ≥ 70% |
| E2E | Playwright | Luồng chính, phím tắt, IME, mất mạng, xung đột 409 | chạy trong CI |
| Hiệu năng | k6/Locust + script | 200 trang xếp hàng; UI với 300 dòng | đạt NFR |
| Bảo mật | bandit, pip-audit, npm audit, Trivy | mã, phụ thuộc, image | không lỗi cao |

## 2. Quy ước

- **Không tải model thật trong test thường.** Dùng `FakeEngine`/`FakeVLM`; test cần model thật gắn `@pytest.mark.gold` và chỉ chạy ở `gold.yml`.
- Test **xác định** (seed cố định); không phụ thuộc thời gian thực (inject đồng hồ).
- Mỗi bug sửa kèm test tái hiện.
- Test tiếng Việt luôn có cặp NFC/NFD của cùng một chuỗi.
- Fixture ảnh nhỏ trong `tests/fixtures/` (≤ 200 KB mỗi file); ảnh lớn/bộ vàng ở `data/` hoặc LFS.
- Tên test mô tả hành vi: `test_patch_line_returns_409_when_version_mismatch`.

## 3. Ca kiểm thử bắt buộc theo chủ đề

| Chủ đề | Ca |
|---|---|
| Bất biến | UPDATE `text_original` bị chặn (DB + service); `line_edits` không UPDATE/DELETE; Hypothesis: chuỗi thao tác ngẫu nhiên không đổi `text_original` |
| NFC | Mọi endpoint nhận văn bản lưu NFC; so sánh NFD↔NFC cho CER = 0 |
| Tọa độ | Quy đổi ngược qua `transform` sai số ≤ 2 px; polygon ngoài ảnh bị clamp |
| Đồng thời | Hai PATCH cùng dòng → một thành công, một 409; reorder song song an toàn |
| Hàng đợi | Giết worker giữa task → chạy lại; hủy run; retry tối đa 3 |
| Upload | Magic bytes sai, quá lớn, quá nhiều trang, PDF có JS |
| Phân quyền | Ma trận vai trò × endpoint |
| Chỉ số | Bảng ca `06` mục 9; trang đối chiếu tay |
| Hybrid | Guard bác kết quả VLM lệch dài/ký tự lạ; giới hạn `max_fraction` |
| Xuất | PDF tìm kiếm được chữ có dấu; DOCX mở được; hOCR hợp lệ; chia train/val không rò rỉ |
| UI | Phím tắt, IME Telex/VNI, ngoại tuyến 30 s, hộp thoại xung đột |

## 4. Dữ liệu kiểm thử

- `data/samples/`: dữ liệu công khai/ẩn danh, nhỏ.
- `data/gold/`: bộ vàng (20–30 trang), schema `scaffold/schemas/gold_page.schema.json`; lớn thì Git LFS.
- Dữ liệu nhạy cảm **không** vào repo.
- `scripts/make_synthetic.py`: sinh ảnh văn bản tiếng Việt tổng hợp (font có dấu, xoay/nhiễu có kiểm soát) kèm nhãn — dùng cho test deskew, detect, tải UI.

## 5. Hồi quy chất lượng

`tests/gold_baseline.json`:
```json
{"profile":"balanced","metrics":{"cer":0.0,"wer":0.0,"cer_no_diacritics":0.0,"det_f1":0.0},"tolerance_pp":0.5}
```
Cập nhật baseline chỉ bằng PR riêng, nêu lý do (đổi model/tham số) và số liệu trước/sau.

## 6. Định nghĩa hoàn thành

**Mỗi task/PR:**
1. Đạt nghiệm thu trong `09-tasks.md`; CI xanh.
2. Test mới cho hành vi mới; không giảm độ phủ.
3. Đổi API → cập nhật OpenAPI + client sinh tự động; đổi DB → migration có downgrade.
4. Không TODO mồ côi (mỗi TODO kèm số issue); không secret trong mã.
5. Cập nhật tài liệu `docs/` liên quan.

**Phát hành v1.0:**
- Mọi FR "Must" hoàn thành; NFR-01..10 đạt trên bộ vàng/phần cứng mục tiêu.
- `docker compose up` từ máy sạch theo README chạy được toàn bộ.
- E2E chính xanh; báo cáo hiệu năng + bảo mật đính kèm.
- Người dùng thử duyệt 10 trang thành công; có số liệu thời gian duyệt.
