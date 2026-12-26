//// What the closest notices look like for a description someone is still
//// writing: how well its words fit them, and the notices as a small graph.
////
//// It runs on every pause in typing, so it asks Jev nothing, writes nothing
//// to the database and logs nothing. The text is read and forgotten.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/set
import gleam/string
import sqlight.{type Connection}
import vindor/db
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/graph/companies
import vindor/graph/http as graph_http
import vindor/graph/search
import vindor/matching/matcher
import vindor_core/api/look.{type Look, Look, Node}
import vindor_core/contract.{type Contract}
import vindor_core/describe

/// As many as Matches shows, so the graph is of the same notices.
pub const closest = 12

/// Longer than anyone needs, short enough that a pasted book costs little.
const most_text = 2000

/// How many open notices say how common a word is.
const sample_size = 400

pub fn at(
  conn: Connection,
  model: Model,
  text: String,
  naics: List(String),
  today: String,
) -> Look {
  let text = string.slice(text, 0, most_text)
  case string.trim(text) {
    "" -> Look(score: 0.0, words: [], nodes: [])
    _ -> {
      let profile =
        db.Partner(
          did: "",
          name: "",
          capabilities: text,
          naics:,
          certifications: [],
          states: [],
          first_contract: False,
        )
      let options =
        matcher.Options(
          db_path: "",
          key: None,
          limit: closest,
          only: None,
          today:,
        )
      let #(found, _) = matcher.candidates(conn, profile, model, options)
      let read =
        list.map(found, fn(c) {
          #(c, describe.vocabulary(notice_text(c.contract)))
        })
      let common = how_common(conn, today)
      let words =
        describe.words(text)
        |> list.map(fn(pair) {
          let #(typed, word) = pair
          describe.Word(
            text: typed,
            found: list.count(read, fn(r) { set.contains(r.1, word) }),
            weight: describe.weight(
              used_by: dict.get(common.uses, word) |> result.unwrap(0),
              sample: common.sample,
            ),
          )
        })
      let alike = most_alike(conn, list.map(found, fn(c) { c.contract.id }))
      Look(
        score: describe.score(words),
        words: list.map(words, fn(w) { look.Word(text: w.text, found: w.found) }),
        nodes: list.map(read, fn(r) {
          let c = { r.0 }.contract
          Node(
            id: c.id,
            title: c.title,
            agency: c.agency,
            similarity: { r.0 }.similarity,
            words: describe.words(text)
              |> list.filter(fn(pair) { set.contains(r.1, pair.1) })
              |> list.map(fn(pair) { pair.0 }),
            alike: dict.get(alike, c.id) |> result.unwrap([]),
          )
        }),
      )
    }
  }
}

fn notice_text(c: Contract) -> String {
  db.contract_text(c)
}

/// For each of these notices, the two others most like it.
fn most_alike(
  conn: Connection,
  ids: List(String),
) -> Dict(String, List(String)) {
  let blobs = db.contract_blobs_by_ids(conn, ids)
  list.map(blobs, fn(this) {
    let nearest =
      list.filter(blobs, fn(other) { other.0 != this.0 })
      |> vectors.scores(vectors.from_blob(this.1), _)
      |> list.sort(fn(a, b) { float.compare(b.1, a.1) })
      |> list.take(2)
      |> list.map(fn(hit) { hit.0 })
    #(this.0, nearest)
  })
  |> dict.from_list
}

// --- how common a word is -----------------------------------------------------

/// `uses`: how many of `sample` open notices use each word. `stamp` says
/// which notices it was counted from.
type Common {
  Common(stamp: String, sample: Int, uses: Dict(String, Int))
}

/// Counted once a day, or when the list of open notices changes, and kept in
/// memory: it is the same for everyone.
fn how_common(conn: Connection, today: String) -> Common {
  let open = db.open_contracts(conn, today)
  let sample = db.contract_sample(conn, today, sample_size)
  let first =
    list.first(sample) |> result.map(fn(c) { c.id }) |> result.unwrap("")
  let stamp = today <> "/" <> int.to_string(open) <> "/" <> first
  case kept("common_words") {
    Ok(common) if common.stamp == stamp -> common
    _ -> {
      let uses =
        list.fold(sample, dict.new(), fn(uses, c) {
          set.fold(describe.vocabulary(notice_text(c)), uses, fn(uses, word) {
            dict.upsert(uses, word, fn(n) { option.unwrap(n, 0) + 1 })
          })
        })
      let common = Common(stamp:, sample: list.length(sample), uses:)
      keep("common_words", common)
      common
    }
  }
}

@external(erlang, "vindor_embed_ffi", "get_model")
fn kept(key: String) -> Result(Common, Nil)

@external(erlang, "vindor_embed_ffi", "put_model")
fn keep(key: String, common: Common) -> Nil

// --- companies ----------------------------------------------------------------

/// Companies on public record for work like this. `loaded` is false on a copy
/// without the contract graph.
pub fn companies(
  conn: Connection,
  model: Model,
  graph: String,
  text: String,
) -> look.Companies {
  let text = string.slice(text, 0, most_text)
  let shown = fn(found: List(search.Company)) {
    list.map(found, fn(c) {
      look.Company(uei: c.uei, name: c.name, reasons: c.reasons)
    })
  }
  graph_http.with(conn, model, graph, fn(ctx) {
    case search.meaning(ctx, text) {
      Error(Nil) -> look.Companies(loaded: True, primes: [], winners: [])
      Ok(m) ->
        look.Companies(
          loaded: True,
          primes: shown(companies.primes(ctx, m, 5)),
          winners: shown(companies.winners(ctx, m, 5)),
        )
    }
  })
  |> result.unwrap(look.Companies(loaded: False, primes: [], winners: []))
}
