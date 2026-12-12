#!/usr/bin/env python3
"""Walk Vindor in a headless browser, the way a visitor and a member would.

    make browser-check

It starts the dev server (`gleam dev`: a fresh sample database, a stand-in
for a member's own server, and /dev/sign-in in place of a password), opens
each page at a desktop width and a phone width, clicks through the
signed-in parts as a made-up member, and saves a picture of every step.

A step fails when words that should be on the page are not, when the page
logs an error, when it scrolls sideways, or when the top bar hides a tab.
It prints one line a step and exits 1 if any failed.

    scripts/browser-check.py [--url http://127.0.0.1:3111] [--out DIR]
                             [--query WORDS] [--only 1280|390]

--url     check a dev server that is already running; none is started
--out     where the pictures go (default server/build/browser/shots)
--query   what to search the finder for (default "construction", which
          the sample notices have)

What it cannot check: Bluesky's own sign-in page, a record landing in a
real repository, and Jetstream sending it back. Those need a real account.
"""

import json
import os
import shlex
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from browser import Browser, BrowserError, free_port  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEMBER = "browser-check.example"

# A tab of the top bar that sticks out of the strip that holds the tabs.
CLIPPED = """
const nav = document.querySelector('.ui-app-bar-nav');
if (!nav) return [];
const box = nav.getBoundingClientRect();
return [...nav.querySelectorAll('.ui-app-bar-link')].filter(a => {
  const r = a.getBoundingClientRect();
  return r.left < box.left - 1 || r.right > box.right + 1;
}).map(a => a.innerText);
"""

# Two things in the top bar drawn on top of each other.
OVERLAPS = """
const all = [...document.querySelectorAll(
  '.ui-app-bar-brand, .ui-app-bar-nav, .ui-app-bar-trailing > *')];
const out = [];
for (let i = 0; i < all.length; i++) for (let j = i + 1; j < all.length; j++) {
  const a = all[i].getBoundingClientRect(), b = all[j].getBoundingClientRect();
  if (a.width && b.width && a.left < b.right - 1 && b.left < a.right - 1
      && a.top < b.bottom - 1 && b.top < a.bottom - 1)
    out.push(all[i].innerText.trim().slice(0, 16) + ' / ' + all[j].innerText.trim().slice(0, 16));
}
return out;
"""

# How well an element's words stand out from its own background (WCAG).
CONTRAST = """
const lum = c => { const [r, g, b] = c.match(/[\\d.]+/g).slice(0, 3).map(Number).map(v => {
  v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const style = getComputedStyle(arguments[0]);
const a = lum(style.color), b = lum(style.backgroundColor);
return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
"""


class Skip(Exception):
    pass


