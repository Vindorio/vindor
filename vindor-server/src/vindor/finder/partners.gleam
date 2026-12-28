//// `io.vindor.teaming.searchPartners` and `io.vindor.teaming.getNotice`:
//// who to team with, from what members have published.
////
//// The candidates are members' "I'm going for this" posts and profiles,
//// read from the network into the board (`vindor/atproto/board`). Scoring
//// is pure: every point comes with a reason a person can read. Companies
//// from public subaward data (`primes`) join when the contract graph is in
//// (docs/prd/finder-and-graph.md, stage C2); until then that list is empty.

import gleam/dict
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/string
import gleam/time/timestamp
import sqlight.{type Connection}
import vindor/atproto/board
import vindor/finder/store
import vindor_core/finder/notice.{type Notice}
import vindor_core/finder/setaside

pub type Params {
  Params(
    /// A notice id. Supplies the industry code, set-aside and state when
    /// those aren't given.
    notice: Option(String),
    naics: List(String),
    states: List(String),
    /// The role the searcher wants filled.
    seeking: Option(String),
    /// The searcher's own certifications.
    certifications: List(String),
    q: Option(String),
    limit: Int,
  )
}

pub type Query {
  Query(
    notice: Option(Notice),
    naics: List(String),
    states: List(String),
    seeking: Option(String),
    certifications: List(String),
    /// Lowercased free-text terms.
    terms: List(String),
    /// RFC 3339; posts that expired before this are left out.
    now: String,
  )
}

/// A member: one of their posts with their profile, or the profile alone
/// when they haven't posted.
pub type Member {
  Member(
    did: String,
    name: String,
    post: Option(String),
    offering: Option(String),
    notice_id: Option(String),
    naics: List(String),
    states: List(String),
    certifications: List(String),
    first_contract: Bool,
    text: String,
    expires_at: Option(String),
  )
}

pub type Scored {
  Scored(member: Member, score: Int, reasons: List(String))
}

pub type Found {
  Found(notice: Option(Notice), members: List(Scored))
}

/// Members worth talking to, best first. `now` is RFC 3339.
pub fn search(conn: Connection, params: Params, now: String) -> Found {
  let notice =
    option.then(params.notice, fn(id) {
      option.from_result(store.notice(conn, id))
    })
  let query =
    Query(
      notice: None,
      naics: params.naics,
      states: list.map(params.states, string.uppercase),
      seeking: params.seeking,
      certifications: params.certifications,
      terms: terms(params.q),
      now:,
    )
    |> with_notice(notice)
  Found(
    notice:,
    members: candidates(conn, now)
      |> list.filter_map(fn(m) { option.to_result(score(query, m), Nil) })
      |> rank(params.limit),
  )
}

