# 06 – Đặc tả đánh giá & chỉ số

Thư viện `backend/evaluation` — hàm thuần, không phụ thuộc DB/web. API/Worker chỉ chuyển dữ liệu dòng vào và ghi kết quả. **Bắt buộc có test tay** cho mọi hàm (mục 9).

## 1. Nguyên tắc

- **Ground truth (GT)** của một dòng = `text_corrected` nếu khác NULL, ngược lại `text_original` **chỉ khi** `line_status='confirmed'`. Chỉ tính trên trang `approved`.
- **Giả thuyết (hyp)** của một dòng = `text_original`.
- Mọi so sánh trên chuỗi NFC, khoảng trắng đã chuẩn hóa (gộp, strip). Tùy chọn (cờ, ghi vào `metric_version`): bỏ qua hoa/thường (`case=fold|keep`, mặc định `keep`), bỏ dấu câu (`punct=strip|keep`, mặc định `keep`).
- Mọi chỉ số đi kèm `n` (số ký tự/từ GT).
- Tổng hợp nhiều trang dùng **micro-average** (tổng lỗi / tổng ký tự GT), không lấy trung bình các CER trang. Báo thêm macro-average khi cần.

## 2. Phân loại dòng khi tính chỉ số nhận dạng

| Loại dòng | Điều kiện | ref | hyp | Vào `cer`/`wer` (nhận dạng) | Vào `cer_e2e`/`wer_e2e` |
|---|---|---|---|---|---|
| Thường | `!is_manual`, `!deleted` | GT | `text_original` | ✔ | ✔ |
| Bị xóa (dương tính giả) | `deleted` | `""` | `text_original` | ✘ | ✔ (chèn) |
| Vẽ tay (bỏ sót) | `is_manual` | GT | `""` | ✘ | ✔ (xóa) |

- `cer`, `wer`: chất lượng **nhận dạng** thuần túy.
- `cer_e2e`, `wer_e2e`: chất lượng **đầu-cuối** gồm cả lỗi phát hiện.

## 3. Chỉ số nhận dạng

| Chỉ số | Định nghĩa |
|---|---|
| `cer` | (S+D+I)/N, Levenshtein ký tự trên NFC, N = tổng số ký tự ref |
| `wer` | Như trên theo **âm tiết** (tách bằng khoảng trắng; mỗi âm tiết tiếng Việt coi là một "từ") |
| `cer_no_diacritics` | CER sau khi bỏ mọi dấu (thanh, mũ, móc, trăng) và `đ→d`, `Đ→D` ở cả ref/hyp. Cho biết lỗi ở chữ gốc hay chỉ ở dấu |
| `tone_error_rate` | `tone_err / n_vowels_gt` |
| `accent_error_rate` | `accent_err / n_accentable_gt` (dấu mũ/móc/trăng/đ) |
| `exact_line_rate` | % dòng thường có `text_original == ref` |
| `edited_line_rate` | % dòng thường có `line_status='edited'` |
| `error_breakdown` | `{sub, del, ins, char_err, tone_err, accent_err}` đếm tuyệt đối |
| `confusions` | `{"tone": {gt:{pred:count}}, "accent": {...}}` |
| `confusable_pairs` | Top cặp (gt_ký_tự → pred_ký_tự) và (gt_âm_tiết → pred_âm_tiết) |

### 3.1 Phân rã lỗi theo ký tự (quan trọng với tiếng Việt)

Căn chỉnh ref–hyp ở mức ký tự bằng `rapidfuzz.distance.Levenshtein.opcodes`. Với mỗi cặp thay thế `(c_ref, c_hyp)`:

1. `decompose(c)` = `(base_letter, accent_mark, tone_mark)`: NFD rồi tách ký tự đầu (`base_letter`, chữ thường) và các dấu kết hợp: `U+0302` (â ê ô), `U+0306` (ă), `U+031B` (ơ ư) là **accent**; `U+0300` huyền, `U+0301` sắc, `U+0309` hỏi, `U+0303` ngã, `U+0323` nặng là **tone**; `đ` coi là `base='đ'` (không có dấu kết hợp).
2. Nếu `base_letter` khác nhau → `char_err` (lỗi ký tự thật).
3. Ngược lại: `accent` khác → `accent_err`; `tone` khác → `tone_err` (có thể đếm cả hai).
4. `đ`↔`d` được tính là `accent_err` (cùng chữ gốc d).
5. Mẫu số: `n_vowels_gt` = số nguyên âm (a ă â e ê i o ô ơ u ư y, không phân biệt hoa/thường, mọi thanh) trong ref; `n_accentable_gt` = số ký tự ref thuộc {a, ă, â, e, ê, o, ô, ơ, u, ư, d, đ}.
6. Khối thay thế độ dài khác nhau: ghép cặp theo vị trí cho phần chung, phần dư là `del`/`ins`.

