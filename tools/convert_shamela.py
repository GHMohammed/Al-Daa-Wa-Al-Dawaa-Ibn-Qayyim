"""يبني assets/data/book.json من صفحات الشاملة المحفوظة (fetch_shamela.py).

الاستخدام:
  python tools/convert_shamela.py <مجلد_الصفحات> [نص_الطبعة_السابقة.json]

نص الطبعة السابقة (الإصدار 1) يلزم لإعادة ربط الدروس؛ لإعادة التشغيل بعد
الاستبدال استخرجه من git:
  git show 80cf940:assets/data/book.json > old_book.json

ما يفعله:
  1. يحلّل الصفحات إلى فقرات، ويصل الفقرة المقطوعة بين صفحتين.
  2. يقسّم النص إلى أقسام عند عناوين [..] بأسماء فهرس الشاملة.
  3. يعيد ربط الدروس بمواضعها في النص الجديد بمطابقة نص الطبعة السابقة.
  4. يكتب جدول تحويل لمواضع القراءة المحفوظة من الطبعة السابقة
     (assets/data/book_legacy_map.json).

بعد كل بناء: في نص الشاملة سبعة أرقام آيات خاطئة صُحّحت في book.json، فأعد
تصحيحها. يعددها اختبار test/book_text_v2_test.dart.
"""
import json
import re
import sys
from difflib import SequenceMatcher
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from shamela_parse import parse_page, parse_toc  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
BOOK = ROOT / "assets" / "data" / "book.json"
LEGACY_MAP = ROOT / "assets" / "data" / "book_legacy_map.json"

TEXT_VERSION = 2

# آخر حرف يدل على تمام الفقرة؛ غيره يعني أنها مقطوعة عند نهاية الصفحة
_TERMINAL = set(".؟!:»﴾]\")")
_DIACRITICS = re.compile("[ً-ٰٟـۖ-ۭ]")


def normalize(text: str) -> str:
    """مثل normalizeArabic في التطبيق، مع حذف الترقيم للمطابقة."""
    t = _DIACRITICS.sub("", text)
    t = re.sub("[إأآٱ]", "ا", t).replace("ى", "ي").replace("ة", "ه")
    t = t.replace("ﷺ", "صلى الله عليه وسلم")
    t = re.sub(r"[^\w\s]", " ", t)
    return re.sub(r"\s+", " ", t).strip()


def _last_letter(text: str) -> str:
    stripped = _DIACRITICS.sub("", text).rstrip()
    return stripped[-1] if stripped else ""


def build_paragraphs(pages_dir: Path):
    files = sorted(pages_dir.glob("[0-9][0-9][0-9].html"))
    flat = []  # عناصر: dict(text, marks, heading, pages=[(offset, page_num)])
    merges = []
    for f in files:
        paras = parse_page(f)
        for i, p in enumerate(paras):
            prev = flat[-1] if flat else None
            continues = (
                i == 0
                and prev is not None
                and not prev["heading"]
                and not p.is_heading
                and len(_DIACRITICS.sub("", prev["text"])) > 40
                and _last_letter(prev["text"]) not in _TERMINAL
            )
            if continues:
                base = len(prev["text"]) + 1
                prev["text"] += " " + p.text
                prev["marks"] += [[a + base, b + base] for a, b in p.marks]
                prev["pages"].append((base, p.page_num))
                merges.append((p.page_num, prev["text"][base - 30 : base + 30]))
                continue
            flat.append(
                {
                    "text": p.text,
                    "marks": list(p.marks),
                    "heading": p.is_heading,
                    "pages": [(0, p.page_num)] if i == 0 else [],
                    "page": p.page_num,
                }
            )
    return flat, merges, len(files)


def _titles(headings, toc):
    """عنوان كل قسم: من فهرس الشاملة بالترتيب، أو نص العنوان نفسه بلا تشكيل
    للعناوين الفرعية التي لا يذكرها الفهرس."""
    titles = []
    j = 0
    for x in headings:
        raw = x["text"].strip("[] ")
        key = normalize(raw).replace(" ", "")
        if j < len(toc) and normalize(toc[j][1]).replace(" ", "") == key:
            titles.append(toc[j][1])
            j += 1
        else:
            titles.append(_DIACRITICS.sub("", raw))
            print(f"  heading not in toc: {titles[-1]} (p. {x['page']})")
    if j != len(toc):
        print(f"! only {j}/{len(toc)} toc entries matched")
    return titles


def build_sections(flat, toc):
    titles = iter(_titles([x for x in flat if x["heading"]], toc))
    sections = []
    for x in flat:
        if x["heading"]:
            title = next(titles)
            sections.append(
                {"title": title, "page": x["page"], "paragraphs": [], "marks": [], "pages": []}
            )
            # إن بدأت صفحة بالعنوان نسجّلها على أول فقرة في القسم
            if x["pages"]:
                sections[-1]["_pending_page"] = x["pages"][0][1]
            continue
        sec = sections[-1]
        p_index = len(sec["paragraphs"])
        sec["paragraphs"].append(x["text"])
        for a, b in x["marks"]:
            sec["marks"].append([p_index, a, b])
        pending = sec.pop("_pending_page", None)
        if pending is not None:
            sec["pages"].append([p_index, 0, pending])
        for off, num in x["pages"]:
            sec["pages"].append([p_index, off, num])
    for sec in sections:
        if not sec["marks"]:
            del sec["marks"]
        if not sec["pages"]:
            del sec["pages"]
    return sections


