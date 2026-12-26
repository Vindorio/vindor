//// Help inside the page: the notes on a match card, the Docs page and the
//// Test cases page. It says where an answer can mislead, and shows the test
//// results behind that. What isn't built yet says TODO, on the page.
////
//// Most of it opens with a plain `<details>`, so it needs no state. The one
//// thing kept is which test cases are listed.

import gleam/float
import gleam/int
import gleam/list
import gleam/string
import help/cases.{type Case}
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import route
import ui/kit
import vindor_core/api/matches.{type Match}

const repository = "https://github.com/Vindorio/vindor"

const rookery = "https://github.com/Vindorio/rookery"

/// How much of a notice Jev reads: `state` in the server's
/// `vindor/matching/matcher`. Change both together.
const characters_read = "1,500"

/// The rank the daily alert asks for, out of 100 (`alert_min_rank`).
const alert_rank = 45

// --- state --------------------------------------------------------------------

/// Which test cases the list shows.
pub type Shown {
  Missed
  Matched
  All
}

pub type Msg {
  UserPickedShown(Shown)
}

// --- the test cases -----------------------------------------------------------

fn is_match(c: Case) -> Bool {
  c.expected == c.picked
}

pub fn shown(which: Shown) -> List(Case) {
  case which {
    Missed -> list.filter(cases.all, fn(c) { !is_match(c) })
    Matched -> list.filter(cases.all, is_match)
    All -> cases.all
  }
}

/// Of the cases where we expected `route`: how many Jev matched, and how many
/// there are.
pub fn tally(route: String) -> #(Int, Int) {
  tally_by(route, is_match)
}

/// The same for the simple rules, which decide on the public copy.
pub fn rules_tally(route: String) -> #(Int, Int) {
  tally_by(route, rules_match)
}

fn tally_by(route: String, matched: fn(Case) -> Bool) -> #(Int, Int) {
  let expected = list.filter(cases.all, fn(c) { c.expected == route })
  #(list.count(expected, matched), list.length(expected))
}

fn rules_match(c: Case) -> Bool {
  c.expected == c.rules
}

/// How many times Jev picked `route`, whatever we expected.
fn times_picked(route: String) -> Int {
  list.count(cases.all, fn(c) { c.picked == route })
}

fn total() -> Int {
  list.length(cases.all)
}

pub fn route_name(route: String) -> String {
  case route {
    "prime" -> "Bid as prime"
    "team" -> "Team up"
    _ -> "Pass"
  }
}

fn of(pair: #(Int, Int)) -> String {
  int.to_string(pair.0) <> " of " <> int.to_string(pair.1)
}

// --- on the Matches page ------------------------------------------------------

/// The three steps for reading a match. Open for someone looking at the
/// sample business, closed once the business is their own.
pub fn guide(new_here new_here: Bool) -> Element(msg) {
  html.details([class("help-guide"), attribute.open(new_here)], [
    html.summary([], [html.text("New here? How to read a match")]),
    html.ol([], [
      step("Start with the route.", "It says how to go after the work."),
      step("Then check fit.", "It says how close the work is to what you do."),
      step(
        "Read the notice before you decide.",
        "Vindor points you to it. It doesn't replace it.",
      ),
    ]),
    html.p([], [
      html.a([attribute.href(route.to_path(route.Docs))], [
        html.text("How matches are decided"),
      ]),
    ]),
  ])
}

/// What to know about a card's route and its rank. The note on the route is
/// about Jev, so a card the rules decided has only the one on its rank.
pub fn card_notes(m: Match) -> Element(msg) {
  html.div([class("help-notes")], [
    case m.source, m.route {
      "jev", "team" -> why_not_prime()
      _, _ -> element.none()
    },
    html.details([class("help-note")], [
      html.summary([], [
        html.text("Rank " <> kit.pct(m.rank) <> ": what's this?"),
      ]),
      html.div([class("help-note-body")], [
        html.p([], [
          html.strong([], [html.text("Rank is only for sorting. ")]),
          html.text(
            "It blends fit, whether you may bid, and whether you can deliver "
            <> "alone. A high rank doesn't mean you're allowed to bid, so check "
            <> "the set-aside. The sum is under \"The numbers\".",
          ),
        ]),
      ]),
    ]),
  ])
}