/// Every active member's posts, plus the profiles of members who haven't
/// posted. Fine while members number in the hundreds; filter in SQL when
/// that grows.
pub fn candidates(conn: Connection, now: String) -> List(Member) {
  let profiles =
    board.members(conn)
    |> list.map(fn(m) { #(m.did, m) })
    |> dict.from_list
  let posts = board.posts(conn, None, Some(now))
  let from_posts =
    list.map(posts, fn(p) {
      let profile = dict.get(profiles, p.did) |> result.map(fn(m) { m.profile })
      let capabilities =
        profile
        |> result.map(fn(pr) { option.unwrap(pr.capabilities, "") })
        |> result.unwrap("")
      Member(
        did: p.did,
        name: p.name
          |> option.lazy_or(fn() { p.handle })
          |> option.unwrap(p.did),
        post: Some(p.uri),
        offering: Some(p.post.offering),
        notice_id: option.map(p.post.notice, fn(n) { n.notice_id }),
        naics: p.post.naics,
        states: p.post.states,
        certifications: profile
          |> result.map(fn(pr) { pr.certifications })
          |> result.unwrap([]),
        first_contract: profile
          |> result.map(fn(pr) { pr.first_contract == Some(True) })
          |> result.unwrap(False),
        text: p.post.summary <> " " <> capabilities,
        expires_at: p.post.expires_at,
      )
    })
  let posted = list.map(posts, fn(p) { p.did })
  let from_profiles =
    dict.values(profiles)
    |> list.filter(fn(m) { !list.contains(posted, m.did) })
    |> list.sort(fn(a, b) { string.compare(a.did, b.did) })
    |> list.map(fn(m) {
      Member(
        did: m.did,
        name: m.profile.name,
        post: None,
        offering: None,
        notice_id: None,
        naics: m.profile.naics,
        states: m.profile.states,
        certifications: m.profile.certifications,
        first_contract: m.profile.first_contract == Some(True),
        text: option.unwrap(m.profile.capabilities, ""),
        expires_at: None,
      )
    })
  list.append(from_posts, from_profiles)
}

/// A notice fills in the industry code and state when the searcher didn't
/// give them.
pub fn with_notice(query: Query, notice: Option(Notice)) -> Query {
  case notice {
    None -> query
    Some(n) ->
      Query(
        ..query,
        notice: Some(n),
        naics: case query.naics, n.contract.naics {
          [], "" -> []
          [], code -> [code]
          given, _ -> given
        },
        states: case query.states, n.contract.state {
          [], "" -> []
          [], state -> [state]
          given, _ -> given
        },
      )
  }
}

pub fn score(query: Query, m: Member) -> Option(Scored) {
  let notice = same_notice(query, m)
  let naics = naics_fit(query.naics, m.naics)
  let text = text_fit(query.terms, m.text)
  // Role, eligibility and location only lift a member who is relevant in
  // the first place: same notice, overlapping industry, or a text match.
  let relevant = notice.0 > 0 || naics.0 > 0 || text.0 > 0
  case is_expired(m.expires_at, query.now), relevant {
    True, _ | _, False -> None
    False, True -> {
      let parts = [
        notice,
        role_fit(query, m),
        naics,
        set_aside_fit(query, m),
        state_fit(query.states, m.states),
        text,
        case m.first_contract {
          True -> #(0, ["also working toward a first contract"])
          False -> #(0, [])
        },
      ]
      let score = list.fold(parts, 0, fn(acc, p) { acc + p.0 })
      case score > 0 {
        True ->
          Some(Scored(
            member: m,
            score:,
            reasons: list.flat_map(parts, fn(p) { p.1 }),
          ))
        False -> None
      }
    }
  }
}

pub fn rank(scored: List(Scored), limit: Int) -> List(Scored) {
  scored
  |> list.sort(fn(a, b) { int.compare(b.score, a.score) })
  |> list.take(limit)
}

// --- parts ----------------------------------------------------------------------

fn same_notice(query: Query, m: Member) -> #(Int, List(String)) {
  case query.notice, m.notice_id {
    Some(n), Some(id) if n.contract.id == id -> #(50, ["posted on this notice"])
    _, _ -> #(0, [])
  }
}

fn role_fit(query: Query, m: Member) -> #(Int, List(String)) {
  case query.seeking, m.offering {
    Some(wanted), Some(offered) if wanted == offered -> #(30, [
      "offers to be " <> article(offered) <> " " <> offered,
    ])
    _, _ -> #(0, [])
  }
}

/// Best industry overlap: the same 6-digit code, the same 4-digit industry
/// group, or the same 2-digit sector.
pub fn naics_fit(
  wanted: List(String),
  have: List(String),
) -> #(Int, List(String)) {
  list.fold(wanted, #(0, []), fn(best, w) {
    list.fold(have, best, fn(best, h) {
      let candidate = case
        w == h,
        prefix(w, 4) == prefix(h, 4),
        prefix(w, 2) == prefix(h, 2)
      {
        True, _, _ -> #(25, ["same NAICS " <> h])
        False, True, _ if w != "" -> #(15, [
          "related NAICS " <> h <> " (same industry group as " <> w <> ")",
        ])
        False, False, True if w != "" -> #(5, [
          "same NAICS sector " <> prefix(h, 2),
        ])
        _, _, _ -> #(0, [])
      }
      case candidate.0 > best.0 {
        True -> candidate
        False -> best
      }
    })
  })
}

