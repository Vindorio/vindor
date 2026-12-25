//// The hand-check sample: stratified by label, a fixed order, and stable
//// as items are answered. Nothing here sends anything anywhere.

import gleam/int
import gleam/list
import vindor/stats/store.{ItemTiming}
import vindor/stats/timing_check

fn item(description: String, label: String) -> store.ItemTiming {
  ItemTiming(
    description:,
    unit: "SY",
    label:,
    confidence: 0.9,
    reversed_label: label,
    reversed_confidence: 0.9,
    model: "jev-latest",
    at: "2026-12-25T00:00:00Z",
  )
}

fn labelled(n: Int, label: String) -> List(store.ItemTiming) {
  list.repeat(Nil, n)
  |> list.index_map(fn(_, i) {
    item(label <> "-" <> int.to_string(i + 1), label)
  })
}

pub fn the_draw_leaves_out_an_item_with_no_used_label_test() {
  let timings = [
    item("A", "early"),
    item("B", "unclear"),
    // Flipped: label and reversed_label differ.
    ItemTiming(..item("C", "late"), reversed_label: "early"),
  ]
  assert timing_check.draw(timings) |> list.map(fn(t) { t.description })
    == [
      "A",
    ]
}

pub fn a_minority_label_is_not_crowded_out_by_a_bigger_one_test() {
  // 100 early items against 3 late, 0 throughout: without stratifying by
  // label first, a plain "take the first 50 by key" draw could cut every
  // late item. The 3 late items must still all make it in.
  let timings = list.flatten([labelled(100, "early"), labelled(3, "late")])
  let drawn = timing_check.draw(timings)
  assert list.length(drawn) == timing_check.size
  assert list.count(drawn, fn(t) { t.label == "late" }) == 3
  assert list.count(drawn, fn(t) { t.label == "early" }) == 47
}

pub fn the_sample_caps_at_fifty_test() {
  let timings =
    list.flatten([
      labelled(20, "early"),
      labelled(20, "late"),
      labelled(20, "throughout"),
    ])
  assert list.length(timing_check.draw(timings)) == timing_check.size
}

pub fn the_draw_does_not_change_as_items_are_answered_test() {
  let timings = list.flatten([labelled(5, "early"), labelled(5, "late")])
  let before = timing_check.draw(timings) |> list.map(fn(t) { t.description })
  let checks = [#("early-1", "SY", "early"), #("late-1", "SY", "late")]
  let after = timing_check.draw(timings) |> list.map(fn(t) { t.description })
  assert before == after
  // The sheet a person sees skips what they already answered, but the draw
  // underneath it is the same set either way.
  let sheet = timing_check.sample(timings, checks)
  assert !list.contains(list.map(sheet, fn(t) { t.description }), "early-1")
  assert list.contains(before, "early-1")
}

pub fn the_sample_skips_items_already_answered_test() {
  let timings = [item("A", "early"), item("B", "early")]
  let checks = [#("A", "SY", "early")]
  assert timing_check.sample(timings, checks)
    |> list.map(fn(t) { t.description })
    == ["B"]
}

pub fn the_draw_order_is_fixed_by_the_seed_test() {
  let timings = [item("A", "early"), item("B", "early"), item("C", "early")]
  let first = timing_check.draw(timings) |> list.map(fn(t) { t.description })
  let second = timing_check.draw(timings) |> list.map(fn(t) { t.description })
  assert first == second
}
