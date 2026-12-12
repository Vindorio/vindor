//// Fetching from the open data sources. Bodies are asked for gzipped (a page
//// of bid rows shrinks about twenty times) and inflated here, because the
//// HTTP client does not do it. A failed call is retried twice, then reported.

import gleam/bit_array
import gleam/erlang/process
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response
import gleam/httpc
import gleam/int
import gleam/list
import gleam/result
import gleam/string

pub type Reply {
  Reply(
    body: String,
    /// The source's own `Last-Modified` header, or "" when it sends none.
    last_modified: String,
  )
}

/// GET a URL with query parameters; the parameters are percent-encoded here.
pub fn get(
  url: String,
  query: List(#(String, String)),
) -> Result(Reply, String) {
  use base <- result.try(
    request.to(url) |> result.replace_error("bad URL: " <> url),
  )
  // With no parameters given, a query already in the URL is kept.
  case query {
    [] -> base
    _ -> request.set_query(base, query)
  }
  |> request.set_body(<<>>)
  |> send(3, 800)
}

/// POST a JSON body.
pub fn post_json(url: String, body: String) -> Result(Reply, String) {
  use base <- result.try(
    request.to(url) |> result.replace_error("bad URL: " <> url),
  )
  base
  |> request.set_method(http.Post)
  |> request.set_header("content-type", "application/json")
  |> request.set_body(bit_array.from_string(body))
  |> send(3, 800)
}

/// GET a file as bytes: a zip archive, say.
pub fn get_bits(url: String) -> Result(BitArray, String) {
  use base <- result.try(
    request.to(url) |> result.replace_error("bad URL: " <> url),
  )
  base
  |> request.set_body(<<>>)
  |> send_bits(3, 800)
  |> result.map(fn(reply) { reply.0 })
}

/// The text of the first file in a zip archive whose name starts with
/// `prefix`. The archive is opened in memory.
pub fn unzip(archive: BitArray, prefix: String) -> Result(String, String) {
  use bytes <- result.try(
    unzip_entry(archive, prefix)
    |> result.replace_error("the archive has no file named " <> prefix <> "…"),
  )
  bit_array.to_string(bytes)
  |> result.replace_error("the file in the archive was not UTF-8 text")
}

fn send(
  req: Request(BitArray),
  attempts: Int,
  delay: Int,
) -> Result(Reply, String) {
  use #(bytes, last_modified) <- result.try(send_bits(req, attempts, delay))
  use body <- result.try(
    bit_array.to_string(bytes)
    |> result.replace_error("the answer was not UTF-8 text"),
  )
  Ok(Reply(body:, last_modified:))
}

/// The body as bytes, and the `Last-Modified` header or "".
fn send_bits(
  req: Request(BitArray),
  attempts: Int,
  delay: Int,
) -> Result(#(BitArray, String), String) {
  let req = request.set_header(req, "accept-encoding", "gzip")
  let again = fn() {
    process.sleep(delay)
    send_bits(req, attempts - 1, delay * 2)
  }
  let began = now_ms()
  let answer =
    httpc.configure() |> httpc.timeout(120_000) |> httpc.dispatch_bits(req)
  let status = case answer {
    Ok(resp) -> resp.status
    Error(_) -> 0
  }
  tally(req.host, status, began, now_ms())
  case answer {
    Ok(resp) if resp.status == 200 -> {
      let bytes = case response.get_header(resp, "content-encoding") {
        Ok("gzip") -> gunzip(resp.body)
        _ -> Ok(resp.body)
      }
      use bytes <- result.try(
        bytes |> result.replace_error("the answer was not valid gzip"),
      )
      Ok(#(
        bytes,
        response.get_header(resp, "last-modified") |> result.unwrap(""),
      ))
    }
    Ok(resp) if { resp.status == 429 || resp.status >= 500 } && attempts > 1 ->
      again()
    Ok(resp) ->
      Error(
        req.host
        <> " answered "
        <> int.to_string(resp.status)
        <> ": "
        <> {
          bit_array.to_string(resp.body)
          |> result.unwrap("")
          |> string.slice(0, 300)
        },
      )
    Error(_) if attempts > 1 -> again()
    Error(e) -> Error("can't reach " <> req.host <> ": " <> string.inspect(e))
  }
}

/// What this run has sent to one host so far.
pub type Tally {
  Tally(host: String, requests: Int, refused: Int, seconds: Int)
}

/// Every host this run has called: requests sent, how many were refused
/// with 429, and the seconds from the first request to the last answer.
pub fn tallies() -> List(Tally) {
  list.map(raw_tallies(), fn(row) {
    let #(host, requests, refused, first, last) = row
    Tally(host:, requests:, refused:, seconds: { last - first + 999 } / 1000)
  })
}

@external(erlang, "vindor_stats_ffi", "tally")
fn tally(host: String, status: Int, began: Int, ended: Int) -> Nil

@external(erlang, "vindor_stats_ffi", "tallies")
fn raw_tallies() -> List(#(String, Int, Int, Int, Int))

@external(erlang, "vindor_stats_ffi", "now_ms")
fn now_ms() -> Int

@external(erlang, "vindor_stats_ffi", "gunzip")
fn gunzip(data: BitArray) -> Result(BitArray, Nil)

@external(erlang, "vindor_stats_ffi", "unzip_entry")
fn unzip_entry(archive: BitArray, prefix: String) -> Result(BitArray, Nil)
