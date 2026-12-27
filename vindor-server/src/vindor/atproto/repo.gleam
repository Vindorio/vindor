//// Writes to a member's own repo on their PDS, as the member, and reads
//// one record back.
////
//// Every call returns the session as well: it may carry refreshed tokens or
//// a new DPoP nonce, and the caller must save it.

import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import vindor/atproto/note
import vindor/atproto/oauth.{type Config, type Session}
import vindor_core/atproto/build
import vindor_core/atproto/teaming

/// What the member's server says it stored.
pub type Written {
  Written(uri: String, cid: String)
}

/// `com.atproto.repo.putRecord`: create or replace the record at `rkey`.
pub fn put(
  config: Config,
  session: Session,
  collection: String,
  rkey: String,
  record: Json,
) -> Result(#(Written, Session), String) {
  call(config, session, "com.atproto.repo.putRecord", [
    #("repo", json.string(session.did)),
    #("collection", json.string(collection)),
    #("rkey", json.string(rkey)),
    #("record", record),
  ])
}

/// A record as the member's server holds it: where it lives, and its value.
pub type Stored {
  Stored(uri: String, value: Dynamic)
}

/// `com.atproto.repo.getRecord`: the record at `rkey`, or None when there
/// is none yet (the server's RecordNotFound, or a 404).
pub fn get(
  config: Config,
  session: Session,
  collection: String,
  rkey: String,
) -> Result(#(Option(Stored), Session), String) {
  let nsid = "com.atproto.repo.getRecord"
  use #(answer, session) <- result.try(
    oauth.query(config, session, nsid, [
      #("repo", session.did),
      #("collection", collection),
      #("rkey", rkey),
    ])
    |> logged(session, nsid),
  )
  case answer.status, answer.error {
    200, _ ->
      json.parse(answer.body, {
        use uri <- decode.field("uri", decode.string)
        use value <- decode.field("value", decode.dynamic)
        decode.success(Stored(uri:, value:))
      })
      |> result.map(fn(record) { #(Some(record), session) })
      |> result.replace_error(
        "Your account's server sent a record we can't read.",
      )
    _, "RecordNotFound" | 400, "" | 404, _ -> Ok(#(None, session))
    status, error ->
      Error(
        "Your account's server refused the read: "
        <> case error {
          "" -> "HTTP " <> int.to_string(status)
          _ -> error
        },
      )
      |> logged(session, nsid)
  }
}

/// `com.atproto.repo.createRecord`: a new record with a server-chosen key.
pub fn create(
  config: Config,
  session: Session,
  collection: String,
  record: Json,
) -> Result(#(Written, Session), String) {
  call(config, session, "com.atproto.repo.createRecord", [
    #("repo", json.string(session.did)),
    #("collection", json.string(collection)),
    #("record", record),
  ])
}

/// `com.atproto.repo.deleteRecord`.
pub fn delete(
  config: Config,
  session: Session,
  collection: String,
  rkey: String,
) -> Result(Session, String) {
  oauth.procedure(
    config,
    session,
    "com.atproto.repo.deleteRecord",
    json.object([
      #("repo", json.string(session.did)),
      #("collection", json.string(collection)),
      #("rkey", json.string(rkey)),
    ]),
  )
  |> result.map(fn(done) { done.1 })
  |> logged(session, "com.atproto.repo.deleteRecord")
}

fn call(
  config: Config,
  session: Session,
  nsid: String,
  body: List(#(String, Json)),
) -> Result(#(Written, Session), String) {
  use #(response, session) <- result.try(
    oauth.procedure(config, session, nsid, json.object(body))
    |> logged(session, nsid),
  )
  let field = fn(name) {
    json.parse(response, decode.at([name], decode.string))
    |> result.unwrap("")
  }
  Ok(#(Written(uri: field("uri"), cid: field("cid")), session))
}

/// The last part of an at:// URI: the record's key.
pub fn rkey_of(uri: String) -> String {
  string.split(uri, "/") |> list.last |> result.unwrap("")
}

fn logged(
  outcome: Result(a, String),
  session: Session,
  nsid: String,
) -> Result(a, String) {
  case outcome {
    Ok(_) -> Nil
    Error(reason) ->
      note.warning("auth", "write to the member's server failed", [
        #("did", session.did),
        #("nsid", nsid),
        #("reason", reason),
      ])
  }
  outcome
}

// --- records (shapes from lexicons/io/vindor/teaming) --------------------------

/// An `io.vindor.teaming.profile` record, always at rkey `self`.
pub fn profile_record(
  name name: String,
  capabilities capabilities: Option(String),
  naics naics: List(String),
  states states: List(String),
  certifications certifications: List(String),
  first_contract first_contract: Bool,
  now now: String,
) -> Json {
  json.object(
    list.flatten([
      [
        #("$type", json.string(teaming.nsid_profile)),
        #("name", json.string(string.slice(name, 0, 64))),
      ],
      case capabilities {
        Some(text) -> [
          #("capabilities", json.string(string.slice(text, 0, 1000))),
        ]
        None -> []
      },
      [
        #(
          "naics",
          naics
            |> list.filter(fn(code) { sized(code, 2, 6) })
            |> list.take(20)
            |> json.array(json.string),
        ),
        #(
          "certifications",
          json.array(list.take(certifications, 10), json.string),
        ),
        #(
          "states",
          states
            |> list.map(string.uppercase)
            |> list.filter(fn(code) { sized(code, 2, 2) })
            |> list.take(60)
            |> json.array(json.string),
        ),
        #("firstContract", json.bool(first_contract)),
        #("createdAt", json.string(now)),
      ],
    ]),
  )
}

