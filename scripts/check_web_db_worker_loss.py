"""웹판에서 SQLite 공유 워커가 사라져도 저장·백업이 끝나는지 실제 브라우저로 확인한다.

브라우저는 확장 프로그램 설치·업데이트 등으로 열려 있는 페이지의 공유 워커를 끝낼 수 있다.
여기서는 같은 상황을 CDP로 두 번 만든다: 프로필 저장 직전, 백업 만들기 직전.

    cd frontend/mobile && flutter build web --release
    python scripts/check_web_db_worker_loss.py frontend/mobile/build/web

Chrome(또는 --browser로 지정한 Chromium 계열)과 `pip install websockets`가 필요하다.
통과하면 0, 멈추면 1.
"""

import argparse
import asyncio
import functools
import http.server
import json
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

import websockets

CHROME = r"C:\Program Files\Google\Chrome\Application\chrome.exe"
NAME = "워커점검"

# 화면 변화를 지켜보다가 조건이 맞으면 끝난다. 글자는 Flutter의 접근성 트리에서 읽는다.
PAGE_HELPERS = """
window.__label = e => (e.getAttribute('aria-label') || '') +
  (e.querySelector('flt-semantics') ? '' : e.textContent);
window.__find = s => [...document.querySelectorAll('flt-semantics')]
  .filter(e => __label(e).includes(s)).pop();
window.__wait = (test, ms = 30000) => new Promise((resolve, reject) => {
  const done = () => { const v = test(); if (v) { watch.disconnect(); clearTimeout(timer); resolve(true); } };
  const watch = new MutationObserver(done);
  const timer = setTimeout(() => { watch.disconnect(); reject(new Error('timeout: ' + test)); }, ms);
  watch.observe(document, {subtree: true, childList: true, attributes: true, characterData: true});
  done();
});
// 생존 확인(varGet)을 보낼 때 알린다. 바쁜 워커에 질문이 쌓인 것을 이것으로 안다.
const post = MessagePort.prototype.postMessage;
MessagePort.prototype.postMessage = function (message, ...rest) {
  if (Array.isArray(message) && message[0] === 'varGet') window.__asked?.();
  return post.call(this, message, ...rest);
};
"""


class Browser:
    def __init__(self, socket):
        self.socket = socket
        self.replies = {}
        self.events = asyncio.Queue()
        self.sent = 0
        self.reader = asyncio.create_task(self._read())

    async def _read(self):
        async for raw in self.socket:
            message = json.loads(raw)
            if "id" in message:
                self.replies.pop(message["id"]).set_result(message)
            else:
                self.events.put_nowait(message)

    async def send(self, method, session=None, **params):
        self.sent += 1
        reply = self.replies[self.sent] = asyncio.get_running_loop().create_future()
        body = {"id": self.sent, "method": method, "params": params}
        if session:
            body["sessionId"] = session
        await self.socket.send(json.dumps(body))
        message = await asyncio.wait_for(reply, 60)
        if "error" in message:
            raise RuntimeError(f"{method}: {message['error']}")
        return message["result"]

    async def event(self, method, match=lambda _: True, timeout=30):
        async with asyncio.timeout(timeout):
            while True:
                message = await self.events.get()
                if message["method"] == method and match(message["params"]):
                    return message["params"]

    async def evaluate(self, session, expression):
        result = await self.send(
            "Runtime.evaluate", session, expression=expression, awaitPromise=True, returnByValue=True
        )
        if "exceptionDetails" in result:
            raise RuntimeError(result["exceptionDetails"]["exception"]["description"].splitlines()[0])
        return result["result"].get("value")

    async def kill_shared_worker(self):
        targets = (await self.send("Target.getTargets"))["targetInfos"]
        workers = [t["targetId"] for t in targets if t["type"] == "shared_worker"]
        if not workers:
            raise RuntimeError("SQLite 공유 워커가 없습니다")
        for worker in workers:
            await self.send("Target.closeTarget", targetId=worker)
            await self.event("Target.targetDestroyed", lambda p, w=worker: p["targetId"] == w)


async def devtools_endpoint(process):
    async with asyncio.timeout(30):
        while line := await asyncio.to_thread(process.stderr.readline):
            if "DevTools listening on" in line:
                return line.split()[-1]
    raise RuntimeError("브라우저가 DevTools 주소를 알리지 않았습니다")