class Walk:
    def __init__(self, browser, site, out, query):
        self.b, self.site, self.out, self.query = browser, site, out, query
        self.width = 1280
        self.passed, self.failed, self.skipped = 0, [], 0
        self.graph = bool(self.status().get("graph"))
        self.notice = None

    def status(self):
        with urllib.request.urlopen(self.site + "/api/status", timeout=10) as r:
            return json.load(r)

    # --- one step --------------------------------------------------------------

    def step(self, name, run):
        label = "%4d  %s" % (self.width, name)
        file = os.path.join(self.out, "%d-%s.png" % (self.width, name.split(":")[0].replace(" ", "-")))
        try:
            run()
            self.page_is_sound()
            self.b.shot(file, full=False)
            self.passed += 1
            print("ok    " + label, flush=True)
        except Skip as why:
            self.skipped += 1
            print("skip  %s (%s)" % (label, why), flush=True)
        except BrowserError as why:
            self.failed.append(label)
            try:
                self.b.shot(file.replace(".png", "-FAILED.png"), full=False)
            except BrowserError:
                pass
            self.b.errors()
            print("FAIL  %s\n      %s\n      at %s" % (label, why, self.b.url()), flush=True)

    def page_is_sound(self):
        errors = self.b.errors()
        if errors:
            raise BrowserError("the page logged: " + "; ".join(errors)[:400])
        wide = self.b.js("return document.documentElement.scrollWidth")
        if wide > self.width + 1:
            raise BrowserError(
                "the page scrolls sideways: %d px wide in a %d px window" % (wide, self.width)
            )
        over = self.b.js(OVERLAPS)
        if over:
            raise BrowserError("drawn on top of each other in the top bar: " + "; ".join(over))
        # The tabs scroll sideways on a screen too narrow for five of them.
        clipped = self.b.js(CLIPPED) if self.width >= 360 else []
        if clipped:
            raise BrowserError("tabs cut off in the top bar: " + ", ".join(clipped))

    def go(self, path):
        self.b.go(self.site + path)

    def arrives(self, part):
        """Wait for the address to change: a click that loads a new page
        returns before the page is there."""
        deadline = time.time() + 10
        while part not in self.b.url():
            if time.time() > deadline:
                raise BrowserError("never got to an address with %r" % part)
            time.sleep(0.1)

    def shows(self, *words):
        for w in words:
            self.b.wait_for(w)

    def lacks(self, *words):
        text = self.b.text()
        for w in words:
            if w in text:
                raise BrowserError("should not be on the page: %r" % w)

    # --- signed out ------------------------------------------------------------

    def find(self):
        self.go("/find")
        self.shows("Find government contracts you can actually win")
        button = self.b.one("form.find button")
        for scheme in ("light", "dark"):
            self.b.cdp(
                "Emulation.setEmulatedMedia",
                features=[{"name": "prefers-color-scheme", "value": scheme}],
            )
            contrast = self.b.js(CONTRAST, {"element-6066-11e4-a52e-4f735466cecf": button})
            if contrast < 4.5:
                raise BrowserError(
                    "the search button's words are hard to read in %s mode: contrast %.1f to 1, and 4.5 is the least"
                    % (scheme, contrast)
                )
        self.b.cdp("Emulation.setEmulatedMedia", features=[])
        self.b.type("form.find input[name=q]", self.query)
        self.b.click("form.find button")
        self.arrives("q=")
        try:
            first = self.b.one("a[href^='/notices/']")
        except BrowserError:
            raise BrowserError("searching for %r found no notice" % self.query)
        self.notice = self.b.attribute(first, "href")

    def notice_page(self):
        if not self.notice:
            raise Skip("the search found no notice")
        self.b.go(self.notice) if self.notice.startswith("http") else self.go(self.notice)
        self.shows("Why a first-timer has a shot", "What you need to bid", "Going for this")
        if self.graph:
            self.shows("Who does this kind of work")

    def company_page(self):
        if not self.graph:
            raise Skip("no contract graph: run make graph")
        if not self.b.find("a[href^='/company/']"):
            raise Skip("no company does work like this notice")
        self.b.click("a[href^='/company/']")
        self.shows("UEI ", "Prime contracts won")
        # The facts are counts. (A description is the government's own
        # words, and may mention money; the facts are ours.)
        facts = self.b.text_of(self.b.one(".facts"))
        if "$" in facts:
            raise BrowserError("an amount among the facts: %r" % facts)

    def trade_page(self):
        if not self.notice:
            raise Skip("the search found no notice")
        self.b.go(self.notice) if self.notice.startswith("http") else self.go(self.notice)
        if not self.b.find("a[href^='/trades/']"):
            raise Skip("this notice has no industry page")
        self.b.click("a[href^='/trades/']")
        self.shows("contracts open to small businesses")

    def app_screens(self):
        self.go("/")
        self.shows("What to go after")
        self.b.wait_for(
            "No open notices" if self.status().get("contracts") == 0 else "closest contracts"
        )
        for tab, words in [
            ("Search", "Search by meaning"),
            ("Pursuits", "The notices you follow"),
            ("Monitor", "HEALTH"),
            ("Stats", "Six questions public data can answer"),
            ("Matches", "What to go after"),
        ]:
            self.b.click(".ui-app-bar-link[href='%s']" % {"Matches": "/"}.get(tab, "/" + tab.lower()))
            self.shows(words)
            self.page_is_sound()

    # --- signed in -------------------------------------------------------------

    def sign_in(self):
        self.go("/dev/sign-in?as=" + MEMBER)
        if "/dev/sign-in" in self.b.url():
            raise Skip("not a dev server: there is no /dev/sign-in here")
        self.shows("@" + MEMBER, "Sign out", "Publish profile")

    def signed_in(self):
        if "@" + MEMBER not in self.b.text():
            raise Skip("not signed in")

    def going(self):
        self.signed_in()
        # The sample's deadlines are real dates, and they pass.
        if self.status().get("contracts") == 0:
            raise Skip("the sample has no open notices: run make data")
        self.b.wait_for("I'm going for this")
        self.b.click(text="I'm going for this")
        self.shows("What you bring", "Public. Saved in your own atproto repository")
        self.b.type("textarea", "Two crews and a bonded project manager.")
        self.b.click(text="Post")
        self.shows("You're going for this as a sub", "Take down")

    def take_down(self):
        self.signed_in()
        if "Take down" not in self.b.text():
            raise Skip("nothing was posted")
        self.b.click(text="Take down")
        self.b.wait_for("Take down", gone=True)

    def profile(self):
        self.signed_in()
        self.b.js("scrollTo(0, 0)")
        self.b.click(text="Edit")
        self.shows("What you do", "NAICS codes")
        self.b.type(".page input", "Browser Check Builders")
        self.b.type(".page textarea", "General contractor, 12 people, tenant fit-outs and small renovations.")
        self.b.click(text="Save and ask Jev")
        self.shows("Browser Check Builders")
        self.b.wait_for("SAMPLE BUSINESS", gone=True)
        self.b.click(text="Publish profile")
        self.shows("Published at://")

    def sign_out(self):
        self.signed_in()
        self.b.click(text="Sign out")
        self.shows("Sign in with Bluesky")
        self.lacks("@" + MEMBER)

    # --- the whole walk ---------------------------------------------------------

    def run(self, width):
        self.width = width
        self.b.resize(width, 844 if width < 600 else 900, phone=width < 600)
        self.step("1 find: search through the form", self.find)
        self.step("2 notice: why a first-timer has a shot", self.notice_page)
        self.step("3 company: a company from the contract graph", self.company_page)
        self.step("4 trade: one industry's notices", self.trade_page)
        self.step("5 app: every tab draws", self.app_screens)
        self.step("6 sign in: as a made-up member", self.sign_in)
        self.step("7 going: post on a notice", self.going)
        self.step("8 take down: remove the post", self.take_down)
        self.step("9 profile: save your own, publish it", self.profile)
        self.step("10 sign out", self.sign_out)


