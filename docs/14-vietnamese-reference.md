# 14 – Tham chiếu tiếng Việt cho xử lý văn bản

## 1. Unicode

- Chuẩn lưu và so sánh: **NFC** (`unicodedata.normalize("NFC", s)`).
- Cùng một chữ có thể có hai dạng: dựng sẵn (`ế` = U+1EBF) và tổ hợp (`e` + U+0302 + U+0301). OCR, copy từ Word/PDF và bộ gõ khác nhau sinh dạng khác nhau → bắt buộc chuẩn hóa trước mọi so sánh.
- Dấu kết hợp: huyền `U+0300`, sắc `U+0301`, hỏi `U+0309`, ngã `U+0303`, nặng `U+0323`; mũ `U+0302` (â ê ô), trăng `U+0306` (ă), móc `U+031B` (ơ ư). `đ/Đ` là chữ riêng (U+0111/U+0110), không phân rã.
- Bảng chữ cái hợp lệ cho kiểm tra ký tự (chữ thường): `a ă â b c d đ e ê g h i k l m n o ô ơ p q r s t u ư v x y` cùng mọi dạng có thanh của nguyên âm. Chữ cái `f j w z` chỉ xuất hiện trong từ mượn/viết tắt.
- Ký tự cho phép thêm: chữ số, dấu câu thông dụng `. , ; : ! ? - – — ( ) [ ] { } " ' “ ” ‘ ’ / % & @ # + = * « » …`, ký hiệu tiền tệ `₫ $ € £`.

## 2. Cấu trúc âm tiết

Âm tiết = `[phụ âm đầu] + vần (âm đệm? + nguyên âm chính + âm cuối?) + thanh điệu`.

**Phụ âm đầu hợp lệ:** `∅ b c ch d đ g gh gi h k kh l m n ng ngh nh p ph qu r s t th tr v x`. (`qu` coi như phụ âm đầu; `gi` + vần bắt đầu bằng `i` rút còn `gi`.)

**Âm cuối hợp lệ:** `∅ c ch m n ng nh p t` (cộng bán nguyên âm `i/y/o/u` trong vần như `ai, oi, ao, au, …`).

**Ràng buộc chính tả cần kiểm (đủ cho `is_valid_syllable`):**
| Quy tắc | Ví dụ đúng | Ví dụ sai |
|---|---|---|
| `c` trước `a,ă,â,o,ô,ơ,u,ư`; `k` trước `e,ê,i,y` | `ca, kê, kỳ` | `ke, ci` |
| `g` trước `a,ă,â,o,ô,ơ,u,ư`; `gh` trước `e,ê,i` | `ga, ghế` | `ge, ghô` |
| `ng` trước `a,ă,â,o,ô,ơ,u,ư`; `ngh` trước `e,ê,i` | `nga, nghe` | `nge, nghu` |
| Âm cuối `c, ch, p, t` chỉ đi với thanh **sắc** hoặc **nặng** | `học, bít, bịp` | `hòc, bìt` |
| `ch` cuối chỉ sau `a, ê, i`; `nh` cuối chỉ sau `a, ê, i, y` | `sách, kênh, tinh` | `ochh` |
| Một âm tiết có đúng một thanh điệu (hoặc ngang), đặt trên nguyên âm chính | `hoà/hòa` | hai dấu thanh |
| Âm tiết không có nguyên âm chỉ hợp lệ nếu là chữ viết tắt/từ mượn | — | `bcd` |

Triển khai: `ocr_core/resources/vi_rules.py` (regex + bảng trên) **và** `vi_syllables.txt` (danh sách ~6.500–7.000 âm tiết tiếng Việt chuẩn; sinh bằng script `scripts/build_syllables.py` từ luật trên kết hợp từ điển mở nếu có). Quy tắc: âm tiết hợp lệ nếu thỏa luật **hoặc** có trong từ điển ngoại lệ (tên riêng, từ mượn do admin bổ sung qua `/settings`).

Hai kiểu đặt dấu `hòa/hoà`, `thủy/thuỷ` đều chấp nhận (không coi là sai); khi so sánh CER vẫn coi là khác nhau vì là chuỗi ký tự khác (ghi nhận vào `confusable_pairs`, người dùng tùy chọn bật `tone_position_fold` để gộp).

## 3. Lỗi OCR tiếng Việt hay gặp (để làm ca test và gợi ý từ điển)

| Loại | Ví dụ nhầm |
|---|---|
| Dấu thanh sắc/huyền/nặng | `á↔à`, `ạ↔a`, `ị↔i` |
| Hỏi/ngã | `ả↔ã`, `ỉ↔ĩ`, `ở↔õ` |
| Dấu mũ/móc | `ơ↔o`, `ư↔u`, `â↔a`, `ê↔e`, `ô↔o`, `ă↔a` |
| `đ/d` | `đ↔d` |
| Ký tự gần giống | `l↔1↔I`, `O↔0`, `rn↔m`, `cl↔d`, `ii↔u` |
| Dính/tách từ | `Việt Nam` ↔ `ViệtNam`, `nguyên` ↔ `ng uyên` |
| Dấu câu | `,` ↔ `.`, `-` ↔ `–` |

## 4. Quy ước tách từ cho WER

Mỗi âm tiết (token phân tách bằng khoảng trắng) tính là một "từ". Không dùng tách từ ngôn ngữ học (VnCoreNLP…) cho chỉ số chính, để chỉ số tái lập và không phụ thuộc công cụ. Có thể bổ sung chỉ số theo từ ghép như tùy chọn sau này.
