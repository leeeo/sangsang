"""웹판에서 저장·복원 성공 안내 직후 SQLite 공유 워커가 끝나면 그 기록이 남는지 잰다.

    (frontend/mobile 에서) flutter build web --release
    (저장소 최상위에서) python -m scripts.measure_web_save_loss frontend/mobile/build/web --runs 40

save: 기록 1건 저장 → "마음을 기록했어요." → 정해 둔 시간 뒤 워커 종료 → 새로고침 → 백업 파일로 기록 수.
restore(--mode restore): 매 회 새 ID로 된 --rows행 백업 복원 → "복원했어요" → 같은 방식으로 늘어난 수를 센다.
종료까지의 시간(0·10·25·50·100ms를 돌아가며)이 재려는 값이라, 그 대기만은 시간으로 둔다.
"""

import argparse
import asyncio
import functools
import http.server
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading

import websockets

from scripts.check_web_db_worker_loss import CHROME, NAME, PAGE_HELPERS, Browser, devtools_endpoint

DELAYS_MS = (0, 10, 25, 50, 100)


async def open_app(browser, url, downloads):
    await browser.send("Target.setDiscoverTargets", discover=True)
    await browser.send("Browser.setDownloadBehavior", behavior="allowAndName",
                       downloadPath=str(downloads), eventsEnabled=True)
    target = (await browser.send("Target.createTarget", url="about:blank"))["targetId"]
    page = (await browser.send("Target.attachToTarget", targetId=target, flatten=True))["sessionId"]
    await browser.send("Page.enable", page)
    await browser.send("DOM.enable", page)
    await browser.send("Page.setInterceptFileChooserDialog", page, enabled=True)
    await browser.send("Page.addScriptToEvaluateOnNewDocument", page, source=PAGE_HELPERS)
    await browser.send("Page.navigate", page, url=url)
    await browser.event("Page.loadEventFired")
    run = functools.partial(browser.evaluate, page)
    await wait_app(run)
    await run("__wait(() => __find('내 기록장 시작하기') && document.querySelector('input'))")
    await run("document.querySelector('input').focus(); document.querySelector('input').click()")
    await run("__wait(() => document.activeElement?.tagName === 'INPUT')")
    await browser.send("Input.insertText", page, text=NAME)
    await run("__find('내 기록장 시작하기').click()")
    await run("__wait(() => __find('축의대 모드') || __find('이름이나 별명을 입력'))")
    if not await run("!!__find('축의대 모드')"):
        raise RuntimeError("첫 설정을 마치지 못했습니다")
    return page, run


async def wait_app(run):
    await run("__wait(() => document.querySelector('flt-semantics-placeholder, flt-semantics'))")
    await run("document.querySelector('flt-semantics-placeholder')?.click()")


async def save_one(run):
    await run("location.hash = '#/transactions/new'")
    await run("__wait(() => __find('보낸 경조사비 저장'))")
    await run("__find('5만 원').click()")
    await run("__find('분류 선택').click()")
    await run("__wait(() => __find('결혼 축의금'))")
    await run("__find('결혼 축의금').click()")
    await run("__wait(() => !__find('분류 선택'))")
    try:
        await run("__wait(() => __find('보낸 경조사비 저장'), 10000)")
    except RuntimeError:
        labels = await run("[...document.querySelectorAll('flt-semantics')].map(__label).filter(Boolean).slice(0, 40)")
        raise RuntimeError(f"저장 버튼이 없습니다: {labels}") from None
    await run("window.__saved = __wait(() => __find('마음을 기록했어요.')); 0")
    await run("__find('보낸 경조사비 저장').click()")
    await run("__saved")


async def count_records(browser, page, run, downloads):
    await run("location.hash = '#/backup'")
    await run("__wait(() => __find('기록 백업 파일 만들기'))")
    await run("__find('기록 백업 파일 만들기').click()")
    started = await browser.event("Browser.downloadWillBegin")
    await browser.event("Browser.downloadProgress",
                        lambda p: p["guid"] == started["guid"] and p["state"] == "completed")
    backup = json.loads((downloads / started["guid"]).read_text(encoding="utf-8"))
    return len(backup["transactions"])


def big_backup(path, rows, tag):
    data = {"app": "sangbu-sangjo", "schema": 1, "exported_at": "2026-12-18T09:00:00.000",
            "profile": [], "categories": [], "relationships": [],
            "transactions": [{"id": f"loss-{tag}-{n}", "category_id": "sys-01", "amount": 50000,
                              "type": "expense", "transaction_date": "2026-12-18",
                              "created_at": "2026-12-18T09:00:00.000"} for n in range(rows)]}
    path.write_text(json.dumps(data), encoding="utf-8")


async def restore_one(browser, page, run, file):
    await run("location.hash = '#/backup'")
    await run("__wait(() => __find('백업 파일로 복원하기'))")
    # 파일 선택 창은 사용자 동작으로 누른 클릭에서만 열린다.
    await browser.send("Runtime.evaluate", page, expression="__find('백업 파일로 복원하기').click()",
                       userGesture=True)
    chooser = await browser.event("Page.fileChooserOpened")
    await browser.send("DOM.setFileInputFiles", page, files=[str(file)], backendNodeId=chooser["backendNodeId"])
    await run("__wait(() => __find('덮어쓰고 가져오기'), 60000)")
    await run("window.__saved = __wait(() => __find('복원했어요'), 120000); 0")
    await run("__find('덮어쓰고 가져오기').click()")
    await run("__saved")


