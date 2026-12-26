#!/usr/bin/env python3
"""Walk Vindor in a headless browser, the way a visitor and a member would.

    make browser-check

It starts a fresh rookery (Vindor's own account server) on a temporary
data folder, and the dev server (`gleam dev`: a fresh sample database, a
stand-in for a made-up member's own server, and /dev/sign-in in place of a
password) pointed at that rookery, with the stream reader on. It opens each
page at a desktop width and a phone width, clicks through the signed-in
parts as a made-up member, and saves a picture of every step.

A second dev server runs as the public copy (VINDOR_READONLY=1, no
rookery) on its own address, so its browser storage starts empty: there a
new visitor is asked for their business, saves one, and finds it again
after a reload.

Then it does what a new member does: at the desktop width it creates a new
account on rookery's own page (an email, handle and password made up here,
never printed) and allows Vindor. The first sign-in lands on the welcome
card, which shows the new handle and account ID (did:plc:...). Next it
adds the company: a UEI with an O in it is turned away, a good one is
saved to the account as io.vindor.bid.company/self, and that record is
read back from rookery. Then it publishes a profile to rookery and waits
for it to come back through rookery's stream and show on the page. At the
phone width it signs in to the same account with its email and password
(landing where it started, not on the welcome card again), publishes a
changed profile, and waits for that to come back.

Signed out, / is the overview page (on both servers): its heading, the
buttons for how sign-in is set up, today's count and one notice in full; signed in, / goes to /matches, where the app is.

In between, signed in, it also joins a project on the build wall
(/build/empowersf) and posts an update.
That is 23 steps at the desktop width and 20 at the phone width.

A step fails when words that should be on the page are not, when the page
logs an error, when it scrolls sideways, or when the top bar hides a tab.
It prints one line a step and exits 1 if any failed.

    scripts/browser-check.py [--url http://127.0.0.1:3111] [--out DIR]
                             [--query WORDS] [--only 1280|390]

--url     check a dev server that is already running; none is started,
          and neither is rookery, so the rookery steps are skipped
--out     where the pictures go (default vindor-server/build/browser/shots)
--query   what to search the finder for (default "construction", which
          the sample notices have)

Rookery is run from ROOKERY_DIR (default ~/github/_gleam/rookery) with
ROOKERY_CMD (default "gleam run"). Its log is rookery.log next to the
pictures.
"""

import json
import os
import re
import secrets
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from browser import Browser, BrowserError, free_port  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEMBER = "browser-check.example"
PROFILE = "io.vindor.teaming.profile"
COMPANY = "io.vindor.bid.company"
# A made-up UEI: 12 letters and numbers, no I or O, not starting with 0.
UEI = "J7M9HPTGJ1S8"

# A section link that sticks out of the sidebar (on a phone, the row of links
# under the bar).
CLIPPED = """
const nav = document.querySelector('.shell-sidebar');
if (!nav) return [];
const box = nav.getBoundingClientRect();
return [...nav.querySelectorAll('.shell-link')].filter(a => {
  const r = a.getBoundingClientRect();
  return r.width && (r.left < box.left - 1 || r.right > box.right + 1);
}).map(a => a.innerText);
"""

# Two things in the top bar or the sidebar drawn on top of each other.
OVERLAPS = """
const all = [...document.querySelectorAll(
  '.shell-header .brand, .shell-account > *, .shell-sidebar .shell-link')];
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


# Press "Partners" in the search page's toggle group.
PICK_PARTNERS = """
const group = document.querySelector('lustre-ui-toggle-group');
const root = group && group.shadowRoot;
if (!root) return false;
const button = [...root.querySelectorAll('button')]
  .find(b => b.textContent.trim() === 'Partners');
