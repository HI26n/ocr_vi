# 13 – Quy trình làm việc với GitHub Copilot

## 1. Chuẩn bị (một lần)

1. Tạo repo; chép `docs/`, `scaffold/`, `.github/` vào nhánh `main`.
2. Bật Copilot coding agent (nếu có) hoặc dùng Copilot Chat/Edits trong IDE; đảm bảo `.github/copilot-instructions.md` có trong nhánh mặc định.
3. Tạo nhãn: `phase-0..6`, `backend`, `frontend`, `ocr-core`, `evaluation`, `infra`, `blocked`.
4. Tạo issue cho **từng task** trong `09-tasks.md` (script gợi ý ở mục 5). Tiêu đề `[1.3] Tiền xử lý ảnh`. Gán milestone = giai đoạn.
5. Bảo vệ `main`: PR bắt buộc, CI xanh, 1 review.

## 2. Vòng lặp mỗi task

1. Chọn task có mọi phụ thuộc đã merge.
2. Giao issue cho Copilot (hoặc dán prompt mẫu mục 3).
3. Copilot mở PR; **người rà soát** kiểm: nghiệm thu từng mục, test, các điểm nhạy cảm (mục 4).
4. Yêu cầu sửa trong PR (comment `@copilot …`) cho tới khi đạt.
5. Squash merge; đóng issue; cập nhật bảng tiến độ.
6. Hết giai đoạn: kiểm **Cổng** (`08` mục 3) rồi mới sang giai đoạn kế.

## 3. Mẫu prompt

**Tổng quát**
```text
Thực hiện task [mã] trong docs/09-tasks.md. Đọc trước các tài liệu liệt kê ở mục "Đọc trước" của task,
và .github/copilot-instructions.md. Làm đúng phạm vi task; không sửa ngoài phạm vi.
Viết test cùng lúc với mã. Cuối cùng chạy `make ci` và tóm tắt: đã làm gì, tiêu chí nghiệm thu nào đã đạt
(kèm bằng chứng: tên test/số liệu), điểm nào chưa chắc chắn.
```

**Task có thuật toán khó (ví dụ 4.2, 4.3, 3.3, 3.7)**
```text
Trước khi viết thuật toán, viết bộ test từ bảng ca kiểm thử trong docs (06-evaluation mục 9) với dữ liệu tính tay.
Sau đó cài đặt cho đến khi test đạt. Không dùng thư viện mới ngoài danh sách ở 02-architecture mục 6.
Giải thích ngắn các quyết định chọn thuật toán trong mô tả PR.
```

**Khi thiếu thông tin**
```text
Nếu tài liệu mâu thuẫn hoặc thiếu chi tiết, dừng và liệt kê câu hỏi kèm đề xuất mặc định
thay vì tự đoán. Ghi quyết định cuối cùng vào docs/decisions/NNNN-<tên>.md.
```

## 4. Checklist rà soát PR (các lỗi tinh vi Copilot hay bỏ sót)

- [ ] Mọi chuỗi vào DB/so sánh đi qua `normalize_text` (NFC).
- [ ] `text_original` không bị sửa ở bất kỳ đường nào; sửa người dùng ghi `text_corrected` + `line_edits` **cùng transaction**.
- [ ] Tọa độ ở hệ ảnh trang; đã quy đổi qua `transform` nếu có tiền xử lý hình học.
- [ ] Không import `app` trong `ocr_core`/`evaluation`.
- [ ] Không tải model thật trong test thường; có dùng `FakeEngine`.
- [ ] Xử lý lỗi từng trang/dòng không làm hỏng cả run.
- [ ] Phân quyền kiểm ở service; không lộ dữ liệu dự án khác (IDOR).
- [ ] Không log nội dung tài liệu; không secret trong mã.
- [ ] Không `any`/`# type: ignore` vô cớ; không `dangerouslySetInnerHTML`.
- [ ] Hiệu năng: không N+1 truy vấn; danh sách lớn có phân trang/virtualization.
- [ ] Migration có downgrade; OpenAPI và client sinh lại.
- [ ] Phím tắt chữ cái không kích hoạt khi đang gõ; IME không bị chặn.

## 5. Script tạo issue hàng loạt (gợi ý)

Yêu cầu Copilot (hoặc tự viết) `scripts/create_issues.py`: đọc `docs/09-tasks.md`, tách theo tiêu đề `### n.m`, gọi `gh issue create --title "[n.m] …" --body-file … --label phase-n`. Task gộp nhiều mã (vd 0.4–0.6, 3.8–3.12) tách thành issue riêng theo từng dòng `###`.

## 6. Bảng tiến độ (cập nhật trong README hoặc GitHub Projects)

| GĐ | Tổng task | Xong | Ghi chú |
|---|---|---|---|
| 0 | 6 | | |
| 1 | 9 | | |
| 2 | 10 | | |
| 3 | 12 | | |
| 4 | 6 | | |
| 5 | 6 | | |
| 6 | 5 | | |

## 7. Mẹo hiệu quả

- Một task – một mục tiêu – một PR; tránh "làm hết backend".
- Cho Copilot thấy **Protocol/schema/DDL trước**, rồi mới cài đặt.
- Phần khó: test tay trước, thuật toán sau.
- Khi Copilot đề xuất thư viện mới hoặc đổi phiên bản: đối chiếu `02` mục 6 và giấy phép.
- Giữ PR nhỏ (< ~500 dòng thay đổi); chia nhỏ task nếu vượt.
- Sau mỗi giai đoạn, chạy bộ vàng và ghi số liệu vào `docs/decisions/` để thấy xu hướng.
