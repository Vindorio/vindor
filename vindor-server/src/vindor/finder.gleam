//// The first-timer finder: `io.vindor.breakin.findNotices`.
////
//// Plain words in, open notices out, best for a company with no federal
//// track record first, each with reasons. SQLite and the vectors find the
//// candidates; `vindor_core/finder/breakin` ranks them and says why.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set
import gleam/string
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/finder/naics
import vindor/finder/store
import vindor_core/finder/breakin.{type Found}
import vindor_core/finder/notice.{type Notice}

pub type Params {
  Params(
    /// What the company does, in plain words. "" when only codes are given.
    q: String,
    naics: List(String),
    state: Option(String),
    certifications: List(String),
    limit: Int,
  )
}

pub type Results {
  Results(
    /// The search words actually used, after dropping filler.
    terms: List(String),
    /// The industries the words were taken to mean: NAICS code and title.
    industries: List(#(String, String)),
    found: List(Found),
    /// Members who said they are going for a notice, per notice id.
    teammates: Dict(String, Int),
  )
}

/// Most candidates to score per search. Title matches are taken first.
const candidate_limit = 600

/// How many of the notices closest in meaning join the candidates.
const semantic_limit = 50

pub fn find(
  conn: Connection,
  model: Model,
  params: Params,
  today: String,
) -> Results {
  let terms = search_terms(params.q)
  // The notices closest to the search in meaning, when it has any words we
  // know. Without them the search is by words and codes only.
  let near = case terms {
    [] -> []
    _ -> nearest(conn, model, params.q, today)
  }
  let index = store.open_index(conn, today)
  let titles = case terms {
    [] -> Titles([], dict.new())
    _ ->
      Titles(
        all: store.title_matches(conn, naics.all_words(terms))
          |> list.map(fn(row) { row.0 }),
        any: store.title_matches(conn, naics.any_word(terms))
          |> dict.from_list,
      )
  }
  let industries = industries(conn, terms, titles.all, near, index)
  let query =
    breakin.Query(
      terms:,
      industry_known: industries != [],
      naics: params.naics,
      state: params.state,
      certifications: params.certifications,
      today:,
    )
  let codes = list.map(industries, fn(i) { i.0 })
  let found =
    candidates(conn, titles, codes, params.naics, near, index)
    |> list.filter_map(fn(row) {
      let #(notice, title, in_industry, closeness) = row
      breakin.Candidate(
        notice:,
        title:,
        in_industry:,
        industry: naics.title(conn, notice.contract.naics)
          |> option.from_result,
        closeness:,
      )
      |> breakin.score(query, _)
      |> option.to_result(Nil)
    })
    |> breakin.rank(params.limit)
  Results(
    terms:,
    industries:,
    found:,
    teammates: board.post_counts(
      conn,
      list.map(found, fn(f) { f.notice.contract.id }),
      today,
    ),
  )
}

/// The industries a search's words mean (NAICS code and title, at most
/// four), without running the search. The contract graph's searches use
/// them to gather candidates.
pub fn industries_of(
  conn: Connection,
  model: Model,
  q: String,
  today: String,
) -> List(#(String, String)) {
  case search_terms(q) {
    [] -> []
    terms -> {
      let all =
        store.title_matches(conn, naics.all_words(terms))
        |> list.map(fn(row) { row.0 })
      industries(
        conn,
        terms,
        all,
        nearest(conn, model, q, today),
        store.open_index(conn, today),
      )
    }
  }
}

/// One notice as a first-timer would see it. `Error` when there is no such
/// notice. The `Found` is `None` when the notice can no longer be answered.
pub fn detail(
  conn: Connection,
  id: String,
  params: Params,
  today: String,
) -> Result(#(Notice, Option(Found)), Nil) {
  use notice <- result.map(store.notice(conn, id))
  let found =
    breakin.assess(
      breakin.Query(
        terms: search_terms(params.q),
        industry_known: False,
        naics: params.naics,
        state: params.state,
        certifications: params.certifications,
        today:,
      ),
      breakin.Candidate(
        notice:,
        title: breakin.NoWords,
        in_industry: False,
        industry: None,
        closeness: None,
      ),
    )
  #(notice, found)
}

// --- trade pages and the sitemap ------------------------------------------------

/// An industry with listed notices.
pub type Trade {
  Trade(
    code: String,
    /// The industry's official title, when the code is one we know.
    title: Option(String),
    open: Int,
    /// The latest day one of its notices was posted. "" when not known.
    latest: String,
  )
}

/// How many notices are listed for search engines: open, reserved for small
/// business, and not already promised to one company. The same notices the
/// trade pages list, so a page in the sitemap is always reachable by a link.
pub fn listed_count(conn: Connection, today: String) -> Int {
  store.listed_count(conn, today:, sole_source_codes: breakin.sole_source_codes)
}

/// Listed notice ids with the day each was posted. `page` counts from 1.
pub fn listed(
  conn: Connection,
  today: String,
  page page: Int,
  size size: Int,
) -> List(#(String, String)) {
  store.listed(
    conn,
    today:,
    sole_source_codes: breakin.sole_source_codes,
    page:,
    size:,
  )
}

/// Industries with at least `min` listed notices, most first.
pub fn trades(conn: Connection, today: String, min min: Int) -> List(Trade) {
  store.listed_industries(
    conn,
    today:,
    sole_source_codes: breakin.sole_source_codes,
    min:,
  )
  |> list.map(fn(row) {
    Trade(
      code: row.0,
      title: option.from_result(naics.title(conn, row.0)),
      open: row.1,
      latest: row.2,
    )
  })
}

/// Other industries in the same four-digit group as `code` with at least one
/// listed notice, most first, at most five. Where to look when `code` has
/// next to nothing open.
pub fn nearby(conn: Connection, code: String, today: String) -> List(Trade) {
  let group = string.slice(code, 0, 4)
  trades(conn, today, min: 1)
  |> list.filter(fn(t) { t.code != code && string.slice(t.code, 0, 4) == group })
  |> list.take(5)
}

/// One industry's listed notices, best for a first-timer first. `Error`
/// when the code isn't a known industry and nothing is listed under it.
pub fn trade(
  conn: Connection,
  code: String,
  today: String,
) -> Result(#(Trade, List(Found)), Nil) {
  let title = option.from_result(naics.title(conn, code))
  let query =
    breakin.Query(
      terms: [],
      industry_known: False,
      naics: [],
      state: None,
      certifications: [],
      today:,
    )
  let rows =
    store.listed_in(
      conn,
      code:,
      today:,
      sole_source_codes: breakin.sole_source_codes,
    )
  let found =
    list.filter_map(rows, fn(notice) {
      breakin.assess(
        query,
        breakin.Candidate(
          notice:,
          title: breakin.NoWords,
          in_industry: True,
          industry: title,
          closeness: None,
        ),
      )
      |> option.to_result(Nil)
    })
    |> breakin.rank(list.length(rows))
  case title, found {
    None, [] -> Error(Nil)
    _, _ ->
      Ok(#(
        Trade(
          code:,
          title:,
          open: list.length(found),
          latest: list.map(found, fn(f) { f.notice.posted })
            |> list.sort(string.compare)
            |> list.last
            |> result.unwrap(""),
        ),
        found,
      ))
  }
}

