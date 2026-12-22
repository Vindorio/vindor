//// The company and graph searches: who subs out work like yours, who wins
//// it, who gets hired for it, which offices buy it, what is coming up for
//// recompete, which mentors back firms like yours, which NAICS fits, and a
//// company's own page. How a search finds its evidence is in
//// `vindor/graph/search`.
////
//// Nothing here is a dollar amount: reasons count things and date them.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import sqlight
import vindor/embed/vectors
import vindor/finder/naics
import vindor/finder/store
import vindor/graph/search.{
  type Company, type Ctx, type Evidence, type Meaning, Award, Company, Evidence,
  Sub, Subbed, count, filled, json_strings, near_cte, near_json,
}
import vindor_core/finder/breakin
import vindor_core/finder/text

@external(erlang, "vindor_graph_ffi", "dot_all")
fn dot_all(query: BitArray, rows: List(#(id, BitArray))) -> List(#(id, Float))

@external(erlang, "vindor_graph_ffi", "centre")
fn centre(vectors: List(BitArray)) -> Result(BitArray, Nil)

// --- primes that sub out work like mine ---------------------------------------------

pub fn primes(ctx: Ctx, meaning: Meaning, limit: Int) -> List(Company) {
  let hits = search.closest(ctx, meaning, Subbed, limit)
  let stats =
    sqlight.query(
      "select w.prime_uei, count(*), sum(s.sub_small),
         count(distinct case when s.sub_small = 1 then s.sub_uei end),
         max(s.action_date)
       from sub_awards w join sub_edges s on s.award = w.id
       where w.prime_uei in (select value from json_each(?)) and s.sub_uei <> ''
       group by w.prime_uei",
      on: ctx.graph,
      with: [ueis(hits)],
      expecting: {
        use uei <- decode.field(0, decode.string)
        use n <- decode.field(1, decode.int)
        use to_small <- decode.field(2, decode.int)
        use small_subs <- decode.field(3, decode.int)
        use last <- decode.field(4, decode.string)
        decode.success(#(uei, #(n, to_small, small_subs, last)))
      },
    )
    |> result.unwrap([])
  with_reasons(hits, stats, fn(s) {
    let #(n, to_small, small_subs, last) = s
    [
      Some(count(n, "subaward", "subawards") <> " reported"),
      case to_small {
        0 -> None
        _ ->
          Some(
            percent(int.to_float(to_small) /. int.to_float(n))
            <> " of them went to small businesses",
          )
      },
      case small_subs {
        0 -> None
        _ -> Some(count(small_subs, "small sub", "different small subs"))
      },
      filled(last) |> option.map(fn(d) { "Last subaward " <> d }),
    ]
  })
}

// --- who already wins this work -----------------------------------------------------

pub fn winners(ctx: Ctx, meaning: Meaning, limit: Int) -> List(Company) {
  let hits = search.closest(ctx, meaning, Award, limit)
  let stats =
    sqlight.query(
      "select recipient_uei, count(*),
         count(distinct nullif(office_code, '')), max(last_action_date)
       from awards where recipient_uei in (select value from json_each(?))
       group by recipient_uei",
      on: ctx.graph,
      with: [ueis(hits)],
      expecting: {
        use uei <- decode.field(0, decode.string)
        use n <- decode.field(1, decode.int)
        use offices <- decode.field(2, decode.int)
        use last <- decode.field(3, decode.string)
        decode.success(#(uei, #(n, offices, last)))
      },
    )
    |> result.unwrap([])
  with_reasons(hits, stats, fn(s) {
    let #(n, offices, last) = s
    [
      Some(count(n, "prime contract", "prime contracts")),
      Some("Buying offices: " <> int.to_string(offices)),
      filled(last) |> option.map(fn(d) { "Last action " <> d }),
    ]
  })
}

// --- who gets hired as a sub for this work ------------------------------------------

pub fn subs(ctx: Ctx, meaning: Meaning, limit: Int) -> List(Company) {
  let hits = search.closest(ctx, meaning, Sub, limit)
  let stats =
    sqlight.query(
      "select s.sub_uei, count(*), count(distinct w.prime_uei),
         max(s.action_date)
       from sub_edges s join sub_awards w on w.id = s.award
       where s.sub_uei in (select value from json_each(?)) and w.prime_uei <> ''
       group by s.sub_uei",
      on: ctx.graph,
      with: [ueis(hits)],
      expecting: {
        use uei <- decode.field(0, decode.string)
        use n <- decode.field(1, decode.int)
        use primes <- decode.field(2, decode.int)
        use last <- decode.field(3, decode.string)
        decode.success(#(uei, #(n, primes, last)))
      },
    )
    |> result.unwrap([])
  with_reasons(hits, stats, fn(s) {
    let #(n, primes, last) = s
    [
      Some(
        count(n, "subaward", "subawards")
        <> " from "
        <> count(primes, "prime", "primes"),
      ),
      filled(last) |> option.map(fn(d) { "Last subaward " <> d }),
    ]
  })
}

fn ueis(hits: List(Company)) -> sqlight.Value {
  json_strings(list.map(hits, fn(c) { c.uei }))
}

fn with_reasons(
  hits: List(Company),
  stats: List(#(String, a)),
  reasons: fn(a) -> List(Option(String)),
) -> List(Company) {
  list.map(hits, fn(c) {
    case list.key_find(stats, c.uei) {
      Ok(s) -> Company(..c, reasons: option.values(reasons(s)))
      Error(Nil) -> c
    }
  })
}

// --- recompetes near my capabilities ------------------------------------------------

pub type Recompete {
  Recompete(
    award_key: String,
    piid: String,
    description: String,
    incumbent_uei: Option(String),
    incumbent: String,
    office_code: Option(String),
    office: Option(String),
    agency: Option(String),
    end_date: String,
    closeness: Float,
    /// The subs reported on it most often, at most three.
    subs: List(String),
    /// Open notices that may be this award's follow-on: id, title and
    /// confidence (confirmed when the notice cites the award's number,
    /// likely when the office is the same and the meaning very close).
    notices: List(#(String, String, String)),
    text_id: Int,
  )
}

/// Awards ending 6 to 18 months from now whose work is close to the search.
pub fn recompetes(ctx: Ctx, meaning: Meaning, limit: Int) -> List(Recompete) {
  let near = search.near(ctx, meaning, Award, search.near_texts * 2)
  let rows =
    sqlight.query("with " <> near_cte <> "
       select a.key, a.piid, x.text, a.recipient_uei,
         coalesce(c.name, a.recipient_name, ''), a.office_code,
         coalesce(o.name, ''), coalesce(o.agency, ''), a.current_end_date,
         n.sim, a.text_id
       from near n join awards a on a.text_id = n.text_id
       join texts x on x.id = a.text_id
       left join companies c on c.uei = a.recipient_uei
       left join offices o on o.code = a.office_code
       where n.sim >= ?2
         and a.current_end_date between date(?3, '+180 days')
           and date(?3, '+540 days')
       order by n.sim desc, a.current_end_date, a.key limit ?4", on: ctx.graph, with: [
      near_json(near),
      sqlight.float(breakin.close),
      sqlight.text(ctx.today),
      sqlight.int(limit * 8),
    ], expecting: {
      use key <- decode.field(0, decode.string)
      use piid <- decode.field(1, decode.string)
      use description <- decode.field(2, decode.string)
      use uei <- decode.field(3, decode.string)
      use name <- decode.field(4, decode.string)
      use office_code <- decode.field(5, decode.string)
      use office <- decode.field(6, decode.string)
      use agency <- decode.field(7, decode.string)
      use end <- decode.field(8, decode.string)
      use sim <- decode.field(9, decode.float)
      use text_id <- decode.field(10, decode.int)
      decode.success(Recompete(
        award_key: key,
        piid:,
        description:,
        incumbent_uei: filled(uei),
        incumbent: text.soften(name),
        office_code: filled(office_code),
        office: filled(office) |> option.map(text.soften),
        agency: filled(agency),
        end_date: end,
        closeness: sim,
        subs: [],
        notices: [],
        text_id:,
      ))
    })
    |> result.unwrap([])
  // The same words on every task order of one contract are one recompete:
  // the first row is the closest, then the soonest to end.
  let top =
    rows
    |> list.fold(#([], dict.new()), fn(acc, r) {
      let #(kept, seen) = acc
      let key = #(r.incumbent, r.text_id)
      case dict.has_key(seen, key) {
        True -> acc
        False -> #([r, ..kept], dict.insert(seen, key, Nil))
      }
    })
    |> fn(acc) { list.reverse(acc.0) }
    |> list.take(limit)
  let subs = subs_of(ctx, top)
  let follow = follow_ons(ctx, top)
  list.map(top, fn(r) {
    Recompete(
      ..r,
      subs: dict.get(subs, r.award_key) |> result.unwrap([]),
      notices: dict.get(follow, r.award_key) |> result.unwrap([]),
    )
  })
}

/// The three subs reported most often on each award, by award key.
fn subs_of(ctx: Ctx, awards: List(Recompete)) -> Dict(String, List(String)) {
  sqlight.query(
    "select w.key, coalesce(c.name, s.sub_name, ''), count(*) as n
     from sub_awards w join sub_edges s on s.award = w.id
     left join companies c on c.uei = s.sub_uei and s.sub_uei <> ''
     where w.key in (select value from json_each(?))
     group by w.key, coalesce(nullif(s.sub_uei, ''), s.sub_name)
     order by w.key, n desc, 2",
    on: ctx.graph,
    with: [json_strings(list.map(awards, fn(r) { r.award_key }))],
    expecting: {
      use key <- decode.field(0, decode.string)
      use name <- decode.field(1, decode.string)
      decode.success(#(key, text.soften(name)))
    },
  )
  |> result.unwrap([])
  |> by_key
  |> dict.map_values(fn(_, names) { list.take(names, 3) })
}

/// Open notices that may follow on from each award, by award key, at most
/// three each, confirmed ones first.
fn follow_ons(
  ctx: Ctx,
  awards: List(Recompete),
) -> Dict(String, List(#(String, String, String))) {
  // Confirmed: the notice's own words cite the award's number.
  let numbers =
    awards
    |> list.filter(fn(r) { string.length(r.piid) >= 6 })
    |> list.map(fn(r) { #(string.uppercase(r.piid), r.award_key) })
  let confirmed = case numbers {
    [] -> []
    _ ->
      sqlight.query("with o as materialized (
           select c.id, c.title, upper(c.title || ' ' || c.description) as txt
           from contracts c where " <> store.open <> ")
         select j.value, o.id, o.title from o, json_each(?) j
         where instr(o.txt, j.value) > 0 order by o.id", on: ctx.app, with: [
        sqlight.text(ctx.today),
        json_strings(list.map(numbers, fn(n) { n.0 })),
      ], expecting: {
        use piid <- decode.field(0, decode.string)
        use id <- decode.field(1, decode.string)
        use title <- decode.field(2, decode.string)
        decode.success(#(piid, id, title))
      })
      |> result.unwrap([])
      |> list.flat_map(fn(row) {
        list.filter(numbers, fn(n) { n.0 == row.0 })
        |> list.map(fn(n) { #(n.1, #(row.1, row.2, "confirmed")) })
      })
  }
  // Likely: the same office is buying, and the notice reads like the award.
  let offices =
    list.filter_map(awards, fn(r) {
      option.to_result(r.office, Nil) |> result.map(string.uppercase)
    })
    |> list.unique
  let likely = case offices {
    [] -> []
    _ -> {
      let award_vectors =
        sqlight.query(
          "select text_id, vec from vectors
           where text_id in (select value from json_each(?))",
          on: ctx.graph,
          with: [
            json_strings(list.map(awards, fn(r) { int.to_string(r.text_id) })),
          ],
          expecting: {
            use id <- decode.field(0, decode.int)
            use vec <- decode.field(1, decode.bit_array)
            decode.success(#(id, vec))
          },
        )
        |> result.unwrap([])
        |> dict.from_list
      sqlight.query("select c.id, c.title, upper(c.office), v.vec
         from contracts c join vectors v
           on v.kind = 'contract' and v.id = c.id and v.recipe = ?
         where " <> store.open <> "
           and upper(c.office) in (select value from json_each(?))
         order by c.id", on: ctx.app, with: [
        sqlight.text(vectors.recipe),
        sqlight.text(ctx.today),
        json_strings(offices),
      ], expecting: {
        use id <- decode.field(0, decode.string)
        use title <- decode.field(1, decode.string)
        use office <- decode.field(2, decode.string)
        use vec <- decode.field(3, decode.bit_array)
        decode.success(#(id, title, office, vec))
      })
      |> result.unwrap([])
      |> list.flat_map(fn(notice) {
        let #(id, title, office, vec) = notice
        awards
        |> list.filter_map(fn(r) {
          case option.map(r.office, string.uppercase) == Some(office) {
            True ->
              dict.get(award_vectors, r.text_id)
              |> result.map(fn(v) { #(r.award_key, v) })
            False -> Error(Nil)
          }
        })
        |> dot_all(vec, _)
        |> list.filter(fn(hit) { hit.1 >=. breakin.very_close })
        |> list.map(fn(hit) { #(hit.0, #(id, title, "likely")) })
      })
    }
  }
  list.append(confirmed, likely)
  |> by_key
  |> dict.map_values(fn(_, notices) {
    notices
    |> list.fold([], fn(kept: List(#(String, String, String)), n) {
      case list.any(kept, fn(k) { k.0 == n.0 }) {
        True -> kept
        False -> [n, ..kept]
      }
    })
    |> list.reverse
    |> list.take(3)
  })
}

/// Values grouped under their key, each group in the order given.
fn by_key(rows: List(#(k, v))) -> Dict(k, List(v)) {
  list.fold(list.reverse(rows), dict.new(), fn(acc, row) {
    dict.upsert(acc, row.0, fn(have) { [row.1, ..option.unwrap(have, [])] })
  })
}

// --- offices that buy what I do -----------------------------------------------------

pub type Office {
  Office(
    code: String,
    name: String,
    agency: Option(String),
    /// Awards from this office whose work is close to the search.
    matches: Int,
    /// Of those that say: the share set aside, and the share won by a
    /// small business. 0 to 1.
    set_aside_share: Option(Float),
    small_share: Option(Float),
    median_offers: Option(Float),
    /// The share that were the winner's first award from this office, in
    /// the years the graph holds.
    newcomer_share: Option(Float),
    open_notices: Int,
  )
}

type Matched {
  Matched(
    office: String,
    set_aside: String,
    small: Option(Bool),
    offers: Option(Int),
    uei: String,
    start: String,
    sim: Float,
  )
}

pub fn offices(ctx: Ctx, meaning: Meaning, limit: Int) -> List(Office) {
  let near = search.near(ctx, meaning, Award, search.near_texts * 2)
  let matched =
    sqlight.query("with " <> near_cte <> "
       select a.office_code, a.set_aside, a.small, a.offers, a.recipient_uei,
         a.start_date, n.sim
       from near n join awards a on a.text_id = n.text_id
       where n.sim >= ?2 and a.office_code <> '' limit 50000", on: ctx.graph, with: [
      near_json(near),
      sqlight.float(breakin.close),
    ], expecting: {
      use office <- decode.field(0, decode.string)
      use set_aside <- decode.field(1, decode.string)
      use small <- decode.field(2, decode.optional(sqlight.decode_bool()))
      use offers <- decode.field(3, decode.optional(decode.int))
      use uei <- decode.field(4, decode.string)
      use start <- decode.field(5, decode.string)
      use sim <- decode.field(6, decode.float)
      decode.success(Matched(
        office:,
        set_aside:,
        small:,
        offers:,
        uei:,
        start:,
        sim:,
      ))
    })
    |> result.unwrap([])
  let top =
    matched
    |> list.group(fn(m) { m.office })
    |> dict.to_list
    |> list.map(fn(group) {
      #(group.0, group.1, float.sum(list.map(group.1, fn(m) { m.sim })))
    })
    |> list.sort(fn(a, b) {
      order.break_tie(float.compare(b.2, a.2), string.compare(a.0, b.0))
    })
    |> list.take(limit)
  let codes = list.map(top, fn(o) { o.0 })
  let named =
    sqlight.query(
      "select code, name, agency from offices
       where code in (select value from json_each(?))",
      on: ctx.graph,
      with: [json_strings(codes)],
      expecting: {
        use code <- decode.field(0, decode.string)
        use name <- decode.field(1, decode.string)
        use agency <- decode.field(2, decode.string)
        decode.success(#(code, #(name, agency)))
      },
    )
    |> result.unwrap([])
    |> dict.from_list
  let first = first_awards(ctx, list.flat_map(top, fn(o) { o.1 }))
  let open =
    sqlight.query("select upper(c.office), count(*) from contracts c
       where " <> store.open <> " group by 1", on: ctx.app, with: [
      sqlight.text(ctx.today),
    ], expecting: {
      use office <- decode.field(0, decode.string)
      use n <- decode.field(1, decode.int)
      decode.success(#(office, n))
    })
    |> result.unwrap([])
    |> dict.from_list
  list.map(top, fn(o) {
    let #(code, awards, _) = o
    let #(name, agency) = dict.get(named, code) |> result.unwrap(#(code, ""))
    Office(
      code:,
      name: text.soften(name),
      agency: filled(agency),
      matches: list.length(awards),
      set_aside_share: share(awards, fn(m) {
        case m.set_aside {
          "" -> None
          "NONE" -> Some(False)
          _ -> Some(True)
        }
      }),
      small_share: share(awards, fn(m) { m.small }),
      median_offers: median(
        list.filter_map(awards, fn(m) { option.to_result(m.offers, Nil) }),
      ),
      newcomer_share: share(awards, fn(m) {
        case m.uei, m.start {
          "", _ | _, "" -> None
          uei, start ->
            dict.get(first, #(code, uei))
            |> option.from_result
            |> option.map(fn(earliest) { earliest == start })
        }
      }),
      open_notices: dict.get(open, string.uppercase(name)) |> result.unwrap(0),
    )
  })
}

/// When each company's first award from each office started, for the
/// office and company of every matched award.
fn first_awards(
  ctx: Ctx,
  matched: List(Matched),
) -> Dict(#(String, String), String) {
  let pairs =
    matched
    |> list.filter(fn(m) { m.uei != "" })
    |> list.map(fn(m) { #(m.office, m.uei) })
    |> list.unique
    |> list.take(4000)
  sqlight.query(
    "select json_extract(j.value, '$[0]'), json_extract(j.value, '$[1]'),
       (select min(b.start_date) from awards b
        where b.recipient_uei = json_extract(j.value, '$[1]')
          and b.office_code = json_extract(j.value, '$[0]')
          and b.start_date <> '')
     from json_each(?) j",
    on: ctx.graph,
    with: [search.json_pairs(pairs)],
    expecting: {
      use office <- decode.field(0, decode.string)
      use uei <- decode.field(1, decode.string)
      use start <- decode.field(2, decode.optional(decode.string))
      decode.success(#(#(office, uei), option.unwrap(start, "")))
    },
  )
  |> result.unwrap([])
  |> dict.from_list
}

/// The share of rows that say yes, among those that say anything.
fn share(rows: List(a), says: fn(a) -> Option(Bool)) -> Option(Float) {
  case list.filter_map(rows, fn(row) { option.to_result(says(row), Nil) }) {
    [] -> None
    known ->
      Some(
        int.to_float(list.count(known, fn(yes) { yes }))
        /. int.to_float(list.length(known)),
      )
  }
}

fn median(values: List(Int)) -> Option(Float) {
  let sorted = list.sort(values, int.compare)
  let n = list.length(sorted)
  case n, list.drop(sorted, { n - 1 } / 2) {
    0, _ -> None
    _, [a, b, ..] if n % 2 == 0 -> Some(int.to_float(a + b) /. 2.0)
    _, [a, ..] -> Some(int.to_float(a))
    _, [] -> None
  }
}

// --- mentors backing firms like mine ------------------------------------------------

pub type Protege {
  Protege(name: String, uei: String, naics: Option(String))
}

pub type Mentor {
  Mentor(company: Company, proteges: List(Protege))
}

/// SBA-approved mentors whose own awards are close to the search, with
/// their current protégés.
pub fn mentors(ctx: Ctx, meaning: Meaning, limit: Int) -> List(Mentor) {
  let hits = search.closest(ctx, meaning, Award, 400)
  let proteges =
    sqlight.query(
      "select mentor_uei, protege, protege_uei, naics, certs
       from mentor_agreements
       where mentor_uei in (select value from json_each(?))
       order by mentor_uei, approved desc, protege",
      on: ctx.graph,
      with: [ueis(hits)],
      expecting: {
        use mentor <- decode.field(0, decode.string)
        use name <- decode.field(1, decode.string)
        use uei <- decode.field(2, decode.string)
        use naics <- decode.field(3, decode.string)
        use certs <- decode.field(4, decode.string)
        decode.success(#(
          mentor,
          #(Protege(name: text.soften(name), uei:, naics: filled(naics)), certs),
        ))
      },
    )
    |> result.unwrap([])
    |> by_key
  hits
  |> list.filter_map(fn(c) {
    use mine <- result.map(dict.get(proteges, c.uei))
    let certs =
      list.map(mine, fn(p) { p.1 })
      |> list.filter(fn(c) { c != "" })
      |> list.unique
    Mentor(
      company: Company(
        ..c,
        reasons: option.values([
          Some(
            "SBA-approved mentor to "
            <> count(list.length(mine), "protégé", "protégés"),
          ),
          case certs {
            [] -> None
            _ -> Some("Protégés' certifications: " <> string.join(certs, ", "))
          },
        ]),
      ),
      proteges: list.map(mine, fn(p) { p.0 }),
    )
  })
  |> list.take(limit)
}

// --- which NAICS fits me --------------------------------------------------------------

pub type Industry {
  Industry(code: String, title: String, close_notices: Int, close_awards: Int)
}

/// Which industry codes fit some words, each with what backs it.
///
/// First the codes the finder takes the words to mean (the Census index
/// and what agencies file open work under, `finder.industries_of`) that
/// something backs: an open notice close in meaning is filed under them,
/// or three different award descriptions are. Then codes two or more of the closest open notices share.
///
/// Awards alone name an industry only when none of that does: one stock
/// phrase ("office furniture") is filed on hundreds of awards, so they are
/// counted by how many different descriptions use a code, not how many
/// awards. And the index alone is the weakest evidence (one word, "yard",
/// names "boat yards"): its codes are given unbacked only when there is
/// nothing else at all.
pub fn industries(ctx: Ctx, meaning: Meaning) -> List(Industry) {
  let tally = fn(codes: List(String)) {
    list.group(codes, fn(code) { code })
    |> dict.map_values(fn(_, same) { list.length(same) })
  }
  let most_first = fn(counts: Dict(String, Int), at_least: Int) {
    dict.to_list(counts)
    |> list.filter(fn(row) { row.1 >= at_least })
    |> list.sort(fn(a, b) {
      order.break_tie(int.compare(b.1, a.1), string.compare(a.0, b.0))
    })
    |> list.map(fn(row) { row.0 })
  }
  let notices =
    vectors.nearest_blobs(
      meaning.vector,
      store.open_vectors(ctx.app, ctx.today),
      30,
    )
    |> list.filter(fn(row) { row.1 >=. breakin.close })
    |> list.map(fn(row) { row.0.1 })
    |> list.filter(fn(code) { code != "" })
    |> tally
  let close_awards =
    sqlight.query("with " <> near_cte <> "
       select a.naics, a.text_id from near n
       join awards a on a.text_id = n.text_id
       where n.sim >= ?2 and a.naics <> '' limit 20000", on: ctx.graph, with: [
      near_json(search.near(ctx, meaning, Award, 300)),
      sqlight.float(breakin.close),
    ], expecting: {
      use code <- decode.field(0, decode.string)
      use text <- decode.field(1, decode.int)
      decode.success(#(code, text))
    })
    |> result.unwrap([])
  let awards = tally(list.map(close_awards, fn(row) { row.0 }))
  // How many different descriptions, not how many awards.
  let described = tally(list.map(list.unique(close_awards), fn(row) { row.0 }))
  let backed =
    list.filter(meaning.industries, fn(code) {
      // One award is not backing: some award is filed under every code.
      dict.has_key(notices, code)
      || { dict.get(described, code) |> result.unwrap(0) } >= 3
    })
  let shared = most_first(notices, 2)
  let chosen = case backed, shared {
    [], [] ->
      case most_first(described, 3) |> list.take(3) {
        [] -> meaning.industries
        codes -> codes
      }
    [], _ -> list.append(shared, most_first(described, 3) |> list.take(2))
    _, _ -> list.append(backed, shared)
  }
  let chosen = list.unique(chosen)
  chosen
  |> list.take(6)
  |> list.map(fn(code) {
    Industry(
      code:,
      title: naics.title(ctx.app, code) |> result.unwrap(code),
      close_notices: dict.get(notices, code) |> result.unwrap(0),
      close_awards: dict.get(awards, code) |> result.unwrap(0),
    )
  })
}

// --- a company's own page -----------------------------------------------------------

/// One relationship of a company: it subbed work to another (`subbed-to`),
/// mentors another (`mentor-of`), owns another (`parent-of`), or an office
/// bought from it (`bought-by`). `direction` is `out` when the company is
/// the one doing it.
pub type Edge {
  Edge(
    kind: String,
    direction: String,
    /// `company` or `office`.
    other_kind: String,
    /// A UEI, or an office code.
    other: String,
    other_name: String,
    count: Int,
    last: Option(String),
  )
}

pub type Profile {
  Profile(
    uei: String,
    name: String,
    small: Option(Bool),
    parent: Option(String),
    /// How many prime contracts it won, subawards it gave and subawards it
    /// got, in the years the graph holds.
    awards_won: Int,
    subs_given: Int,
    subs_got: Int,
    edges: List(Edge),
    /// Its newest prime contracts.
    awards: List(Evidence),
    /// Open notices closest to its work: id, title, closeness.
    open_notices: List(#(String, String, Float)),
    similar: List(Company),
  )
}

/// How many of each kind of relationship a page lists.
const edges_each = 25

pub fn profile(ctx: Ctx, uei: String) -> Option(Profile) {
  let uei = string.uppercase(string.trim(uei))
  let found =
    sqlight.query(
      "select name, small, parent_uei, parent_name, awards, subs_out, subs_in
       from companies where uei = ?",
      on: ctx.graph,
      with: [sqlight.text(uei)],
      expecting: {
        use name <- decode.field(0, decode.string)
        use small <- decode.field(1, decode.optional(sqlight.decode_bool()))
        use parent_uei <- decode.field(2, decode.string)
        use parent_name <- decode.field(3, decode.string)
        use awards <- decode.field(4, decode.int)
        use subs_out <- decode.field(5, decode.int)
        use subs_in <- decode.field(6, decode.int)
        decode.success(#(
          name,
          small,
          parent_uei,
          parent_name,
          awards,
          subs_out,
          subs_in,
        ))
      },
    )
    |> result.unwrap([])
  case found {
    [] -> None
    [#(name, small, parent_uei, parent_name, awards, subs_out, subs_in), ..] -> {
      let owned_by = case parent_uei != "" && parent_uei != uei {
        True -> [
          Edge(
            kind: "parent-of",
            direction: "in",
            other_kind: "company",
            other: parent_uei,
            other_name: text.soften(parent_name),
            count: 1,
            last: None,
          ),
        ]
        False -> []
      }
      let pieces = pieces_of(ctx, uei)
      let centre = centre(pieces)
      Some(
        Profile(
          uei:,
          name: text.soften(name),
          small:,
          parent: case owned_by {
            [edge, ..] -> filled(edge.other_name)
            [] -> None
          },
          awards_won: awards,
          subs_given: subs_out,
          subs_got: subs_in,
          edges: list.flatten([
            edges(
              ctx,
              uei,
              "bought-by",
              "in",
              "office",
              "select a.office_code, coalesce(o.name, a.office_code), count(*),
               max(a.last_action_date)
             from awards a left join offices o on o.code = a.office_code
             where a.recipient_uei = ?1 and a.office_code <> ''
             group by a.office_code order by 3 desc, 1 limit ?2",
            ),
            edges(
              ctx,
              uei,
              "subbed-to",
              "out",
              "company",
              "select s.sub_uei, coalesce(c.name, max(s.sub_name), s.sub_uei),
               count(*), max(s.action_date)
             from sub_awards w join sub_edges s on s.award = w.id
             left join companies c on c.uei = s.sub_uei
             where w.prime_uei = ?1 and s.sub_uei <> ''
             group by s.sub_uei order by 3 desc, 1 limit ?2",
            ),
            edges(
              ctx,
              uei,
              "subbed-to",
              "in",
              "company",
              "select w.prime_uei, coalesce(c.name, w.prime_uei), count(*),
               max(s.action_date)
             from sub_edges s join sub_awards w on w.id = s.award
             left join companies c on c.uei = w.prime_uei
             where s.sub_uei = ?1 and w.prime_uei <> ''
             group by w.prime_uei order by 3 desc, 1 limit ?2",
            ),
            edges(
              ctx,
              uei,
              "mentor-of",
              "out",
              "company",
              "select m.protege_uei, coalesce(c.name, m.protege), 1, m.approved
             from mentor_agreements m
             left join companies c on c.uei = m.protege_uei
             where m.mentor_uei = ?1 order by m.approved desc, 2 limit ?2",
            ),
            edges(
              ctx,
              uei,
              "mentor-of",
              "in",
              "company",
              "select m.mentor_uei, coalesce(c.name, m.mentor), 1, m.approved
             from mentor_agreements m
             left join companies c on c.uei = m.mentor_uei
             where m.protege_uei = ?1 order by m.approved desc, 2 limit ?2",
            ),
            edges(
              ctx,
              uei,
              "parent-of",
              "out",
              "company",
              "select uei, name, 1, '' from companies
             where parent_uei = ?1 and parent_uei <> '' and uei <> ?1
             order by awards + subs_out + subs_in desc, 1 limit ?2",
            ),
            owned_by,
          ]),
          awards: newest_awards(ctx, uei),
          open_notices: case centre {
            Error(Nil) -> []
            Ok(vector) -> close_notices(ctx, vector, pieces)
          },
          similar: case centre {
            Error(Nil) -> []
            Ok(vector) ->
              search.closest(
                ctx,
                search.Meaning(
                  vector: vectors.from_blob(vector),
                  terms: [],
                  industries: industries_of(ctx, uei),
                ),
                Award,
                9,
              )
              |> list.filter(fn(c) { c.uei != uei })
              |> list.take(8)
          },
        ),
      )
    }
  }
}

fn edges(
  ctx: Ctx,
  uei: String,
  kind: String,
  direction: String,
  other_kind: String,
  sql: String,
) -> List(Edge) {
  sqlight.query(
    sql,
    on: ctx.graph,
    with: [sqlight.text(uei), sqlight.int(edges_each)],
    expecting: {
      use other <- decode.field(0, decode.string)
      use name <- decode.field(1, decode.string)
      use count <- decode.field(2, decode.int)
      use last <- decode.field(3, decode.string)
      decode.success(Edge(
        kind:,
        direction:,
        other_kind:,
        other:,
        other_name: text.soften(name),
        count:,
        last: filled(last),
      ))
    },
  )
  |> result.unwrap([])
}

fn newest_awards(ctx: Ctx, uei: String) -> List(Evidence) {
  sqlight.query(
    // One line a description: a firm with ten task orders under one
    // contract has one thing to say about them. The date is the newest
    // action on any of them, which is also the order.
    "select a.key, coalesce(x.text, a.piid) as what,
       max(a.last_action_date) as last, coalesce(o.name, '')
     from awards a left join texts x on x.id = a.text_id
     left join offices o on o.code = a.office_code
     where a.recipient_uei = ?
     group by what order by last desc, a.key limit 10",
    on: ctx.graph,
    with: [sqlight.text(uei)],
    expecting: {
      use ref <- decode.field(0, decode.string)
      use text <- decode.field(1, decode.string)
      use date <- decode.field(2, decode.string)
      use office <- decode.field(3, decode.string)
      decode.success(Evidence(
        ref:,
        text:,
        date: filled(date),
        office: filled(office) |> option.map(text.soften),
        closeness: 1.0,
      ))
    },
  )
  |> result.unwrap([])
}

/// The middle of a company's work: the mean of the vectors of what it won
/// and what it was hired for, newest first, at most 500 of them.
fn pieces_of(ctx: Ctx, uei: String) -> List(BitArray) {
  sqlight.query(
    "select v.vec from vectors v where v.text_id in (
       select text_id from (select text_id from awards
         where recipient_uei = ?1 and text_id is not null
         order by last_action_date desc limit 300)
       union
       select text_id from (select text_id from sub_edges
         where sub_uei = ?1 and text_id is not null
         order by action_date desc limit 200))",
    on: ctx.graph,
    with: [sqlight.text(uei)],
    expecting: decode.at([0], decode.bit_array),
  )
  |> result.unwrap([])
}

/// The industries most of a company's prime contracts are filed under.
fn industries_of(ctx: Ctx, uei: String) -> List(String) {
  sqlight.query(
    "select naics from awards where recipient_uei = ? and naics <> ''
     group by naics order by count(*) desc, naics limit 3",
    on: ctx.graph,
    with: [sqlight.text(uei)],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

/// Open notices that read like the company's own work. The middle of its
/// work only picks which notices to look at: the middle of a varied record
/// is a little like everything, and put a physicians contract on a
/// janitor's page. Each notice looked at is then scored against the pieces
/// themselves, by the mean of its three closest, as a company is in a search.
fn close_notices(
  ctx: Ctx,
  centre: BitArray,
  pieces: List(BitArray),
) -> List(#(String, String, Float)) {
  let open = store.open_vectors(ctx.app, ctx.today)
  let shortlist =
    vectors.nearest_blobs(vectors.from_blob(centre), open, 40)
    |> list.map(fn(row) { row.0 })
  let pieces = list.map(pieces, fn(piece) { #(Nil, piece) })
  let near =
    list.filter(open, fn(row) { list.contains(shortlist, row.0) })
    |> list.map(fn(row) {
      let closest =
        dot_all(row.1, pieces)
        |> list.map(fn(hit) { hit.1 })
        |> list.sort(fn(a, b) { float.compare(b, a) })
        |> list.take(3)
      #(
        row.0,
        float.sum(closest) /. int.to_float(int.max(list.length(closest), 1)),
      )
    })
    |> list.filter(fn(row) { row.1 >=. breakin.very_close })
    |> list.sort(vectors.by_score_desc)
    |> list.take(8)
  let titles =
    store.notices(ctx.app, list.map(near, fn(row) { row.0.0 }))
    |> list.map(fn(n) { #(n.contract.id, n.contract.title) })
  list.filter_map(near, fn(row) {
    let id = row.0.0
    use title <- result.map(list.key_find(titles, id))
    #(id, title, row.1)
  })
}

pub fn percent(share: Float) -> String {
  int.to_string(float.round(share *. 100.0)) <> "%"
}
