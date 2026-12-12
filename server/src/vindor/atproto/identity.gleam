//// atproto identity: handle → DID → DID document → PDS.
////
//// Resolution is done here, directly against DNS, the handle's own domain
//// and the DID's own registry, so no third-party API learns who is signing
//// in. The handle is trusted only when the DID document claims it back.
////
//// `did:plc` documents come from `VINDOR_PLC_URL` (`vindor/config`): the
//// public directory in production, rookery's stand-in on this computer.

import envoy
import gleam/bool
import gleam/dynamic/decode
import gleam/http
import gleam/http/request.{type Request}
import gleam/httpc
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import gleam/uri
import vindor/atproto/note as logger
import vindor/config

pub type Identity {
  Identity(did: String, handle: String, pds: String)
}

@external(erlang, "vindor_atproto_ffi", "txt_records")
fn txt_records(name: String) -> List(String)

/// What someone typed as a handle → a handle, or nothing if it can't be
/// one.
pub fn normalize_handle(input: String) -> Result(String, Nil) {
  let handle = input |> string.trim |> string.lowercase
  let handle = case handle {
    "@" <> rest -> rest
    other -> other
  }
  let allowed = "abcdefghijklmnopqrstuvwxyz0123456789.-"
  let valid =
    string.contains(handle, ".")
    && string.length(handle) <= 253
    && !string.starts_with(handle, ".")
    && !string.ends_with(handle, ".")
    && list.all(string.to_graphemes(handle), string.contains(allowed, _))
  case valid {
    True -> Ok(handle)
    False -> Error(Nil)
  }
}

pub fn resolve(handle: String) -> Result(Identity, String) {
  use did <- result.try(
    did_for_handle(handle)
    |> result.replace_error("We couldn't find the account @" <> handle <> "."),
  )
  use identity <- result.try(document(did))
  case identity.handle == handle {
    True -> Ok(identity)
    False ->
      Error("The account behind @" <> handle <> " doesn't claim that handle.")
  }
}

/// DNS TXT `_atproto.<handle>` first, then `https://<handle>/.well-known/atproto-did`.
fn did_for_handle(handle: String) -> Result(String, Nil) {
  let from_dns =
    txt_records("_atproto." <> handle)
    |> list.find_map(fn(record) {
      case record {
        "did=" <> did -> valid_did(did)
        _ -> Error(Nil)
      }
    })
  use _ <- result.try_recover(from_dns)
  use body <- result.try(get("https://" <> handle <> "/.well-known/atproto-did"))
  valid_did(string.trim(body))
}

fn valid_did(did: String) -> Result(String, Nil) {
  case did {
    "did:plc:" <> _ | "did:web:" <> _ -> Ok(did)
    _ -> Error(Nil)
  }
}

/// Fetch a DID document and read the handle and PDS it declares.
pub fn document(did: String) -> Result(Identity, String) {
  use url <- result.try(document_url(did, config.plc_url(envoy.get)))
  use body <- result.try(get(url) |> result.replace_error(unreadable))
  read_document(did, body, config.pds_url(envoy.get))
}

const unreadable = "We couldn't read the account's identity document."

/// Where a DID's document is: `plc` is the PLC directory's address.
pub fn document_url(did: String, plc: String) -> Result(String, String) {
  case did {
    "did:plc:" <> _ -> Ok(trim_slash(plc) <> "/" <> did)
    "did:web:" <> host ->
      case string.contains(host, ":") || string.contains(host, "/") {
        True -> Error(unreadable)
        False -> Ok("https://" <> host <> "/.well-known/did.json")
      }
    _ -> Error(unreadable)
  }
}

