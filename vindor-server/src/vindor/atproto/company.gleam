//// Your company, as a record you own: `io.vindor.bid.company/self` in your
//// own account on rookery. The welcome form (`/welcome/company`) reads and
//// saves it here.
////
//// GET  /api/company    the saved company, or `{"company": null}`
//// POST /api/company    save it; the body is a `Company` (vindor_core/api/company)
////
//// Saving checks the UEI first (`vindor_core/uei`): a bad one is refused
//// with plain words and nothing is written. The record is not followed by
//// the Jetstream reader, so it is read back from the member's own server.

import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/calendar
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/atproto/account.{type Auth}
import vindor/atproto/going.{type Pds}
import vindor/atproto/note
import vindor/atproto/oauth.{type Session}
import vindor/atproto/repo
import vindor/atproto/sessions
import vindor_core/api/company.{type Company, Company}
import vindor_core/atproto/teaming
import vindor_core/uei
import wisp.{type Request, type Response}

/// What a member whose sign-in predates the bid records is told.
pub const sign_in_again = "Sign in again to allow company records"

/// GET /api/company: the member's saved company, read from their server.
pub fn get(req: Request, conn: Connection, auth: Auth, pds: Pds) -> Response {
  case account.current(req, conn, auth) {
    None -> account.error(401, "Sign in first.")
    Some(session) ->
      case pds.get(session, teaming.nsid_bid_company, "self") {
        Error(reason) -> account.error(502, reason)
        Ok(#(found, session)) -> {
          let _ = sessions.save(conn, auth.vault, session)
          let company =
            option.then(found, fn(record) {
              decode.run(record.value, record_decoder())
              |> option.from_result
              |> option.map(fn(c) {
                Company(..c, at_uri: Some(address(session)))
              })
            })
          answer(company)
        }
      }
  }
}

/// POST /api/company: save the company in the body as the member's record.
/// `fill` is told what was saved, so the working profile can take what it
/// lacks; it does not publish the teaming profile.
pub fn post(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  fill: fn(Company) -> Nil,
) -> Response {
  case account.current(req, conn, auth) {
    None -> {
      let _ = wisp.read_body_bits(req)
      account.error(401, "Sign in first.")
    }
    Some(session) -> {
      use body <- wisp.require_json(req)
      case decode.run(body, company.company_decoder()) |> result.map(clean) {
        Error(_) -> account.error(400, "Send a company with a legal name.")
        Ok(Error(message)) -> account.error(400, message)
        Ok(Ok(c)) -> save(conn, auth, pds, session, c, fill)
      }
    }
  }
}

fn save(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  c: Company,
  fill: fn(Company) -> Nil,
) -> Response {
  let now = timestamp.to_rfc3339(timestamp.system_time(), calendar.utc_offset)
  let record =
    repo.company_record(
      legal_name: c.legal_name,
      uei: c.uei,
      cage: c.cage,
      naics: c.naics,
      website: c.website,
      now:,
    )
  case pds.put(session, teaming.nsid_bid_company, "self", record) {
    Error(reason) -> refused(reason)
    Ok(#(written, session)) -> {
      // The session may hold refreshed tokens; losing them signs the
      // member out early.
      let _ = sessions.save(conn, auth.vault, session)
      fill(c)
      note.info("auth", "company saved", [#("uri", written.uri)])
      answer(Some(Company(..c, at_uri: Some(address(session)))))
    }
  }
}

/// Why the member's server refused the write, in words they can act on.
fn refused(reason: String) -> Response {
  case
    string.contains(reason, "ScopeMissingError"),
    string.split_once(reason, "InvalidRecord")
  {
    True, _ -> account.error(403, sign_in_again)
    False, Ok(#(_, message)) ->
      account.error(400, case string.trim(message) {
        "" -> "Your account's server says this company record isn't valid."
        message -> message
      })
    False, Error(Nil) -> account.error(502, reason)
  }
}

/// The record's address, by handle, as the receipt shows it.
fn address(session: Session) -> String {
  "at://" <> session.handle <> "/" <> teaming.nsid_bid_company <> "/self"
}

fn answer(c: Option(Company)) -> Response {
  wisp.json_response(json.to_string(company.answer_to_json(c)), 200)
}

/// Trimmed, with empty fields as None, and the UEI checked. The legal name
/// is the one field a company needs.
fn clean(c: Company) -> Result(Company, String) {
  let given = fn(value: Option(String)) {
    case option.map(value, string.trim) {
      Some("") | None -> None
      Some(text) -> Some(text)
    }
  }
  let uei = case given(c.uei) {
    None -> Ok(None)
    Some(text) ->
      uei.check(text)
      |> result.map(fn(u) { Some(uei.to_string(u)) })
      |> result.map_error(uei.problem_message)
  }
  case string.trim(c.legal_name), uei {
    "", _ -> Error("Your company's legal name is needed.")
    _, Error(message) -> Error(message)
    name, Ok(uei) ->
      Ok(Company(
        legal_name: name,
        uei:,
        cage: given(c.cage) |> option.map(string.uppercase),
        naics: c.naics
          |> list.map(string.trim)
          |> list.filter(fn(code) { code != "" }),
        website: given(c.website) |> option.map(with_scheme),
        at_uri: None,
      ))
  }
}

/// A website typed without `https://` gets it: the record wants a full URI.
fn with_scheme(site: String) -> String {
  case string.contains(site, "://") {
    True -> site
    False -> "https://" <> site
  }
}

/// The record, read with the lexicon's field names.
fn record_decoder() -> decode.Decoder(Company) {
  let text = decode.optional(decode.string)
  use legal_name <- decode.field("legalName", decode.string)
  use uei <- decode.optional_field("uei", None, text)
  use cage <- decode.optional_field("cageCode", None, text)
  use naics <- decode.optional_field("naics", [], decode.list(decode.string))
  use website <- decode.optional_field("website", None, text)
  decode.success(Company(
    legal_name:,
    uei:,
    cage:,
    naics:,
    website:,
    at_uri: None,
  ))
}