### 3.2 Mã tham chiếu

```python
# evaluation/viet_metrics.py
import unicodedata as ud
from rapidfuzz.distance import Levenshtein

TONES = {"\u0300": "huyen", "\u0301": "sac", "\u0309": "hoi", "\u0303": "nga", "\u0323": "nang"}
ACCENTS = {"\u0302": "mu", "\u0306": "trang", "\u031B": "mong"}
VOWELS = set("aăâeêioôơuưyAĂÂEÊIOÔƠUƯY")  # so sánh sau khi lower() + NFC
ACCENTABLE = set("aăâeêoôơuưdđ")

def normalize_text(s: str) -> str:
    s = ud.normalize("NFC", s)
    s = "".join(ch for ch in s if ud.category(ch)[0] != "C" or ch in "\n\t")
    return " ".join(s.split())

def decompose(ch: str) -> tuple[str, str | None, str | None]:
    nfd = ud.normalize("NFD", ch.lower())
    base, marks = nfd[0], nfd[1:]
    accent = next((ACCENTS[m] for m in marks if m in ACCENTS), None)
    tone = next((TONES[m] for m in marks if m in TONES), None)
    return base, accent, tone

def strip_diacritics(s: str) -> str:
    s = s.replace("đ", "d").replace("Đ", "D")
    return "".join(c for c in ud.normalize("NFD", s) if ud.category(c) != "Mn")

def cer(ref: str, hyp: str) -> tuple[int, int]:
    """trả (số_lỗi, N)"""
    return Levenshtein.distance(ref, hyp), len(ref)

def classify_substitutions(ref: str, hyp: str, acc: "Counters") -> None:
    for op in Levenshtein.opcodes(ref, hyp):
        if op.tag == "equal":
            continue
        r, h = ref[op.src_start:op.src_end], hyp[op.dest_start:op.dest_end]
        n = min(len(r), len(h))
        for i in range(n):
            (rb, ra, rt), (hb, ha, ht) = decompose(r[i]), decompose(h[i])
            if rb != hb and not {rb, hb} == {"d", "đ"}:
                acc.char_err += 1; acc.sub += 1
            else:
                acc.sub += 1
                if ra != ha or {rb, hb} == {"d", "đ"}:
                    acc.accent_err += 1
                    acc.add_confusion("accent", ra or ("dd" if rb == "đ" else None), ha or ("dd" if hb == "đ" else None))
                if rt != ht:
                    acc.tone_err += 1
                    acc.add_confusion("tone", rt, ht)
        acc.dele += max(0, len(r) - n); acc.ins += max(0, len(h) - n)
```

(`Counters` là dataclass đơn giản chứa các bộ đếm; `add_confusion(kind, gt, pred)` tăng `confusions[kind][gt or "none"][pred or "none"]`. Có thể viết lại, nhưng **ngữ nghĩa phải giữ nguyên**.)

## 4. Chỉ số phát hiện (`detection_metrics.py`)

Tập so sánh:
- **Pred** = mọi dòng engine phát hiện ban đầu (kể cả dòng sau đó bị `deleted`), dùng `orig_polygon` nếu có, không thì `polygon`; **loại** dòng `is_manual`.
- **GT** = dòng `!deleted` (kể cả `is_manual`) dùng `polygon` hiện tại.

Khớp: ma trận IoU (IoU polygon bằng `shapely` nếu cài, không thì IoU bbox), thuật toán Hungarian (`scipy.optimize.linear_sum_assignment`), chỉ nhận cặp IoU ≥ `iou_thr` (mặc định 0.5).
- TP = số cặp khớp; FP = |Pred| − TP; FN = |GT| − TP.
- `det_precision = TP/(TP+FP)`, `det_recall = TP/(TP+FN)`, `det_f1`; thêm `det_f1_iou75` với ngưỡng 0.75. Mẫu số 0 → trả `None` (không phải 0).
- Gộp/tách dòng được tính là lỗi phát hiện (vì engine phân mảnh/gộp sai): đã phản ánh tự nhiên qua IoU thấp. Báo thêm `n_merged`, `n_split`, `n_deleted`, `n_manual` (đếm từ `line_edits`) để người xem biết nguyên nhân.

## 5. Calibration (`calibration.py`)

Dữ liệu: các dòng thường đã duyệt, mỗi dòng `(confidence, correct)` với `correct = (text_original == ref)`; thêm `(confidence, line_cer)`.