// --- search words ---------------------------------------------------------------

/// Words so common in contract titles that matching on them finds
/// everything. Dropped unless they're all the searcher typed.
const filler = [
  "and", "the", "for", "services", "service", "support", "contract", "contracts",
  "contracting", "contractor", "government", "federal", "company", "business",
  "work", "general", "small",
]

const alphanumeric = "abcdefghijklmnopqrstuvwxyz0123456789"

/// Plain words → lowercase alphanumeric search terms, at most eight.
pub fn search_terms(q: String) -> List(String) {
  let words =
    q
    |> string.lowercase
    |> string.to_graphemes
    |> list.map(fn(g) {
      case string.contains(alphanumeric, g) {
        True -> g
        False -> " "
      }
    })
    |> string.concat
    |> string.split(" ")
    |> list.flat_map(fn(word) {
      case word {
        // Too short to search for, and how most people say it.
        "it" -> ["information", "technology"]
        _ -> [word]
      }
    })
    |> list.filter(fn(word) { string.length(word) >= 3 })
    |> list.unique
  let specific = list.filter(words, fn(word) { !list.contains(filler, word) })
  case specific {
    [] -> words
    _ -> specific
  }
  |> list.take(8)
}

// --- candidates -----------------------------------------------------------------

type Titles {
  Titles(
    /// Ids of open notices with every word in the title.
    all: List(String),
    /// Ids with at least one word, and how well the title matches (lower is
    /// better).
    any: Dict(String, Float),
  )
}