async def measure_restore(browser, url, downloads, runs, rows):
    lost = {d: 0 for d in DELAYS_MS}
    tried = {d: 0 for d in DELAYS_MS}
    page, run = await open_app(browser, url, downloads)
    expected = await count_records(browser, page, run, downloads)
    for i in range(runs):
        delay = DELAYS_MS[i % len(DELAYS_MS)]
        file = downloads.parent / f"big-{i}.json"
        big_backup(file, rows, i)
        await restore_one(browser, page, run, file)
        await asyncio.sleep(delay / 1000)
        await browser.kill_shared_worker()
        tried[delay] += 1
        await browser.send("Page.reload", page)
        await browser.event("Page.loadEventFired")
        await wait_app(run)
        await run("__wait(() => __find('축의대 모드'))")
        found = await count_records(browser, page, run, downloads)
        expected += rows
        if found < expected:
            lost[delay] += 1
            expected = found
        file.unlink()
        print(f"{i + 1}/{runs} 대기 {delay}ms · 기록 {found} · 유실 회차 {sum(lost.values())}", flush=True)
    return {"mode": "restore", "rows": rows, "runs": runs, "lost_runs": sum(lost.values()),
            "by_delay_ms": {str(d): {"tried": tried[d], "lost": lost[d]} for d in DELAYS_MS}}


async def measure(browser, url, downloads, runs):
    page, run = await open_app(browser, url, downloads)
    expected = await count_records(browser, page, run, downloads)
    lost = {d: 0 for d in DELAYS_MS}
    tried = {d: 0 for d in DELAYS_MS}
    for i in range(runs):
        delay = DELAYS_MS[i % len(DELAYS_MS)]
        await save_one(run)
        await asyncio.sleep(delay / 1000)
        await browser.kill_shared_worker()
        expected += 1
        tried[delay] += 1
        await browser.send("Page.reload", page)
        await browser.event("Page.loadEventFired")
        await wait_app(run)
        await run("__wait(() => __find('축의대 모드'))")
        found = await count_records(browser, page, run, downloads)
        if found < expected:
            lost[delay] += expected - found
            expected = found
        print(f"{i + 1}/{runs} 대기 {delay}ms · 기록 {found} · 유실 누계 {sum(lost.values())}", flush=True)
    return {"runs": runs, "lost": sum(lost.values()),
            "by_delay_ms": {str(d): {"tried": tried[d], "lost": lost[d]} for d in DELAYS_MS}}


async def main():
    parser = argparse.ArgumentParser(description="웹판 저장 직후 워커 종료 시 유실 측정")
    parser.add_argument("build", type=Path, help="flutter build web 결과 폴더")
    parser.add_argument("--runs", type=int, default=40)
    parser.add_argument("--mode", choices=("save", "restore"), default="save")
    parser.add_argument("--rows", type=int, default=3000)
    parser.add_argument("--browser", default=CHROME)
    args = parser.parse_args()

    class Handler(http.server.SimpleHTTPRequestHandler):
        extensions_map = {
            **http.server.SimpleHTTPRequestHandler.extensions_map,
            ".js": "application/javascript",
            ".wasm": "application/wasm",
        }

        def log_message(self, format, *args):
            pass

    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 0), functools.partial(Handler, directory=str(args.build.resolve(strict=True)))
    )
    threading.Thread(target=server.serve_forever, daemon=True).start()
    work = Path(tempfile.mkdtemp(prefix="sangsang-save-loss-"))
    downloads = work / "downloads"
    downloads.mkdir()
    process = subprocess.Popen(
        [args.browser, "--headless=new", "--disable-extensions", "--no-first-run",
         "--remote-debugging-port=0", "--window-size=1280,1000", f"--user-data-dir={work / 'profile'}",
         "about:blank"],
        stderr=subprocess.PIPE, stdout=subprocess.DEVNULL, text=True, errors="replace",
    )
    try:
        endpoint = await devtools_endpoint(process)
        stderr = process.stderr
        if stderr is None:
            raise RuntimeError("브라우저 stderr 를 열지 못했습니다")
        threading.Thread(target=stderr.read, daemon=True).start()
        async with websockets.connect(endpoint, max_size=None) as socket:
            browser = Browser(socket)
            try:
                url = f"http://localhost:{server.server_port}/"
                result = (await measure_restore(browser, url, downloads, args.runs, args.rows) if args.mode == "restore"
                          else await measure(browser, url, downloads, args.runs))
            finally:
                await browser.send("Browser.close")
                browser.reader.cancel()
        print(json.dumps(result, ensure_ascii=False))
        return 0
    finally:
        try:
            process.wait(15)
        except subprocess.TimeoutExpired:
            process.kill()
        server.shutdown()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(asyncio.run(main()))
