//// Federal contract awards from the USAspending API: one cohort of awards,
//// each with its detail and every action taken on it.
////
//// The API needs no key. Every answer is kept in `http_cache`, so the pull can
//// stop and start again, and a second run asks for nothing. Set
//// `VINDOR_STATS_FRESH=1` to ask again.

import gleam/dict
import gleam/dynamic/decode.{type Decoder}
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/uri
import sqlight.{type Connection}
import vindor/config
import vindor/stats/http
import vindor/stats/store.{Finding}
import vindor_core/clock

pub const source_id = "usaspending-api"

const api = "https://api.usaspending.gov/api/v2"

/// The cohort every federal page is built on, in words.
pub const cohort = "definitive contracts for highway, street and bridge construction (NAICS 237310) signed in fiscal year 2021"

const naics = "237310"

const award_type = "D"

const period_start = "2020-10-01"

const period_end = "2021-09-30"

/// Action types that end a contract early: default, convenience, cause.
pub const terminations = ["E", "F", "X"]

/// Each termination action type and the kind it records, in the words FPDS
/// uses ("TERMINATE FOR DEFAULT (COMPLETE OR PARTIAL)", and so on).
pub const termination_kinds = [
  #("E", "For default"),
  #("F", "For convenience"),
  #("X", "For cause"),
]

// --- requests -------------------------------------------------------------------