class Locator:
    """يبحث عن بداية نص من الطبعة السابقة داخل النص الجديد (بلا تشكيل)."""

    def __init__(self, sections):
        self.words = []  # (word, section, paragraph, char_offset)
        for s, sec in enumerate(sections):
            for p, text in enumerate(sec["paragraphs"]):
                for m in re.finditer(r"\S+", text):
                    w = normalize(m.group(0))
                    for part in w.split():
                        self.words.append((part, s, p, m.start()))
        self.tokens = [w for w, *_ in self.words]

    def find(self, text: str, expected: float, window: float = 0.1, n: int = 8):
        """يُعيد (درجة التطابق، فهرس الكلمة) لأفضل موضع قرب النسبة المتوقعة."""
        probe = normalize(text).split()[:n]
        if not probe:
            return 0.0, None
        total = len(self.tokens)
        lo = max(0, int((expected - window) * total))
        hi = min(total, int((expected + window) * total))
        best = (0.0, None)
        first = probe[0]
        for i in range(lo, hi):
            # تسريع: نجرّب فقط حيث تتشابه أول كلمة أو الثانية
            if self.tokens[i] != first and (len(probe) < 2 or self.tokens[i] != probe[1]):
                continue
            start = i if self.tokens[i] == first else i - 1
            cand = self.tokens[max(0, start) : max(0, start) + len(probe)]
            score = SequenceMatcher(None, probe, cand).ratio()
            if score > best[0]:
                best = (score, max(0, start))
        return best

    def position(self, word_index):
        _, s, p, off = self.words[word_index]
        return s, p, off


def remap(old_book, sections):
    loc = Locator(sections)
    old_secs = old_book["sections"]
    old_total = sum(len(normalize(t).split()) for s in old_secs for t in s["paragraphs"])

    # كلمات قبل كل فقرة قديمة — للنسبة المتوقعة
    before = {}
    count = 0
    for s, sec in enumerate(old_secs):
        for p, t in enumerate(sec["paragraphs"]):
            before[(s, p)] = count
            count += len(normalize(t).split())

    def locate(s, p):
        text = old_secs[s]["paragraphs"][p]
        expected = before[(s, p)] / old_total
        score, wi = loc.find(text, expected)
        if score < 0.6:
            score2, wi2 = loc.find(text, expected, window=0.25, n=12)
            if score2 > score:
                score, wi = score2, wi2
        return score, wi

    anchors = []
    weak = []
    for a in old_book["anchors"]:
        score, wi = locate(a["section"], a["paragraph"])
        if wi is None or score < 0.6:
            weak.append((a["lesson"], score, old_secs[a["section"]]["paragraphs"][a["paragraph"]][:60]))
            continue
        s, p, off = loc.position(wi)
        anchors.append({"lesson": a["lesson"], "section": s, "paragraph": p})
        if score < 0.8:
            weak.append((a["lesson"], score, old_secs[a["section"]]["paragraphs"][a["paragraph"]][:60]))

    # جدول التحويل: لكل فقرة قديمة موضعها الجديد؛ الفقرات غير المطابقة
    # تأخذ موضع آخر فقرة طوبقت قبلها حتى يبقى الترتيب متصاعداً
    legacy = []
    last = (0, 0)
    last_wi = 0
    matched = 0
    for s, sec in enumerate(old_secs):
        row = []
        for p in range(len(sec["paragraphs"])):
            score, wi = locate(s, p)
            if wi is not None and score >= 0.7 and wi >= last_wi:
                ns, np_, _ = loc.position(wi)
                last, last_wi = (ns, np_), wi
                matched += 1
            row.append(list(last))
        legacy.append(row)
    total = sum(len(r) for r in legacy)
    return anchors, weak, legacy, matched, total


def main():
    pages_dir = Path(sys.argv[1])
    flat, merges, n_pages = build_paragraphs(pages_dir)
    toc = parse_toc(pages_dir / "info.html")
    sections = build_sections(flat, toc)

    old_path = Path(sys.argv[2]) if len(sys.argv) > 2 else BOOK
    old_book = json.loads(old_path.read_text(encoding="utf-8"))
    if old_book.get("textVersion", 1) != 1:
        sys.exit("need the version-1 book.json as the old text (see usage)")
    anchors, weak, legacy, matched, total = remap(old_book, sections)
    anchors.sort(key=lambda a: a["lesson"])

    book = {
        "textVersion": TEXT_VERSION,
        "title": "الداء والدواء",
        "altTitle": "الجواب الكافي لمن سأل عن الدواء الشافي",
        "author": "ابن قيم الجوزية (٦٩١ - ٧٥١ هـ)",
        "edition": "دار المعرفة - المغرب، الطبعة الأولى ١٤١٨ هـ - ١٩٩٧ م",
        "source": "المكتبة الشاملة (shamela.ws/book/158)",
        "sections": sections,
        "anchors": anchors,
    }
    BOOK.write_text(json.dumps(book, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    LEGACY_MAP.write_text(
        json.dumps({"fromTextVersion": 1, "sections": legacy}, separators=(",", ":")),
        encoding="utf-8",
    )

    paras = sum(len(s["paragraphs"]) for s in sections)
    print(f"pages={n_pages} sections={len(sections)} toc={len(toc)} paragraphs={paras}")
    print(f"page-break merges={len(merges)}")
    print(f"anchors={len(anchors)}/{len(old_book['anchors'])} legacy matched={matched}/{total}")
    for w in weak:
        print("  weak anchor:", w)


if __name__ == "__main__":
    main()
