//// The build wall: failed government systems from We Could've Built That,
//// and the members building the open version of each. Plain pages built on
//// the server, with forms; no script.
////
//// GET  /build                  the wall: each project with its counts, and
////                              the newest updates across the wall
//// GET  /build/:slug            one project: who is building it, links, updates;
////                              forms when signed in
//// POST /build/:slug/join       write an `io.vindor.build.join` in your account
//// POST /build/:slug/leave      delete your join records on it
//// POST /build/:slug/links      write an `io.vindor.build.link`
//// POST /build/:slug/updates    write an `io.vindor.build.update`
////
//// Every write goes to the member's own repository (`vindor/atproto/repo`)
//// and then into the local log, so the page shows it at once; the stream
//// brings everyone else's. Everything shown from the database is escaped.

import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import sqlight.{type Connection}
import vindor/atproto/account.{type Auth}
import vindor/atproto/board
import vindor/atproto/going.{type Pds}
import vindor/atproto/log
import vindor/atproto/note
import vindor/atproto/oauth.{type Session}
import vindor/atproto/repo
import vindor/atproto/sessions
import vindor/finder/pages.{esc}
import vindor_core/atproto/build.{type Project}
import vindor_core/clock
import wisp.{type Request, type Response}

const wall_title = "Build: the open version of government software that failed"

const wall_subhead = "Each of these systems failed the people it was for. Pick one, say you're building it, and post what you've got. Every entry on We Could've Built That is sourced; everything here is a record in its author's own account."

// --- pages ----------------------------------------------------------------------

/// GET /build
pub fn wall_page(
  req: Request,
  conn: Connection,
  auth: Option(Auth),
) -> Response {
  let me = viewer(req, conn, auth)
  let cards =
    list.map(build.wall, fn(p) {
      let #(builders, links, updates) =
        board.build_counts(conn, build.subject_of(p.slug))
      string.concat([
        "<li class=\"build-card\"><h3><a href=\"/build/",
        esc(p.slug),
        "\">",
        esc(p.title),
        "</a></h3><p class=\"build-agency\">",
        esc(p.agency),
        "</p><p class=\"build-counts\">",
        count(builders, "builder", "builders"),
        " · ",
        count(links, "link", "links"),
        " · ",
        count(updates, "update", "updates"),
        "</p></li>\n",
      ])
    })
  let recent = board.build_updates(conn, None, 20)
  let body =
    string.concat([
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<p class=\"landing-eyebrow\">Build</p><h1>",
      esc("Government software that failed. Build the open version."),
      "</h1><p class=\"landing-sub\">",
      esc(wall_subhead),
      " <a href=\"",
      esc(build.wcbt),
      "\">We Could've Built That</a>.</p>",
      "</div></section>\n",
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<h2>The wall</h2><ul class=\"build-wall\">\n",
      string.concat(cards),
      "</ul></div></section>\n",
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<h2>Latest</h2>",
      case recent {
        [] -> "<p>No updates yet. Be the first: pick a project above.</p>"
        _ -> updates_list(recent, show_project: True)
      },
      "</div></section>\n",
    ])
  layout(wall_title, wall_subhead, "/build", me, body)
  |> wisp.html_response(200)
}

