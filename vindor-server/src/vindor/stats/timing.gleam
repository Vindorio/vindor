//// `make stats-timing`: ask a model when in a highway job each pay item's
//// work is mostly done (early, late, throughout, or unclear), and keep its
//// answer.
////
//// The answer is a label, never a number. Code sums each bid's dollars on
//// the items labelled early and compares the low bid with the other bids
//// and with the engineer's estimate; the unbalanced bidding page shows that
//// as a model reading, with the question printed beside it. Each item is
//// asked twice, the second time with the options in reverse order, and an
//// answer is used only when both agree with confidence 0.7 or more.
////
//// The questions can go to two places only, the same two as
//// `make stats-suggest`. With `VINDOR_JEV_ENDPOINT` unset they go to
//// TypeSafe's Jev, with the key in `TYPESAFE_API_KEY`; with the endpoint set
//// to an address on this computer they go to that model and nothing leaves.
//// Any other endpoint is refused. The one thing sent is the item's
//// description and its unit of payment: public text from TxDOT's bid tabs.
////
//// `make stats-timing` is a dry run: it says how many items would be asked
//// and what that would cost, and asks nothing. `make stats-timing-go` asks,
//// and refuses above `VINDOR_TIMING_MAX_USD` (0.25 unless set).

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/config
import vindor/db
import vindor/matching/jev
import vindor/matching/leads
import vindor/stats/store.{type ItemTiming, ItemTiming}
import vindor/stats/suggest
import vindor/stats/txdot
import vindor_core/clock

/// The question, as the model is asked it.
pub const instructions = "This is one pay item from a Texas Department of Transportation highway construction bid, with its unit of payment. When in the job is this item's work mostly done?"

/// The answers the model picks from, each with what it means.
pub fn options() -> List(#(String, String)) {
  [
    #(
      "early",
      "At the start of the job, before most other work. Examples: mobilization; clearing and grubbing.",
    ),
    #(
      "late",
      "At the end of the job, after most other work. Examples: pavement markings (striping); seeding and final signs.",
    ),
    #(
      "throughout",
      "During the main body of the job, or spread across it. Examples: concrete paving; barricades and traffic handling paid by the month.",
    ),
    #(
      "unclear",
      "The description does not say enough to tell. Examples: a lump-sum item named only by a code; MISC WORK.",
    ),
  ]
}

/// Both questions of one request: the options as listed, then reversed. An
/// answer that changes with the order is not used.
pub fn questions() -> List(#(String, jev.Question)) {
  [
    #("when", jev.Choice(instructions, options())),
    #("when_reversed", jev.Choice(instructions, list.reverse(options()))),
  ]
}

/// What the model is shown: the item's description and unit, nothing else.
pub fn state(description: String, unit: String) -> Json {
  json.object([
    #("item", json.string(description)),
    #("unit", json.string(unit)),
  ])
}

// --- which items --------------------------------------------------------------

/// One pay item, by its description and unit, with the dollars every bid put
/// on it.
pub type Item {
  Item(description: String, unit: String, dollars: Float)
}

/// The items worth asking about: the largest by bid dollars first, the
/// fewest whose dollars together reach `share` of all the priced dollars.
/// Items paid by the day price time, not work, and are left out.
pub fn items(conn: Connection, share: Float) -> List(Item) {
  covering(priced(conn), share)
}

/// Every priced item, the largest by bid dollars first.
fn priced(conn: Connection) -> List(Item) {
  sqlight.query(
    "select l.description, l.unit, sum(i.quantity * i.price) as dollars
     from txdot_item i
     join txdot_line l using (ccsj, let_date, seq)
     where l.unit != '$/D' and i.quantity > 0 and i.price > 0
     group by l.description, l.unit
     order by dollars desc, l.description, l.unit",
    on: conn,
    with: [],
    expecting: {
      use description <- decode.field(0, decode.string)
      use unit <- decode.field(1, decode.string)
      use dollars <- decode.field(2, txdot.real())
      decode.success(Item(description:, unit:, dollars:))
    },
  )
  |> result.unwrap([])
}