def start_server(out):
    """`gleam dev` on a free port. Returns (process, address)."""
    port = free_port()
    command = shlex.split(os.environ.get("VINDOR_DEV_CMD", "gleam dev"))
    log = open(os.path.join(out, "server.log"), "w")
    env = dict(os.environ, VINDOR_PORT=str(port))
    env.pop("VINDOR_DB", None)
    server = subprocess.Popen(
        command,
        cwd=os.path.join(ROOT, "server"),
        env=env,
        stdout=log,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    site = "http://127.0.0.1:%d" % port
    deadline = time.time() + 300
    while True:
        try:
            urllib.request.urlopen(site + "/api/status", timeout=2).close()
            return server, site
        except (OSError, urllib.error.URLError):
            pass
        if server.poll() is not None or time.time() > deadline:
            stop_server(server)
            raise SystemExit(
                "browser-check: the dev server did not start; see %s" % log.name
            )
        time.sleep(0.5)


def stop_server(server):
    try:
        os.killpg(server.pid, signal.SIGTERM)
        server.wait(timeout=10)
    except ProcessLookupError:
        pass
    except subprocess.TimeoutExpired:
        os.killpg(server.pid, signal.SIGKILL)


def option(argv, name, default):
    if name in argv:
        return argv[argv.index(name) + 1]
    return default


def main(argv):
    if "-h" in argv or "--help" in argv:
        print(__doc__.strip())
        return 0
    out = os.path.abspath(option(argv, "--out", os.path.join(ROOT, "server", "build", "browser", "shots")))
    os.makedirs(out, exist_ok=True)
    query = option(argv, "--query", "construction")
    only = option(argv, "--only", None)
    site = option(argv, "--url", None)
    server = None
    try:
        if site is None:
            server, site = start_server(out)
        site = site.rstrip("/")
        with Browser() as browser:
            walk = Walk(browser, site, out, query)
            for width in (1280, 390):
                if only in (None, str(width)):
                    walk.run(width)
    except BrowserError as why:
        print("browser-check: %s" % why, file=sys.stderr)
        return 1
    finally:
        if server is not None:
            stop_server(server)
    print(
        "%d passed, %d failed, %d skipped. Pictures: %s"
        % (walk.passed, len(walk.failed), walk.skipped, out)
    )
    return 1 if walk.failed else 0


if __name__ == "__main__":
    sys.exit(main(list(sys.argv)))