if (!button) return false;
button.click();
return true;
"""


# The heading of the form the public copy asks a new visitor to fill in, as
# innerText reads a panel label: in capitals.
ASKS = "TELL VINDOR ABOUT YOUR BUSINESS"


class Skip(Exception):
    pass


def new_account():
    """A Vindor account made up for this run: nobody's real email, a handle
    nobody has, and a password that is never printed."""
    tag = secrets.token_hex(4)
    return {
        "name": "check" + tag,
        "email": "check-%s@example.com" % tag,
        "password": secrets.token_urlsafe(18),
    }


class Walk:
    def __init__(self, browser, site, out, query, rookery=None, public=None):
        self.b, self.site, self.out, self.query = browser, site, out, query
        # The second server: the public copy, with nothing kept in the browser.
        self.public = public
        self.width = 1280
        self.passed, self.failed, self.skipped = 0, [], 0
        self.graph = bool(self.status().get("graph"))
        self.notice = None
        # The rookery the dev server signs in at, and the account made there.
        self.rookery = rookery
        self.account = new_account()
        self.made = False
        self.handle = None
        self.did = None
        self.published = None
        self.heard_at = 0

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
            raise BrowserError("drawn on top of each other in the bar or sidebar: " + "; ".join(over))
        # On a phone the sidebar is a wrapped row of links; none may be cut off.
        clipped = self.b.js(CLIPPED) if self.width >= 360 else []
        if clipped:
            raise BrowserError("section links cut off in the sidebar: " + ", ".join(clipped))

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

    def find_frame(self):
        """/find sits in the app's frame: the bar with the brand, the
        sections, and the page's own title, each drawn where it can be seen."""
        self.go("/find")
        for css, what in [
            (".shell-header .brand", "the top bar's brand"),
            (".shell-sidebar .shell-link[aria-current='page']", "the current section link"),
            (".shell-main .page-title", "the page title"),
        ]:
            box = self.b.js(
                "const r = arguments[0].getBoundingClientRect();"
                "return [r.width, r.height, r.top, r.left];",
                {"element-6066-11e4-a52e-4f735466cecf": self.b.one(css)},
            )
            if box[0] < 1 or box[1] < 1 or box[2] < 0 or box[3] < 0 or box[3] >= self.width:
                raise BrowserError("%s is not drawn where it can be seen: %r" % (what, box))
        self.shows("First-timer finder", "Find government contracts you can actually win")

    def notice_page(self):
        if not self.notice:
            raise Skip("the search found no notice")
        self.b.go(self.notice) if self.notice.startswith("http") else self.go(self.notice)
        # Panel labels are drawn in capitals, and innerText reads them so.
        self.shows("WHY A FIRST-TIMER HAS A SHOT", "WHAT YOU NEED TO BID", "GOING FOR THIS")
        if self.graph:
            self.shows("WHO DOES THIS KIND OF WORK")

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
        self.shows("reserved for small businesses and not promised to one company")

    def matched(self):
        """The words that say the matches came back."""
        return "No open notices" if self.status().get("contracts") == 0 else "closest contracts"

    def asked_or_matched(self):
        """Wait for Matches to settle: it asks for your business, or shows
        the matches. True when it asks."""
        deadline = time.time() + 30
        while True:
            text = self.b.text()
            # Panel labels are drawn in capitals, and innerText reads them so.
            if ASKS in text:
                return True
            if self.matched() in text:
                return False
            if time.time() > deadline:
                raise BrowserError("Matches neither asked for a business nor matched")
            time.sleep(0.2)

    def app_screens(self):
        self.go("/matches")
        self.shows("What to go after")
        # A browser with no business kept asks for one; the sample will do.
        if self.asked_or_matched():
            self.b.click(".try-sample")
        self.b.wait_for(self.matched())
        for tab, words in [
            ("Search", "Search by meaning"),
            ("Stats", "Six questions public data can answer"),
            ("Matches", "What to go after"),
        ]:
            self.b.click(".shell-sidebar .shell-link[href='%s']" % {"Matches": "/matches"}.get(tab, "/" + tab.lower()))
            self.shows(words)
            self.page_is_sound()

    def open_source(self):
        """Build in the open: the heading, then the list's "How it was
        counted" panel once the list has loaded."""
        self.go("/stats/open-source")
        self.shows("Contracts the public could build in the open")
        # The list loads after the page draws. Panel labels are drawn in
        # capitals, and innerText reads them so.
        deadline = time.time() + 10
        while "HOW IT WAS COUNTED" not in self.b.text().upper():
            if "built yet" in self.b.text():
                raise Skip("the open-source list hasn't been built")
            if time.time() > deadline:
                raise BrowserError("the How it was counted panel never drew")
            time.sleep(0.1)

    def sf_contracts(self):
        """SF software contracts: click the sidebar link and check the page loads
        without a console error."""
        self.go("/stats/open-source")
        self.shows("Contracts the public could build in the open")
        self.b.click(".shell-sidebar .shell-link", text="SF software contracts")
        self.shows("San Francisco city software contracts")
        self.page_is_sound()

    def public_copy(self):
        """The public copy asks a new visitor for their business, matches
        for the one they save, and keeps it in the browser."""
        if not self.public:
            raise Skip("no public copy: the check did not start one")
        # The first width leaves a business kept: start this one empty too.
        self.b.go(self.public + "/matches")
        self.b.js("localStorage.clear()")
        self.b.go(self.public + "/matches")
        self.shows(ASKS, "Try it with a sample business")
        self.lacks("CLOSEST NOTICES", "Closest notices")
        self.b.type("#profile-name", "Harbor Data Works")
        self.b.type(
            "#profile-capabilities",
            "Data engineering and cloud hosting for state agencies, 9 people.",
        )
        self.b.type("#profile-naics", "541512")
        self.b.click(text="Save and find matches")
        self.b.wait_for(self.public_matched())
        self.in_bar("Harbor Data Works")
        # Reload: the business comes back from the browser.
        self.b.go(self.public + "/matches")
        self.b.wait_for(self.public_matched())
        self.in_bar("Harbor Data Works")
        self.lacks(ASKS)
        self.b.click(text="Change")
        self.shows("What you do", "NAICS codes", "Cancel")

    def public_matched(self):
        with urllib.request.urlopen(self.public + "/api/status", timeout=10) as r:
            contracts = json.load(r).get("contracts")
        return "No open notices" if contracts == 0 else "closest contracts"

    def in_bar(self, name):
        deadline = time.time() + 10
        while True:
            found = self.b.find(".profile-bar")
            if found and name in self.b.text_of(found[0]):
                return
            if time.time() > deadline:
                raise BrowserError("the bar above the matches never named %r" % name)
            time.sleep(0.1)

    # --- signed in -------------------------------------------------------------

    def sign_in(self):
        self.go("/dev/sign-in?as=" + MEMBER)
        if "/dev/sign-in" in self.b.url():
            raise Skip("not a dev server: there is no /dev/sign-in here")
        self.shows("@" + MEMBER, "Sign out", "Publish profile")
        # Signed in, the overview page at / sends you straight to Matches.
        self.go("/")
        self.arrives("/matches")
        self.shows("@" + MEMBER, "What to go after")

    def signed_in(self):
        if "@" + MEMBER not in self.b.text():
            raise Skip("not signed in")

    def going(self):
        self.signed_in()
        # The sample's deadlines are real dates, and they pass.
        if self.status().get("contracts") == 0:
            raise Skip("the sample has no open notices: run make data")
        # Asked for a business first: the sample's matches will do.
        if self.asked_or_matched():
            self.b.click(".try-sample")
        self.b.wait_for("I'm going for this")
        self.b.click(text="I'm going for this")
        self.shows("What you bring", "Public. Saved in your own atproto repository")
        self.b.type("textarea", "Two crews and a bonded project manager.")
        self.b.click(text="Post")
        self.shows("You're going for this as a sub", "Take down")

    def pursuit(self):
        """Track a seed notice that asks for past performance, then read its
        checklist: the rules answer (the dev server has no Jev key), and a
        tick lands in the history. Only on your own copy
        (VINDOR_READONLY=0): the public one takes no pursuits."""
        if self.status().get("readonly", True):
            raise Skip("the public copy takes no pursuits: run with VINDOR_READONLY=0")
        back = self.b.url()
        # Fence Repair BPA Fort Drum, from priv/seed: due 2028, names past performance.
        id = "88a9a46fc76641c08c454102b628f5ce"
        try:
            self.go("/pursuits")
            # Tracking twice (the second width) is refused; either way it is tracked.
            self.b.js(
                "return fetch('/api/pursuits/' + arguments[0], {method: 'POST'}).then(r => r.status)",
                id,
            )
            self.go("/pursuits/" + id)
            self.shows("WHAT THE NOTICE ASKS FOR", "Next:")
            self.b.click(text="Ask Jev about the notice")
            self.shows("The rules read the notice for the checklist")
            box = self.b.one(".pursuit-checklist input[type=checkbox]")
            was = self.b.js("return arguments[0].checked", {"element-6066-11e4-a52e-4f735466cecf": box})
            self.b.click(".pursuit-checklist input[type=checkbox]")
            self.shows("Not done after all" if was else "Done: ")
            # The step's own picture is taken after going back, so keep one of the panel.
            self.b.js("arguments[0].scrollIntoView({block: 'center'})", {"element-6066-11e4-a52e-4f735466cecf": box})
            self.b.shot(os.path.join(self.out, "%d-9b-pursuit-panel.png" % self.width), full=False)
        finally:
            self.b.go(back)

    def take_down(self):
        self.signed_in()
        if "Take down" not in self.b.text():
            raise Skip("nothing was posted")
        self.b.click(text="Take down")
        self.b.wait_for("Take down", gone=True)

    def change_profile(self):
        """Open the profile form: it may be open already, asking for a
        business; otherwise press Change in the bar."""
        self.b.js("scrollTo(0, 0)")
        if not self.asked_or_matched():
            self.b.click(text="Change")
        self.shows("What you do", "NAICS codes")

    def profile(self):
        self.signed_in()
        self.change_profile()
        self.b.type(".shell-main input", "Browser Check Builders")
        self.b.type(".shell-main textarea", "General contractor, 12 people, tenant fit-outs and small renovations.")
        self.b.click(text="Save and find matches")
        self.shows("Browser Check Builders")
        self.b.wait_for("Sample business", gone=True)
        self.b.click(text="Publish profile")
        self.shows("Published at://")

    def build_wall(self):
        """Join a project on the build wall and post an update, as the
        signed-in member. The build pages' own frame has no "@handle", so
        go back to where we came from when done (as `pursuit` does)."""
        self.signed_in()
        back = self.b.url()
        try:
            self.go("/build/empowersf")
            if self.b.find(text="I'm building this"):
                self.b.click(text="I'm building this")
            self.shows("You're building this.")
            text = "Browser check (%d): forking the repo now." % self.width
            self.b.type("textarea[name=text]", text)
            self.b.click(text="Post update")
            self.shows(text)
        finally:
            self.b.go(back)

    def sign_out(self):
        self.signed_in()
        self.b.click(text="Sign out")
        self.shows("Sign in", "Create your company's account")
        self.lacks("@" + MEMBER)
        # Matches, signed out, offers a new account.
        self.go("/matches")
        self.shows("Create your company's account")

    # --- the overview page, signed out -----------------------------------------

    def landing(self):
        """The overview page at /, signed out: the heading, the buttons for
        how sign-in is set up, today's count, and one notice in full; then
        the public copy's. (gleam dev turns sign-in on for both; with it off,
        the page shows the other pair of buttons, and this checks those.)"""
        self.go("/")
        if urllib.parse.urlparse(self.b.url()).path != "/":
            raise BrowserError("signed out, / went to %s" % self.b.url())
        self.landing_page(self.site, signin=self.rookery is not None or bool(self.b.find(".landing-signin")))
        if self.public:
            self.b.go(self.public + "/")
            self.landing_page(self.public, signin=bool(self.b.find(".landing-signin")))
            self.page_is_sound()
            self.go("/")

    def landing_page(self, site, signin):
        h1 = self.b.text_of(self.b.one("h1"))
        if "The people can work for the people." not in h1:
            raise BrowserError("the overview page's heading is %r" % h1)
        hero = self.b.one(".landing-hero")
        self.b.one(text="Read the docs", within=hero)
        self.b.one(text="See today's matches", within=hero)
        account = self.b.one("#account")
        if signin:
            self.b.one(".landing-bar .landing-signin button")
            link = self.b.text_of(self.b.one(".landing-bar a[href^='/oauth/login']"))
            if link != "Sign in":
                raise BrowserError("the overview page's bar says %r, not Sign in" % link)
            self.b.one(".landing-signin button", within=account)
            self.lacks("Company accounts open on vindor.io soon.")
        else:
            self.shows("Company accounts open on vindor.io soon.")
            if self.b.find(".landing-signin"):
                raise BrowserError("sign-in is off, yet %s/ offers a new account" % site)
        if self.b.find("a[href^='/stats']"):
            raise BrowserError("the overview page still links to /stats")
        if self.width < 600:
            sizes = self.b.js(
                "return [document.documentElement.scrollWidth, document.documentElement.clientWidth]"
            )
            if sizes[0] > sizes[1]:
                raise BrowserError("the overview page scrolls sideways: %d px in %d" % tuple(sizes))
        with urllib.request.urlopen(site + "/assets/logo.svg", timeout=10) as r:
            kind = r.headers.get("content-type", "")
            if r.status != 200 or "image/svg+xml" not in kind:
                raise BrowserError("%s/assets/logo.svg: %d %s" % (site, r.status, kind))
        with urllib.request.urlopen(site + "/api/status", timeout=10) as r:
            contracts = json.load(r).get("contracts")
        live = self.b.text_of(self.b.one(".landing-live"))
        if contracts == 0:
            if "The first file of the day is loading." not in live:
                raise BrowserError("no open notices, yet the live band says %r" % live)
            return
        found = re.search(r"([\d,]+) open federal contracts", live)
        if not found or int(found.group(1).replace(",", "")) < 1:
            raise BrowserError("the live band has no count of open contracts: %r" % live)
        try:
            link = self.b.one("a.ui-button[href^='/notices/']")
        except BrowserError:
            raise BrowserError("%d open notices, yet no 'One notice, in full'" % contracts)
        if self.b.text_of(link) != "Read the whole notice":
            raise BrowserError("the showcase link says %r" % self.b.text_of(link))
        self.shows("One notice, in full")

    # --- a real Vindor account, on rookery --------------------------------------

    def on_rookery(self):
        if not self.rookery:
            raise Skip("no rookery: the check did not start one")

    def to_rookery(self, button):
        self.go("/matches")
        self.b.click(text=button)
        self.arrives(self.rookery + "/oauth/authorize")

    def post_from_rookery(self, css=None, text=None):
        """Press a button of one of rookery's forms, as a person would."""
        self.b.click(css, text)

    def allow(self):
        """Rookery's consent page: allow Vindor, and come back signed in."""
        self.shows("If you allow it, the app may")
        self.post_from_rookery(text="Allow")
        self.arrives(self.site)
        handle = self.account["name"] + "."
        self.b.wait_for("@" + handle)
        found = re.search(r"@(" + re.escape(handle) + r"[a-z.]+)", self.b.text())
        self.handle = found.group(1) if found else None
        self.shows("Sign out", "Publish profile")

    def sign_up(self):
        """A new account on rookery's own page, then allow Vindor."""
        self.on_rookery()
        self.to_rookery("Create your company's account")
        self.shows("Create an account")
        form = "form[action='/oauth/authorize/create'] "
        self.b.type(form + "input[name=email]", self.account["email"])
        self.b.type(form + "input[name=handle]", self.account["name"])
        self.b.type(form + "input[name=new-password]", self.account["password"])
        self.post_from_rookery(form + "button[type=submit]")
        self.allow()
        # A first sign-in lands on the welcome card.
        self.arrives(self.site + "/welcome")
        self.shows("Your account is ready", "This is not your UEI", "Next: add your company")

    def welcome(self):
        """The welcome card: the new handle and its account ID."""
        self.on_rookery()
        if not self.handle:
            raise Skip("the account could not be made")
        if "/welcome" not in self.b.url():
            raise BrowserError("the first sign-in did not land on /welcome")
        self.shows("@" + self.handle, "did:plc:")
        found = re.search(r"did:plc:[a-z0-9]+", self.b.text())
        if not found:
            raise BrowserError("the welcome card shows no did:plc account ID")
        self.did = found.group(0)

    def company(self):
        """Add the company: a UEI with an O is turned away before it is
        sent; a good one is saved to the account."""
        self.on_rookery()
        if not self.did:
            raise Skip("no welcome card")
        self.b.click(text="Next: add your company")
        self.arrives(self.site + "/welcome/company")
        self.shows("Add your company")
        self.b.type("#company-name", "Rookery Check Builders LLC")
        self.b.type("#company-uei", "OBCDEFGH1234")
        self.b.click(text="Save")
        self.shows("A UEI never uses the letters I or O.")
        self.lacks("Saved to your account:")
        self.b.type("#company-uei", UEI)
        self.b.wait_for("A UEI never uses the letters I or O.", gone=True)
        self.b.click(text="Save")
        self.shows("Saved to your account:", COMPANY + "/self")

    def company_record(self):
        """The company record is in the account's own repository on rookery."""
        self.on_rookery()
        if not self.did or "Saved to your account:" not in self.b.text():
            raise Skip("no company was saved")
        url = "%s/xrpc/com.atproto.repo.getRecord?repo=%s&collection=%s&rkey=self" % (
            self.rookery,
            self.did,
            COMPANY,
        )
        try:
            with urllib.request.urlopen(url, timeout=10) as r:
                record = json.load(r)
        except (OSError, urllib.error.URLError) as why:
            raise BrowserError("rookery has no company record: %s" % why)
        uei = record.get("value", {}).get("uei")
        if uei != UEI:
            raise BrowserError("the company record's UEI is %r, not %r" % (uei, UEI))

    def sign_in_rookery(self):
        """The same account again, with its email and password."""
        self.on_rookery()
        if not self.handle:
            raise Skip("the account could not be made")
        self.to_rookery("Sign in")
        # Rookery remembers this browser; sign in with the password anyway.
        if self.b.find(text="Use another account"):
            self.post_from_rookery(text="Use another account")
        form = "form[action='/oauth/authorize/sign-in'] "
        self.b.type(form + "input[name=identifier]", self.account["email"])
        self.b.type(form + "input[name=password]", self.account["password"])
        self.post_from_rookery(form + "button[type=submit]")
        self.allow()
        # Only a first sign-in shows the welcome card.
        path = urllib.parse.urlparse(self.b.url()).path
        if path.startswith("/welcome"):
            raise BrowserError("a second sign-in landed on %s, not where it started" % path)

    def publish_real(self):
        """Save a profile and publish it: a record in the account's own
        repository on rookery."""
        self.on_rookery()
        if not self.handle:
            raise Skip("not signed in with the rookery account")
        # The sign-up ends on the welcome pages; the profile is on Matches.
        if urllib.parse.urlparse(self.b.url()).path.startswith("/welcome"):
            self.go("/matches")
            try:
                self.b.wait_for("@" + self.handle)
            except BrowserError:
                pass
        if "@" + self.handle not in self.b.text():
            raise Skip("not signed in with the rookery account")
        name = "Rookery Check %s %s" % (
            "Welding" if self.width >= 600 else "Fabrication",
            self.account["name"][5:],
        )
        self.change_profile()
        self.b.type(".shell-main input", name)
        self.b.type(".shell-main textarea", "Structural steel welding and field repairs, 8 people.")
        self.b.click(text="Save and find matches")
        self.shows(name)
        self.b.click(text="Publish profile")
        self.shows("Published at://did:plc:")
        found = re.search(r"at://(did:plc:[a-z0-9]+)/" + re.escape(PROFILE), self.b.text())
        if not found:
            raise BrowserError("the published address names no did:plc account")
        self.did = found.group(1)
        self.published = name

    def read_back(self):
        """The record comes back through rookery's stream, then shows on
        the page: the partner search finds the member by what they do."""
        self.on_rookery()
        if not self.published:
            raise Skip("nothing was published")
        deadline = time.time() + 30
        while True:
            heard = self.from_stream()
            if heard:
                break
            if time.time() > deadline:
                raise BrowserError(
                    "the profile %r never came back through the stream" % self.published
                )
            time.sleep(0.5)
        self.heard_at = heard
        self.go("/search")
        self.shows("Search by meaning")
        # The kind is a toggle group, a component that draws its buttons in
        # its own shadow root, out of reach of a plain selector.
        pressed = self.b.js(PICK_PARTNERS)
        if not pressed:
            raise BrowserError("no Partners button in the search's toggle group")
        self.b.type(".search-box input", "structural steel welding")
        self.b.click(".search-go")
        self.shows(self.published)

    def from_stream(self):
        """The `time_us` the stream gave the published record, or 0. A
        record Vindor has only just written is shown at once with time 0;
        the stream's copy has the time rookery sent."""
        url = self.site + "/api/records?collection=" + PROFILE
        with urllib.request.urlopen(url, timeout=10) as r:
            records = json.load(r)["records"]
        for record in records:
            if (
                record["did"] == self.did
                and record["time_us"] > self.heard_at
                and json.loads(record["json"]).get("name") == self.published
            ):
                return record["time_us"]
        return 0

    # --- the whole walk ---------------------------------------------------------

    def run(self, width):
        self.width = width
        self.b.resize(width, 844 if width < 600 else 900, phone=width < 600)
        self.step("1 find: search through the form", self.find)
        self.step("1b frame: /find in the app's bar and sections", self.find_frame)
        self.step("2 notice: why a first-timer has a shot", self.notice_page)
        self.step("3 company: a company from the contract graph", self.company_page)
        self.step("4 trade: one industry's notices", self.trade_page)
        self.step("5 app: every tab draws", self.app_screens)
        self.step("6b open source: the list and how it was counted", self.open_source)
        self.step("6c sf contracts: SF software contracts in the sidebar", self.sf_contracts)
        self.step("6d public_copy: asks for your business, keeps it", self.public_copy)
        self.step("7 sign in: as a made-up member", self.sign_in)
        self.step("8 going: post on a notice", self.going)
        self.step("9 take down: remove the post", self.take_down)
        self.step("9b pursuit: track a notice, read its checklist, tick an item", self.pursuit)
        self.step("10 profile: save your own, publish it", self.profile)
        self.step("10b build: join a project on the wall, post an update", self.build_wall)
        self.step("11 sign out", self.sign_out)
        self.step("11b landing: the overview page at /, signed out", self.landing)
        # The first width makes the account; the second signs in to it.
        if not self.made:
            self.made = True
            self.step("12 sign up: a new Vindor account on rookery's page", self.sign_up)
            self.step("12b welcome: the new handle and account ID", self.welcome)
            self.step("12c company: a bad UEI turned away, a good one saved", self.company)
            self.step("12d company record: read back from rookery", self.company_record)
        else:
            self.step("12 sign in: email and password on rookery's page", self.sign_in_rookery)
        self.step("13 publish: the profile goes to rookery", self.publish_real)
        self.step("14 read back: it comes back through the stream", self.read_back)