fn covering(all: List(Item), share: Float) -> List(Item) {
  case share >=. 1.0 {
    True -> all
    False -> {
      let wanted = share *. dollars(all)
      list.fold_until(all, #([], 0.0), fn(acc, item) {
        let #(kept, sum) = acc
        case sum >=. wanted {
          True -> list.Stop(acc)
          False -> list.Continue(#([item, ..kept], sum +. item.dollars))
        }
      })
      |> fn(acc) { list.reverse(acc.0) }
    }
  }
}

fn dollars(items: List(Item)) -> Float {
  list.fold(items, 0.0, fn(sum, item) { sum +. item.dollars })
}

/// All the priced dollars, items paid by the day left out.
pub fn total_dollars(conn: Connection) -> Float {
  sqlight.query(
    "select coalesce(sum(i.quantity * i.price), 0.0)
     from txdot_item i
     join txdot_line l using (ccsj, let_date, seq)
     where l.unit != '$/D' and i.quantity > 0 and i.price > 0",
    on: conn,
    with: [],
    expecting: decode.at([0], txdot.real()),
  )
  |> result.unwrap([])
  |> list.first
  |> result.unwrap(0.0)
}

// --- which answers are used ---------------------------------------------------

/// The least confidence an answer needs, on both orders, to be used.
pub const cutoff = 0.7

/// Why a stored answer is not used.
pub type Dropped {
  /// The model was less sure than the cutoff on one order or both.
  Unsure
  /// The answer changed when the options were reversed.
  Flipped
}

/// The label used for an item, or why there is none. A changed answer is
/// dropped whatever the confidence.
pub fn label(t: ItemTiming) -> Result(String, Dropped) {
  case t.label == t.reversed_label {
    False -> Error(Flipped)
    True ->
      case t.confidence <. cutoff || t.reversed_confidence <. cutoff {
        True -> Error(Unsure)
        False -> Ok(t.label)
      }
  }
}

/// The per-item schema any view uses: never the raw row. `label` is always
/// one of the four options; `used` says whether it may enter a share.
pub type ItemReading {
  ItemReading(label: String, confidence: Float, used: Bool, reason: String)
}

/// One item's reading, computed from its row and never stored.
pub fn reading(t: ItemTiming) -> ItemReading {
  let resolved = case label(t) {
    Ok(l) -> l
    Error(_) -> "unclear"
  }
  ItemReading(
    label: resolved,
    confidence: float.min(t.confidence, t.reversed_confidence),
    used: label(t) == Ok(resolved) && resolved != "unclear",
    reason: reason(t),
  )
}

fn reason(t: ItemTiming) -> String {
  let c1 = percent(t.confidence)
  let c2 = percent(t.reversed_confidence)
  case t.label == t.reversed_label {
    False ->
      "Changed when the options were reversed: "
      <> t.label
      <> " "
      <> c1
      <> ", then "
      <> t.reversed_label
      <> " "
      <> c2
      <> "."
    True ->
      case t.confidence <. cutoff || t.reversed_confidence <. cutoff {
        True ->
          "Under the 0.7 cutoff: "
          <> t.label
          <> " "
          <> c1
          <> ", reversed "
          <> c2
          <> "."
        False ->
          case t.label {
            "unclear" ->
              "The model read the description as too thin to tell ("
              <> c1
              <> ", "
              <> c2
              <> ")."
            _ ->
              string.capitalise(t.label)
              <> " both ways ("
              <> c1
              <> ", "
              <> c2
              <> ")."
          }
      }
  }
}

/// The text any view shows for one item: never early, late or throughout
/// for an item that is not used, so no view writes its own wording.
pub fn shown(r: ItemReading) -> String {
  case r.used {
    True -> string.capitalise(r.label)
    False -> "unclear / needs a person — " <> r.reason
  }
}

/// How often a person agreed with the label used: #(agree, checked), over
/// the checked items that have a used label (early, late or throughout;
/// never a confident `unclear`).
pub fn agreement(
  timings: List(ItemTiming),
  checks: List(#(String, String, String)),
) -> #(Int, Int) {
  let used =
    list.filter_map(timings, fn(t) {
      let r = reading(t)
      case r.used {
        True -> Ok(#(#(t.description, t.unit), r.label))
        False -> Error(Nil)
      }
    })
    |> dict.from_list
  list.fold(checks, #(0, 0), fn(acc, check) {
    let #(description, unit, answer) = check
    case dict.get(used, #(description, unit)) {
      Ok(l) if l == answer -> #(acc.0 + 1, acc.1 + 1)
      Ok(_) -> #(acc.0, acc.1 + 1)
      Error(Nil) -> acc
    }
  })
}

