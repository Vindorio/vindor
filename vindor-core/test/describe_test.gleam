import gleam/list
import vindor_core/describe.{Word}

fn compared(text: String) -> List(String) {
  describe.words(text) |> list.map(fn(pair) { pair.1 })
}

pub fn only_words_that_name_something_count_test() {
  assert compared("We are a passionate leader in innovative solutions.") == []
  assert compared("A small business that provides services") == []
  assert compared("We repair roofs, a ROOF at a time, since 2009.")
    == ["repair", "roof", "time", "since"]
}

/// The words come back as typed, so the page can show them.
pub fn a_word_is_shown_as_typed_and_compared_as_one_test() {
  assert describe.words("Roofs and gutters")
    == [#("roofs", "roof"), #("gutters", "gutter")]
}

pub fn a_word_every_notice_uses_weighs_nothing_test() {
  assert describe.weight(used_by: 100, sample: 100) == 0.0
  assert describe.weight(used_by: 1, sample: 100)
    >. describe.weight(used_by: 30, sample: 100)
  assert describe.weight(used_by: 0, sample: 1_000_000) == 4.0
}

/// One word, however rare, is not a description. Several are.
pub fn one_word_stays_vague_and_several_do_not_test() {
  let word = fn(found) { Word(text: "x", found:, weight: 4.0) }
  let one = describe.score([word(5)])
  assert describe.level("x", one) == describe.Vague
  assert describe.level("x", describe.score([word(5), word(5), word(1)]))
    == describe.Specific
  assert describe.score([word(0), word(0)]) == 0.0
  assert describe.level("  ", 0.0) == describe.Empty
}