/// GET /build/:slug
pub fn project_page(
  req: Request,
  conn: Connection,
  auth: Option(Auth),
  slug: String,
) -> Response {
  use p <- known(slug)
  let me = viewer(req, conn, auth)
  let subject = build.subject_of(p.slug)
  let builders = board.build_joins(conn, subject)
  let links = board.build_links(conn, subject)
  let updates = board.build_updates(conn, Some(subject), 50)
  let mine = case me {
    Some(session) -> board.own_build_joins(conn, session.did, subject) != []
    None -> False
  }
  let action = "/build/" <> esc(p.slug)
  let body =
    string.concat([
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<p class=\"landing-eyebrow\"><a href=\"/build\">Build</a> · ",
      esc(p.agency),
      "</p><h1>",
      esc(p.title),
      "</h1><p class=\"landing-sub\">",
      esc(p.status),
      "</p><p><a href=\"",
      esc(subject),
      "\">What happened, with sources, on We Could've Built That</a></p>",
      case me, mine {
        None, _ ->
          "<p><a class=\"ui-button ui-button-solid ui-button-square\" href=\"/oauth/login?return_to="
          <> action
          <> "\">Sign in to build this</a></p>"
        Some(_), False ->
          "<form method=\"post\" action=\""
          <> action
          <> "/join\"><button type=\"submit\" class=\"ui-button ui-button-solid ui-button-square\">I'm building this</button></form>"
        Some(_), True ->
          "<form method=\"post\" action=\""
          <> action
          <> "/leave\"><span class=\"build-you\">You're building this.</span> <button type=\"submit\" class=\"ui-button ui-button-outline ui-button-small ui-button-square\">Leave</button></form>"
      },
      "</div></section>\n",
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<h2>",
      count(list.length(builders), "builder", "builders"),
      "</h2>",
      case builders {
        [] -> "<p>Nobody yet.</p>"
        _ ->
          "<ul class=\"build-people\">"
          <> string.concat(
            list.map(builders, fn(b) {
              "<li>" <> esc(name(b.handle, b.did)) <> "</li>"
            }),
          )
          <> "</ul>"
      },
      "</div></section>\n",
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<h2>Links</h2>",
      case links {
        [] -> "<p>No links yet.</p>"
        _ ->
          "<ul class=\"build-links\">"
          <> string.concat(
            list.map(links, fn(l) {
              string.concat([
                "<li><span class=\"ui-badge\">",
                esc(l.kind),
                "</span> <a href=\"",
                esc(l.url),
                "\" rel=\"nofollow noopener\">",
                esc(option.unwrap(l.title, l.url)),
                "</a> <span class=\"build-by\">",
                esc(name(l.handle, l.did)),
                "</span></li>",
              ])
            }),
          )
          <> "</ul>"
      },
      case me {
        Some(_) ->
          string.concat([
            "<form class=\"build-form\" method=\"post\" action=\"",
            action,
            "/links\">",
            "<label>URL <input type=\"url\" name=\"url\" required placeholder=\"https://\"></label> ",
            "<label>Title <input type=\"text\" name=\"title\" maxlength=\"100\"></label> ",
            "<label>Kind <select name=\"kind\">",
            string.concat(
              list.map(build.known_kinds, fn(k) {
                "<option value=\"" <> k <> "\">" <> k <> "</option>"
              }),
            ),
            "</select></label> ",
            "<button type=\"submit\" class=\"ui-button ui-button-outline ui-button-small ui-button-square\">Add link</button></form>",
          ])
        None -> ""
      },
      "</div></section>\n",
      "<section class=\"landing-band\"><div class=\"landing-inner\">",
      "<h2>Updates</h2>",
      case me {
        Some(_) ->
          string.concat([
            "<form class=\"build-form\" method=\"post\" action=\"",
            action,
            "/updates\">",
            "<label>What's new <textarea name=\"text\" rows=\"3\" maxlength=\"300\" required></textarea></label> ",
            "<button type=\"submit\" class=\"ui-button ui-button-solid ui-button-small ui-button-square\">Post update</button></form>",
          ])
        None -> ""
      },
      case updates {
        [] -> "<p>No updates yet.</p>"
        _ -> updates_list(updates, show_project: False)
      },
      "</div></section>\n",
    ])
  layout(p.title <> " · Build", p.status, "/build/" <> p.slug, me, body)
  |> wisp.html_response(200)
}

// --- writes ---------------------------------------------------------------------

/// POST /build/:slug/join
pub fn join(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  slug: String,
) -> Response {
  drain(req)
  use p <- known(slug)
  use session <- signed_in(req, conn, auth, slug)
  let subject = build.subject_of(p.slug)
  case board.own_build_joins(conn, session.did, subject) {
    [_, ..] -> back(slug)
    [] ->
      write(
        conn,
        auth,
        pds,
        session,
        slug,
        build.nsid_join,
        repo.join_record(subject:, now: clock.now()),
      )
  }
}

/// POST /build/:slug/leave
pub fn leave(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  slug: String,
) -> Response {
  drain(req)
  use p <- known(slug)
  use session <- signed_in(req, conn, auth, slug)
  let subject = build.subject_of(p.slug)
  let outcome =
    board.own_build_joins(conn, session.did, subject)
    |> list.try_fold(session, fn(session, uri) {
      let rkey = repo.rkey_of(uri)
      case pds.delete(session, build.nsid_join, rkey) {
        Error(reason) -> Error(reason)
        Ok(session) -> {
          let _ =
            log.removed(
              conn,
              did: session.did,
              collection: build.nsid_join,
              rkey:,
            )
          Ok(session)
        }
      }
    })
  case outcome {
    Error(_) -> refused()
    Ok(session) -> {
      let _ = sessions.save(conn, auth.vault, session)
      back(slug)
    }
  }
}