- **ECE** (10 ngăn đều trên [0,1]): `Σ (n_b/N) · |acc_b − conf_b|`; trả cả bảng `bins=[{lo,hi,n,mean_conf,acc}]` cho biểu đồ reliability.
- **AUROC**: dùng `1 − confidence` làm điểm dự đoán "dòng sai" (`sklearn.metrics.roc_auc_score`).
- **Gợi ý ngưỡng** (cần ≥ 2.000 dòng, nếu không trả `{"warning":"small_sample"}`):
  - `threshold_review`: giá trị `τ` nhỏ nhất sao cho dòng có `conf < τ` chứa ≥ 95% số dòng sai; kèm `flag_fraction` (tỷ lệ dòng phải duyệt).
  - `threshold_vlm`: `τ` nhỏ nhất sao cho dòng `conf < τ` chứa ≥ 80% **tổng số ký tự lỗi** (tổng edit distance) và `flag_fraction ≤ max_fraction`; nếu không đạt thì `τ` lớn nhất thỏa `flag_fraction ≤ max_fraction`. Trả đường cong `[(τ, capture, flag_fraction)]`.

## 6. Hiệu năng & hiệu quả duyệt

- Từ `page_results.duration_ms` và `ocr_runs`: giây/trang (mean, p50, p95), phân rã theo bước, trang/phút theo worker, tỷ lệ dòng VLM, tỷ lệ retry/lỗi.
- RAM/VRAM đỉnh worker (nếu ghi nhận).
- Từ `page_review_sessions`: thời gian duyệt trung bình/trang (`active_seconds`, loại thời gian rảnh > 60 s giữa hai sự kiện), số lần sửa/trang, tỷ lệ "xác nhận hàng loạt" (`confirm-all` / dòng) — cảnh báo nếu > 80% vì chất lượng GT đáng ngờ.

## 7. Tổng hợp & thống kê (`aggregate.py`, `stats.py`)

- `aggregate(page_metrics_rows, group_by)`: cộng `n_chars_gt`, tổng lỗi; CER nhóm = tổng lỗi / tổng N. Cần lưu trong `page_metrics.error_breakdown` các tổng lỗi thô (không chỉ tỷ lệ) để cộng được.
- **CI bootstrap**: resample trang có hoàn lại (1000 lần, `seed` cố định), trả `[p2.5, p97.5]` của chỉ số nhóm.
- **So sánh hai profile trên cùng tập trang**: bootstrap theo cặp cho hiệu CER và kiểm định Wilcoxon signed-rank theo trang (`scipy.stats.wilcoxon`); báo `p`, hiệu trung bình, CI.
- `metric_version` ví dụ `"v1;case=keep;punct=keep;iou=0.5"`; đổi định nghĩa/cờ phải tăng version và cho phép `recompute` toàn bộ.

## 8. Dashboard (dữ liệu cần cung cấp)

1. Thẻ tóm tắt: `cer`, `wer`, `cer_no_diacritics`, `tone_error_rate`, `det_f1`, s/trang, `exact_line_rate`.
2. Chuỗi thời gian (ngày/tuần) CER/WER, tách theo engine/profile.
3. Bảng so sánh engine/profile/phiên bản (kèm `n`, CI).
4. Phân loại lỗi: ký tự / dấu thanh / dấu mũ / chèn / xóa.
5. Heatmap ma trận nhầm dấu thanh (6×6 gồm "none").
6. Reliability diagram + ECE + AUROC + gợi ý ngưỡng.
7. Top 20 ký tự/âm tiết hay nhầm.
8. Danh sách trang tệ nhất (link tới màn duyệt).
9. Bộ lọc: dự án, loại tài liệu, ngày, engine, run; xuất CSV (UTF-8 BOM) / JSON.

## 9. Ca kiểm thử bắt buộc (dữ liệu tay)

| Hàm | Ca |
|---|---|
| `cer`/`wer` | ref=`"Việt Nam"`, hyp=`"Viet Nam"` → 1 lỗi/8 ký tự; NFC vs NFD cùng chuỗi → 0 lỗi sau chuẩn hóa |
| `strip_diacritics` | `"Nguyễn Đình"` → `"Nguyen Dinh"` |
| `classify` | `ơ→o`: accent_err=1; `á→à`: tone_err=1; `a→b`: char_err=1; `đ→d`: accent_err=1; `ế→ề`: tone_err=1, accent_err=0 |
| detection | khớp hoàn hảo; 1 dòng bị xóa (FP); 1 dòng vẽ tay (FN); hai dòng gộp thành một; một dòng tách hai; IoU đúng 0.5 biên |
| calibration | Dữ liệu tổng hợp có ECE biết trước (vd conf=0.9, acc=0.7 → ECE=0.2), sai số ≤ 0.01 |
| aggregate | Micro khác macro trong ví dụ hai trang độ dài khác nhau |
| bootstrap | Cố định seed → kết quả lặp lại |