fn why_not_prime() -> Element(msg) {
  let picked = times_picked("prime")
  let #(_, expected) = tally("prime")
  html.details([class("help-note help-note-warn")], [
    html.summary([], [html.text("Why not prime?")]),
    html.div([class("help-note-body")], [
      html.p([], [
        html.strong([], [html.text("Jev leans toward \"team up\". ")]),
        html.text(
          "In our "
          <> int.to_string(total())
          <> " test cases it "
          <> case picked {
            0 -> "never picked \"bid as prime\""
            n -> "picked \"bid as prime\" " <> int.to_string(n) <> " times"
          }
          <> ". We expected it "
          <> int.to_string(expected)
          <> " times. If the fit is strong and you can do the work alone, "
          <> "consider bidding as prime anyway.",
        ),
      ]),
      html.p([class("help-scores-title")], [
        html.text("How often Jev matched the answer we expected"),
      ]),
      html.dl(
        [class("help-scores")],
        list.flat_map(["pass", "team", "prime"], fn(name) {
          [
            html.dt([], [html.text(route_name(name))]),
            html.dd([], [html.text(of(tally(name)))]),
          ]
        }),
      ),
      html.p([], [
        html.a([attribute.href(route.to_path(route.TestCases))], [
          html.text("See every test and why"),
        ]),
      ]),
    ]),
  ])
}

/// What Jev never saw of a notice, and where to say an answer is wrong.
pub fn card_limits(m: Match) -> Element(msg) {
  html.div([class("help-limits")], [
    html.p([class("help-limits-title")], [html.text("What Vindor couldn't see")]),
    html.p([], [
      html.text(
        case m.source {
          "jev" ->
            "Attachments, and anything past the first "
            <> characters_read
            <> " characters of the notice."
          _ ->
            "Most of the notice. Simple rules decided this card from its NAICS "
            <> "code, its set-aside and how close its wording is to yours."
        }
        <> " If a requirement isn't mentioned here, it may still exist.",
      ),
    ]),
    case m.contract.link {
      "" -> element.none()
      link ->
        html.p([], [
          html.a([attribute.href(link)], [
            html.text("Read the full notice on SAM.gov"),
          ]),
        ])
    },
    html.details([class("help-note")], [
      html.summary([], [html.text("This looks wrong")]),
      html.div([class("help-note-body")], [
        todo_note([
          html.text("a feedback form. For now, "),
          html.a([attribute.href(repository <> "/issues/new")], [
            html.text("open an issue on GitHub"),
          ]),
          html.text(". Issues are public, so leave out anything private."),
        ]),
      ]),
    ]),
  ])
}

// --- the Docs page ------------------------------------------------------------

/// `rules_decide`: Jev is off on this copy right now.
pub fn docs_view(rules_decide rules_decide: Bool) -> Element(msg) {
  let #(prime_matched, prime_expected) = tally("prime")
  html.div([class("help-page")], [
    kit.page_head(
      "Help",
      "Docs",
      "How Vindor reaches its answers, where it can mislead you, and how to "
        <> "run it or help build it.",
      [],
    ),
    section("How a match is decided", [
      who_decides(rules_decide),
      html.ol([class("help-steps")], [
        step(
          "Vindor finds the closest notices.",
          "It compares your description with every open notice and keeps the "
            <> "nearest 12.",
        ),
        step("It finds possible partners.", "Up to four for each notice."),
        html.li([], [
          html.strong([], [html.text("Jev answers five questions. ")]),
          html.text("Jev is the AI model Vindor uses."),
          five_questions(),
        ]),
        step(
          "Vindor sorts the results.",
          "Fit counts for half, permission to bid for 30%, and delivering "
            <> "alone for 20%. A \"pass\" drops down the list.",
        ),
      ]),
    ]),
    section("Easy to misread", [
      html.dl([class("help-misread")], [
        html.dt([], [html.text("Jev says \"team up\" a lot")]),
        html.dd([], [
          html.text(
            "We expected \"bid as prime\" in "
            <> int.to_string(prime_expected)
            <> " test cases. Jev picked it in "
            <> int.to_string(prime_matched)
            <> " of them. ",
          ),
          html.a([attribute.href(route.to_path(route.TestCases))], [
            html.text("See all " <> int.to_string(total()) <> " test cases"),
          ]),
        ]),
        html.dt([], [html.text("A high rank isn't permission")]),
        html.dd([], [
          html.text(
            "A business that can't bid can still rank high if the work fits. "
            <> "Check the set-aside yourself.",
          ),
        ]),
        html.dt([], [html.text("Not mentioned isn't \"not required\"")]),
        html.dd([], [
          html.text(
            "Jev reads the first "
            <> characters_read
            <> " characters of a notice and no attachments.",
          ),
        ]),
        html.dt([], [html.text("A close call isn't an answer")]),
        html.dd([], [
          html.text(
            "When the two most likely answers are within 20 points of each "
            <> "other, the notice doesn't settle it. Read it and decide.",
          ),
        ]),
      ]),
    ]),
    section("Run it on your computer", [
      html.p([], [
        html.text("You need Git, Make and "),
        html.a([attribute.href("https://mise.jdx.dev")], [html.text("mise")]),
        html.text(", which installs the right Gleam and Erlang for you."),
      ]),
      html.pre([class("help-code")], [
        html.text(
          "git clone " <> repository <> "\ncd vindor\nmise install\nmake",
        ),
      ]),
      html.p([], [
        html.strong([], [html.text("It worked if ")]),
        html.text(
          "http://127.0.0.1:3000 shows this site. Without a Jev key, simple "
          <> "rules answer in place of Jev. Accounts need ",
        ),
        html.a([attribute.href(rookery)], [html.text("Rookery")]),
        html.text(", Vindor's account server."),
      ]),
    ]),
    section("Make your first change", [
      html.ol([class("help-steps")], [
        html.li([], [
          html.text("Search the site for the word TODO and pick one."),
        ]),
        html.li([], [
          html.text("Make the change, then run "),
          html.code([], [html.text("make test")]),
          html.text("."),
        ]),
        html.li([], [
          html.text("Open a pull request that says what you changed and why."),
        ]),
      ]),
      html.p([], [
        html.strong([], [html.text("Stuck before it runs? ")]),
        html.text("That's a problem with these docs. "),
        html.a([attribute.href(repository <> "/issues/new")], [
          html.text("Tell us the step and what you expected"),
        ]),
        html.text("."),
      ]),
    ]),
  ])
}

