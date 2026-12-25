//// rde/save: session persistence (PRD section 7), trimmed to what this card saves —
//// input values and cell-source edits — and what is rebuilt by replay on load
//// (Python/kernel values, node states). JSON, with a `schema` number so later
//// versions can migrate, same as the PRD.

import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/json.{type Json}
import gleam/list
import rde/doc.{type BlockId, type Name, BlockId, Name}
import rde/exec.{type Value}

pub type Progress {
  Progress(
    schema: Int,
    doc_id: String,
    inputs: Dict(Name, Value),
    edits: Dict(BlockId, String),
  )
}

pub fn to_json(progress: Progress) -> Json {
  json.object([
    #("schema", json.int(progress.schema)),
    #("doc", json.string(progress.doc_id)),
    #(
      "inputs",
      json.object(dict_entries(progress.inputs, name_key, value_to_json)),
    ),
    #(
      "edits",
      json.object(dict_entries(progress.edits, block_id_key, json.string)),
    ),
  ])
}

fn dict_entries(
  values: Dict(k, v),
  key_fn: fn(k) -> String,
  value_fn: fn(v) -> Json,
) -> List(#(String, Json)) {
  values
  |> dict.to_list
  |> list.map(fn(pair) { #(key_fn(pair.0), value_fn(pair.1)) })
}

fn name_key(name: Name) -> String {
  let Name(text) = name
  text
}

fn block_id_key(id: BlockId) -> String {
  let BlockId(text) = id
  text
}

// Only inputs are saved (PRD section 7), and the PRD's own input kinds (slider,
// number, text, choose) only ever produce int, float, or text — never a list. So
// `value_to_json`/`value_decoder` below only round-trip the scalar `Value`
// constructors; a `VList` would fail to decode, which is fine because no input ever
// produces one.
fn value_to_json(value: Value) -> Json {
  case value {
    exec.VInt(n) -> json.object([#("int", json.int(n))])
    exec.VText(t) -> json.object([#("text", json.string(t))])
    exec.VBool(b) -> json.object([#("bool", json.bool(b))])
    exec.VList(_) -> json.object([#("text", json.string("<list>"))])
  }
}

pub fn decoder() -> decode.Decoder(Progress) {
  use schema <- decode.field("schema", decode.int)
  use doc_id <- decode.field("doc", decode.string)
  use inputs <- decode.field(
    "inputs",
    decode.dict(decode.string, value_decoder()),
  )
  use edits <- decode.field("edits", decode.dict(decode.string, decode.string))
  decode.success(Progress(
    schema: schema,
    doc_id: doc_id,
    inputs: rekey(inputs, Name),
    edits: rekey(edits, BlockId),
  ))
}

fn rekey(values: Dict(String, v), wrap: fn(String) -> k) -> Dict(k, v) {
  values
  |> dict.to_list
  |> list.map(fn(pair) { #(wrap(pair.0), pair.1) })
  |> dict.from_list
}

fn value_decoder() -> decode.Decoder(Value) {
  decode.one_of(decode.at(["int"], decode.int) |> decode.map(exec.VInt), [
    decode.at(["text"], decode.string) |> decode.map(exec.VText),
    decode.at(["bool"], decode.bool) |> decode.map(exec.VBool),
  ])
}

pub fn encode(progress: Progress) -> String {
  json.to_string(to_json(progress))
}

pub fn decode_string(text: String) -> Result(Progress, json.DecodeError) {
  json.parse(text, decoder())
}