/// POST /build/:slug/links  (form: url, title?, kind)
pub fn add_link(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  slug: String,
) -> Response {
  use p <- known(slug)
  use form <- wisp.require_form(req)
  use session <- signed_in(req, conn, auth, slug)
  let field = fn(name) {
    list.key_find(form.values, name) |> option.from_result
  }
  let url = field("url") |> option.map(string.trim) |> option.unwrap("")
  let title = case field("title") |> option.map(string.trim) {
    Some("") | None -> None
    Some(t) -> Some(string.slice(t, 0, 100))
  }
  let kind = case field("kind") {
    Some(k) -> {
      case list.contains(build.known_kinds, k) {
        True -> k
        False -> "repo"
      }
    }
    None -> "repo"
  }
  case string.starts_with(url, "https://") {
    False -> bad("The link needs an https:// URL.")
    True ->
      write(
        conn,
        auth,
        pds,
        session,
        slug,
        build.nsid_link,
        repo.link_record(
          subject: build.subject_of(p.slug),
          url:,
          title:,
          kind:,
          now: clock.now(),
        ),
      )
  }
}

/// POST /build/:slug/updates  (form: text)
pub fn add_update(
  req: Request,
  conn: Connection,
  auth: Auth,
  pds: Pds,
  slug: String,
) -> Response {
  use p <- known(slug)
  use form <- wisp.require_form(req)
  use session <- signed_in(req, conn, auth, slug)
  let text =
    list.key_find(form.values, "text")
    |> option.from_result
    |> option.unwrap("")
    |> string.trim
  case text == "" || string.length(text) > build.update_max_graphemes {
    True -> bad("An update is 1 to 300 characters.")
    False ->
      write(
        conn,
        auth,
        pds,
        session,
        slug,
        build.nsid_update,
        repo.update_record(
          subject: build.subject_of(p.slug),
          text:,
          now: clock.now(),
        ),
      )
  }
}

/// Create one record in the member's repo, log it, and go back to the page.
fn write(
  conn: Connection,
  auth: Auth,
  pds: Pds,
  session: Session,
  slug: String,
  collection: String,
  record: Json,
) -> Response {
  case pds.create(session, collection, record) {
    Error(_) -> refused()
    Ok(#(written, session)) -> {
      let _ = sessions.save(conn, auth.vault, session)
      let _ =
        log.wrote(
          conn,
          did: session.did,
          collection:,
          rkey: repo.rkey_of(written.uri),
          cid: written.cid,
          record:,
        )
      note.info("auth", "build record written", [
        #("uri", written.uri),
        #("project", slug),
      ])
      back(slug)
    }
  }
}

// --- helpers --------------------------------------------------------------------

fn viewer(
  req: Request,
  conn: Connection,
  auth: Option(Auth),
) -> Option(Session) {
  case auth {
    Some(auth) -> account.current(req, conn, auth)
    None -> None
  }
}

fn known(slug: String, next: fn(Project) -> Response) -> Response {
  case build.by_slug(slug) {
    Ok(p) -> next(p)
    Error(Nil) -> wisp.not_found()
  }
}

fn signed_in(
  req: Request,
  conn: Connection,
  auth: Auth,
  slug: String,
  next: fn(Session) -> Response,
) -> Response {
  case account.current(req, conn, auth) {
    Some(session) -> next(session)
    None ->
      wisp.html_response(
        layout(
          "Sign in first",
          "",
          "/build/" <> slug,
          None,
          "<section class=\"landing-band\"><div class=\"landing-inner\"><h1>Sign in first</h1><p><a href=\"/oauth/login?return_to=/build/"
            <> esc(slug)
            <> "\">Sign in</a> to build this.</p></div></section>",
        ),
        401,
      )
  }
}

fn back(slug: String) -> Response {
  wisp.response(303)
  |> wisp.set_header("location", "/build/" <> slug)
  |> wisp.string_body("See /build/" <> slug)
}

fn refused() -> Response {
  wisp.html_response(
    "<!DOCTYPE html><title>Not written</title><p>Your account's server refused the write. Sign in again and retry.</p>",
    502,
  )
}

fn bad(message: String) -> Response {
  wisp.html_response(
    "<!DOCTYPE html><title>Not written</title><p>" <> esc(message) <> "</p>",
    400,
  )
}

/// Read and drop the body: nothing in it is used.
fn drain(req: Request) -> Nil {
  let _ = wisp.read_body_bits(req)
  Nil
}

fn name(handle: Option(String), did: String) -> String {
  case handle {
    Some(h) -> "@" <> h
    None -> string.slice(did, 0, 24) <> "…"
  }
}