/// Says so when the rules decide the matches: this copy has no Jev key, or
/// today's limit on Jev's questions is reached. Nothing while Jev is on.
pub fn who_decides(rules_decide: Bool) -> Element(msg) {
  let matched = list.count(cases.all, rules_match)
  case rules_decide {
    False -> element.none()
    True ->
      html.p([class("help-caution")], [
        html.span([], [
          html.strong([], [html.text("Right now, simple rules decide. ")]),
          html.text(
            "Jev, the AI model, is off: this copy has no key, or it reached "
            <> "today's limit. The rules compare NAICS codes, set-asides and wording, "
            <> "and matched our answer in "
            <> of(#(matched, total()))
            <> " tests.",
          ),
        ]),
      ])
  }
}

/// The five questions of `matcher.questions` on the server, in plain words.
fn five_questions() -> Element(msg) {
  let question = fn(title: String, answers: String) {
    [
      html.dt([], [html.text(title)]),
      html.dd([], [html.text(answers)]),
    ]
  }
  html.details([class("help-note")], [
    html.summary([], [html.text("See the five questions")]),
    html.dl(
      [class("help-note-body help-questions")],
      list.flatten([
        question(
          "How well does this work match what you do?",
          "Four answers, from \"work you don't do at all\" to \"exactly the "
            <> "kind of work you describe\".",
        ),
        question(
          "May you bid as prime under the set-aside?",
          "Yes or no, answered as a percentage.",
        ),
        question(
          "Could you deliver all of it alone?",
          "Three answers: far beyond you, only with help, or all on your own. "
            <> "It looks at your size, your states, and whether this is your "
            <> "first federal contract.",
        ),
        question("What should you do?", "Bid as prime, team up, or pass."),
        question(
          "Which partner fills the gap?",
          "Up to four partners, or none of them.",
        ),
      ]),
    ),
  ])
}

// --- the Test cases page ------------------------------------------------------

pub fn cases_view(
  which: Shown,
  rules_decide rules_decide: Bool,
) -> Element(Msg) {
  let matched = list.length(shown(Matched))
  html.div([class("help-page")], [
    kit.page_head(
      "Help",
      "Jev matched our answer in "
        <> int.to_string(matched)
        <> " of "
        <> int.to_string(total())
        <> " tests",
      "Each test pairs a made-up business with a real government notice. We "
        <> "wrote down the route we expected, then compared it with the one "
        <> "Jev picked.",
      [],
    ),
    who_decides(rules_decide),
    section("Where it gets it right, and where it doesn't", [
      html.div(
        [class("help-tallies")],
        list.map(["pass", "team", "prime"], tally_row),
      ),
    ]),
    html.div([class("help-caution")], [
      html.p([], [
        html.strong([], [html.text("Our expected answers could be wrong too. ")]),
        html.text(
          "Claude, an AI, drafted them from the notice text. Tell us when you "
          <> "disagree.",
        ),
      ]),
      todo_note([
        html.text(
          "have a person check all "
          <> int.to_string(total())
          <> " expected answers.",
        ),
      ]),
    ]),
    section("Every test", [
      html.div(
        [
          class("help-filter"),
          attribute.role("group"),
          attribute.aria_label("Show"),
        ],
        [
          pick(which, Missed, "Missed"),
          pick(which, Matched, "Matched"),
          pick(which, All, "All"),
        ],
      ),
      html.div([class("help-cases")], list.map(shown(which), case_row)),
    ]),
  ])
}

fn pick(current: Shown, which: Shown, label: String) -> Element(Msg) {
  html.button(
    [
      class("seg-item"),
      attribute.type_("button"),
      attribute.aria_pressed(case current == which {
        True -> "true"
        False -> "false"
      }),
      event.on_click(UserPickedShown(which)),
    ],
    [
      html.text(
        label <> " (" <> int.to_string(list.length(shown(which))) <> ")",
      ),
    ],
  )
}

fn tally_row(name: String) -> Element(msg) {
  let #(matched, expected) = tally(name)
  let rules = rules_tally(name)
  let share = int.to_float(matched) /. int.to_float(int.max(expected, 1))
  html.div([class("help-tally")], [
    html.span([class("help-tally-name")], [
      html.text("We expected \"" <> string.lowercase(route_name(name)) <> "\""),
    ]),
    html.span([class("help-bar"), attribute.attribute("aria-hidden", "true")], [
      html.span(
        [attribute.style("width", float.to_string(share *. 100.0) <> "%")],
        [],
      ),
    ]),
    html.span([], [
      html.strong([], [html.text(of(#(matched, expected)))]),
      html.text(" matched by Jev, " <> of(rules) <> " by the rules"),
    ]),
  ])
}

fn case_row(c: Case) -> Element(msg) {
  let expected = route_name(c.expected)
  // The key parts are in the summary, so a closed row already says whether
  // Jev and we agreed.
  html.details([class("help-case")], [
    html.summary([], [
      html.span(
        [
          class(case is_match(c) {
            True -> "help-mark help-mark-ok"
            False -> "help-mark help-mark-no"
          }),
        ],
        [
          html.text(case is_match(c) {
            True -> "Matched"
            False -> "Missed"
          }),
        ],
      ),
      html.span([class("help-case-what")], [
        html.strong([], [html.text(c.title)]),
        html.span([class("muted small")], [html.text(c.business)]),
      ]),
      html.span([class("help-case-routes small")], [
        html.span([], [
          html.text("We expected: "),
          html.strong([], [html.text(expected)]),
        ]),
        html.span([], [
          html.text("Jev picked: "),
          html.strong([], [html.text(route_name(c.picked))]),
        ]),
        html.span([class("muted")], [
          html.text("Rules picked: " <> route_name(c.rules)),
        ]),
      ]),
    ]),
    html.div([class("help-note-body")], [
      html.p([], [
        html.strong([], [html.text("Why we expected \"" <> expected <> "\": ")]),
        html.text(c.why),
      ]),
      html.p([], [
        html.strong([], [html.text("Rank from Jev's answers: ")]),
        html.text(int.to_string(c.rank) <> "%. " <> rank_note(c)),
      ]),
      html.p([], [
        html.a(
          [
            attribute.href(
              "https://sam.gov/workspace/contract/opp/" <> c.notice <> "/view",
            ),
          ],
          [html.text("Read the notice on SAM.gov")],
        ),
      ]),
      html.details([class("help-note")], [
        html.summary([], [html.text("I disagree with the expected answer")]),
        html.div([class("help-note-body")], [
          html.p([], [
            html.text(
              "Thanks, we'll save your response and use it to help us tune the "
              <> "model in the future for a more accurate result.",
            ),
          ]),
          html.p([], [
            html.text("If you'd like, you can "),
            html.a([attribute.href(repository)], [
              html.text("clone the repository"),
            ]),
            html.text(
              " and tune it yourself. Submit evals so we can compare our "
              <> "results to yours, and we can determine whether the available "
              <> "data warrants a change to the model.",
            ),
          ]),
          todo_note([
            html.text(
              "responses don't save yet, and tuning hasn't started. It's open "
              <> "source, so you can ",
            ),
            html.a([attribute.href(repository)], [html.text("help build it")]),
            html.text("."),
          ]),
        ]),
      ]),
    ]),
  ])
}

fn rank_note(c: Case) -> String {
  case c.picked, c.rank >= alert_rank {
    "pass", _ -> "A pass is pushed down the list."
    _, True -> "That's high enough for the daily email."
    _, False ->
      "That's below "
      <> int.to_string(alert_rank)
      <> "%, so the daily email would leave it out."
  }
}

// --- pieces -------------------------------------------------------------------

fn section(title: String, children: List(Element(msg))) -> Element(msg) {
  html.section([class("help-section")], [
    html.h2([class("section-title")], [html.text(title)]),
    ..children
  ])
}

fn step(lead: String, rest: String) -> Element(msg) {
  html.li([], [html.strong([], [html.text(lead)]), html.text(" " <> rest)])
}

/// Something not built yet, said on the page.
fn todo_note(children: List(Element(msg))) -> Element(msg) {
  html.p([class("help-todo")], [
    html.strong([], [html.text("TODO: ")]),
    ..children
  ])
}
