//// Award notices: SAM.gov's public record of who won a contract. The daily
//// file lists each one for a while; we keep them, so a notice's page can
//// say who has won work like it.
////
//// Only who, when and where. The award amount is never read.

import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}
import vindor/db
import vindor_core/contract.{type Contract}

pub type Award {
  Award(
    id: String,
    title: String,
    solicitation: String,
    agency: String,
    office: String,
    naics: String,
    state: String,
    /// The winner as SAM.gov prints it: the name, then usually the address.
    awardee: String,
    /// YYYY-MM-DD.
    award_date: String,
    award_number: String,
    link: String,
  )
}

/// The award notices in a file `scripts/refresh-contracts.py --all` wrote.
pub fn read(path: String) -> Result(List(Award), String) {
  use text <- result.try(
    simplifile.read(path) |> result.replace_error("cannot read " <> path),
  )
  text
  |> string.split("\n")
  |> list.filter(fn(line) { string.trim(line) != "" })
  |> list.try_map(fn(line) {
    json.parse(line, decoder()) |> result.replace_error("bad line in " <> path)
  })
}

fn decoder() -> decode.Decoder(Award) {
  use id <- decode.field("id", decode.string)
  use title <- decode.field("title", decode.string)
  use solicitation <- decode.field("solicitation", decode.string)
  use agency <- decode.field("agency", decode.string)
  use office <- decode.field("office", decode.string)
  use naics <- decode.field("naics", decode.string)
  use state <- decode.field("state", decode.string)
  use awardee <- decode.field("awardee", decode.string)
  use award_date <- decode.field("award_date", decode.string)
  use award_number <- decode.field("award_number", decode.string)
  use link <- decode.field("link", decode.string)
  decode.success(Award(
    id:,
    title:,
    solicitation:,
    agency:,
    office:,
    naics:,
    state:,
    awardee:,
    award_date:,
    award_number:,
    link:,
  ))
}

/// Add the awards we have not seen and bring the others up to date. `now`
/// becomes `first_seen` on new rows. Returns how many were new.
pub fn apply(conn: Connection, awards: List(Award), now: String) -> Int {
  let before = db.count(conn, "award_notices")
  db.transaction(conn, fn() {
    list.each(awards, fn(a) {
      let _ =
        sqlight.query(
          "insert into award_notices
             (id, title, solicitation, agency, office, naics, state, awardee,
              award_date, award_number, link, first_seen)
           values (?,?,?,?,?,?,?,?,?,?,?,?)
           on conflict (id) do update set
             title = excluded.title, solicitation = excluded.solicitation,
             agency = excluded.agency, office = excluded.office,
             naics = excluded.naics, state = excluded.state,
             awardee = excluded.awardee, award_date = excluded.award_date,
             award_number = excluded.award_number, link = excluded.link",
          on: conn,
          with: [
            sqlight.text(a.id),
            sqlight.text(a.title),
            sqlight.text(a.solicitation),
            sqlight.text(a.agency),
            sqlight.text(a.office),
            sqlight.text(a.naics),
            sqlight.text(a.state),
            sqlight.text(a.awardee),
            sqlight.text(a.award_date),
            sqlight.text(a.award_number),
            sqlight.text(a.link),
            sqlight.text(now),
          ],
          expecting: decode.success(Nil),
        )
      Nil
    })
  })
  db.count(conn, "award_notices") - before
}

const columns = "id, title, solicitation, agency, office, naics, state,
  awardee, award_date, award_number, link"

fn row() -> decode.Decoder(Award) {
  use id <- decode.field(0, decode.string)
  use title <- decode.field(1, decode.string)
  use solicitation <- decode.field(2, decode.string)
  use agency <- decode.field(3, decode.string)
  use office <- decode.field(4, decode.string)
  use naics <- decode.field(5, decode.string)
  use state <- decode.field(6, decode.string)
  use awardee <- decode.field(7, decode.string)
  use award_date <- decode.field(8, decode.string)
  use award_number <- decode.field(9, decode.string)
  use link <- decode.field(10, decode.string)
  decode.success(Award(
    id:,
    title:,
    solicitation:,
    agency:,
    office:,
    naics:,
    state:,
    awardee:,
    award_date:,
    award_number:,
    link:,
  ))
}

/// Recent awards for work like this notice: the same industry code, the
/// same buying office first, newest first. With whether each came from that
/// office. Empty when the notice has no industry code.
pub fn similar(
  conn: Connection,
  notice: Contract,
  limit: Int,
) -> List(#(Award, Bool)) {
  case notice.naics {
    "" -> []
    code ->
      sqlight.query("select " <> columns <> ", office = ?2 and office <> ''
         from award_notices
         where naics = ?1 and id <> ?3
         order by (office = ?2 and office <> '') desc, award_date desc, id
         limit ?4", on: conn, with: [
        sqlight.text(code),
        sqlight.text(notice.office),
        sqlight.text(notice.id),
        sqlight.int(limit),
      ], expecting: {
        use award <- decode.then(row())
        use same_office <- decode.field(11, sqlight.decode_bool())
        decode.success(#(award, same_office))
      })
      |> result.unwrap([])
  }
}

/// The award made under a solicitation number, if SAM.gov has published
/// one: the newest when there are several. "" finds nothing.
pub fn for_solicitation(
  conn: Connection,
  number: String,
) -> Result(Award, Nil) {
  case string.trim(number) {
    "" -> Error(Nil)
    number ->
      sqlight.query("select " <> columns <> " from award_notices
         where solicitation = ? order by award_date desc, id limit 1", on: conn, with: [
        sqlight.text(number),
      ], expecting: row())
      |> result.replace_error(Nil)
      |> result.try(list.first)
  }
}

/// The winner's name without the street address and postcode SAM.gov
/// prints after it: everything before the first plain number of three or
/// more digits. What is left is the name, and often the town and state.
/// "3M COMPANY" and "1ST CHOICE LLC" keep their numbers: neither is plain.
pub fn name(a: Award) -> String {
  let words = string.split(a.awardee, " ") |> list.filter(fn(w) { w != "" })
  let kept = case words {
    [] -> []
    [first, ..rest] -> [first, ..list.take_while(rest, fn(w) { !is_number(w) })]
  }
  case list.reverse(kept) {
    ["USA", ..before] -> list.reverse(before)
    _ -> kept
  }
  |> string.join(" ")
}

/// "5620", "33131" or "55082-1052": three or more digits, dashes allowed.
fn is_number(word: String) -> Bool {
  let digits = string.replace(word, "-", "")
  string.length(digits) >= 3
  && list.all(string.to_graphemes(digits), string.contains("0123456789", _))
}

pub fn to_json(a: Award) -> Json {
  json.object([
    #("noticeId", json.string(a.id)),
    #("title", json.string(a.title)),
    #("solicitationNumber", json.string(a.solicitation)),
    #("agency", json.string(a.agency)),
    #("office", json.string(a.office)),
    #("naics", json.string(a.naics)),
    #("state", json.string(a.state)),
    #("awardee", json.string(a.awardee)),
    #("awardDate", json.string(a.award_date)),
    #("awardNumber", json.string(a.award_number)),
    #("link", json.string(a.link)),
  ])
}
