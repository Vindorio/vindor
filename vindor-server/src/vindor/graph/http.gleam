//// The contract graph over HTTP: the `io.vindor.gov.*` queries
//// (lexicons/io/vindor/gov/) and the company page. Public and read-only:
//// no sign-in, never gated. Without a graph file they answer 503.

import gleam/dict
import gleam/float
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import sqlight.{type Connection}
import vindor/embed/model2vec.{type Model}
import vindor/finder/pages
import vindor/finder/store
import vindor/graph
import vindor/graph/companies.{
  type Edge, type Mentor, type Office, type Profile, type Recompete,
}
import vindor/graph/page
import vindor/graph/search.{type Company, type Ctx, type Evidence, type Meaning}
import vindor_core/clock
import vindor_core/finder/notice.{type Notice}
import wisp.{type Request, type Response}

/// Run `read` with the graph open. `Error` when there is no graph file, or
/// its descriptions have no vectors yet (`make graph-vectors`).
pub fn with(
  app: Connection,
  model: Model,
  path: String,
  read: fn(Ctx) -> a,
) -> Result(a, Nil) {
  graph.with(path, fn(conn) {
    case dict.get(graph.meta(conn), "vectors") {
      Ok("0") | Error(Nil) -> Error(Nil)
      Ok(_) ->
        Ok(read(search.Ctx(app:, graph: conn, model:, today: clock.today())))
    }
  })
  |> result.flatten
}

/// GET /xrpc/io.vindor.gov.<method>
pub fn handle(
  req: Request,
  method: String,
  app: Connection,
  model: Model,
  path: String,
) -> Response {
  let params = wisp.get_query(req)
  let limit =
    first(params, "limit")
    |> option.then(fn(s) { option.from_result(int.parse(s)) })
    |> option.unwrap(20)
    |> int.clamp(1, 50)
  let answer =
    with(app, model, path, fn(ctx) {
      case method {
        "searchCompanies" -> search_companies(ctx, params, limit)
        "getCompany" ->
          case first(params, "uei") {
            None -> error(400, "InvalidRequest", "uei is required")
            Some(uei) ->
              case companies.profile(ctx, uei) {
                None -> error(400, "NotFound", "no such company")
                Some(p) -> ok(profile_json(p))
              }
          }
        "findRecompetes" ->
          with_meaning(ctx, params, fn(m) {
            ok(
              json.object([
                #(
                  "recompetes",
                  json.array(
                    companies.recompetes(ctx, m, limit),
                    recompete_json,
                  ),
                ),
              ]),
            )
          })
        "findOffices" ->
          with_meaning(ctx, params, fn(m) {
            ok(
              json.object([
                #(
                  "offices",
                  json.array(companies.offices(ctx, m, limit), office_json),
                ),
              ]),
            )
          })
        "findMentors" ->
          with_meaning(ctx, params, fn(m) {
            ok(
              json.object([
                #(
                  "mentors",
                  json.array(companies.mentors(ctx, m, limit), mentor_json),
                ),
              ]),
            )
          })
        "suggestNaics" ->
          with_meaning(ctx, params, fn(m) {
            ok(
              json.object([
                #(
                  "industries",
                  json.array(companies.industries(ctx, m), fn(i) {
                    json.object([
                      #("code", json.string(i.code)),
                      #("title", json.string(i.title)),
                      #("closeNotices", json.int(i.close_notices)),
                      #("closeAwards", json.int(i.close_awards)),
                    ])
                  }),
                ),
              ]),
            )
          })
        _ -> error(404, "MethodNotImplemented", "unknown method")
      }
    })
  case answer {
    Ok(response) -> response
    Error(Nil) ->
      error(
        503,
        "GraphNotLoaded",
        "this copy of Vindor has no contract graph loaded",
      )
  }
}