/// Agreement broken out by the label used, in the order the question lists
/// them (`unclear` is never used, so it is left out).
pub fn agreement_by_label(
  timings: List(ItemTiming),
  checks: List(#(String, String, String)),
) -> List(#(String, Int, Int)) {
  ["early", "late", "throughout"]
  |> list.map(fn(l) {
    let only = list.filter(timings, fn(t) { reading(t).label == l })
    let #(agree, checked) = agreement(only, checks)
    #(l, agree, checked)
  })
}

/// How many hand-checked items a reading needs before its figures show
/// (section 4 of the spec). Below this, the reading still prints its
/// question and checks, but says how many of this many have been checked.
pub const check_floor = 30

// --- each bid's early-work share ------------------------------------------------

/// The items whose label is used in a share, with that label: `label` in
/// SQL, with the cutoff as `?1`. Unclear items price nothing either way.
const used_labels = "(select description, unit, label as used from item_timing
  where label = reversed_label
    and confidence >= ?1 and reversed_confidence >= ?1
    and label in ('early', 'late', 'throughout'))"

/// The priced dollars on items with a label used in the shares.
pub fn labelled_dollars(conn: Connection) -> Float {
  sqlight.query("select coalesce(sum(i.quantity * i.price), 0.0)
     from txdot_item i
     join txdot_line l using (ccsj, let_date, seq)
     join " <> used_labels <> " u
       on u.description = l.description and u.unit = l.unit
     where l.unit != '$/D' and i.quantity > 0 and i.price > 0", on: conn, with: [
    sqlight.float(cutoff),
  ], expecting: decode.at([0], txdot.real()))
  |> result.unwrap([])
  |> list.first
  |> result.unwrap(0.0)
}

/// One letting's early-work shares: the dollars on items labelled early
/// over the dollars on items labelled early, late or throughout.
pub type Shares {
  Shares(
    ccsj: String,
    let_date: String,
    /// The same ratio with the engineer's unit estimate times the low bid's
    /// quantity, when the estimate puts dollars on labelled items.
    estimate: Result(Float, Nil),
    low: Float,
    others: List(Float),
  )
}

/// Every letting whose low bid puts dollars on labelled items. The labels
/// are those `label` uses: the same answer on both orders, both at the
/// cutoff or above.
pub fn shares(conn: Connection) -> List(Shares) {
  sqlight.query("select i.ccsj, i.let_date, i.rank,
            sum(case when u.used = 'early' then i.quantity * i.price else 0.0 end),
            sum(i.quantity * i.price),
            sum(case when u.used = 'early' then i.quantity * l.est_price else 0.0 end),
            sum(i.quantity * l.est_price),
            (select x.rank from txdot_bid x
             where x.ccsj = i.ccsj and x.let_date = i.let_date
             order by x.total, x.rank limit 1)
     from txdot_item i
     join txdot_line l using (ccsj, let_date, seq)
     join " <> used_labels <> " u
       on u.description = l.description and u.unit = l.unit
     join txdot_bid b on b.ccsj = i.ccsj and b.let_date = i.let_date
       and b.rank = i.rank
     where l.unit != '$/D' and i.quantity > 0 and i.price > 0
     group by i.ccsj, i.let_date, i.rank
     order by i.ccsj, i.let_date, b.total, i.rank", on: conn, with: [
    sqlight.float(cutoff),
  ], expecting: {
    use ccsj <- decode.field(0, decode.string)
    use let_date <- decode.field(1, decode.string)
    use rank <- decode.field(2, decode.int)
    use early <- decode.field(3, txdot.real())
    use labelled <- decode.field(4, txdot.real())
    use early_estimate <- decode.field(5, txdot.real())
    use labelled_estimate <- decode.field(6, txdot.real())
    use low_rank <- decode.field(7, decode.int)
    decode.success(#(
      #(ccsj, let_date),
      rank,
      #(early, labelled),
      #(early_estimate, labelled_estimate),
      low_rank,
    ))
  })
  |> result.unwrap([])
  |> list.chunk(fn(row) { row.0 })
  |> list.filter_map(fn(rows) {
    use first <- result.try(list.first(rows))
    let #(#(ccsj, let_date), _, _, _, low_rank) = first
    let #(low, rest) = list.partition(rows, fn(row) { row.1 == low_rank })
    use low <- result.try(list.first(low))
    use low_share <- result.try(ratio(low.2))
    Ok(Shares(
      ccsj:,
      let_date:,
      estimate: ratio(low.3),
      low: low_share,
      others: list.filter_map(rest, fn(row) { ratio(row.2) }),
    ))
  })
}

