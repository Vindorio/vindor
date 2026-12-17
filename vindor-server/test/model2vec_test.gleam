//// The tokenizer and vectors must match Python's `model2vec` exactly, or
//// vectors made here and by anyone rebuilding the index elsewhere won't
//// agree. Fixtures: `test/fixtures/model2vec_golden.json`, from
//// `test/fixtures/model2vec_golden.py`. The golden tests need the model
//// files (`make model`) and pass trivially without them. Brought over from
//// the old finder; see docs/prd/members.md, step 5.

import gleam/dict
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import simplifile
import vindor/embed/model2vec
import vindor/embed/wordpiece.{Vocab}

// --- without the model ----------------------------------------------------------

pub fn normalize_cleans_lowercases_and_strips_accents_test() {
  assert wordpiece.normalize("Café\r\nRÉSUMÉ\tzero\u{200B}width")
    == "cafe  resume zerowidth"
}

pub fn normalize_spaces_out_cjk_test() {
  assert wordpiece.normalize("北京x") == " 北  京 x"
}

pub fn pre_tokenize_splits_punctuation_off_test() {
  assert wordpiece.pre_tokenize("c++/c# (50%) floor-care!")
    == [
      "c",
      "+",
      "+",
      "/",
      "c",
      "#",
      "(",
      "50",
      "%",
      ")",
      "floor",
      "-",
      "care",
      "!",
    ]
}

fn tiny() {
  Vocab(
    ids: dict.from_list([
      #("[UNK]", 0),
      #("mo", 1),
      #("##wing", 2),
      #("lawn", 3),
      #("##w", 4),
    ]),
    unk: 0,
    max_chars: 10,
  )
}

pub fn word_pieces_take_the_longest_match_test() {
  assert wordpiece.word_pieces(tiny(), "mowing") == [1, 2]
  assert wordpiece.word_pieces(tiny(), "lawn") == [3]
}

pub fn a_word_with_an_unmatched_part_is_unknown_test() {
  assert wordpiece.word_pieces(tiny(), "mowx") == [0]
  assert wordpiece.word_pieces(tiny(), "lawnlawnlawn") == [0]
}

pub fn tokenize_drops_unknown_tokens_test() {
  assert wordpiece.tokenize(tiny(), "Lawn mowing, xyz") == [3, 1, 2]
}

// --- against Python model2vec ---------------------------------------------------

type Golden {
  Golden(dim: Int, ids: List(List(Int)), vectors: List(List(Float)))
}

fn golden(name: String) -> #(List(String), Golden) {
  let assert Ok(text) = simplifile.read("test/fixtures/model2vec_golden.json")
  let number =
    decode.one_of(decode.float, [decode.int |> decode.map(int.to_float)])
  let model = {
    use dim <- decode.field("dim", decode.int)
    use ids <- decode.field("ids", decode.list(decode.list(decode.int)))
    use vectors <- decode.field("vectors", decode.list(decode.list(number)))
    decode.success(Golden(dim:, ids:, vectors:))
  }
  let decoder = {
    use texts <- decode.field("texts", decode.list(decode.string))
    use g <- decode.subfield(["models", name], model)
    decode.success(#(texts, g))
  }
  let assert Ok(pair) = json.parse(text, decoder)
  pair
}

fn with_model(name: String, run: fn(model2vec.Model) -> Nil) -> Nil {
  case model2vec.load("priv/model/" <> name, name) {
    Ok(model) -> run(model)
    Error(_) ->
      io.println_error(
        "\n  skipped " <> name <> " golden test: run `make model`",
      )
  }
}

fn cosine(a: List(Float), b: List(Float)) -> Float {
  let dot = list.fold(list.zip(a, b), 0.0, fn(acc, p) { acc +. p.0 *. p.1 })
  let norm = fn(v) {
    let assert Ok(n) =
      float.square_root(list.fold(v, 0.0, fn(acc, x) { acc +. x *. x }))
    n
  }
  dot /. { norm(a) *. norm(b) }
}

fn check(name: String) -> Nil {
  use model <- with_model(name)
  let #(texts, g) = golden(name)
  list.zip(texts, list.zip(g.ids, g.vectors))
  |> list.each(fn(row) {
    let #(text, #(ids, vector)) = row
    assert wordpiece.tokenize(model.vocab, text) == ids
    case model2vec.encode(model, text, g.dim) {
      Error(Nil) -> {
        assert ids == []
      }
      Ok(ours) -> {
        assert cosine(ours, vector) >. 0.99999
      }
    }
  })
}

pub fn blink_matches_python_model2vec_test() {
  check("blink-8M")
}

/// Cut to fewer dimensions, the vector is the reference's leading
/// dimensions, renormalised.
pub fn truncated_vectors_are_the_leading_dimensions_test() {
  use model <- with_model("blink-8M")
  let #(texts, g) = golden("blink-8M")
  let assert [text, ..] = texts
  let assert [vector, ..] = g.vectors
  let assert Ok(ours) = model2vec.encode(model, text, 64)
  assert list.length(ours) == 64
  assert cosine(ours, list.take(vector, 64)) >. 0.99999
}