/// `role`: prime (who subs out work like this), winner (who wins it as a
/// prime) or sub (who gets hired for it). Searched by `q`, or by a
/// notice's own meaning with `notice`.
fn search_companies(
  ctx: Ctx,
  params: List(#(String, String)),
  limit: Int,
) -> Response {
  let role = first(params, "role") |> option.unwrap("prime")
  let run = fn(m: Meaning) {
    case role {
      "prime" -> Ok(companies.primes(ctx, m, limit))
      "winner" -> Ok(companies.winners(ctx, m, limit))
      "sub" -> Ok(companies.subs(ctx, m, limit))
      _ -> Error(Nil)
    }
  }
  let respond = fn(m: Meaning) {
    case run(m) {
      Error(Nil) -> error(400, "InvalidRequest", "role is prime, winner or sub")
      Ok(found) ->
        ok(
          json.object([
            #("role", json.string(role)),
            #("companies", json.array(found, company_json)),
          ]),
        )
    }
  }
  case first(params, "notice") {
    Some(id) ->
      case store.notice(ctx.app, id) {
        Error(Nil) -> error(400, "NotFound", "no such notice")
        Ok(notice) ->
          case notice_meaning(ctx, notice) {
            Error(Nil) ->
              error(400, "NotFound", "none of that notice's words are known")
            Ok(m) -> respond(m)
          }
      }
    None -> with_meaning(ctx, params, respond)
  }
}

pub fn notice_meaning(ctx: Ctx, notice: Notice) -> Result(Meaning, Nil) {
  search.notice_meaning(ctx, notice.contract.title, notice.contract.naics)
}

fn with_meaning(
  ctx: Ctx,
  params: List(#(String, String)),
  next: fn(Meaning) -> Response,
) -> Response {
  case first(params, "q") {
    None -> error(400, "InvalidRequest", "q is required")
    Some(q) ->
      case search.meaning(ctx, q) {
        Error(Nil) ->
          error(400, "InvalidRequest", "none of the words in q are known")
        Ok(m) -> next(m)
      }
  }
}

/// GET /company/:uei
pub fn company_page(
  app: Connection,
  model: Model,
  path: String,
  uei: String,
) -> Response {
  case with(app, model, path, companies.profile(_, uei)) {
    Ok(Some(profile)) ->
      wisp.html_response(page.company(profile), 200)
      |> wisp.set_header("cache-control", "public, max-age=300")
    _ -> wisp.html_response(pages.missing(), 404)
  }
}

/// Who does this kind of work, for a notice's page. "" without a graph.
pub fn doers(
  app: Connection,
  model: Model,
  path: String,
  notice: Notice,
) -> String {
  with(app, model, path, fn(ctx) {
    case notice_meaning(ctx, notice) {
      Error(Nil) -> ""
      Ok(m) ->
        page.doers(
          winners: companies.winners(ctx, m, 4),
          primes: companies.primes(ctx, m, 4),
          subs: companies.subs(ctx, m, 4),
        )
    }
  })
  |> result.unwrap("")
}

/// Primes that sub out work like a notice's, or like some words: the
/// `primes` of `io.vindor.teaming.searchPartners`. [] without a graph.
pub fn primes_for(
  app: Connection,
  model: Model,
  path: String,
  notice: Option(Notice),
  q: Option(String),
) -> List(Json) {
  with(app, model, path, fn(ctx) {
    let meaning = case notice, q {
      Some(n), _ -> notice_meaning(ctx, n)
      None, Some(q) -> search.meaning(ctx, q)
      None, None -> Error(Nil)
    }
    case meaning {
      Error(Nil) -> []
      Ok(m) ->
        companies.primes(ctx, m, 5)
        |> list.map(fn(c) {
          json.object([
            #("kind", json.string("prime")),
            #("uei", json.string(c.uei)),
            #("name", json.string(c.name)),
            #("score", json.int(c.score)),
            #("reasons", json.array(c.reasons, json.string)),
          ])
        })
    }
  })
  |> result.unwrap([])
}

// --- JSON (shapes from lexicons/io/vindor/gov) ----------------------------------

pub fn evidence_json(e: Evidence) -> Json {
  json.object(
    list.flatten([
      [
        #("ref", json.string(e.ref)),
        #("text", json.string(e.text)),
        #("closeness", json.int(percent(e.closeness))),
      ],
      opt("date", e.date),
      opt("office", e.office),
    ]),
  )
}

pub fn company_json(c: Company) -> Json {
  json.object(
    list.flatten([
      [
        #("uei", json.string(c.uei)),
        #("name", json.string(c.name)),
        #("score", json.int(c.score)),
        #("evidence", json.array(c.evidence, evidence_json)),
        #("reasons", json.array(c.reasons, json.string)),
      ],
      case c.small {
        Some(small) -> [#("small", json.bool(small))]
        None -> []
      },
      opt("parent", c.parent),
    ]),
  )
}

fn recompete_json(r: Recompete) -> Json {
  json.object(
    list.flatten([
      [
        #("awardKey", json.string(r.award_key)),
        #("piid", json.string(r.piid)),
        #("description", json.string(r.description)),
        #("incumbent", json.string(r.incumbent)),
        #("endDate", json.string(r.end_date)),
        #("closeness", json.int(percent(r.closeness))),
        #("subs", json.array(r.subs, json.string)),
        #(
          "notices",
          json.array(r.notices, fn(n) {
            json.object([
              #("notice", json.string(n.0)),
              #("title", json.string(n.1)),
              #("confidence", json.string(n.2)),
            ])
          }),
        ),
      ],
      opt("incumbentUei", r.incumbent_uei),
      opt("officeCode", r.office_code),
      opt("office", r.office),
      opt("agency", r.agency),
    ]),
  )
}

fn office_json(o: Office) -> Json {
  let share = fn(key, value: Option(Float)) {
    case value {
      Some(x) -> [#(key, json.int(percent(x)))]
      None -> []
    }
  }
  json.object(
    list.flatten([
      [
        #("code", json.string(o.code)),
        #("name", json.string(o.name)),
        #("matchingAwards", json.int(o.matches)),
        #("openNotices", json.int(o.open_notices)),
      ],
      opt("agency", o.agency),
      share("setAsidePercent", o.set_aside_share),
      share("smallPercent", o.small_share),
      share("newcomerPercent", o.newcomer_share),
      case o.median_offers {
        Some(x) -> [#("medianOffers", json.int(float.round(x)))]
        None -> []
      },
    ]),
  )
}

fn mentor_json(m: Mentor) -> Json {
  json.object([
    #("mentor", company_json(m.company)),
    #(
      "proteges",
      json.array(m.proteges, fn(p) {
        json.object(
          list.flatten([
            [#("name", json.string(p.name)), #("uei", json.string(p.uei))],
            opt("naics", p.naics),
          ]),
        )
      }),
    ),
  ])
}

pub fn edge_json(e: Edge) -> Json {
  json.object(
    list.flatten([
      [
        #("kind", json.string(e.kind)),
        #("direction", json.string(e.direction)),
        #("otherKind", json.string(e.other_kind)),
        #("other", json.string(e.other)),
        #("otherName", json.string(e.other_name)),
        // Every edge today is a government record naming both sides.
        #("confidence", json.string("confirmed")),
        #("count", json.int(e.count)),
      ],
      opt("lastDate", e.last),
    ]),
  )
}

fn profile_json(p: Profile) -> Json {
  json.object(
    list.flatten([
      [
        #("uei", json.string(p.uei)),
        #("name", json.string(p.name)),
        #("awardsWon", json.int(p.awards_won)),
        #("subawardsGiven", json.int(p.subs_given)),
        #("subawardsReceived", json.int(p.subs_got)),
        #("edges", json.array(p.edges, edge_json)),
        #("awards", json.array(p.awards, evidence_json)),
        #(
          "closeOpenNotices",
          json.array(p.open_notices, fn(n) {
            json.object([
              #("notice", json.string(n.0)),
              #("title", json.string(n.1)),
              #("closeness", json.int(percent(n.2))),
            ])
          }),
        ),
        #("similar", json.array(p.similar, company_json)),
      ],
      case p.small {
        Some(small) -> [#("small", json.bool(small))]
        None -> []
      },
      opt("parent", p.parent),
    ]),
  )
}

fn percent(x: Float) -> Int {
  float.round(x *. 100.0)
}

fn opt(key: String, value: Option(String)) -> List(#(String, Json)) {
  case value {
    Some(v) -> [#(key, json.string(v))]
    None -> []
  }
}

fn ok(body: Json) -> Response {
  wisp.json_response(json.to_string(body), 200)
}

fn error(status: Int, name: String, message: String) -> Response {
  json.object([
    #("error", json.string(name)),
    #("message", json.string(message)),
  ])
  |> json.to_string
  |> wisp.json_response(status)
}

fn first(params: List(#(String, String)), key: String) -> Option(String) {
  list.key_find(params, key)
  |> option.from_result
  |> option.then(fn(value) {
    case string.trim(value) {
      "" -> None
      trimmed -> Some(trimmed)
    }
  })
}
