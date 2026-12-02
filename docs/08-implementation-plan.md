# 08 – Kế hoạch triển khai theo giai đoạn

Ước lượng cho 1–2 lập trình viên có Copilot. Chi tiết từng task: `09-tasks.md`.

## 1. Lộ trình

| GĐ | Nội dung | Thời lượng | Cổng nghiệm thu (gate) |
|---|---|---|---|
| 0 | Khảo sát dữ liệu, chọn engine, bộ vàng | 1 tuần | Báo cáo so sánh engine; NFR hiệu chỉnh |
| 1 | Nền tảng repo, lõi OCR, CLI | 2 tuần | Bộ vàng chạy hết; đạt NFR-01 hoặc có kế hoạch cải thiện |
| 2 | Backend: API, DB, hàng đợi | 2 tuần | Luồng upload→OCR→sửa→duyệt chạy bằng API |
| 3 | Frontend: upload, đối chiếu, chỉnh sửa | 3 tuần | Người dùng mới duyệt 10 trang không cần hướng dẫn |
| 4 | Đánh giá & dashboard | 2 tuần | Số liệu khớp tính tay; dashboard đủ 9 khối |
| 5 | Hybrid VLM, benchmark, xuất, tối ưu | 2 tuần | Hybrid giảm CER ≥ 20% tương đối; đạt NFR-02/03 |
| 6 | Hoàn thiện, bảo mật, phát hành | 1–2 tuần | DoD v1.0 |

Tổng: ~13–14 tuần. Có thể song song: GĐ2 backend (người A) với GĐ3 giao diện tĩnh dựa trên OpenAPI/mock (người B) sau khi task 2.1–2.2 xong; GĐ4.1–4.3 (thư viện thuần) có thể bắt đầu ngay từ GĐ1.

## 2. Đồ thị phụ thuộc chính

```
0.x ─► 1.1 ─► 1.2 ─► 1.3 ─► 1.4 ─► 1.5 ─► 1.6 ─► 1.7 ─► 1.9
                 └──────────────► 1.8 (evaluation cơ bản)
1.1 ─► 2.1 ─► 2.2 ─► 2.3 ─► 2.5 ─► 2.6 ─► 2.7
          └► 2.4          └─────► 2.8 ─► 2.9 ─► 4.4
1.7 ─► 2.6 (worker gọi pipeline)
2.1 ─► 2.10 ─► 3.1 ─► 3.2 … 3.12
1.8 ─► 4.1 ─► 4.2 ─► 4.3 ─► 4.4 ─► 4.5 ─► 4.6
1.7 ─► 5.1 ─► 5.2 ;  4.4 ─► 5.3 ;  2.8 ─► 5.5
```

## 3. Cổng giai đoạn (tiêu chí vào/ra)

**Ra GĐ0:** có `data/gold` (≥ 20 trang), báo cáo CER/WER/giây-mỗi-trang cho ≥ 3 phương án trên bộ vàng, quyết định engine mặc định + VLM (ADR), danh sách NFR chốt.

**Ra GĐ1:** `make ci` xanh; `python -m ocr_core run` OCR được toàn bộ bộ vàng; JSON đúng schema; F1 phát hiện ≥ 0.9; kế hoạch cải thiện nếu chưa đạt NFR-01.

**Ra GĐ2:** integration test kịch bản đầy đủ bằng `httpx`; migration lên/xuống sạch; test xung đột 409; test mất worker giữa chừng.

**Ra GĐ3:** E2E Playwright xanh; đo thời gian duyệt trung bình làm mốc; Lighthouse a11y ≥ 90.

**Ra GĐ4:** số liệu chỉ số của 3 trang mẫu khớp tính tay (bảng đối chiếu trong PR); dashboard đủ 9 khối.

**Ra GĐ5:** báo cáo benchmark tái lập được; NFR-02/03 đạt trên phần cứng mục tiêu.

**Ra GĐ6:** mọi mục DoD v1.0 (`11-testing.md` mục 6).

## 4. Quản lý rủi ro theo giai đoạn

| Rủi ro | Giai đoạn chú ý | Hành động |
|---|---|---|
| CER không đạt mục tiêu | 0–1 | Đo sớm; bổ sung hybrid; fine-tune VietOCR từ dữ liệu đã sửa (sau GĐ4) |
| Xung đột phiên bản Paddle/torch/CUDA | 1 | Image worker tách; thử trên máy mục tiêu ngay GĐ1 |
| UI chậm với trang lớn | 3 | Đo hiệu năng tuần đầu GĐ3 bằng trang 300 dòng giả |
| GT kém chất lượng | 4 | Cảnh báo xác nhận hàng loạt; kiểm tra mẫu |
| VLM ảo giác | 5 | Guard + giới hạn tỷ lệ + hiển thị nguồn |
| Chậm tiến độ | mọi | Cắt Should (FR-09, 14, 17, 18, 20) trước, giữ Must |

## 5. Cắt giảm phạm vi nếu thiếu thời gian (thứ tự ưu tiên cắt)

1. FR-17 Benchmark UI (giữ CLI). 2. FR-20 xuất fine-tune (giữ script CLI). 3. Chế độ văn bản liền mạch. 4. hOCR/ALTO. 5. FR-09 hybrid (nhưng đây là đòn bẩy chính về độ chính xác – cắt sau cùng).

## 6. Sau v1.0 (backlog)

Fine-tune VietOCR theo domain và vòng lặp active learning (ưu tiên dòng confidence thấp); nhận dạng bảng; chữ viết tay; SSO/OIDC; Kubernetes + HPA theo độ dài hàng đợi; đa ngôn ngữ UI.
