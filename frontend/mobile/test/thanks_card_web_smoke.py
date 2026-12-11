"""After `flutter build web --release`, run `python test/thanks_card_web_smoke.py`.

Requires Playwright for Python and Microsoft Edge. Serves the local build and
creates a synthetic person through the app. Pass an output directory to save
screenshots outside build/web-smoke-evidence.
"""

import base64
import re
import sys
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import TimeoutError as PlaywrightTimeout
from playwright.sync_api import expect, sync_playwright


BUILD = Path(__file__).resolve().parents[1] / "build" / "web"
EVIDENCE = Path(sys.argv[1]) if len(sys.argv) > 1 else BUILD.parent / "web-smoke-evidence"
GREETINGS = {
    "two-dates": "2026.12.10, 2026.12.11에 만나요",
    "date-newline-year": "2026-12-10.\n2027년에도 만나요",
}
REJECTED = (
    "1﹐000", "1,000,000", "30,000원", "010,1234,5678", "010 2012 12 12",
    "010\n2012-12-12", "2012-12-12.\n010 1234 5678", "010 2012-12-12.\n2027년에도 만나요",
)


def seed_person(page):
    name = page.get_by_role("textbox", name="어떤 이름")
    focus_by_position(page, name, 'input[aria-label^="어떤 이름"]')
    page.locator("input:focus").fill("QA")
    expect(page.locator("input:focus")).to_have_value("QA")
    page.get_by_role("button", name="내 기록장 시작하기").click()
    page.get_by_role("tab", name="사람", exact=True).click()
    page.get_by_role("button", name="첫 사람 추가하기", exact=True).click()
    person_name = page.get_by_role("textbox", name=re.compile(r"^이름(?:$| 예:)"))
    input_selector = 'input[aria-label^="이름"]:not([aria-label="이름으로 찾기"])'
    focus_by_position(page, person_name, input_selector)
    page.keyboard.type("Card QA", delay=35)
    expect(page.locator(f"{input_selector}:focus")).to_have_value("Card QA")
    page.get_by_role("button", name="사람 추가하기", exact=True).click()
    person = page.get_by_role("banner", name="Card QA 내역 보기")
    person.wait_for()
    bounds = person.bounding_box()
    assert bounds is not None
    page.mouse.click(bounds["x"] + bounds["width"] / 2, bounds["y"] + 20)
    page.get_by_role("button", name="감사 카드 보내기").click()
    print("SETUP: Card QA created via 사람 → 첫 사람 추가하기", flush=True)


def focus_by_position(page, field, tag):
    # Flutter replaces the semantics element during the route transition.
    for attempt in range(3):
        field.wait_for()
        bounds = field.bounding_box()
        if bounds is not None:
            page.mouse.click(bounds["x"] + bounds["width"] / 2, bounds["y"] + bounds["height"] / 2)
        try:
            page.locator(f"{tag}:focus").wait_for(timeout=1500)
            return
        except PlaywrightTimeout:
            if attempt == 2:
                raise


def check_card(context, origin, label, greeting, sender_rejections):
    sender = context.new_page()
    sender.add_init_script("""
        window.addEventListener('flutter-first-frame', () =>
          document.querySelector('flt-semantics-placeholder')?.click(), {once: true});
    """)
    sender.goto(origin)
    try:
        seed_person(sender)
    except Exception:
        print(sender.locator("body").aria_snapshot(), flush=True)
        sender.screenshot(path=EVIDENCE / "sender-setup-failure.png")
        raise
    message = sender.get_by_role("textbox", name="인사말")
    share = sender.get_by_role("button", name="링크 공유하기")
    open_card = sender.get_by_role("button", name="받는 분 화면으로 열어 보기")
    for text in sender_rejections:
        focus_by_position(sender, message, "textarea")
        sender.keyboard.press("ControlOrMeta+A")
        sender.keyboard.insert_text(text)
        expect(sender.locator("textarea:focus")).to_have_value(text)
        expect(share).to_be_disabled()
        expect(open_card).to_be_disabled()
        if text == REJECTED[0]:
            sender.screenshot(path=EVIDENCE / "sender-fe50-blocked.png")
        print(f"SENDER: {text!r}; share disabled; open disabled", flush=True)
    focus_by_position(sender, message, "textarea")
    sender.keyboard.press("ControlOrMeta+A")
    sender.keyboard.insert_text(greeting)
    expect(sender.locator("textarea:focus")).to_have_value(greeting)
    expect(share).to_be_enabled()
    expect(open_card).to_be_enabled()
    with sender.expect_popup() as popup:
        open_card.click()
    card = popup.value
    card.wait_for_url(re.compile(rf"^{re.escape(origin)}/thanks/#1"), wait_until="domcontentloaded")
    print(f"GENERATED LINK ({label}): {card.url}", flush=True)
    card.get_by_role("button", name="감사 카드 열어 보기").click()
    rendered = card.locator("article .msg")
    expect(rendered).to_be_visible()
    assert rendered.inner_text() == greeting, repr(rendered.inner_text())
    card.screenshot(path=EVIDENCE / f"recipient-{label}-open.png")
    print(f"RENDERED ({label}): {rendered.inner_text()!r}", flush=True)


def check_recipient_rejections(browser, origin):
    context = browser.new_context(viewport={"width": 1440, "height": 1000})
    try:
        rejection = context.new_page()
        for text in REJECTED:
            # The sender won't issue a bad link; test the wire format independently.
            body = base64.urlsafe_b64encode(f"w\x1f0\x1f\x1f\x1f{text}".encode()).decode().rstrip("=")
            rejection.goto(f"{origin}/thanks/#1{body}")
            expect(rejection.get_by_text("카드를 열 수 없어요.", exact=True)).to_be_visible()
            expect(rejection.locator("article.card")).to_have_count(0)
            if text == REJECTED[0]:
                rejection.screenshot(path=EVIDENCE / "recipient-fe50-blocked.png")
            print(f"RECIPIENT: {text!r}; 카드를 열 수 없어요.; no card", flush=True)
    finally:
        context.close()


def main():
    if not (BUILD / "thanks" / "index.html").is_file():
        raise SystemExit("Run flutter build web --release first.")
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    handler = partial(SimpleHTTPRequestHandler, directory=BUILD)
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as playwright:
                browser = playwright.chromium.launch(channel="msedge", headless=True)
                try:
                    print(f"EDGE: {browser.version}", flush=True)
                    origin = f"http://127.0.0.1:{server.server_port}"
                    for i, (label, greeting) in enumerate(GREETINGS.items()):
                        with browser.new_context(viewport={"width": 1440, "height": 1000}) as context:
                            context.set_default_timeout(25000)
                            check_card(context, origin, label, greeting, REJECTED if i == 0 else (REJECTED[-1],))
                    check_recipient_rejections(browser, origin)
                    print(f"PASS: {len(GREETINGS)} full greetings rendered; both sides blocked {len(REJECTED)} cases")
                finally:
                    browser.close()
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
