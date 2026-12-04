"""يسحب صفحات كتاب «الداء والدواء» (الشاملة، رقم 158) إلى مجلد محلي.

الاستخدام: python tools/fetch_shamela.py <مجلد_الحفظ>
يتخطى الصفحات المحفوظة سابقاً، وينتظر بين الطلبات حتى لا يُثقل على الموقع.
"""
import sys
import time
import urllib.request
from pathlib import Path

BOOK_ID = 158
LAST_PAGE = 237
DELAY_SECONDS = 1.5


def main() -> None:
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for page in range(1, LAST_PAGE + 1):
        target = out / f"{page:03d}.html"
        if target.exists() and target.stat().st_size > 10_000:
            continue
        url = f"https://shamela.ws/book/{BOOK_ID}/{page}"
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=30) as resp:
                    target.write_bytes(resp.read())
                break
            except Exception as e:  # noqa: BLE001
                print(f"page {page} attempt {attempt + 1}: {e}", flush=True)
                time.sleep(5)
        print(f"page {page} done", flush=True)
        time.sleep(DELAY_SECONDS)
    (out / "info.html").write_bytes(
        urllib.request.urlopen(
            urllib.request.Request(
                f"https://shamela.ws/book/{BOOK_ID}",
                headers={"User-Agent": "Mozilla/5.0"},
            ),
            timeout=30,
        ).read()
    )
    print("all done", flush=True)


if __name__ == "__main__":
    main()