/// A notice close to the search in meaning: its id, its industry code, and
/// how close, from 0 to 1.
type Near =
  #(#(String, String), Float)

fn nearest(
  conn: Connection,
  model: Model,
  q: String,
  today: String,
) -> List(Near) {
  case vectors.encode(model, q) {
    Error(Nil) -> []
    Ok(query) ->
      vectors.nearest_blobs(
        query,
        store.open_vectors(conn, today),
        semantic_limit,
      )
  }
}

/// Which industries the searcher's words mean: NAICS code and title, at
/// most four.
///
/// Two kinds of evidence. The Census NAICS index says which codes a phrase
/// describes ("office cleaning" → Janitorial Services), but for a single
/// word it also lists every maker and wholesaler of the thing. Open notices
/// whose titles contain the words say which codes agencies actually buy the
/// work under. A code both agree on is best; failing that the index's top
/// codes; failing that, codes several title matches share. The codes the
/// notices closest in meaning share stand in for the index's codes when
/// titles don't back them up, and for everything when the words match
/// nothing: that's how "yard upkeep" finds grounds maintenance.
fn industries(
  conn: Connection,
  terms: List(String),
  title_all: List(String),
  near: List(Near),
  index: List(#(String, String)),
) -> List(#(String, String)) {
  case terms {
    [] -> []
    _ -> {
      let indexed = naics.indexed_codes(conn, terms)
      let bought = title_codes(title_all, index)
      let near = near_codes(near)
      let at_least = fn(n) {
        list.filter_map(bought, fn(row) {
          case row.1 >= n {
            True -> Ok(row.0)
            False -> Error(Nil)
          }
        })
      }
      let agreed =
        list.filter(indexed, fn(code) {
          list.key_find(bought, code) != Error(Nil)
        })
      let often_bought = at_least(3)
      let chosen = case agreed, indexed {
        [], [] -> at_least(2)
        // The index alone is the weakest evidence: one word of the search
        // ("yard") can name an industry ("boat yards") it isn't about.
        // Notices close in meaning outweigh it.
        [], _ ->
          case near {
            [] -> list.take(indexed, 2)
            _ -> near
          }
        _, _ -> agreed
      }
      let chosen = case chosen, often_bought {
        [], [] -> near
        _, _ -> chosen
      }
      list.append(chosen, often_bought)
      |> list.unique
      |> list.take(4)
      |> naics.titled(conn, _)
    }
  }
}

/// Industry codes of open notices whose titles contain every word, with how
/// many such notices each has, most first; at most eight.
fn title_codes(
  title_all: List(String),
  index: List(#(String, String)),
) -> List(#(String, Int)) {
  let naics_of = dict.from_list(index)
  title_all
  |> list.filter_map(dict.get(naics_of, _))
  |> list.filter(fn(code) { code != "" })
  |> tally
  |> list.take(8)
}

/// Industry codes that at least three of the ten open notices closest in
/// meaning to the search share, most first; at most two.
fn near_codes(near: List(Near)) -> List(String) {
  near
  |> list.filter(fn(row) { row.1 >=. breakin.close })
  |> list.take(10)
  |> list.map(fn(row) { row.0.1 })
  |> list.filter(fn(code) { code != "" })
  |> tally
  |> list.filter(fn(row) { row.1 >= 3 })
  |> list.take(2)
  |> list.map(fn(row) { row.0 })
}

/// How often each value occurs, most first, ties in order of value.
fn tally(values: List(String)) -> List(#(String, Int)) {
  values
  |> list.group(fn(v) { v })
  |> dict.to_list
  |> list.map(fn(row) { #(row.0, list.length(row.1)) })
  |> list.sort(fn(a, b) {
    order.break_tie(int.compare(b.1, a.1), string.compare(a.0, b.0))
  })
}

/// Open notices that are about what the searcher does: every word is in the
/// title, or the notice is classed in one of `industries` (which is how
/// "janitorial" also finds "custodial services"), or in a NAICS group the
/// searcher asked for, or it is close to the search in meaning.
fn candidates(
  conn: Connection,
  titles: Titles,
  industries: List(String),
  asked: List(String),
  near: List(Near),
  index: List(#(String, String)),
) -> List(#(Notice, breakin.TitleMatch, Bool, Option(Float))) {
  let groups =
    asked
    |> list.filter(fn(code) { string.length(code) >= 4 })
    |> list.map(string.slice(_, 0, 4))
    |> set.from_list
  let industries = set.from_list(industries)
  let all = set.from_list(titles.all)
  let closeness = dict.from_list(list.map(near, fn(row) { #(row.0.0, row.1) }))
  let close_enough = fn(id) {
    case dict.get(closeness, id) {
      Ok(x) -> x >=. breakin.close
      Error(Nil) -> False
    }
  }
  let ids =
    index
    |> list.filter(fn(row) {
      set.contains(all, row.0)
      || set.contains(industries, row.1)
      || set.contains(groups, string.slice(row.1, 0, 4))
      || close_enough(row.0)
    })
    |> list.map(fn(row) {
      #(
        row.0,
        set.contains(all, row.0),
        set.contains(industries, row.1),
        dict.get(titles.any, row.0),
      )
    })
    // Every word in the title first, then the industry, then how well the
    // title matches.
    |> list.sort(fn(a, b) {
      bool_desc(a.1, b.1)
      |> order.break_tie(bool_desc(a.2, b.2))
      |> order.break_tie(float.compare(
        result.unwrap(a.3, 0.0),
        result.unwrap(b.3, 0.0),
      ))
      |> order.break_tie(string.compare(a.0, b.0))
    })
    |> list.take(candidate_limit)
  let facts = dict.from_list(list.map(ids, fn(row) { #(row.0, row) }))
  store.notices(conn, list.map(ids, fn(row) { row.0 }))
  |> list.filter_map(fn(notice) {
    use #(id, all_words, in_industry, some) <- result.map(dict.get(
      facts,
      notice.contract.id,
    ))
    let title = case all_words, some {
      True, _ -> breakin.AllWords
      False, Ok(_) -> breakin.SomeWords
      False, Error(Nil) -> breakin.NoWords
    }
    #(notice, title, in_industry, option.from_result(dict.get(closeness, id)))
  })
}

fn bool_desc(a: Bool, b: Bool) -> order.Order {
  case a, b {
    True, False -> order.Lt
    False, True -> order.Gt
    _, _ -> order.Eq
  }
}

// --- JSON (shapes from lexicons/io/vindor/breakin/findNotices.json) ---------

pub fn results_json(r: Results) -> Json {
  json.object([
    #("terms", json.array(r.terms, json.string)),
    #(
      "industries",
      json.array(r.industries, fn(i) {
        json.object([#("code", json.string(i.0)), #("title", json.string(i.1))])
      }),
    ),
    #(
      "notices",
      json.array(r.found, fn(f) {
        found_json(
          f,
          dict.get(r.teammates, f.notice.contract.id) |> result.unwrap(0),
        )
      }),
    ),
  ])
}

pub fn found_json(f: Found, teammates: Int) -> Json {
  json.object(
    list.flatten([
      [
        #("notice", notice.to_json(f.notice)),
        #(
          "stage",
          json.string(case f.stage {
            breakin.BidNow -> "bidNow"
            breakin.Upcoming -> "upcoming"
          }),
        ),
        #("score", json.int(f.score)),
        #("reasons", json.array(f.reasons, json.string)),
        #("cautions", json.array(f.cautions, json.string)),
        #("needsPartner", json.array(f.needs_partner, json.string)),
        #("teammates", json.int(teammates)),
      ],
      case f.days_left {
        Some(days) -> [#("daysLeft", json.int(days))]
        None -> []
      },
    ]),
  )
}