/// An `io.vindor.teaming.lookingFor` record on one notice: "I'm going for
/// this, as `offering`". What is sought follows from that: a prime wants
/// subs, a sub wants a prime, anyone else wants a partner.
pub fn looking_for_record(
  offering offering: String,
  summary summary: String,
  notice_id notice_id: String,
  naics naics: List(String),
  states states: List(String),
  expires_at expires_at: Option(String),
  now now: String,
) -> Json {
  let seeking = case offering {
    "prime" -> "sub"
    "sub" -> "prime"
    _ -> "partner"
  }
  json.object(
    list.flatten([
      [
        #("$type", json.string(teaming.nsid_looking_for)),
        #("offering", json.string(offering)),
        #("seeking", json.string(seeking)),
        #("notice", json.object([#("noticeId", json.string(notice_id))])),
        #("summary", json.string(string.slice(summary, 0, 1000))),
        #(
          "naics",
          naics
            |> list.filter(fn(code) { sized(code, 2, 6) })
            |> list.take(20)
            |> json.array(json.string),
        ),
        #(
          "states",
          states
            |> list.map(string.uppercase)
            |> list.filter(fn(code) { sized(code, 2, 2) })
            |> list.take(60)
            |> json.array(json.string),
        ),
      ],
      case expires_at {
        Some(at) -> [#("expiresAt", json.string(at))]
        None -> []
      },
      [#("createdAt", json.string(now))],
    ]),
  )
}