async def scenario(browser, url, downloads):
    await browser.send("Target.setDiscoverTargets", discover=True)
    await browser.send(
        "Browser.setDownloadBehavior", behavior="allow", downloadPath=str(downloads), eventsEnabled=True
    )
    target = (await browser.send("Target.createTarget", url="about:blank"))["targetId"]
    page = (await browser.send("Target.attachToTarget", targetId=target, flatten=True))["sessionId"]
    await browser.send("Page.enable", page)
    await browser.send("Page.addScriptToEvaluateOnNewDocument", page, source=PAGE_HELPERS)
    await browser.send("Page.navigate", page, url=url)
    await browser.event("Page.loadEventFired")

    run = functools.partial(browser.evaluate, page)
    await run("__wait(() => document.querySelector('flt-semantics-placeholder, flt-semantics'))")
    await run("document.querySelector('flt-semantics-placeholder')?.click()")
    await run("__wait(() => __find('내 기록장 시작하기') && document.querySelector('input'))")

    async def type_name_and_start():
        await run("document.querySelector('input').focus(); document.querySelector('input').click()")
        await run("__wait(() => document.activeElement?.tagName === 'INPUT')")
        await run("document.activeElement.select()")
        await browser.send("Input.insertText", page, text=NAME)
        await run("__find('내 기록장 시작하기').click()")

    await browser.kill_shared_worker()
    await type_name_and_start()
    # Flutter가 입력란에 붙기 전에 친 글자는 버려진다. 그때는 이름을 물어보므로 한 번 더 친다.
    await run("__wait(() => __find('축의대 모드') || __find('이름이나 별명을 입력'))")
    if not await run("!!__find('축의대 모드')"):
        await type_name_and_start()
        await run("__wait(() => __find('축의대 모드'))")
    print("통과: 워커가 사라진 뒤 프로필 저장")

    await run("location.hash = '#/backup'")
    await run("__wait(() => __find('기록 백업 파일 만들기'))")
    await browser.kill_shared_worker()
    await run("__find('기록 백업 파일 만들기').click()")
    started = await browser.event("Browser.downloadWillBegin")
    await browser.event("Browser.downloadProgress", lambda p: p["state"] == "completed")
    backup = json.loads((downloads / started["suggestedFilename"]).read_text(encoding="utf-8"))
    if [row["name"] for row in backup["profile"]] != [NAME]:
        raise RuntimeError(f"백업에 저장한 프로필이 없습니다: {backup['profile']}")
    print("통과: 워커가 다시 사라진 뒤 백업 파일 만들기")

    # 워커가 바쁜 동안(생존 확인이 워커에 쌓여 있는 동안) 끝나는 경우
    await run("location.hash = '#/home'")
    await run("__wait(() => __find('축의대 모드'))")
    await run("location.hash = '#/backup'")
    await run("__wait(() => __find('기록 백업 파일 만들기'))")
    workers = [t for t in (await browser.send("Target.getTargets"))["targetInfos"] if t["type"] == "shared_worker"]
    worker = (await browser.send("Target.attachToTarget", targetId=workers[0]["targetId"], flatten=True))["sessionId"]
    # 일반 작업으로 10초 바쁘게 만들고 DevTools 연결은 뗀다(붙어 있으면 종료가 루프 뒤로 밀린다).
    await browser.send("Runtime.evaluate", worker,
                       expression="setTimeout(() => { for (const end = Date.now() + 10000; Date.now() < end;) {} }); 1")
    await browser.send("Target.detachFromTarget", sessionId=worker)
    while not browser.events.empty():
        browser.events.get_nowait()
    await run("window.__liveness = new Promise(resolve => { window.__asked = resolve; }); 0")
    await run("__find('기록 백업 파일 만들기').click()")
    await run("__liveness")
    await browser.kill_shared_worker()
    await browser.event("Browser.downloadWillBegin")
    await browser.event("Browser.downloadProgress", lambda p: p["state"] == "completed")
    print("통과: 바쁜 워커가 사라진 뒤 백업 파일 만들기")


async def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("build", type=Path, help="flutter build web 결과 폴더")
    parser.add_argument("--browser", default=CHROME)
    args = parser.parse_args()

    class Handler(http.server.SimpleHTTPRequestHandler):
        extensions_map = {
            **http.server.SimpleHTTPRequestHandler.extensions_map,
            ".js": "application/javascript",
            ".wasm": "application/wasm",
        }

        def log_message(self, *_):
            pass

    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 0), functools.partial(Handler, directory=str(args.build.resolve(strict=True)))
    )
    threading.Thread(target=server.serve_forever, daemon=True).start()
    work = Path(tempfile.mkdtemp(prefix="sangsang-worker-"))
    downloads = work / "downloads"
    downloads.mkdir()
    # 확장 프로그램을 끄면 워커는 이 스크립트가 끝낼 때만 사라진다.
    process = subprocess.Popen(
        [
            args.browser,
            "--headless=new",
            "--disable-extensions",
            "--no-first-run",
            "--remote-debugging-port=0",
            "--window-size=1280,1000",
            f"--user-data-dir={work / 'profile'}",
            "about:blank",
        ],
        stderr=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        text=True,
        errors="replace",
    )
    try:
        endpoint = await devtools_endpoint(process)
        # 남는 로그로 파이프가 차서 브라우저가 멈추지 않게 계속 비운다.
        threading.Thread(target=process.stderr.read, daemon=True).start()
        async with websockets.connect(endpoint, max_size=None) as socket:
            browser = Browser(socket)
            try:
                await scenario(browser, f"http://localhost:{server.server_port}/", downloads)
            except (RuntimeError, TimeoutError) as error:
                print(f"실패: {str(error) or '시간 초과'}")
                return 1
            finally:
                await browser.send("Browser.close")
                browser.reader.cancel()
        return 0
    finally:
        try:
            process.wait(15)
        except subprocess.TimeoutExpired:
            process.kill()
        server.shutdown()
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(asyncio.run(main()))
