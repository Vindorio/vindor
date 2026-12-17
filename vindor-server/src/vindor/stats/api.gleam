//// The JSON behind the Stats screens.
////
//// GET /api/stats/index            the six problems, each with one headline number
//// GET /api/stats/problem/<slug>   one page
//// GET /api/stats/sources          every source and what was checked
//// GET /api/stats/review           every item that could not simply be stated, and how it ended up
//// GET /api/stats/review/<id>      the page of one item: the rule and the rows it touched

import gleam/http
import gleam/json.{type Json}
import gleam/list
import gleam/option
import sqlight.{type Connection}
import vindor/stats/ledger
import vindor/stats/pages
import vindor/stats/review_pages
import vindor/stats/screens
import vindor/stats/store
import vindor_core/clock
import vindor_core/stats/catalog
import vindor_core/stats/doc
import wisp.{type Request, type Response}

pub fn handle(req: Request, path: List(String)) -> Response {
  let answer =
    store.with(fn(conn) {
      case req.method, path {
        http.Get, ["index"] -> ok(index(conn))
        http.Get, ["problem", slug] ->
          case pages.find(slug) {
            Ok(page) -> ok(page_json(conn, pages.document(conn, page)))
            Error(Nil) -> error(404, "no such problem")
          }
        http.Get, ["letting"] -> {
          let query = wisp.get_query(req)
          case list.key_find(query, "ccsj"), list.key_find(query, "let") {
            Ok(ccsj), Ok(let_date) ->
              case screens.letting(conn, ccsj, let_date) {
                Ok(document) -> ok(page_json(conn, document))
                Error(Nil) -> error(404, "no such letting")
              }
            _, _ -> error(400, "give ccsj and let")
          }
        }
        http.Get, ["sources"] ->
          ok(
            json.object([
              #("checked_on", json.string(catalog.checked_on)),
              #(
                "sources",
                json.array(ledger.sources(conn), catalog.source_to_json),
              ),
            ]),
          )
        http.Get, ["review"] -> {
          let all = ledger.entries(conn)
          ok(
            json.object([
              #("items", json.array(all, catalog.review_to_json)),
              #("counts", ledger.counts_to_json(ledger.counts(all))),
            ]),
          )
        }
        // An answer about one group of matching names: "same", "different",
        // or "none" to take the answer back.
        http.Post, ["verdict", id, answer] -> {
          let saved = case answer {
            "same" | "different" ->
              store.set_verdict(conn, id, answer, clock.now())
            "none" -> store.set_verdict(conn, id, "", clock.now())
            _ -> Error(Nil)
          }
          case saved {
            Ok(Nil) -> ok(json.object([#("saved", json.bool(True))]))
            Error(Nil) -> error(404, "no such group, or no such answer")
          }
        }
        http.Get, ["review", id] ->
          case review_pages.page(conn, id) {
            Ok(document) -> ok(page_json(conn, document))
            Error(Nil) -> error(404, "no page for that item")
          }
        _, _ -> error(404, "no such endpoint")
      }
    })
  case answer {
    Ok(response) -> response
    Error(message) -> error(500, message)
  }
}

/// A page as JSON, its sources carrying what the data pulls saw.
fn page_json(conn: Connection, document: doc.Document) -> Json {
  doc.to_json(
    doc.Document(..document, sources: ledger.observed(conn, document.sources)),
  )
}

fn index(conn: Connection) -> Json {
  let sources = ledger.sources(conn)
  json.object([
    #(
      "problems",
      json.array(pages.pages, fn(page) {
        let document = pages.document(conn, page)
        json.object([
          #("slug", json.string(page.slug)),
          #("title", json.string(page.title)),
          #("question", json.string(page.question)),
          #(
            "state",
            json.string(case document.state {
              doc.Live -> "live"
              doc.NoData(..) -> "no-data"
              doc.Planned -> "planned"
            }),
          ),
          #("headline", case pages.headline(page, document) {
            Ok(tile) -> doc.tile_to_json(tile)
            Error(Nil) -> json.null()
          }),
          #("deferred", json.int(list.length(document.deferred))),
        ])
      }),
    ),
    #("sources", json.int(list.length(sources))),
    #("live_sources", json.int(list.count(sources, fn(s) { s.live }))),
    #("review", ledger.counts_to_json(ledger.counts(ledger.entries(conn)))),
    #("checked_on", json.string(catalog.checked_on)),
    #(
      "fetched",
      json.preprocessed_array(
        [
          #("TxDOT bids", "txdot_bids_fetched_at"),
          #("Federal awards", "fed_fetched_at"),
          #("Subaward reports", "fed_subawards_fetched_at"),
        ]
        |> list.map(fn(pull) {
          json.object([
            #("label", json.string(pull.0)),
            #("at", json.string(store.meta(conn, pull.1) |> option.unwrap(""))),
          ])
        }),
      ),
    ),
  ])
}

fn ok(body: Json) -> Response {
  wisp.json_response(json.to_string(body), 200)
}

fn error(status: Int, message: String) -> Response {
  wisp.json_response(
    json.to_string(json.object([#("error", json.string(message))])),
    status,
  )
}
