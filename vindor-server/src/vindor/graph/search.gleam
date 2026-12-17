//// How every search over the contract graph starts.
////
//// The words' vector finds the closest pieces of evidence (award and
//// subaward descriptions), and a company's score is the mean of its three
//// closest pieces, so one lucky match doesn't outrank a steady record.
//// Each result carries the evidence itself as its reason. Companies are
//// keyed by UEI, never by name.
////
//// The graph holds about a million descriptions, too many to compare one
//// by one on each search. So a search first gathers candidates: the
//// descriptions that share a word with it, and descriptions filed under
//// the industries its words mean. Then it ranks those by meaning. A
//// description that shares no word stem with the search and sits outside
//// those industries is not found (docs/prd/finder-and-graph.md).

import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/embed/model2vec.{type Model}
import vindor/embed/vectors
import vindor/finder
import vindor/finder/naics
import vindor_core/finder/breakin
import vindor_core/finder/text

/// What a search needs: the app's database (notices, the NAICS index), the
/// graph, the embedding model and today's date.
pub type Ctx {
  Ctx(app: Connection, graph: Connection, model: Model, today: String)
}

/// What is being looked for.
pub type Meaning {
  Meaning(
    /// Unit length.
    vector: List(Float),
    /// Word stems to look up, already cleaned (`finder.search_terms`).
    terms: List(String),
    /// NAICS codes the search is about.
    industries: List(String),
  )
}

/// Which side of the evidence a search reads.
pub type Role {
  /// What a prime subcontracted out.
  Subbed
  /// What a sub was hired to do.
  Sub
  /// What a company won as a prime.
  Award
}

/// One piece of evidence: a subaward or award whose description is close
/// to the search.
pub type Evidence {
  Evidence(
    /// The subaward's id or the award's key, as USAspending gives it.
    ref: String,
    text: String,
    date: Option(String),
    office: Option(String),
    closeness: Float,
  )
}

pub type Company {
  Company(
    uei: String,
    name: String,
    /// 0-100: the mean closeness of its three closest pieces of evidence.
    score: Int,
    evidence: List(Evidence),
    reasons: List(String),
    small: Option(Bool),
    parent: Option(String),
  )
}

/// Evidence texts kept per search.
pub const near_texts = 1500

/// Most candidates gathered by word, and by industry.
const word_candidates = 3000

const industry_candidates = 2000

