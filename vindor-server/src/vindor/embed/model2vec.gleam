//// Model2Vec static embedding models (MIT-licensed `minishlab/*`), loaded
//// and run in pure Gleam. A model is a WordPiece vocabulary
//// (`tokenizer.json`) and one table of vectors, a row per token
//// (`model.safetensors`). A text's vector is the normalised mean of the rows
//// of its tokens. There is no neural network to run, so a query takes
//// microseconds and needs no extra service.

import gleam/bit_array
import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import simplifile
import vindor/embed/wordpiece.{type Vocab, Vocab}

pub type Model {
  Model(
    name: String,
    vocab: Vocab,
    /// Little-endian f32, `rows` × `row_dims`.
    table: BitArray,
    rows: Int,
    row_dims: Int,
  )
}

/// Load `<dir>/tokenizer.json` and `<dir>/model.safetensors`.
pub fn load(dir: String, name: String) -> Result(Model, String) {
  use tokenizer <- result.try(
    simplifile.read(dir <> "/tokenizer.json")
    |> result.replace_error("no " <> dir <> "/tokenizer.json"),
  )
  use vocab <- result.try(parse_vocab(tokenizer))
  use bits <- result.try(
    simplifile.read_bits(dir <> "/model.safetensors")
    |> result.replace_error("no " <> dir <> "/model.safetensors"),
  )
  use #(table, rows, row_dims) <- result.try(parse_safetensors(bits))
  case rows >= dict.size(vocab.ids) {
    True -> Ok(Model(name:, vocab:, table:, rows:, row_dims:))
    False ->
      Error(
        "table has "
        <> int.to_string(rows)
        <> " rows for "
        <> int.to_string(dict.size(vocab.ids))
        <> " tokens",
      )
  }
}

/// The vector for a text, cut to its first `dims` dimensions (Matryoshka
/// models keep the most in the leading ones), then L2-normalised. `Error`
/// when the text has no known tokens.
pub fn encode(
  model: Model,
  text: String,
  dims: Int,
) -> Result(List(Float), Nil) {
  let dims = int.min(dims, model.row_dims)
  wordpiece.tokenize(model.vocab, text)
  |> list.filter(fn(id) { id < model.rows })
  |> mean_rows(model.table, _, model.row_dims, dims)
}

pub fn parse_vocab(tokenizer_json: String) -> Result(Vocab, String) {
  let decoder = {
    use kind <- decode.subfield(["model", "type"], decode.string)
    use ids <- decode.subfield(
      ["model", "vocab"],
      decode.dict(decode.string, decode.int),
    )
    use unk <- decode.subfield(["model", "unk_token"], decode.string)
    use max_chars <- decode.subfield(
      ["model", "max_input_chars_per_word"],
      decode.int,
    )
    decode.success(#(kind, ids, unk, max_chars))
  }
  case json.parse(tokenizer_json, decoder) {
    Ok(#("WordPiece", ids, unk, max_chars)) ->
      case dict.get(ids, unk) {
        Ok(unk) -> Ok(Vocab(ids:, unk:, max_chars:))
        Error(Nil) -> Error("tokenizer.json: unknown token not in vocab")
      }
    Ok(#(kind, _, _, _)) ->
      Error("tokenizer.json: " <> kind <> ", not WordPiece")
    Error(_) -> Error("tokenizer.json: not a Hugging Face tokenizer")
  }
}

/// The `embeddings` tensor of a safetensors file: 8 bytes of header length,
/// a JSON header, then the raw data.
pub fn parse_safetensors(
  bits: BitArray,
) -> Result(#(BitArray, Int, Int), String) {
  case bits {
    <<length:size(64)-little-unsigned, rest:bits>> -> {
      use header <- result.try(
        bit_array.slice(rest, 0, length)
        |> result.try(bit_array.to_string)
        |> result.replace_error("safetensors: bad header"),
      )
      let tensor = {
        use dtype <- decode.subfield(["embeddings", "dtype"], decode.string)
        use shape <- decode.subfield(
          ["embeddings", "shape"],
          decode.list(decode.int),
        )
        use offsets <- decode.subfield(
          ["embeddings", "data_offsets"],
          decode.list(decode.int),
        )
        decode.success(#(dtype, shape, offsets))
      }
      case json.parse(header, tensor) {
        Ok(#("F32", [rows, dims], [start, end]))
          if end - start == rows * dims * 4
        ->
          bit_array.slice(rest, length + start, end - start)
          |> result.map(fn(table) { #(table, rows, dims) })
          |> result.replace_error("safetensors: data shorter than header says")
        Ok(#(dtype, _, _)) ->
          Error(
            "safetensors: want a 2-D F32 `embeddings` tensor, got " <> dtype,
          )
        Error(_) -> Error("safetensors: no `embeddings` tensor")
      }
    }
    _ -> Error("safetensors: too short")
  }
}

@external(erlang, "vindor_embed_ffi", "mean_rows")
fn mean_rows(
  table: BitArray,
  ids: List(Int),
  row_dims: Int,
  dims: Int,
) -> Result(List(Float), Nil)
