//// The description pop-up: what the bar says, where the map puts things, and
//// which answers it listens to.

import describe
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import lustre/element
import remote
import vindor_core/api/look.{type Node, Look, Node, Word}

fn node(id: String, similarity: Float, alike: List(String)) -> Node {
  Node(
    id:,
    title: "Notice " <> id,
    agency: "Navy",
    similarity:,
    words: [],
    alike:,
  )
}

fn some_nodes() -> List(Node) {
  [
    node("a", 0.9, ["c", "b"]),
    node("b", 0.8, ["d", "a"]),
    node("c", 0.7, ["a", "b"]),
    node("d", 0.5, ["b", "a"]),
  ]
}

pub fn the_bar_asks_for_more_until_the_words_are_specific_test() {
  let look = fn(score) { Look(score, [Word("roofs", 3)], []) }
  assert describe.verdict("", look(0.0)).0 == "Start typing"
  assert describe.verdict("SOFTWARE", look(0.2))
    == #("Too vague", "What kind of work? Done for whom?")
  let unused = list.map(["janitorial", "barracks", "floors"], Word(_, 0))
  assert describe.verdict("x", Look(0.0, unused, [])).0 == "Few matches"
  assert describe.verdict("x", look(0.5)).0 == "Getting there"
  assert describe.verdict("x", look(0.8))
    == #("Specific", "1 word matches your closest notices.")
}

/// A better match sits closer to the middle.
pub fn the_map_puts_better_matches_closer_test() {
  let placed = describe.place(some_nodes())
  let far = fn(p: describe.Placed) {
    { p.x -. 180.0 } *. { p.x -. 180.0 } +. { p.y -. 165.0 } *. { p.y -. 165.0 }
  }
  assert list.sort(placed, fn(a, b) { float.compare(far(a), far(b)) })
    |> list.map(fn(p) { p.number })
    == [1, 2, 3, 4]
}

/// Two kinds of work, handed over mixed up, end up as two runs of dots.
pub fn similar_notices_sit_side_by_side_test() {
  let placed =
    describe.place([
      node("roof1", 0.9, ["roof2", "roof3"]),
      node("data1", 0.8, ["data2", "data3"]),
      node("roof2", 0.7, ["roof1", "roof3"]),
      node("data2", 0.6, ["data1", "data3"]),
      node("roof3", 0.5, ["roof1", "roof2"]),
      node("data3", 0.4, ["data1", "data2"]),
    ])
  let kinds = list.map(placed, fn(p) { string.slice(p.node.id, 0, 4) })
  let around = list.append(kinds, list.take(kinds, 1))
  let changes =
    list.window_by_2(around) |> list.count(fn(pair) { pair.0 != pair.1 })
  assert changes == 2
}

/// No two of twelve dots overlap, whatever is like what, and all fit.
pub fn twelve_notices_fit_on_the_map_test() {
  let nodes =
    int.range(from: 1, to: 13, with: [], run: fn(all, i) {
      let near = int.to_string(i % 12 + 1)
      [node(int.to_string(i), 0.9 -. int.to_float(i) *. 0.03, [near]), ..all]
    })
  let placed = describe.place(nodes)
  assert list.length(placed) == 12
  assert list.all(placed, fn(p) {
    p.x >. 15.0 && p.x <. 345.0 && p.y >. 15.0 && p.y <. 315.0
  })
  assert list.combination_pairs(placed)
    |> list.all(fn(pair) {
      let #(a, b) = pair
      let #(dx, dy) = #(a.x -. b.x, a.y -. b.y)
      dx *. dx +. dy *. dy >. 31.0 *. 31.0
    })
}

/// A slow answer about older words must not replace the newer one.
pub fn an_answer_to_older_words_is_dropped_test() {
  let old = describe.Model(..describe.init(), edit: 5)
  let late = describe.ApiLooked(4, Ok(Look(0.9, [], [])))
  let #(model, _) = describe.update(old, late, "roofs", [])
  assert model == old
}

pub fn a_copy_without_contract_records_says_so_test() {
  let model =
    describe.Model(
      ..describe.init(),
      open: True,
      tab: "companies",
      companies: remote.Loaded(look.Companies(False, [], [])),
    )
  let page = element.to_string(describe.view(model, "roofs"))
  assert string.contains(page, "TODO: ")
  assert string.contains(page, "contract records")
}