/// Read the handle and PDS a DID document declares. The PDS must be an
/// https address, or the account server this copy is configured with
/// (`pds`), which may be `http://localhost` on this computer.
pub fn read_document(
  did: String,
  body: String,
  pds: String,
) -> Result(Identity, String) {
  let failed = unreadable
  use #(id, names, services) <- result.try(
    json.parse(body, {
      use id <- decode.field("id", decode.string)
      use names <- decode.optional_field(
        "alsoKnownAs",
        [],
        decode.list(decode.string),
      )
      use services <- decode.optional_field(
        "service",
        [],
        decode.list({
          use id <- decode.field("id", decode.string)
          use kind <- decode.field("type", decode.string)
          use endpoint <- decode.field("serviceEndpoint", decode.string)
          decode.success(#(id, kind, endpoint))
        }),
      )
      decode.success(#(id, names, services))
    })
    |> result.replace_error(failed),
  )
  use handle <- result.try(
    list.find_map(names, fn(name) {
      case name {
        "at://" <> handle -> Ok(handle)
        _ -> Error(Nil)
      }
    })
    |> result.replace_error(failed),
  )
  use pds <- result.try(
    list.find_map(services, fn(service) {
      let #(service_id, kind, endpoint) = service
      let reachable =
        string.starts_with(endpoint, "https://") || same_origin(endpoint, pds)
      case string.ends_with(service_id, "#atproto_pds"), kind, reachable {
        True, "AtprotoPersonalDataServer", True -> Ok(endpoint)
        _, _, _ -> Error(Nil)
      }
    })
    |> result.replace_error(failed),
  )
  case id == did {
    True -> Ok(Identity(did:, handle:, pds: trim_slash(pds)))
    False -> Error(failed)
  }
}

pub fn trim_slash(url: String) -> String {
  case string.ends_with(url, "/") {
    True -> string.drop_end(url, 1)
    False -> url
  }
}

/// Sign-in fetches addresses derived from what an account says about
/// itself: its identity document, its server. Only https, and only hosts
/// that resolve to public internet addresses, so nobody can point the
/// server at something on its own network.
///
/// The one exception is exactly the account server and PLC directory this
/// copy is configured with (`VINDOR_PDS_URL`, `VINDOR_PLC_URL`): on this
/// computer they are a rookery on `http://localhost:2583`.
///
/// The host is resolved again when the request is made, so a name that
/// changes its answer between the two lookups could still slip through.
pub fn allowed(req: Request(a)) -> Bool {
  allowed_with(req, [config.pds_url(envoy.get), config.plc_url(envoy.get)])
}

/// `allowed`, with the configured addresses given: `trusted` are URLs whose
/// origin (scheme, host and port) is let through as it is.
pub fn allowed_with(req: Request(a), trusted: List(String)) -> Bool {
  { req.scheme == http.Https && public_host(req.host) }
  || list.any(trusted, fn(url) { origin_of_request(req) == origin(url) })
}

type Origin {
  Origin(scheme: String, host: String, port: Int)
}

/// Whether two URLs have the same scheme, host and port.
pub fn same_origin(a: String, b: String) -> Bool {
  case origin(a), origin(b) {
    Ok(a), Ok(b) -> a == b
    _, _ -> False
  }
}

fn origin(url: String) -> Result(Origin, Nil) {
  use parsed <- result.try(uri.parse(url))
  use scheme <- result.try(option.to_result(parsed.scheme, Nil))
  use host <- result.try(option.to_result(parsed.host, Nil))
  let scheme = string.lowercase(scheme)
  use port <- result.try(case parsed.port, scheme {
    Some(port), _ -> Ok(port)
    None, "https" | None, "wss" -> Ok(443)
    None, "http" | None, "ws" -> Ok(80)
    None, _ -> Error(Nil)
  })
  Ok(Origin(scheme:, host: string.lowercase(host), port:))
}

fn origin_of_request(req: Request(a)) -> Result(Origin, Nil) {
  let scheme = http.scheme_to_string(req.scheme)
  let port =
    option.unwrap(req.port, case req.scheme {
      http.Https -> 443
      http.Http -> 80
    })
  case req.host {
    "" -> Error(Nil)
    host -> Ok(Origin(scheme:, host: string.lowercase(host), port:))
  }
}

@external(erlang, "vindor_atproto_ffi", "public_host")
pub fn public_host(host: String) -> Bool

/// GET a URL and return the body of a 200 response.
pub fn get(url: String) -> Result(String, Nil) {
  use req <- result.try(request.to(url))
  let where = [#("host", req.host), #("path", req.path)]
  use <- bool.lazy_guard(!allowed(req), fn() {
    logger.warning("auth", "fetch refused: not a public https address", where)
    Error(Nil)
  })
  case httpc.configure() |> httpc.timeout(10_000) |> httpc.dispatch(req) {
    Ok(response) if response.status == 200 -> Ok(response.body)
    Ok(response) -> {
      logger.warning("auth", "fetch failed", [
        logger.int("status", response.status),
        ..where
      ])
      Error(Nil)
    }
    Error(e) -> {
      logger.warning("auth", "fetch failed", [
        #("error", string.inspect(e)),
        ..where
      ])
      Error(Nil)
    }
  }
}