fn ratio(pair: #(Float, Float)) -> Result(Float, Nil) {
  case pair.1 >. 0.0 {
    True -> Ok(pair.0 /. pair.1)
    False -> Error(Nil)
  }
}

// --- asking -------------------------------------------------------------------

/// The model's two answers about one item: #(choice, confidence) as listed
/// and reversed, and the model's name.
pub type Asked {
  Asked(forward: #(String, Float), reversed: #(String, Float), model: String)
}

/// Ask about every item and store each answer. Returns how many items got
/// one. It stops at the first failure and stores nothing for that item: a
/// failed call, a choice that is not an option, or a confidence outside 0
/// to 1 is not an answer.
pub fn run(
  conn: Connection,
  items: List(Item),
  ask: fn(Item) -> Result(Asked, String),
  at: String,
) -> Result(Int, String) {
  let names = list.map(options(), fn(o) { o.0 })
  let valid = fn(answer: #(String, Float)) {
    case list.contains(names, answer.0) {
      False ->
        Error("the model chose " <> answer.0 <> ", which is not an option")
      True ->
        case answer.1 >=. 0.0 && answer.1 <=. 1.0 {
          True -> Ok(Nil)
          False -> Error("the model gave a confidence outside 0 to 1")
        }
    }
  }
  list.try_fold(items, 0, fn(done, item) {
    use asked <- result.try(ask(item))
    use Nil <- result.try(valid(asked.forward))
    use Nil <- result.try(valid(asked.reversed))
    store.set_timing(
      conn,
      ItemTiming(
        description: item.description,
        unit: item.unit,
        label: asked.forward.0,
        confidence: asked.forward.1,
        reversed_label: asked.reversed.0,
        reversed_confidence: asked.reversed.1,
        model: asked.model,
        at:,
      ),
    )
    Ok(done + 1)
  })
}

// --- the command ----------------------------------------------------------------

pub fn main() -> Nil {
  let env = fn(name, default) {
    config.get(name) |> result.map(string.trim) |> result.unwrap(default)
  }
  case suggest.target(env("VINDOR_JEV_ENDPOINT", ""), jev.env_key()) {
    suggest.Refused(url) -> {
      io.println_error(
        "VINDOR_JEV_ENDPOINT is "
        <> url
        <> ", which is not on this computer. Item timing is asked only of TypeSafe's Jev (leave the endpoint unset) or of a model on this computer; nothing was asked.",
      )
      halt(1)
    }
    target -> {
      let share =
        env("VINDOR_TIMING_SHARE", "0.9") |> float.parse |> result.unwrap(0.9)
      let max_usd =
        env("VINDOR_TIMING_MAX_USD", "0.25")
        |> float.parse
        |> result.unwrap(0.25)
      let go = env("VINDOR_TIMING_GO", "") == "1"
      let assert Ok(app) = db.open(env("VINDOR_DB", "vindor.db"))
      let assert Ok(Nil) = db.migrate(app)
      let outcome =
        store.with(fn(conn) { command(conn, app, target, share, max_usd, go) })
      case outcome {
        Ok(Ok(Nil)) -> Nil
        Ok(Error(message)) | Error(message) -> {
          io.println_error("  failed: " <> message)
          halt(1)
        }
      }
    }
  }
}

/// What a dry run reports: nothing is sent to compute this.
pub type Plan {
  Plan(
    items: Int,
    covering: Float,
    answered_before: Int,
    tokens: Int,
    cost: Float,
  )
}

/// The dry run, as a value: how many items would be asked, how much of the
/// bid dollars they cover, how many were answered before (free), and the
/// estimated cost of the rest. Touches only the local cache (`app`), never
/// the network.
pub fn plan(app: Connection, all: List(Item), share: Float) -> Plan {
  let chosen = covering(all, share)
  let total = dollars(all)
  let answered_before =
    list.count(chosen, fn(item) {
      jev.answered_before(app, state(item.description, item.unit), questions())
    })
  let tokens =
    list.filter(chosen, fn(item) {
      !jev.answered_before(app, state(item.description, item.unit), questions())
    })
    |> list.fold(0, fn(sum, item) {
      sum + jev.estimate_tokens(state(item.description, item.unit), questions())
    })
  Plan(
    items: list.length(chosen),
    covering: case total >. 0.0 {
      True -> dollars(chosen) /. total
      False -> 0.0
    },
    answered_before:,
    tokens:,
    cost: leads.usd(tokens),
  )
}

/// `plan` printed as a sentence, as `make stats-timing` shows it. A model
/// on this computer is never billed, whatever `target` says.
pub fn describe_plan(p: Plan, target: suggest.Target) -> String {
  "Item timing: "
  <> int.to_string(p.items)
  <> " items covering "
  <> percent(p.covering)
  <> " of the bid dollars (items paid by the day left out). "
  <> int.to_string(p.answered_before)
  <> " were answered before and cost nothing. The rest is about "
  <> int.to_string(p.tokens)
  <> " input tokens, about "
  <> leads.dollars(p.cost)
  <> case target {
    suggest.Local(_) -> " if billed; a model on this computer is not."
    _ -> "."
  }
}

fn command(
  conn: Connection,
  app: Connection,
  target: suggest.Target,
  share: Float,
  max_usd: Float,
  go: Bool,
) -> Result(Nil, String) {
  let all = priced(conn)
  let chosen = covering(all, share)
  let planned = plan(app, all, share)
  let cost = planned.cost
  io.println(describe_plan(planned, target))
  case go, target {
    False, _ -> {
      io.println("Nothing was asked. `make stats-timing-go` asks.")
      Ok(Nil)
    }
    True, suggest.NoKey -> {
      io.println(
        "TYPESAFE_API_KEY is not set, and VINDOR_JEV_ENDPOINT names no model on this computer, so there is no model to ask. Nothing was asked.",
      )
      Ok(Nil)
    }
    True, suggest.Hosted(_) if cost >. max_usd -> {
      io.println(
        "That is more than the limit of "
        <> leads.dollars(max_usd)
        <> " (VINDOR_TIMING_MAX_USD). Nothing was asked. Lower VINDOR_TIMING_SHARE or raise the limit.",
      )
      Ok(Nil)
    }
    True, _ -> {
      let key = case target {
        suggest.Hosted(key) -> key
        // A local model needs no key, and the TypeSafe key is never sent to
        // another server.
        _ -> "local"
      }
      use done <- result.try(run(conn, chosen, ask_with(app, key), clock.now()))
      io.println(
        "  "
        <> int.to_string(done)
        <> " items labelled. They show as a model reading on /stats/unbalanced-bidding; no number on the page comes from the model.",
      )
      Ok(Nil)
    }
  }
}

fn ask_with(app: Connection, key: String) -> fn(Item) -> Result(Asked, String) {
  fn(item: Item) {
    jev.ask(
      app,
      key,
      "Timing: " <> item.description,
      state(item.description, item.unit),
      questions(),
    )
    |> result.map_error(jev.describe_error)
    |> result.try(fn(reply) {
      case
        dict.get(reply.answers, "when"),
        dict.get(reply.answers, "when_reversed")
      {
        Ok(jev.ChoiceAnswer(choice: a, confidence: ca, ..)),
          Ok(jev.ChoiceAnswer(choice: b, confidence: cb, ..))
        -> {
          io.println(
            "  "
            <> item.description
            <> " ("
            <> item.unit
            <> "): "
            <> a
            <> " "
            <> percent(ca)
            <> ", reversed "
            <> b
            <> " "
            <> percent(cb),
          )
          Ok(Asked(forward: #(a, ca), reversed: #(b, cb), model: reply.model))
        }
        _, _ -> Error("the model did not answer both questions")
      }
    })
  }
}

/// "87%".
pub fn percent(x: Float) -> String {
  int.to_string(float.round(x *. 100.0)) <> "%"
}

@external(erlang, "erlang", "halt")
fn halt(code: Int) -> Nil