@external(erlang, "vindor_graph_ffi", "dot_all")
fn dot_all(query: BitArray, rows: List(#(id, BitArray))) -> List(#(id, Float))

/// The meaning of plain words. `Error` when none of the words are known.
pub fn meaning(ctx: Ctx, q: String) -> Result(Meaning, Nil) {
  use vector <- result.map(vectors.encode(ctx.model, q))
  Meaning(
    vector:,
    terms: finder.search_terms(q),
    industries: finder.industries_of(ctx.app, ctx.model, q, ctx.today)
      |> list.map(fn(industry) { industry.0 }),
  )
}

/// The meaning of a notice: what the work is and its industry, not the
/// whole notice. A description's boilerplate ("the scope of work detailed
/// in this document…") matches other boilerplate, so a gardening notice
/// found business-analysis contracts.
pub fn notice_meaning(
  ctx: Ctx,
  title: String,
  naics_code: String,
) -> Result(Meaning, Nil) {
  let industry = naics.title(ctx.app, naics_code) |> option.from_result
  let words =
    [Some(title), option.map(industry, fn(i) { "Industry: " <> i })]
    |> option.values
    |> string.join("\n")
  use vector <- result.map(vectors.encode(ctx.model, words))
  Meaning(
    vector:,
    terms: finder.search_terms(title),
    industries: case naics_code {
      "" -> []
      code -> [code]
    },
  )
}

/// A JSON array of values, for `json_each` in a query.
pub fn json_strings(values: List(String)) -> sqlight.Value {
  sqlight.text(json.to_string(json.array(values, json.string)))
}

/// A JSON array of two-value arrays.
pub fn json_pairs(pairs: List(#(String, String))) -> sqlight.Value {
  json.array(pairs, fn(pair) {
    json.preprocessed_array([json.string(pair.0), json.string(pair.1)])
  })
  |> json.to_string
  |> sqlight.text
}

fn json_ints(values: List(Int)) -> sqlight.Value {
  sqlight.text(json.to_string(json.array(values, json.int)))
}

/// The evidence texts with `role` closest to a meaning: text id and
/// closeness (0 to 1), closest first, at most `limit`.
pub fn near(
  ctx: Ctx,
  meaning: Meaning,
  role: Role,
  limit: Int,
) -> List(#(Int, Float)) {
  let ids = decode.at([0], decode.int)
  let by_word = case meaning.terms {
    [] -> []
    terms ->
      sqlight.query(
        "select rowid from texts_fts where texts_fts match ?
         order by rank limit ?",
        on: ctx.graph,
        with: [
          sqlight.text(
            case role {
              Award -> "award"
              Sub | Subbed -> "sub"
            }
            <> " : ("
            <> naics.any_word(terms)
            <> ")",
          ),
          sqlight.int(word_candidates),
        ],
        expecting: ids,
      )
      |> result.unwrap([])
  }
  let groups =
    meaning.industries
    |> list.map(string.slice(_, 0, 4))
    |> list.filter(fn(group) { string.length(group) == 4 })
    |> list.unique
  let each = industry_candidates / int.max(list.length(groups), 1)
  let by_industry =
    list.flat_map(groups, fn(group) {
      sqlight.query(
        case role {
          Award ->
            "select text_id from awards
             where substr(naics, 1, 4) = ? and text_id is not null
             order by last_action_date desc limit ?"
          Sub | Subbed ->
            "select s.text_id from sub_awards w
             join sub_edges s on s.award = w.id
             where substr(w.naics, 1, 4) = ? and s.text_id is not null
             limit ?"
        },
        on: ctx.graph,
        with: [sqlight.text(group), sqlight.int(each)],
        expecting: ids,
      )
      |> result.unwrap([])
    })
  rank(ctx, meaning, list.append(by_word, by_industry) |> list.unique, limit)
}

/// Candidates ranked by closeness of meaning, closest first.
pub fn rank(
  ctx: Ctx,
  meaning: Meaning,
  candidates: List(Int),
  limit: Int,
) -> List(#(Int, Float)) {
  case candidates {
    [] -> []
    _ ->
      sqlight.query(
        "select text_id, vec from vectors
         where text_id in (select value from json_each(?))",
        on: ctx.graph,
        with: [json_ints(candidates)],
        expecting: {
          use id <- decode.field(0, decode.int)
          use vec <- decode.field(1, decode.bit_array)
          decode.success(#(id, vec))
        },
      )
      |> result.unwrap([])
      |> dot_all(vectors.to_blob(meaning.vector), _)
      |> list.sort(vectors.by_score_desc)
      |> list.take(limit)
  }
}

/// `near`, as the parameter the queries below read it from.
pub fn near_json(near: List(#(Int, Float))) -> sqlight.Value {
  json.array(near, fn(row) {
    json.preprocessed_array([json.int(row.0), json.float(row.1)])
  })
  |> json.to_string
  |> sqlight.text
}

/// A CTE named `near` (text_id, sim) over the first parameter.
pub const near_cte = "near(text_id, sim) as materialized (
  select json_extract(value, '$[0]'), json_extract(value, '$[1]')
  from json_each(?1))"

/// Companies whose evidence in `role` is closest to a meaning, best first.
/// `reasons` are filled in by the caller, per company.
pub fn closest(
  ctx: Ctx,
  meaning: Meaning,
  role: Role,
  limit: Int,
) -> List(Company) {
  // One row per company and text: a description filed many times (the same
  // words on every task order) is one match. The newest filing stands for it.
  let each = case role {
    Award ->
      "select a.recipient_uei as uei, a.text_id, a.key as ref,
         max(case when a.start_date <> '' then a.start_date
             else a.last_action_date end) as at,
         a.office_code, n.sim
       from near n join awards a on a.text_id = n.text_id
       where a.recipient_uei <> ''
       group by a.recipient_uei, a.text_id"
    Sub ->
      "select s.sub_uei as uei, s.text_id, s.ref, max(s.action_date) as at,
         w.office_code, n.sim
       from near n join sub_edges s on s.text_id = n.text_id
       join sub_awards w on w.id = s.award
       where s.sub_uei <> '' and w.prime_uei <> ''
       group by s.sub_uei, s.text_id"
    Subbed ->
      "select w.prime_uei as uei, s.text_id, s.ref, max(s.action_date) as at,
         w.office_code, n.sim
       from near n join sub_edges s on s.text_id = n.text_id
       join sub_awards w on w.id = s.award
       where s.sub_uei <> '' and w.prime_uei <> ''
       group by w.prime_uei, s.text_id"
  }
  let rows =
    sqlight.query("with " <> near_cte <> ",
       each as materialized (" <> each <> "),
       hits as materialized (
         select uei, ref, text_id, at, office_code, sim,
           row_number() over (partition by uei order by sim desc, at desc) as rn
         from each),
       top as (
         select uei, avg(sim) filter (where rn <= 3) as score,
           -- three pieces count fully; fewer are discounted
           min(count(*), 3) as pieces
         from hits group by uei)
       select t.uei, t.score * (0.8 + 0.2 * t.pieces / 3.0) as final,
         h.ref, x.text, h.at, coalesce(o.name, ''), h.sim
       from top t join hits h on h.uei = t.uei and h.rn <= 3
       join texts x on x.id = h.text_id
       left join offices o on o.code = h.office_code
       where t.score >= ?2
       order by final desc, t.uei, h.rn limit ?3", on: ctx.graph, with: [
      near_json(near(ctx, meaning, role, near_texts)),
      sqlight.float(breakin.close),
      sqlight.int(limit * 3),
    ], expecting: {
      use uei <- decode.field(0, decode.string)
      use score <- decode.field(1, decode.float)
      use ref <- decode.field(2, decode.string)
      use text <- decode.field(3, decode.string)
      use at <- decode.field(4, decode.string)
      use office <- decode.field(5, decode.string)
      use sim <- decode.field(6, decode.float)
      decode.success(#(
        uei,
        score,
        Evidence(
          ref:,
          text:,
          date: filled(at),
          office: filled(office) |> option.map(text.soften),
          closeness: sim,
        ),
      ))
    })
    |> result.unwrap([])
  let hits = group(rows) |> list.take(limit)
  let known = known(ctx.graph, list.map(hits, fn(hit) { hit.0 }))
  list.map(hits, fn(hit) {
    let #(uei, score, evidence) = hit
    let k =
      list.key_find(known, uei)
      |> result.unwrap(Known(name: uei, small: None, parent: None))
    Company(
      uei:,
      name: k.name,
      score: float.round(score *. 100.0),
      evidence:,
      reasons: [],
      small: k.small,
      parent: k.parent,
    )
  })
}

/// Rows ordered by company → one entry per company, order kept.
fn group(
  rows: List(#(String, Float, Evidence)),
) -> List(#(String, Float, List(Evidence))) {
  list.fold(rows, [], fn(acc, row) {
    case acc {
      [#(uei, score, evidence), ..rest] if uei == row.0 -> [
        #(uei, score, [row.2, ..evidence]),
        ..rest
      ]
      _ -> [#(row.0, row.1, [row.2]), ..acc]
    }
  })
  |> list.map(fn(c) { #(c.0, c.1, list.reverse(c.2)) })
  |> list.reverse
}

/// What the graph knows of a company: its name, whether it is small, and
/// its parent's name.
pub type Known {
  Known(name: String, small: Option(Bool), parent: Option(String))
}

pub fn known(graph: Connection, ueis: List(String)) -> List(#(String, Known)) {
  sqlight.query(
    "select uei, name, small,
       case when parent_uei <> uei then parent_name else '' end
     from companies where uei in (select value from json_each(?))",
    on: graph,
    with: [json_strings(ueis)],
    expecting: {
      use uei <- decode.field(0, decode.string)
      use name <- decode.field(1, decode.string)
      use small <- decode.field(2, decode.optional(sqlight.decode_bool()))
      use parent <- decode.field(3, decode.string)
      decode.success(#(
        uei,
        Known(
          name: text.soften(name),
          small:,
          parent: filled(parent) |> option.map(text.soften),
        ),
      ))
    },
  )
  |> result.unwrap([])
}

/// "" is how the graph's tables say "not given".
pub fn filled(value: String) -> Option(String) {
  case value {
    "" -> None
    _ -> Some(value)
  }
}

/// "1 subaward", "3 subawards".
pub fn count(n: Int, one: String, many: String) -> String {
  case n {
    1 -> "1 " <> one
    _ -> int.to_string(n) <> " " <> many
  }
}
