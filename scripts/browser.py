#!/usr/bin/env python3
"""Drive a headless Chromium, to look at Vindor the way a visitor does.

Python's standard library only: chromedriver speaks WebDriver over plain HTTP.
It needs `chromium` (or Chrome) and a `chromedriver` of the same version on
the PATH. The browser has no window and a throwaway profile, so it never
touches a browser you have open.

As a library (scripts/browser-check.py uses it):

    with Browser() as b:
        b.go("http://127.0.0.1:3000/find")
        b.type("input[name=q]", "janitorial")
        b.click(text="Search")
        b.wait_for("results")
        b.shot("find.png")
        print(b.errors())

From a shell, for one page:

    scripts/browser.py shot http://127.0.0.1:3000/find find.png [--width 390]
    scripts/browser.py text http://127.0.0.1:3000/find
"""

import base64
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ELEMENT = "element-6066-11e4-a52e-4f735466cecf"


class BrowserError(Exception):
    pass


def which(*names):
    for name in names:
        found = shutil.which(name)
        if found:
            return found
    raise BrowserError("none of these is on the PATH: " + ", ".join(names))


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Browser:
    def __init__(self, width=1280, height=900, timeout=10.0):
        self.width, self.height, self.timeout = width, height, timeout
        self.driver = None
        self.session = None
        self.profile = tempfile.mkdtemp(prefix="vindor-browser-")
        self.seen = []

    # --- starting and stopping -------------------------------------------------

    def __enter__(self):
        try:
            self.start()
        except BaseException:
            self.close()
            raise
        return self

    def __exit__(self, *exc):
        self.close()

    def start(self):
        port = free_port()
        self.base = "http://127.0.0.1:%d" % port
        # Its own process group, so closing takes the browser with it.
        self.driver = subprocess.Popen(
            [which("chromedriver"), "--port=%d" % port],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        deadline = time.time() + 15
        while True:
            try:
                if self.call("GET", "/status")["ready"]:
                    break
            except (OSError, BrowserError):
                pass
            if time.time() > deadline or self.driver.poll() is not None:
                raise BrowserError("chromedriver did not start")
            time.sleep(0.1)
        made = self.call(
            "POST",
            "/session",
            {
                "capabilities": {
                    "alwaysMatch": {
                        "browserName": "chrome",
                        "goog:loggingPrefs": {"browser": "ALL"},
                        "goog:chromeOptions": {
                            "binary": which(
                                "chromium", "chromium-browser", "google-chrome-stable"
                            ),
                            "args": [
                                "--headless=new",
                                "--user-data-dir=" + self.profile,
                                "--window-size=%d,%d" % (self.width, self.height),
                                "--no-first-run",
                                "--disable-extensions",
                                "--hide-scrollbars",
                            ],
                        },
                    }
                }
            },
        )
        self.session = made["sessionId"]
        self.resize(self.width, self.height)

    def close(self):
        if self.session:
            try:
                self.call("DELETE", "/session/" + self.session)
            except (OSError, BrowserError):
                pass
            self.session = None
        if self.driver:
            try:
                os.killpg(self.driver.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                self.driver.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(self.driver.pid, signal.SIGKILL)
            self.driver = None
        shutil.rmtree(self.profile, ignore_errors=True)

    # --- the wire ---------------------------------------------------------------

    def call(self, method, path, body=None):
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(
            self.base + path,
            data=data,
            method=method,
            headers={"content-type": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.load(response)["value"]
        except urllib.error.HTTPError as error:
            value = json.load(error).get("value", {})
            raise BrowserError(
                "%s: %s"
                % (value.get("error", error.code), value.get("message", "").split("\n")[0])
            ) from None

    def cmd(self, method, path, body=None):
        return self.call(method, "/session/%s%s" % (self.session, path), body)

    def cdp(self, command, **params):
        return self.cmd("POST", "/goog/cdp/execute", {"cmd": command, "params": params})

    def js(self, script, *args):
        return self.cmd("POST", "/execute/sync", {"script": script, "args": list(args)})

    # --- what a visitor does ------------------------------------------------------

    def resize(self, width, height, phone=False):
        """The page's size. `phone` also says it is a touch screen."""
        self.width, self.height = width, height
        self.cdp(
            "Emulation.setDeviceMetricsOverride",
            width=width,
            height=height,
            deviceScaleFactor=1,
            mobile=phone,
        )

    def go(self, url):
        self.cmd("POST", "/url", {"url": url})
        return self

    def url(self):
        return self.cmd("GET", "/url")

    def title(self):
        return self.cmd("GET", "/title")

    def text(self):
        return self.js("return document.body ? document.body.innerText : ''")

    def html(self):
        return self.cmd("GET", "/source")

    def find(self, css=None, text=None, within=None):
        """Every element that matches: a CSS selector, a link, button or
        label that says exactly `text`, or, with both given, a CSS match
        narrowed to the ones that say exactly `text`."""
        path = "/elements" if within is None else "/element/%s/elements" % within
        if css is not None:
            found = [
                e[ELEMENT]
                for e in self.cmd("POST", path, {"using": "css selector", "value": css})
            ]
            if text is not None:
                found = [e for e in found if self.text_of(e).strip() == text]
            return found
        quoted = "concat('" + text.replace("'", "', \"'\", '") + "', '')"
        value = (
            ".//*[self::a or self::button or self::summary or self::label]"
            "[normalize-space(.)=%s] | .//input[@type='submit'][@value=%s]"
            % (quoted, quoted)
        )
        return [e[ELEMENT] for e in self.cmd("POST", path, {"using": "xpath", "value": value})]

    def one(self, css=None, text=None, within=None):
        """The first match, waiting for it to appear."""
        deadline = time.time() + self.timeout
        while True:
            found = self.find(css, text, within)
            if found:
                return found[0]
            if time.time() > deadline:
                raise BrowserError("not on the page: %s" % (css or text))
            time.sleep(0.1)

    def click(self, css=None, text=None, within=None):
        element = self.one(css, text, within)
        self.js("arguments[0].scrollIntoView({block: 'center'})", {ELEMENT: element})
        self.cmd("POST", "/element/%s/click" % element, {})
        return self

    def type(self, css, words, clear=True):
        element = self.one(css)
        if clear:
            self.cmd("POST", "/element/%s/clear" % element, {})
        self.cmd("POST", "/element/%s/value" % element, {"text": words})
        return self

    def text_of(self, element):
        return self.cmd("GET", "/element/%s/text" % element)

    def attribute(self, element, name):
        return self.cmd("GET", "/element/%s/attribute/%s" % (element, name))

    def wait_for(self, words, gone=False):
        """Wait until the page shows `words` (or, with `gone`, stops)."""
        deadline = time.time() + self.timeout
        while True:
            if (words in self.text()) != gone:
                return self
            if time.time() > deadline:
                raise BrowserError(
                    "%s: %r" % ("still on the page" if gone else "never showed", words)
                )
            time.sleep(0.1)

    def shot(self, file, full=True, of=None):
        """A picture of the whole page; with `full=False`, of the part on
        screen; with `of` (a CSS selector), of that element."""
        if of is not None:
            box = self.js(
                "const r = arguments[0].getBoundingClientRect();"
                "return {x: r.x + scrollX, y: r.y + scrollY, width: r.width, height: r.height}",
                {ELEMENT: self.one(of)},
            )
            clip = dict(box, scale=1)
        elif full:
            size = self.cdp("Page.getLayoutMetrics")["cssContentSize"]
            clip = {
                "x": 0,
                "y": 0,
                "width": max(size["width"], self.width),
                "height": min(max(size["height"], self.height), 12000),
                "scale": 1,
            }
        else:
            at = self.js("return [scrollX, scrollY]")
            clip = {
                "x": at[0],
                "y": at[1],
                "width": self.width,
                "height": self.height,
                "scale": 1,
            }
        picture = self.cdp(
            "Page.captureScreenshot",
            format="png",
            captureBeyondViewport=True,
            clip=clip,
        )
        os.makedirs(os.path.dirname(os.path.abspath(file)), exist_ok=True)
        with open(file, "wb") as out:
            out.write(base64.b64decode(picture["data"]))
        return file

    def console(self):
        """What the page has logged since the last call: (level, message)."""
        entries = self.cmd("POST", "/se/log", {"type": "browser"})
        new = [(e["level"], e["message"]) for e in entries]
        self.seen.extend(new)
        return new

    def errors(self):
        """Errors the page logged since the last call, a missing favicon aside."""
        return [
            message
            for level, message in self.console()
            if level == "SEVERE" and "favicon" not in message
        ]


def main(argv):
    if len(argv) < 3 or argv[1] not in ("shot", "text"):
        print(__doc__.strip().split("From a shell")[1].split("\n", 1)[1], file=sys.stderr)
        return 2
    width = 1280
    if "--width" in argv:
        at = argv.index("--width")
        width = int(argv[at + 1])
        del argv[at : at + 2]
    with Browser(width=width, height=844 if width < 600 else 900) as b:
        if width < 600:
            b.resize(width, 844, phone=True)
        b.go(argv[2])
        time.sleep(0.5)
        if argv[1] == "shot":
            print(b.shot(argv[3] if len(argv) > 3 else "page.png"))
        else:
            print(b.text())
        for error in b.errors():
            print("console error: " + error, file=sys.stderr)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(list(sys.argv)))
    except BrowserError as error:
        print("browser: %s" % error, file=sys.stderr)
        sys.exit(1)