/// The search filter. Only keys the API documents are sent: it ignores a key
/// it does not know without an error, and the answer is then unfiltered.
pub fn filters(award_types: List(String), naics_codes: List(String)) -> Json {
  json.object(
    list.flatten([
      [#("award_type_codes", json.array(award_types, json.string))],
      case naics_codes {
        [] -> []
        _ -> [#("naics_codes", json.array(naics_codes, json.string))]
      },
      [
        #(
          "time_period",
          json.preprocessed_array([
            json.object([
              #("start_date", json.string(period_start)),
              #("end_date", json.string(period_end)),
              #("date_type", json.string("new_awards_only")),
            ]),
          ]),
        ),
      ],
    ]),
  )
}

fn fresh() -> Bool {
  case config.get("VINDOR_STATS_FRESH") {
    Ok("") | Error(Nil) -> False
    Ok(_) -> True
  }
}

/// POST, or the stored answer to the same request.
fn post(conn: Connection, path: String, body: Json) -> Result(String, String) {
  let text = json.to_string(body)
  let key = "POST " <> path <> " " <> text
  case store.cached(conn, key), fresh() {
    Ok(#(answer, _)), False -> Ok(answer)
    _, _ -> {
      use reply <- result.try(http.post_json(api <> path, text))
      store.cache(conn, key, reply.body, clock.now())
      Ok(reply.body)
    }
  }
}

fn get(conn: Connection, path: String) -> Result(String, String) {
  let key = "GET " <> path
  case store.cached(conn, key), fresh() {
    Ok(#(answer, _)), False -> Ok(answer)
    _, _ -> {
      use reply <- result.try(http.get(api <> path, []))
      store.cache(conn, key, reply.body, clock.now())
      Ok(reply.body)
    }
  }
}

fn parse(body: String, decoder: Decoder(a), what: String) -> Result(a, String) {
  json.parse(body, decoder)
  |> result.map_error(fn(e) { what <> " did not decode: " <> string.inspect(e) })
}

fn count(
  conn: Connection,
  award_types: List(String),
  naics_codes: List(String),
) -> Result(Int, String) {
  use body <- result.try(post(
    conn,
    "/search/spending_by_award_count/",
    json.object([#("filters", filters(award_types, naics_codes))]),
  ))
  parse(
    body,
    decode.at(["results", "contracts"], decode.int),
    "the award count",
  )
}

/// The ids of every award in the cohort, a page at a time.
fn ids(conn: Connection, page: Int, so_far: List(String)) {
  use body <- result.try(post(
    conn,
    "/search/spending_by_award/",
    json.object([
      #("filters", filters([award_type], [naics])),
      #("fields", json.array(["Award ID"], json.string)),
      #("limit", json.int(100)),
      #("page", json.int(page)),
      #("sort", json.string("Award ID")),
      #("order", json.string("asc")),
      #("subawards", json.bool(False)),
    ]),
  ))
  use #(found, more) <- result.try(parse(
    body,
    {
      use found <- decode.field(
        "results",
        decode.list(decode.at(["generated_internal_id"], decode.string)),
      )
      use more <- decode.then(decode.at(
        ["page_metadata", "hasNext"],
        decode.bool,
      ))
      decode.success(#(found, more))
    },
    "the award list",
  ))
  let so_far = list.append(so_far, found)
  case more && found != [] {
    True -> ids(conn, page + 1, so_far)
    False -> Ok(so_far)
  }
}

// --- one award ------------------------------------------------------------------

pub type Award {
  Award(
    id: String,
    piid: String,
    recipient: String,
    recipient_uei: String,
    parent_uei: String,
    agency: String,
    sub_agency: String,
    date_signed: String,
    total_obligation: Float,
    pricing_code: String,
    pricing: String,
    competed_code: String,
    competed: String,
    procedures: String,
    offers: Option(Int),
    subawards: Int,
    /// The award's ceiling now: base and all options.
    ceiling: Float,
  )
}

pub type Action {
  Action(
    modification: String,
    action_date: String,
    /// "" on the base award.
    action_type: String,
    action_type_description: String,
    obligation: Float,
  )
}

/// A string that may be null or missing.
fn text(path: List(String)) -> Decoder(String) {
  decode.optionally_at(
    path,
    "",
    decode.optional(decode.string) |> decode.map(option.unwrap(_, "")),
  )
}

fn number() -> Decoder(Float) {
  decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
}

fn amount(path: List(String)) -> Decoder(Float) {
  decode.optionally_at(
    path,
    0.0,
    decode.optional(number()) |> decode.map(option.unwrap(_, 0.0)),
  )
}

pub fn award_decoder(id: String) -> Decoder(Award) {
  let contract = "latest_transaction_contract_data"
  use piid <- decode.then(text(["piid"]))
  use recipient <- decode.then(text(["recipient", "recipient_name"]))
  use recipient_uei <- decode.then(text(["recipient", "recipient_uei"]))
  use parent_uei <- decode.then(text(["recipient", "parent_recipient_uei"]))
  use agency <- decode.then(text(["awarding_agency", "toptier_agency", "name"]))
  use sub_agency <- decode.then(
    text(["awarding_agency", "subtier_agency", "name"]),
  )
  use date_signed <- decode.then(text(["date_signed"]))
  use total_obligation <- decode.then(amount(["total_obligation"]))
  use pricing_code <- decode.then(text([contract, "type_of_contract_pricing"]))
  use pricing <- decode.then(
    text([contract, "type_of_contract_pricing_description"]),
  )
  use competed_code <- decode.then(text([contract, "extent_competed"]))
  use competed <- decode.then(text([contract, "extent_competed_description"]))
  use procedures <- decode.then(
    text([contract, "solicitation_procedures_description"]),
  )
  use offers <- decode.then(text([contract, "number_of_offers_received"]))
  use subawards <- decode.then(decode.optionally_at(
    ["subaward_count"],
    0,
    decode.optional(decode.int) |> decode.map(option.unwrap(_, 0)),
  ))
  use ceiling <- decode.then(amount(["base_and_all_options"]))
  decode.success(Award(
    ceiling:,
    id:,
    piid:,
    recipient:,
    recipient_uei:,
    parent_uei:,
    agency:,
    sub_agency:,
    date_signed:,
    total_obligation:,
    pricing_code:,
    pricing:,
    competed_code:,
    competed:,
    procedures:,
    offers: int.parse(offers) |> option.from_result,
    subawards:,
  ))
}

/// Every action on an award, oldest first, and whether there are more pages.
pub fn actions_decoder() -> Decoder(#(List(Action), Bool)) {
  use actions <- decode.field(
    "results",
    decode.list({
      use modification <- decode.then(text(["modification_number"]))
      use action_date <- decode.then(text(["action_date"]))
      use action_type <- decode.then(text(["action_type"]))
      use action_type_description <- decode.then(
        text(["action_type_description"]),
      )
      use obligation <- decode.then(amount(["federal_action_obligation"]))
      decode.success(Action(
        modification:,
        action_date:,
        action_type:,
        action_type_description:,
        obligation:,
      ))
    }),
  )
  use more <- decode.then(decode.optionally_at(
    ["page_metadata", "hasNext"],
    False,
    decode.bool,
  ))
  decode.success(#(actions, more))
}

fn fetch_award(
  conn: Connection,
  id: String,
) -> Result(#(Award, List(Action)), String) {
  use body <- result.try(get(conn, "/awards/" <> uri.percent_encode(id) <> "/"))
  use award <- result.try(parse(body, award_decoder(id), "award " <> id))
  use body <- result.try(post(
    conn,
    "/transactions/",
    json.object([
      #("award_id", json.string(id)),
      #("limit", json.int(5000)),
      #("page", json.int(1)),
      #("sort", json.string("action_date")),
      #("order", json.string("asc")),
    ]),
  ))
  use #(actions, more) <- result.try(parse(
    body,
    actions_decoder(),
    "the actions of " <> id,
  ))
  case more {
    True -> Error(id <> " has more actions than one request returns")
    False -> Ok(#(award, actions))
  }
}

pub fn store_award(
  conn: Connection,
  award: Award,
  actions: List(Action),
  fetched_at: String,
) -> Result(Nil, String) {
  let run = fn(sql: String, with: List(sqlight.Value)) {
    sqlight.query(sql, on: conn, with:, expecting: decode.success(Nil))
    |> result.replace(Nil)
    |> result.map_error(fn(e) { "writing " <> award.id <> ": " <> e.message })
  }
  use _ <- result.try(
    run("delete from fed_action where award_id = ?", [sqlight.text(award.id)]),
  )
  use _ <- result.try(
    run(
      "insert or replace into fed_award
       (id, piid, recipient, recipient_uei, parent_uei, agency, sub_agency,
        date_signed, total_obligation, pricing_code, pricing, competed_code,
        competed, procedures, offers, subawards, fetched_at)
     values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
      [
        sqlight.text(award.id),
        sqlight.text(award.piid),
        sqlight.text(award.recipient),
        sqlight.text(award.recipient_uei),
        sqlight.text(award.parent_uei),
        sqlight.text(award.agency),
        sqlight.text(award.sub_agency),
        sqlight.text(award.date_signed),
        sqlight.float(award.total_obligation),
        sqlight.text(award.pricing_code),
        sqlight.text(award.pricing),
        sqlight.text(award.competed_code),
        sqlight.text(award.competed),
        sqlight.text(award.procedures),
        sqlight.nullable(sqlight.int, award.offers),
        sqlight.int(award.subawards),
        sqlight.text(fetched_at),
      ],
    ),
  )
  use _ <- result.try(
    run(
      "insert into fed_ceiling (award_id, current) values (?, ?)
       on conflict (award_id) do update set current = excluded.current",
      [sqlight.text(award.id), sqlight.float(award.ceiling)],
    ),
  )
  store.insert_many(
    conn,
    "fed_action",
    [
      "award_id", "seq", "modification", "action_date", "action_type",
      "action_type_description", "obligation",
    ],
    list.index_map(actions, fn(a, i) {
      [
        sqlight.text(award.id),
        sqlight.int(i),
        sqlight.text(a.modification),
        sqlight.text(a.action_date),
        sqlight.text(a.action_type),
        sqlight.text(a.action_type_description),
        sqlight.float(a.obligation),
      ]
    }),
  )
}

// --- the pull -------------------------------------------------------------------

pub type Pulled {
  Pulled(awards: Int, actions: Int, findings: Int)
}

/// Fetch the cohort. `say` gets a line of progress now and then.
pub fn pull(
  conn: Connection,
  say: fn(String) -> Nil,
) -> Result(Pulled, String) {
  use expected <- result.try(count(conn, [award_type], [naics]))
  // Two checks that the filters took: each must narrow the answer.
  use any_industry <- result.try(count(conn, [award_type], []))
  use any_type <- result.try(count(conn, ["A", "B", "C", "D"], [naics]))
  use _ <- result.try(
    case expected > 0 && expected < any_industry && expected < any_type {
      True -> Ok(Nil)
      False ->
        Error(
          "a search filter was ignored: "
          <> int.to_string(expected)
          <> " awards with both filters, "
          <> int.to_string(any_industry)
          <> " without the industry, "
          <> int.to_string(any_type)
          <> " without the award type",
        )
    },
  )
  use found <- result.try(ids(conn, 1, []))
  let found = list.unique(found)
  use _ <- result.try(case list.length(found) == expected {
    True -> Ok(Nil)
    False ->
      Error(
        "the API counts "
        <> int.to_string(expected)
        <> " awards and listed "
        <> int.to_string(list.length(found)),
      )
  })
  say(int.to_string(expected) <> " awards in the cohort")
  let now = clock.now()
  use actions <- result.try(
    list.index_fold(found, Ok(0), fn(total, id, i) {
      use total <- result.try(total)
      use #(award, actions) <- result.try(fetch_award(conn, id))
      use _ <- result.try(store_award(conn, award, actions, now))
      case { i + 1 } % 50 {
        0 -> say(int.to_string(i + 1) <> " awards read")
        _ -> Nil
      }
      Ok(total + list.length(actions))
    }),
  )
  // An award that left the cohort since the last pull.
  let keep = dict.from_list(list.map(found, fn(id) { #(id, Nil) }))
  stored_ids(conn)
  |> list.filter(fn(id) { !dict.has_key(keep, id) })
  |> list.each(fn(id) {
    let gone = [sqlight.text(id)]
    let _ =
      sqlight.query(
        "delete from fed_action where award_id = ?",
        on: conn,
        with: gone,
        expecting: decode.success(Nil),
      )
    let _ =
      sqlight.query(
        "delete from fed_ceiling where award_id = ?",
        on: conn,
        with: gone,
        expecting: decode.success(Nil),
      )
    sqlight.query(
      "delete from fed_award where id = ?",
      on: conn,
      with: gone,
      expecting: decode.success(Nil),
    )
  })
  store.set_meta(conn, "fed_fetched_at", now)
  let found = findings(conn)
  store.replace_findings(conn, source_id, found)
  Ok(Pulled(awards: expected, actions:, findings: list.length(found)))
}

fn stored_ids(conn: Connection) -> List(String) {
  sqlight.query(
    "select id from fed_award",
    on: conn,
    with: [],
    expecting: decode.at([0], decode.string),
  )
  |> result.unwrap([])
}

// --- recipients -------------------------------------------------------------------

/// What USAspending has on record for one UEI. Empty strings where it has
/// nothing.
pub type Recipient {
  Recipient(
    uei: String,
    /// The id of its profile page on USAspending.gov.
    recipient_id: String,
    name: String,
    /// "C" a child of a parent, "P" a parent, "R" neither.
    level: String,
    parent_uei: String,
    parent_name: String,
    address: String,
    city: String,
    state: String,
    zip: String,
    alternate_names: List(String),
  )
}

/// The profiles a search for one UEI lists: #(profile id, UEI, level).
pub fn recipient_search_decoder() -> Decoder(List(#(String, String, String))) {
  decode.at(
    ["results"],
    decode.list({
      use id <- decode.then(text(["id"]))
      use uei <- decode.then(text(["uei"]))
      use level <- decode.then(text(["recipient_level"]))
      decode.success(#(id, uei, level))
    }),
  )
}

pub fn recipient_decoder() -> Decoder(Recipient) {
  use uei <- decode.then(text(["uei"]))
  use recipient_id <- decode.then(text(["recipient_id"]))
  use name <- decode.then(text(["name"]))
  use level <- decode.then(text(["recipient_level"]))
  use parent_uei <- decode.then(text(["parent_uei"]))
  use parent_name <- decode.then(text(["parent_name"]))
  use address <- decode.then(text(["location", "address_line1"]))
  use city <- decode.then(text(["location", "city_name"]))
  use state <- decode.then(text(["location", "state_code"]))
  use zip <- decode.then(text(["location", "zip"]))
  use alternate_names <- decode.then(decode.optionally_at(
    ["alternate_names"],
    [],
    decode.optional(decode.list(decode.string))
      |> decode.map(option.unwrap(_, [])),
  ))
  decode.success(Recipient(
    uei:,
    recipient_id:,
    name:,
    level:,
    parent_uei:,
    parent_name:,
    address:,
    city:,
    state:,
    zip:,
    alternate_names:,
  ))
}

/// Which of a UEI's profiles to read: the child profile names the parent,
/// so it comes first; then the stand-alone one; then the parent's own.
pub fn pick_profile(
  found: List(#(String, String, String)),
  uei: String,
) -> Result(String, Nil) {
  let of = fn(level) {
    list.find(found, fn(f) { f.1 == uei && f.2 == level })
    |> result.map(fn(f) { f.0 })
  }
  of("C")
  |> result.lazy_or(fn() { of("R") })
  |> result.lazy_or(fn() { of("P") })
}

/// Fetch what USAspending has on record for each UEI and store it. A UEI
/// with no profile is skipped. Returns how many were stored.
pub fn pull_recipients(
  conn: Connection,
  ueis: List(String),
  say: fn(String) -> Nil,
) -> Result(Int, String) {
  let wanted = list.filter(ueis, fn(u) { u != "" }) |> list.unique
  use found <- result.try(
    list.index_map(wanted, fn(uei, i) { #(i + 1, uei) })
    |> list.try_fold(0, fn(found, numbered) {
      let #(i, uei) = numbered
      case i % 100 {
        0 -> say(int.to_string(i) <> " companies read")
        _ -> Nil
      }
      use listed <- result.try(post(
        conn,
        "/recipient/",
        json.object([#("keyword", json.string(uei)), #("limit", json.int(10))]),
      ))
      use profiles <- result.try(parse(
        listed,
        recipient_search_decoder(),
        "the recipient search",
      ))
      case pick_profile(profiles, uei) {
        Error(Nil) -> Ok(found)
        Ok(id) -> {
          use body <- result.try(get(conn, "/recipient/" <> id <> "/"))
          use recipient <- result.try(parse(
            body,
            recipient_decoder(),
            "the recipient profile",
          ))
          // The profile must be the company asked for.
          case recipient.uei == uei {
            True -> {
              use _ <- result.try(store_recipient(conn, recipient, clock.now()))
              Ok(found + 1)
            }
            False -> Ok(found)
          }
        }
      }
    }),
  )
  Ok(found)
}

pub fn store_recipient(
  conn: Connection,
  r: Recipient,
  at: String,
) -> Result(Nil, String) {
  sqlight.query(
    "insert or replace into fed_recipient
       (uei, recipient_id, name, level, parent_uei, parent_name, address,
        city, state, zip, alternate_names, fetched_at)
     values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    on: conn,
    with: [
      sqlight.text(r.uei),
      sqlight.text(r.recipient_id),
      sqlight.text(r.name),
      sqlight.text(r.level),
      sqlight.text(r.parent_uei),
      sqlight.text(r.parent_name),
      sqlight.text(r.address),
      sqlight.text(r.city),
      sqlight.text(r.state),
      sqlight.text(r.zip),
      sqlight.text(json.to_string(json.array(r.alternate_names, json.string))),
      sqlight.text(at),
    ],
    expecting: decode.success(Nil),
  )
  |> result.replace(Nil)
  |> result.map_error(fn(e) { "writing a recipient: " <> e.message })
}

pub fn recipients(conn: Connection) -> List(Recipient) {
  sqlight.query(
    "select uei, recipient_id, name, level, parent_uei, parent_name, address,
            city, state, zip, alternate_names
     from fed_recipient order by uei",
    on: conn,
    with: [],
    expecting: {
      use uei <- decode.field(0, decode.string)
      use recipient_id <- decode.field(1, decode.string)
      use name <- decode.field(2, decode.string)
      use level <- decode.field(3, decode.string)
      use parent_uei <- decode.field(4, decode.string)
      use parent_name <- decode.field(5, decode.string)
      use address <- decode.field(6, decode.string)
      use city <- decode.field(7, decode.string)
      use state <- decode.field(8, decode.string)
      use zip <- decode.field(9, decode.string)
      use names <- decode.field(10, decode.string)
      decode.success(Recipient(
        uei:,
        recipient_id:,
        name:,
        level:,
        parent_uei:,
        parent_name:,
        address:,
        city:,
        state:,
        zip:,
        alternate_names: json.parse(names, decode.list(decode.string))
          |> result.unwrap([]),
      ))
    },
  )
  |> result.unwrap([])
}

// --- the ceiling at award ---------------------------------------------------------

const files = "https://files.usaspending.gov/"

/// What the transaction file is asked for: every contract action in the
/// cohort's industry dated in the cohort's year, three columns of it. The
/// base action of every cohort award is in there, because an award signed
/// in the year has its first action in the year.
pub fn ceiling_request() -> Json {
  json.object([
    #(
      "filters",
      json.object([
        #("award_type_codes", json.array(["A", "B", "C", "D"], json.string)),
        #("naics_codes", json.array([naics], json.string)),
        #(
          "time_period",
          json.preprocessed_array([
            json.object([
              #("start_date", json.string(period_start)),
              #("end_date", json.string(period_end)),
              #("date_type", json.string("action_date")),
            ]),
          ]),
        ),
      ]),
    ),
    #("columns", json.array(ceiling_columns, json.string)),
    #("file_format", json.string("csv")),
  ])
}

const ceiling_columns = [
  "contract_award_unique_key", "modification_number",
  "base_and_all_options_value",
]

/// The rows of the transaction file: #(award, modification, ceiling set by
/// the action). The header must be exactly the columns asked for, and a
/// quote anywhere means the file is not the plain one this reads.
pub fn parse_ceilings(
  csv: String,
) -> Result(List(#(String, String, Float)), String) {
  let lines =
    string.split(csv, "\n")
    |> list.map(string.trim)
    |> list.filter(fn(line) { line != "" })
  case lines {
    [header, ..rows] -> {
      use _ <- result.try(
        case
          header == string.join(ceiling_columns, ",")
          && !string.contains(csv, "\"")
        {
          True -> Ok(Nil)
          False -> Error("the transaction file is not in the expected layout")
        },
      )
      list.try_map(rows, fn(row) {
        case string.split(row, ",") {
          [award, modification, value] ->
            case float.parse(value), int.parse(value) {
              Ok(x), _ -> Ok(#(award, modification, x))
              _, Ok(n) -> Ok(#(award, modification, int.to_float(n)))
              _, _ -> Error("not a dollar amount: " <> row)
            }
          _ -> Error("not three columns: " <> row)
        }
      })
    }
    [] -> Error("the transaction file is empty")
  }
}

/// Ask USAspending to prepare the file, wait for it, and return its text.
fn fetch_ceilings(say: fn(String) -> Nil) -> Result(String, String) {
  use reply <- result.try(http.post_json(
    api <> "/download/transactions/",
    json.to_string(ceiling_request()),
  ))
  use #(status_url, file_url) <- result.try(parse(
    reply.body,
    {
      use status_url <- decode.field("status_url", decode.string)
      use file_url <- decode.field("file_url", decode.string)
      decode.success(#(status_url, file_url))
    },
    "the download request",
  ))
  // Only this API's own addresses are followed.
  use _ <- result.try(
    case
      string.starts_with(status_url, api <> "/download/status")
      && string.starts_with(file_url, files)
    {
      True -> Ok(Nil)
      False -> Error("the download points somewhere unexpected: " <> file_url)
    },
  )
  say("the transaction file is being prepared; this takes about half a minute")
  use _ <- result.try(wait_for_file(status_url, 60))
  use archive <- result.try(http.get_bits(file_url))
  http.unzip(archive, "Contracts_PrimeTransactions")
}

fn wait_for_file(status_url: String, tries: Int) -> Result(Nil, String) {
  process.sleep(5000)
  use reply <- result.try(http.get(status_url, []))
  use status <- result.try(parse(
    reply.body,
    decode.at(["status"], decode.string),
    "the download status",
  ))
  case status, tries {
    "finished", _ -> Ok(Nil)
    "failed", _ -> Error("USAspending could not prepare the transaction file")
    _, 1 -> Error("the transaction file was not ready after five minutes")
    _, _ -> wait_for_file(status_url, tries - 1)
  }
}

/// Store the ceiling each stored award had when it was signed. Returns how
/// many awards have one. The file is kept like every other answer, so a
/// second run asks for nothing.
pub fn pull_ceilings(
  conn: Connection,
  say: fn(String) -> Nil,
) -> Result(Int, String) {
  let key = "FILE transactions " <> json.to_string(ceiling_request())
  use csv <- result.try(case store.cached(conn, key), fresh() {
    Ok(#(text, _)), False -> Ok(text)
    _, _ -> {
      use text <- result.try(fetch_ceilings(say))
      store.cache(conn, key, text, clock.now())
      Ok(text)
    }
  })
  use rows <- result.try(parse_ceilings(csv))
  store_ceilings(conn, rows)
}

/// An award's ceiling at award is what its one base action set. An award
/// with no base action in the file, or several, gets none.
pub fn store_ceilings(
  conn: Connection,
  rows: List(#(String, String, Float)),
) -> Result(Int, String) {
  let base =
    list.filter(rows, fn(row) { row.1 == "0" })
    |> list.group(fn(row) { row.0 })
  let found =
    list.filter_map(stored_ids(conn), fn(id) {
      case dict.get(base, id) {
        Ok([only]) -> Ok(#(id, only.2))
        _ -> Error(Nil)
      }
    })
  use _ <- result.try(case found, stored_ids(conn) {
    [], [_, ..] -> Error("the transaction file names none of the stored awards")
    _, _ -> Ok(Nil)
  })
  let _ =
    sqlight.query(
      "update fed_ceiling set at_award = null",
      on: conn,
      with: [],
      expecting: decode.success(Nil),
    )
  use _ <- result.try(
    list.try_each(found, fn(pair) {
      sqlight.query(
        "update fed_ceiling set at_award = ? where award_id = ?",
        on: conn,
        with: [sqlight.float(pair.1), sqlight.text(pair.0)],
        expecting: decode.success(Nil),
      )
      |> result.replace(Nil)
      |> result.map_error(fn(e) { "writing a ceiling: " <> e.message })
    }),
  )
  Ok(list.length(found))
}

// --- subawards ------------------------------------------------------------------

/// The subawards the supply chain page is built on, in words.
pub const sub_cohort = "subcontracts reported under prime contracts for highway, street and bridge construction (NAICS 237310), with a subaward date from 2020-10-01 to 2025-09-30"

const sub_start = "2020-10-01"

const sub_end = "2025-09-30"

/// One report of a subcontract, as the prime contractor filed it.
pub type Report {
  Report(
    prime_award: String,
    prime_piid: String,
    prime_name: String,
    prime_uei: String,
    sub_id: String,
    sub_name: String,
    sub_uei: String,
    sub_date: String,
    amount: Float,
    sub_agency: String,
  )
}

/// The subaward search filter: prime contracts of every type, by the date of
/// the subaward.
pub fn sub_filters(naics_codes: List(String)) -> Json {
  json.object(
    list.flatten([
      [#("award_type_codes", json.array(["A", "B", "C", "D"], json.string))],
      case naics_codes {
        [] -> []
        _ -> [#("naics_codes", json.array(naics_codes, json.string))]
      },
      [
        #(
          "time_period",
          json.preprocessed_array([
            json.object([
              #("start_date", json.string(sub_start)),
              #("end_date", json.string(sub_end)),
            ]),
          ]),
        ),
      ],
    ]),
  )
}

fn sub_count(
  conn: Connection,
  naics_codes: List(String),
) -> Result(Int, String) {
  use body <- result.try(post(
    conn,
    "/search/spending_by_award_count/",
    json.object([
      #("filters", sub_filters(naics_codes)),
      #("subawards", json.bool(True)),
    ]),
  ))
  parse(
    body,
    decode.at(["results", "subcontracts"], decode.int),
    "the subaward count",
  )
}

pub fn reports_decoder() -> Decoder(#(List(Report), Bool)) {
  use reports <- decode.field(
    "results",
    decode.list({
      use prime_award <- decode.then(
        text(["prime_award_generated_internal_id"]),
      )
      use prime_piid <- decode.then(text(["Prime Award ID"]))
      use prime_name <- decode.then(text(["Prime Recipient Name"]))
      use prime_uei <- decode.then(text(["Prime Award Recipient UEI"]))
      use sub_id <- decode.then(text(["Sub-Award ID"]))
      use sub_name <- decode.then(text(["Sub-Awardee Name"]))
      use sub_uei <- decode.then(text(["Sub-Recipient UEI"]))
      use sub_date <- decode.then(text(["Sub-Award Date"]))
      use amount <- decode.then(amount(["Sub-Award Amount"]))
      use sub_agency <- decode.then(text(["Awarding Sub Agency"]))
      decode.success(Report(
        prime_award:,
        prime_piid:,
        prime_name:,
        prime_uei:,
        sub_id:,
        sub_name:,
        sub_uei:,
        sub_date:,
        amount:,
        sub_agency:,
      ))
    }),
  )
  use more <- decode.then(decode.optionally_at(
    ["page_metadata", "hasNext"],
    False,
    decode.bool,
  ))
  decode.success(#(reports, more))
}

fn report_pages(
  conn: Connection,
  order: String,
  page: Int,
  so_far: List(Report),
) {
  use body <- result.try(post(
    conn,
    "/search/spending_by_award/",
    json.object([
      #("filters", sub_filters([naics])),
      #(
        "fields",
        json.array(
          [
            "Sub-Award ID", "Sub-Awardee Name", "Sub-Recipient UEI",
            "Sub-Award Date", "Sub-Award Amount", "Awarding Sub Agency",
            "Prime Award ID", "Prime Recipient Name",
            "Prime Award Recipient UEI", "prime_award_generated_internal_id",
          ],
          json.string,
        ),
      ),
      #("limit", json.int(100)),
      #("page", json.int(page)),
      #("sort", json.string("Sub-Award ID")),
      #("order", json.string(order)),
      #("subawards", json.bool(True)),
    ]),
  ))
  use #(found, more) <- result.try(parse(
    body,
    reports_decoder(),
    "the subaward list",
  ))
  let so_far = list.append(so_far, found)
  case more && found != [] {
    True -> report_pages(conn, order, page + 1, so_far)
    False -> Ok(so_far)
  }
}

pub fn store_reports(conn: Connection, reports: List(Report)) {
  let _ = sqlight.exec("begin immediate", conn)
  let _ = sqlight.exec("delete from fed_subaward", conn)
  let written =
    store.insert_many(
      conn,
      "fed_subaward",
      [
        "prime_award", "prime_piid", "prime_name", "prime_uei", "sub_id",
        "sub_name", "sub_uei", "sub_date", "amount", "sub_agency",
      ],
      list.map(reports, fn(r) {
        [
          sqlight.text(r.prime_award),
          sqlight.text(r.prime_piid),
          sqlight.text(r.prime_name),
          sqlight.text(r.prime_uei),
          sqlight.text(r.sub_id),
          sqlight.text(r.sub_name),
          sqlight.text(r.sub_uei),
          sqlight.text(r.sub_date),
          sqlight.float(r.amount),
          sqlight.text(r.sub_agency),
        ]
      }),
    )
  let _ = case written {
    Ok(Nil) -> sqlight.exec("commit", conn)
    Error(_) -> sqlight.exec("rollback", conn)
  }
  written
}

/// Fetch every subaward report in the cohort and replace what is stored.
pub fn pull_subawards(conn: Connection) -> Result(Int, String) {
  use expected <- result.try(sub_count(conn, [naics]))
  use any_industry <- result.try(sub_count(conn, []))
  use _ <- result.try(case expected > 0 && expected < any_industry {
    True -> Ok(Nil)
    False ->
      Error(
        "the industry filter was ignored: "
        <> int.to_string(expected)
        <> " subawards with it, "
        <> int.to_string(any_industry)
        <> " without",
      )
  })
  use reports <- result.try(report_pages(conn, "asc", 1, []))
  // The subaward number the list is sorted by repeats, so a page could
  // repeat one report and skip another. Read the list in both directions:
  // the two must hold the same reports.
  use backwards <- result.try(report_pages(conn, "desc", 1, []))
  use _ <- result.try(case in_order(reports) == in_order(backwards) {
    True -> Ok(Nil)
    False ->
      Error(
        "the subaward list differs when read in the other direction, so its pages are not stable",
      )
  })
  use _ <- result.try(case list.length(reports) == expected {
    True -> Ok(Nil)
    False ->
      Error(
        "the API counts "
        <> int.to_string(expected)
        <> " subaward reports and listed "
        <> int.to_string(list.length(reports)),
      )
  })
  use _ <- result.try(store_reports(conn, reports))
  store.set_meta(conn, "fed_subawards_fetched_at", clock.now())
  Ok(expected)
}

fn in_order(reports: List(Report)) -> List(Report) {
  let key = fn(r: Report) {
    string.join(
      [
        r.prime_award,
        r.sub_id,
        r.sub_uei,
        r.sub_date,
        float.to_string(r.amount),
        r.sub_name,
        r.prime_name,
      ],
      "\u{1f}",
    )
  }
  list.sort(reports, fn(a, b) { string.compare(key(a), key(b)) })
}

/// When the stored subaward reports were fetched, or "".
pub fn subawards_fetched_at(conn: Connection) -> String {
  case store.meta(conn, "fed_subawards_fetched_at") {
    Some(at) -> at
    None -> ""
  }
}

pub fn reports(conn: Connection) -> List(Report) {
  sqlight.query(
    "select prime_award, prime_piid, prime_name, prime_uei, sub_id, sub_name,
            sub_uei, sub_date, amount, sub_agency
     from fed_subaward order by prime_award, sub_id, sub_date, rowid",
    on: conn,
    with: [],
    expecting: {
      use prime_award <- decode.field(0, decode.string)
      use prime_piid <- decode.field(1, decode.string)
      use prime_name <- decode.field(2, decode.string)
      use prime_uei <- decode.field(3, decode.string)
      use sub_id <- decode.field(4, decode.string)
      use sub_name <- decode.field(5, decode.string)
      use sub_uei <- decode.field(6, decode.string)
      use sub_date <- decode.field(7, decode.string)
      use amount <- decode.field(8, number())
      use sub_agency <- decode.field(9, decode.string)
      decode.success(Report(
        prime_award:,
        prime_piid:,
        prime_name:,
        prime_uei:,
        sub_id:,
        sub_name:,
        sub_uei:,
        sub_date:,
        amount:,
        sub_agency:,
      ))
    },
  )
  |> result.unwrap([])
}

// --- reading it back -------------------------------------------------------------

/// An award with its actions, oldest first.
pub type History {
  History(
    award: Award,
    actions: List(Action),
    /// The ceiling the base action set, when the transaction file has it.
    ceiling_at_award: Result(Float, Nil),
  )
}

pub fn records(conn: Connection) -> List(History) {
  let actions =
    sqlight.query(
      "select award_id, modification, action_date, action_type,
              action_type_description, obligation
       from fed_action order by award_id, seq",
      on: conn,
      with: [],
      expecting: {
        use id <- decode.field(0, decode.string)
        use modification <- decode.field(1, decode.string)
        use action_date <- decode.field(2, decode.string)
        use action_type <- decode.field(3, decode.string)
        use action_type_description <- decode.field(4, decode.string)
        use obligation <- decode.field(5, number())
        decode.success(#(
          id,
          Action(
            modification:,
            action_date:,
            action_type:,
            action_type_description:,
            obligation:,
          ),
        ))
      },
    )
    |> result.unwrap([])
    |> list.group(fn(row) { row.0 })
  sqlight.query(
    "select id, piid, recipient, recipient_uei, parent_uei, agency, sub_agency,
            date_signed, total_obligation, pricing_code, pricing,
            competed_code, competed, procedures, offers, subawards,
            coalesce(c.current, 0.0), c.at_award
     from fed_award left join fed_ceiling c on c.award_id = id order by id",
    on: conn,
    with: [],
    expecting: {
      use id <- decode.field(0, decode.string)
      use piid <- decode.field(1, decode.string)
      use recipient <- decode.field(2, decode.string)
      use recipient_uei <- decode.field(3, decode.string)
      use parent_uei <- decode.field(4, decode.string)
      use agency <- decode.field(5, decode.string)
      use sub_agency <- decode.field(6, decode.string)
      use date_signed <- decode.field(7, decode.string)
      use total_obligation <- decode.field(8, number())
      use pricing_code <- decode.field(9, decode.string)
      use pricing <- decode.field(10, decode.string)
      use competed_code <- decode.field(11, decode.string)
      use competed <- decode.field(12, decode.string)
      use procedures <- decode.field(13, decode.string)
      use offers <- decode.field(14, decode.optional(decode.int))
      use subawards <- decode.field(15, decode.int)
      use ceiling <- decode.field(16, number())
      use at_award <- decode.field(17, decode.optional(number()))
      decode.success(#(
        option.to_result(at_award, Nil),
        Award(
          ceiling:,
          id:,
          piid:,
          recipient:,
          recipient_uei:,
          parent_uei:,
          agency:,
          sub_agency:,
          date_signed:,
          total_obligation:,
          pricing_code:,
          pricing:,
          competed_code:,
          competed:,
          procedures:,
          offers:,
          subawards:,
        ),
      ))
    },
  )
  |> result.unwrap([])
  |> list.map(fn(row) {
    let #(ceiling_at_award, award) = row
    History(
      award:,
      ceiling_at_award:,
      // Grouping reverses the order within a group.
      actions: dict.get(actions, award.id)
        |> result.unwrap([])
        |> list.map(fn(row) { row.1 })
        |> list.reverse,
    )
  })
}

/// The obligation of the base award: the action numbered 0. `Error` when an
/// award has no such action or more than one.
pub fn base(history: History) -> Result(Float, Nil) {
  case list.filter(history.actions, fn(a) { a.modification == "0" }) {
    [only] -> Ok(only.obligation)
    _ -> Error(Nil)
  }
}

/// Everything obligated on the award so far: the sum of its actions.
pub fn obligated(history: History) -> Float {
  list.fold(history.actions, 0.0, fn(sum, a) { sum +. a.obligation })
}

/// Growth after the base award, as a share of the base. `Error` when there is
/// no single base action or it obligated nothing.
pub fn growth(history: History) -> Result(Float, Nil) {
  use start <- result.try(base(history))
  case start >. 0.0 {
    True -> Ok({ obligated(history) -. start } /. start)
    False -> Error(Nil)
  }
}

/// How far the ceiling has moved since the award: (ceiling now − ceiling at
/// award) ÷ ceiling at award. `Error` when either is missing or not positive.
pub fn ceiling_growth(history: History) -> Result(Float, Nil) {
  use start <- result.try(history.ceiling_at_award)
  case start >. 0.0 && history.award.ceiling >. 0.0 {
    True -> Ok({ history.award.ceiling -. start } /. start)
    False -> Error(Nil)
  }
}

pub fn terminated(history: History) -> Bool {
  list.any(history.actions, fn(a) { list.contains(terminations, a.action_type) })
}

/// The termination actions on an award, earliest first.
pub fn termination_actions(history: History) -> List(Action) {
  list.filter(history.actions, fn(a) {
    list.contains(terminations, a.action_type)
  })
  |> list.sort(fn(a, b) { string.compare(a.action_date, b.action_date) })
}

fn findings(conn: Connection) -> List(store.Finding) {
  let all = records(conn)
  let no_base = list.count(all, fn(r) { base(r) == Error(Nil) })
  let zero_base =
    list.count(all, fn(r) {
      case base(r) {
        Ok(x) -> x <=. 0.0
        Error(Nil) -> False
      }
    })
  let mismatch =
    list.count(all, fn(r) {
      let gap = obligated(r) -. r.award.total_obligation
      gap >. 1.0 || gap <. -1.0
    })
  let no_offers = list.count(all, fn(r) { r.award.offers == None })
  [
    #(
      "fed-no-base",
      "cost-overrun",
      no_base,
      "Awards without one base action",
      "No action, or more than one, is numbered modification 0. They have no obligation growth.",
    ),
    #(
      "fed-zero-base",
      "cost-overrun",
      zero_base,
      "Awards whose base action obligated nothing",
      "Growth as a share of zero is undefined, so they are left out of the growth figures.",
    ),
    #(
      "fed-total-mismatch",
      "cost-overrun",
      mismatch,
      "Awards whose actions do not add up to the stated total",
      "The sum of federal_action_obligation differs from total_obligation by more than $1. The pages use the sum of the actions.",
    ),
    #(
      "fed-no-offers",
      "contract-risk",
      no_offers,
      "Awards that do not say how many offers were received",
      "They are left out of every figure that groups by offers.",
    ),
  ]
  |> list.filter(fn(f) { f.2 > 0 })
  |> list.map(fn(f) {
    Finding(
      id: f.0,
      problem: f.1,
      title: f.3,
      reason: f.4,
      source: source_id,
      count: f.2,
    )
  })
}

/// When the stored cohort was fetched, or "" before the first pull.
pub fn fetched_at(conn: Connection) -> String {
  case store.meta(conn, "fed_fetched_at") {
    Some(at) -> at
    None -> ""
  }
}
