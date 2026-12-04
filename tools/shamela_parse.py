"""تحليل صفحات الشاملة المحفوظة إلى فقرات مسطّحة (يستخدمه convert_shamela.py)."""
import html
import re
from dataclasses import dataclass, field
from pathlib import Path

_NASS = re.compile(
    r'<div class="nass"[^>]*data-page-id="(\d+)"[^>]*data-page-num="(\d+)"[^>]*>(.*?)</div>\s*<div id="appended_pages"',
    re.S,
)
_P = re.compile(r"<p>(.*?)</p>", re.S)
_TAG = re.compile(r"<[^>]+>")


@dataclass
class RawPara:
    page_id: int
    page_num: int
    text: str
    # مواضع عبارات القول (c5) في النص: (بداية، نهاية)
    marks: list = field(default_factory=list)
    # الفقرة كلها عنوان بين [] بلون c4
    is_heading: bool = False


def _clean_inner(inner: str):
    """يحوّل HTML الفقرة إلى نص، ويُعيد مواضع c5."""
    inner = re.sub(r'<span[^>]*class="anchor"[^>]*></span>', "", inner)
    inner = re.sub(r'<a [^>]*class="btn_tag[^"]*"[^>]*>.*?</a>', "", inner, flags=re.S)
    out = []
    marks = []
    pos = 0
    stack = []
    for tok in re.split(r"(<[^>]+>)", inner):
        if not tok:
            continue
        if tok.startswith("<"):
            m = re.match(r'<span class="(c\d)">', tok)
            if m:
                stack.append((m.group(1), pos))
            elif tok.startswith("</span"):
                if stack:
                    cls, start = stack.pop()
                    if cls == "c5":
                        marks.append([start, pos])
            continue
        t = html.unescape(tok)
        out.append(t)
        pos += len(t)
    return "".join(out), marks


def _tidy(text: str, marks):
    """يوحّد المسافات ويحذف المسافة قبل علامات الترقيم مع تعديل المواضع."""
    keep = []
    n = len(text)
    for i, ch in enumerate(text):
        if ch.isspace():
            nxt = text[i + 1] if i + 1 < n else ""
            prev = keep[-1][1] if keep else ""
            if not keep or prev == " " or nxt in ".،؛:؟!)" or nxt.isspace() or nxt == "":
                continue
            ch = " "
        keep.append((i, ch))
    mapping = {}
    for new, (old, _) in enumerate(keep):
        mapping[old] = new
    def remap(x):
        while x < n and x not in mapping:
            x += 1
        return mapping.get(x, len(keep))
    new_marks = []
    for a, b in marks:
        na, nb = remap(a), remap(b)
        # لا نُدخل المسافات الطرفية في العبارة
        s = "".join(c for _, c in keep)
        while na < nb and s[na] == " ":
            na += 1
        while nb > na and s[nb - 1] == " ":
            nb -= 1
        if nb > na:
            new_marks.append([na, nb])
    return "".join(c for _, c in keep), new_marks


def _quran_brackets(text: str) -> str:
    """الآيات في الشاملة بين {} — نحوّلها إلى ﴿﴾ كما يعرضها التطبيق."""
    return text.replace("{", "﴿").replace("}", "﴾")


def parse_page(path: Path):
    s = path.read_text(encoding="utf-8")
    m = _NASS.search(s)
    if not m:
        raise ValueError(f"no text in {path}")
    page_id, page_num, body = int(m.group(1)), int(m.group(2)), m.group(3)
    paras = []
    for pm in _P.finditer(body):
        inner = pm.group(1)
        stripped = _TAG.sub("", re.sub(r'<a [^>]*class="btn_tag.*?</a>', "", inner, flags=re.S))
        is_heading = bool(
            re.fullmatch(r'\s*(?:<span[^>]*class="anchor"[^>]*></span>)?\s*<span class="c4">\[[^\]]*\]</span>\s*(?:<a .*?</a>)?\s*', inner, re.S)
        )
        text, marks = _clean_inner(inner)
        text, marks = _tidy(text, marks)
        text = _quran_brackets(text)
        if not text:
            continue
        paras.append(RawPara(page_id, page_num, text, marks, is_heading))
    return paras


def parse_toc(path: Path):
    s = path.read_text(encoding="utf-8")
    i = s.find('class="betaka-index"')
    seg = s[i:]
    seg = seg[: seg.find("</ul></div>") + 10] if "</ul></div>" in seg else seg
    return [
        (int(pid), html.unescape(title).strip())
        for pid, title in re.findall(
            r'<a href="https://shamela.ws/book/158/(\d+)[^"]*">([^<]+)</a>', seg
        )
    ]