/// An `io.vindor.teaming.interest` record: "I'm in" on the post at
/// `subject`, offering `offering`, with an optional `note`.
pub fn interest_record(
  subject subject: String,
  offering offering: String,
  note note: Option(String),
  now now: String,
) -> Json {
  json.object(
    list.flatten([
      [
        #("$type", json.string(teaming.nsid_interest)),
        #("subject", json.string(subject)),
        #("offering", json.string(offering)),
      ],
      case note {
        Some(n) -> [#("note", json.string(string.slice(n, 0, 1000)))]
        None -> []
      },
      [#("createdAt", json.string(now))],
    ]),
  )
}

/// An `io.vindor.teaming.team` record: the lead's declaration of who is
/// on the team, and its status in the bid lifecycle.
pub fn team_record(
  name name: String,
  notice_id notice_id: Option(String),
  lead_role lead_role: Option(String),
  members members: List(#(String, String)),
  status status: String,
  now now: String,
) -> Json {
  json.object(
    list.flatten([
      [
        #("$type", json.string(teaming.nsid_team)),
        #("name", json.string(string.slice(name, 0, 64))),
      ],
      case notice_id {
        Some(id) -> [
          #("notice", json.object([#("noticeId", json.string(id))])),
        ]
        None -> []
      },
      case lead_role {
        Some(role) -> [#("leadRole", json.string(role))]
        None -> []
      },
      [
        #(
          "members",
          json.array(members, fn(m) {
            json.object([
              #("did", json.string(m.0)),
              #("role", json.string(m.1)),
            ])
          }),
        ),
        #("status", json.string(status)),
        #("createdAt", json.string(now)),
      ],
    ]),
  )
}

/// An `io.vindor.teaming.membership` record: "I accept my place on this
/// team." Delete it to leave.
pub fn membership_record(team team: String, now now: String) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_membership)),
    #("team", json.string(team)),
    #("createdAt", json.string(now)),
  ])
}

/// An `io.vindor.alternatives.follow` record: the author follows (`intent`
/// "follow") or offers to team up on ("team") the entry at `subject`.
pub fn follow_record(
  subject subject: String,
  intent intent: String,
  now now: String,
) -> Json {
  json.object([
    #("$type", json.string(teaming.nsid_follow)),
    #("subject", json.string(subject)),
    #("intent", json.string(intent)),
    #("createdAt", json.string(now)),
  ])
}

/// An `io.vindor.build.link` record: a repo, issue, demo or doc for it.
pub fn link_record(
  subject subject: String,
  url url: String,
  title title: Option(String),
  kind kind: String,
  now now: String,
) -> Json {
  let title = case title {
    Some(t) -> [#("title", json.string(t))]
    None -> []
  }
  json.object(
    list.flatten([
      [
        #("$type", json.string(build.nsid_link)),
        #("subject", json.string(subject)),
        #("url", json.string(url)),
      ],
      title,
      [#("kind", json.string(kind)), #("createdAt", json.string(now))],
    ]),
  )
}

/// An `io.vindor.build.update` record: a short note on how it is going.
pub fn update_record(
  subject subject: String,
  text text: String,
  now now: String,
) -> Json {
  json.object([
    #("$type", json.string(build.nsid_update)),
    #("subject", json.string(subject)),
    #("text", json.string(text)),
    #("createdAt", json.string(now)),
  ])
}

/// An `io.vindor.bid.company` record, always at rkey `self`
/// (lexicons/io/vindor/bid/company.json in rookery). Empty fields are left
/// out; each is cut to the lexicon's length.
pub fn company_record(
  legal_name legal_name: String,
  uei uei: Option(String),
  cage cage: Option(String),
  naics naics: List(String),
  website website: Option(String),
  now now: String,
) -> Json {
  let optional = fn(name, value, max) {
    case value {
      Some(text) -> [#(name, json.string(string.slice(text, 0, max)))]
      None -> []
    }
  }
  json.object(
    list.flatten([
      [
        #("$type", json.string(teaming.nsid_bid_company)),
        #("legalName", json.string(string.slice(legal_name, 0, 300))),
      ],
      optional("uei", uei, 12),
      optional("cageCode", cage, 5),
      [
        #(
          "naics",
          naics
            |> list.filter(fn(code) { sized(code, 2, 6) })
            |> list.take(100)
            |> json.array(json.string),
        ),
      ],
      optional("website", website, 2000),
      [#("createdAt", json.string(now))],
    ]),
  )
}

fn sized(text: String, min: Int, max: Int) -> Bool {
  let length = string.length(text)
  length >= min && length <= max
}