fn count(n: Int, one: String, many: String) -> String {
  case n {
    1 -> "1 " <> one
    _ -> string.inspect(n) <> " " <> many
  }
}

fn updates_list(
  updates: List(board.BuildUpdate),
  show_project show_project: Bool,
) -> String {
  "<ul class=\"build-updates\">"
  <> string.concat(
    list.map(updates, fn(u) {
      let where = case show_project, build.slug_of(u.subject) {
        True, Ok(slug) ->
          case build.by_slug(slug) {
            Ok(p) ->
              " on <a href=\"/build/"
              <> esc(slug)
              <> "\">"
              <> esc(p.title)
              <> "</a>"
            Error(Nil) -> ""
          }
        _, _ -> ""
      }
      string.concat([
        "<li><p>",
        esc(u.text),
        "</p><p class=\"build-by\">",
        esc(name(u.handle, u.did)),
        where,
        " · <time datetime=\"",
        esc(u.created_at),
        "\">",
        esc(string.slice(u.created_at, 0, 10)),
        "</time></p></li>",
      ])
    }),
  )
  <> "</ul>"
}

// --- the frame (the landing page's, with a different title) --------------------

fn layout(
  title: String,
  description: String,
  path: String,
  me: Option(Session),
  body: String,
) -> String {
  string.concat([
    "<!DOCTYPE html>\n<html lang=\"en\" data-ui-theme=\"light\">\n<head>\n<meta charset=\"utf-8\">\n",
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n",
    "<meta name=\"color-scheme\" content=\"light\">\n",
    "<title>",
    esc(title),
    "</title>\n<meta name=\"description\" content=\"",
    esc(description),
    "\">\n",
    "<link rel=\"icon\" href=\"/assets/logo.svg\" type=\"image/svg+xml\">\n",
    "<link href=\"/assets/ui_system.css\" rel=\"stylesheet\">\n",
    "<link href=\"/assets/app.css\" rel=\"stylesheet\">\n",
    "<link href=\"/assets/css/pages.css\" rel=\"stylesheet\">\n",
    "<style>.build-wall,.build-people,.build-links,.build-updates{list-style:none;padding:0;margin:0}.build-card{padding:1rem 0;border-top:1px solid var(--ui-border,#ddd)}.build-card h3{margin:0 0 .25rem}.build-agency,.build-counts,.build-by{color:var(--ui-muted,#555);margin:.15rem 0}.build-form{display:flex;flex-wrap:wrap;gap:.75rem;align-items:flex-end;margin:1rem 0}.build-form label{display:flex;flex-direction:column;gap:.25rem;font-size:.9rem}.build-form input,.build-form select,.build-form textarea{font:inherit;padding:.4rem;border:1px solid var(--ui-border,#bbb)}.build-form textarea{min-width:min(32rem,90vw)}.build-updates li{padding:.75rem 0;border-top:1px solid var(--ui-border,#ddd)}.build-updates p{margin:.2rem 0}.build-people li,.build-links li{padding:.3rem 0}</style>\n",
    "</head>\n<body>\n<div class=\"landing\" data-ui-theme=\"light\" data-ui-radius=\"square\">\n",
    "<header class=\"landing-bar\"><a class=\"brand\" href=\"/\"><img class=\"brand-mark\" src=\"/assets/logo.svg\" alt=\"\" width=\"24\" height=\"24\"><span class=\"brand-name\">Vindor</span></a>",
    "<nav class=\"landing-nav\" aria-label=\"Sections\">",
    "<a href=\"/matches\">Matches</a>",
    "<a href=\"/find\">Finder</a>",
    "<a href=\"/build\">Build</a>",
    "<a href=\"/stats\">Stats</a>",
    case me {
      Some(_) ->
        "<form class=\"landing-signin\" method=\"post\" action=\"/oauth/logout\"><button type=\"submit\" class=\"ui-button ui-button-ghost ui-button-small ui-button-square\">Sign out</button></form>"
      None ->
        "<a href=\"/oauth/login?return_to=" <> esc(path) <> "\">Sign in</a>"
    },
    "</nav></header>\n<main>\n",
    body,
    "</main>\n",
    "<footer class=\"landing-foot\"><p>",
    "<span>Failures from <a href=\"",
    esc(build.wcbt),
    "\">We Could've Built That</a>. Records live in each builder's own account.</span>",
    "<a href=\"https://github.com/Vindorio/rookery\">Rookery</a>",
    "</p></footer>\n",
    "</div>\n</body>\n</html>\n",
  ])
}