fn set_aside_fit(query: Query, m: Member) -> #(Int, List(String)) {
  let set_aside =
    option.then(query.notice, fn(n) {
      option.from_result(setaside.normalize(n.contract.set_aside))
    })
  case m.offering, set_aside {
    // Eligibility only matters for whoever leads the bid.
    Some("prime"), Some(code) ->
      case setaside.eligibility(m.certifications, Some(code)) {
        setaside.Eligible(cert) -> #(20, [
          string.uppercase(cert) <> ": can prime this " <> setaside.label(code),
        ])
        setaside.NotEligible(_) -> #(-15, [
          "not eligible to prime this " <> setaside.label(code),
        ])
        setaside.Open | setaside.Unknown(_) -> #(0, [])
      }
    _, _ -> #(0, [])
  }
}

fn state_fit(wanted: List(String), have: List(String)) -> #(Int, List(String)) {
  case list.find(wanted, list.contains(have, _)) {
    Ok(state) -> #(10, ["works in " <> state])
    Error(_) -> #(0, [])
  }
}

fn text_fit(terms: List(String), text: String) -> #(Int, List(String)) {
  let text = string.lowercase(text)
  case list.filter(terms, string.contains(text, _)) {
    [] -> #(0, [])
    hits -> #(int.min(15, 5 * list.length(hits)), [
      "mentions " <> string.join(hits, ", "),
    ])
  }
}

fn is_expired(expires_at: Option(String), now: String) -> Bool {
  case expires_at {
    None -> False
    Some(exp) ->
      case timestamp.parse_rfc3339(exp), timestamp.parse_rfc3339(now) {
        Ok(e), Ok(n) -> timestamp.compare(e, n) == order.Lt
        _, _ -> False
      }
  }
}

/// Free text as lowercase words of three letters or more.
pub fn terms(q: Option(String)) -> List(String) {
  case q {
    None -> []
    Some(text) ->
      text
      |> string.lowercase
      |> string.split(" ")
      |> list.map(string.trim)
      |> list.filter(fn(t) { string.length(t) >= 3 })
      |> list.unique
  }
}

fn prefix(code: String, n: Int) -> String {
  case string.length(code) >= n {
    True -> string.slice(code, 0, n)
    False -> code
  }
}

fn article(role: String) -> String {
  case role {
    "a" <> _ | "e" <> _ | "i" <> _ | "o" <> _ | "u" <> _ -> "an"
    _ -> "a"
  }
}

// --- JSON (shapes from lexicons/io/vindor/teaming) --------------------------------

/// The answer to searchPartners. `primes` are companies that subcontract
/// this kind of work, from the contract graph; none without one.
pub fn found_json(found: Found, primes: List(Json)) -> Json {
  json.object(
    list.flatten([
      case found.notice {
        Some(n) -> [#("notice", notice.to_json(n))]
        None -> []
      },
      [
        #("members", json.array(found.members, scored_json)),
        #("primes", json.preprocessed_array(primes)),
      ],
    ]),
  )
}

fn scored_json(s: Scored) -> Json {
  let m = s.member
  json.object(
    list.flatten([
      [
        #("kind", json.string("member")),
        #("did", json.string(m.did)),
        #("name", json.string(m.name)),
      ],
      case m.post {
        Some(uri) -> [#("post", json.string(uri))]
        None -> []
      },
      [
        #("score", json.int(s.score)),
        #("reasons", json.array(s.reasons, json.string)),
      ],
    ]),
  )
}

/// The answer to getNotice: the notice, and the at:// addresses of the
/// posts and teams on it.
pub fn notice_json(conn: Connection, id: String) -> Result(Json, Nil) {
  use n <- result.map(store.notice(conn, id))
  json.object([
    #("notice", notice.to_json(n)),
    #(
      "posts",
      json.array(board.posts(conn, Some(id), None), fn(p) { json.string(p.uri) }),
    ),
    #("teams", json.array(board.team_uris(conn, id), json.string)),
  ])
}
