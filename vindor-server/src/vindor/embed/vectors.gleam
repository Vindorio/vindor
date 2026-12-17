//// Vector search, all on this machine: Model2Vec (`blink-8M`, cut to 256
//// dimensions) turns text into a vector, SQLite stores the vectors as
//// little-endian f32 blobs, and search is a cosine scan over those blobs
//// (`scores`, in Erlang, because walking binaries is many times faster than
//// walking lists). That is plenty for tens of thousands of rows; swap the
//// scan for an index when it isn't.

import gleam/float
import gleam/list
import gleam/order
import gleam/result
import vindor/embed/model2vec.{type Model}

pub const model_name = "blink-8M"

pub const dims = 256

/// Everything that went into a vector. Stored next to each one, so a model
/// change shows up as stale rows instead of silently wrong scores.
pub const recipe = "blink-8M/256/1"

pub fn load(priv: String) -> Result(Model, String) {
  model2vec.load(priv <> "/model/" <> model_name, model_name)
}

/// The unit-length vector for a text; `Error` when no word in it is known.
pub fn encode(model: Model, text: String) -> Result(List(Float), Nil) {
  model2vec.encode(model, text, dims)
}

pub fn to_blob(vector: List(Float)) -> BitArray {
  list.fold(vector, <<>>, fn(acc, x) { <<acc:bits, x:float-size(32)-little>> })
}

pub fn from_blob(blob: BitArray) -> List(Float) {
  from_blob_loop(blob, []) |> list.reverse
}

fn from_blob_loop(blob: BitArray, acc: List(Float)) -> List(Float) {
  case blob {
    <<x:float-size(32)-little, rest:bits>> -> from_blob_loop(rest, [x, ..acc])
    _ -> acc
  }
}

/// Both vectors are unit length, so the dot product is the cosine.
pub fn cosine(a: List(Float), b: List(Float)) -> Float {
  list.map2(a, b, float.multiply) |> float.sum
}

/// The `limit` rows closest to `query`, best first.
pub fn nearest(
  query: List(Float),
  rows: List(#(id, List(Float))),
  limit: Int,
) -> List(#(id, Float)) {
  rows
  |> list.map(fn(row) { #(row.0, cosine(query, row.1)) })
  |> list.sort(fn(a, b) { float.compare(b.1, a.1) })
  |> list.take(limit)
}

/// The cosine of `query` against every stored vector, in the order given.
/// The vectors stay as the blobs SQLite holds.
pub fn scores(
  query: List(Float),
  rows: List(#(id, BitArray)),
) -> List(#(id, Float)) {
  dot_all(to_blob(query), rows)
}

@external(erlang, "vindor_embed_ffi", "dot_all")
fn dot_all(query: BitArray, rows: List(#(id, BitArray))) -> List(#(id, Float))

/// The `limit` stored vectors closest to `query`, best first.
pub fn nearest_blobs(
  query: List(Float),
  rows: List(#(id, BitArray)),
  limit: Int,
) -> List(#(id, Float)) {
  scores(query, rows) |> list.sort(by_score_desc) |> list.take(limit)
}

/// Highest score first, for callers that already have scores.
pub fn by_score_desc(a: #(x, Float), b: #(x, Float)) -> order.Order {
  float.compare(b.1, a.1)
}

pub fn encode_or_zero(model: Model, text: String) -> List(Float) {
  encode(model, text) |> result.unwrap(list.repeat(0.0, dims))
}