def start_rookery(out):
    """A fresh rookery on a free port and a temporary data folder. Returns
    (process, address, folder)."""
    port = free_port()
    folder = tempfile.mkdtemp(prefix="vindor-rookery-")
    base = "http://localhost:%d" % port
    where = os.path.expanduser(
        os.environ.get("ROOKERY_DIR", "~/github/_gleam/rookery")
    )
    if not os.path.isdir(where):
        shutil.rmtree(folder, ignore_errors=True)
        raise SystemExit("browser-check: no rookery at %s; set ROOKERY_DIR" % where)
    command = shlex.split(os.environ.get("ROOKERY_CMD", "gleam run"))
    log = open(os.path.join(out, "rookery.log"), "w")
    env = dict(
        os.environ,
        ROOKERY_DATA=folder,
        ROOKERY_PORT=str(port),
        ROOKERY_PUBLIC_URL=base,
    )
    for name in ("PORT", "ROOKERY_HOST", "ROOKERY_SECRET_KEY", "ROOKERY_PLC_URL"):
        env.pop(name, None)
    rookery = subprocess.Popen(
        command,
        cwd=where,
        env=env,
        stdout=log,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    deadline = time.time() + 300
    while True:
        try:
            urllib.request.urlopen(base + "/xrpc/_health", timeout=2).close()
            return rookery, base, folder
        except (OSError, urllib.error.URLError):
            pass
        if rookery.poll() is not None or time.time() > deadline:
            stop_server(rookery)
            shutil.rmtree(folder, ignore_errors=True)
            raise SystemExit("browser-check: rookery did not start; see %s" % log.name)
        time.sleep(0.5)


def start_server(out, rookery=None, public=False):
    """`gleam dev` on a free port, signing in at `rookery` and reading its
    stream. Returns (process, address). With `public`: the public copy, on
    its own database, with no rookery and no stream."""
    port = free_port()
    command = shlex.split(os.environ.get("VINDOR_DEV_CMD", "gleam dev"))
    log = open(os.path.join(out, "public.log" if public else "server.log"), "w")
    env = dict(os.environ, VINDOR_PORT=str(port))
    env.pop("VINDOR_DB", None)
    if public:
        # Not the first server's database: gleam dev makes that one afresh.
        db = os.path.join(ROOT, "vindor-server", "build", "browser", "public.db")
        for suffix in ("", "-wal", "-shm"):
            if os.path.exists(db + suffix):
                os.remove(db + suffix)
        env.update(VINDOR_READONLY="1", VINDOR_DB=db)
        for name in ("VINDOR_PDS_URL", "VINDOR_PLC_URL", "VINDOR_STREAM_URL", "VINDOR_JETSTREAM"):
            env.pop(name, None)
    if rookery:
        env.update(
            VINDOR_PDS_URL=rookery,
            VINDOR_PLC_URL=rookery + "/plc",
            VINDOR_STREAM_URL=rookery.replace("http://", "ws://", 1) + "/subscribe",
            VINDOR_JETSTREAM="1",
        )
    server = subprocess.Popen(
        command,
        cwd=os.path.join(ROOT, "vindor-server"),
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
    out = os.path.abspath(option(argv, "--out", os.path.join(ROOT, "vindor-server", "build", "browser", "shots")))
    os.makedirs(out, exist_ok=True)
    query = option(argv, "--query", "construction")
    only = option(argv, "--only", None)
    site = option(argv, "--url", None)
    server = rookery = folder = base = public = public_site = None
    walk = None
    try:
        if site is None:
            rookery, base, folder = start_rookery(out)
            server, site = start_server(out, base)
            public, public_site = start_server(out, public=True)
        site = site.rstrip("/")
        with Browser() as browser:
            walk = Walk(browser, site, out, query, base, public_site)
            for width in (1280, 390):
                if only in (None, str(width)):
                    walk.run(width)
    except BrowserError as why:
        print("browser-check: %s" % why, file=sys.stderr)
        return 1
    finally:
        if server is not None:
            stop_server(server)
        if public is not None:
            stop_server(public)
        if rookery is not None:
            stop_server(rookery)
        if folder is not None:
            shutil.rmtree(folder, ignore_errors=True)
    print(
        "%d passed, %d failed, %d skipped. Pictures: %s"
        % (walk.passed, len(walk.failed), walk.skipped, out)
    )
    return 1 if walk.failed else 0


if __name__ == "__main__":
    sys.exit(main(list(sys.argv)))
