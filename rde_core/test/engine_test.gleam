//// Tests for `rde/engine`: the fixpoint runner that re-executes stale or
//// never-run cells once their upstream is fresh, and re-renders prose
//// blocks whose interpolations changed.

import fixtures
import gleam/string
import rde/doc.{type BlockId, BlockId, Name}
import rde/doc/parse
import rde/engine
import rde/exec
import rde/graph
import rde/store

fn squares_engine() -> engine.Engine {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  engine.new(document)
}

pub fn setting_an_input_runs_every_stale_dependent_in_order_test() {
  let e = squares_engine()
  let #(e2, _) = engine.step(e, engine.InputChanged(Name("n"), exec.VInt(3)))
  let store2 = engine.store(e2)
  // squares = [1, 4, 9]; total = 14
  assert store.value_of(store2, BlockId("loop-squares"), Name("squares"))
    == Ok(exec.VList([exec.VInt(1), exec.VInt(4), exec.VInt(9)]))
  assert store.value_of(store2, BlockId("sum-squares"), Name("total"))
    == Ok(exec.VInt(14))
  assert store.state_of(store2, BlockId("loop-squares")) == graph.Fresh
  assert store.state_of(store2, BlockId("sum-squares")) == graph.Fresh
}

pub fn a_cell_with_no_dependency_on_the_changed_input_runs_too_because_it_was_never_run_test() {
  let e = squares_engine()
  let #(e2, _) = engine.step(e, engine.InputChanged(Name("n"), exec.VInt(3)))
  let store2 = engine.store(e2)
  assert store.value_of(store2, BlockId("make-nums"), Name("nums"))
    == Ok(
      exec.VList([
        exec.VInt(1),
        exec.VInt(2),
        exec.VInt(3),
        exec.VInt(4),
        exec.VInt(5),
      ]),
    )
}

pub fn prose_re_renders_with_the_new_total_test() {
  let e = squares_engine()
  let #(e2, _) = engine.step(e, engine.InputChanged(Name("n"), exec.VInt(3)))
  let assert Ok(prose_id) = find_prose_id(e2, "add up to")
  assert engine.render(e2, prose_id) == "The first 3 squares add up to 14."
}

pub fn moving_the_input_again_re_runs_its_dependents_with_the_new_value_test() {
  let e = squares_engine()
  let #(e2, _) = engine.step(e, engine.InputChanged(Name("n"), exec.VInt(3)))
  let #(e3, _) = engine.step(e2, engine.InputChanged(Name("n"), exec.VInt(5)))
  let store3 = engine.store(e3)
  // squares = [1, 4, 9, 16, 25]; total = 55
  assert store.value_of(store3, BlockId("sum-squares"), Name("total"))
    == Ok(exec.VInt(55))
  let assert Ok(prose_id) = find_prose_id(e3, "add up to")
  assert engine.render(e3, prose_id) == "The first 5 squares add up to 55."
}

pub fn editing_a_cell_invalidates_and_re_runs_its_dependents_test() {
  let e = squares_engine()
  let #(e2, _) = engine.step(e, engine.InputChanged(Name("n"), exec.VInt(3)))
  // Redefine squares as the plain range, not the squares, and check total follows.
  let #(e3, _) =
    engine.step(
      e2,
      engine.CellEdited(
        BlockId("loop-squares"),
        "squares = [i for i in range(1, n + 1)]",
      ),
    )
  let store3 = engine.store(e3)
  assert store.value_of(store3, BlockId("loop-squares"), Name("squares"))
    == Ok(exec.VList([exec.VInt(1), exec.VInt(2), exec.VInt(3)]))
  // total depends on squares, so it reruns too: 1 + 2 + 3 = 6.
  assert store.value_of(store3, BlockId("sum-squares"), Name("total"))
    == Ok(exec.VInt(6))
}

pub fn a_mastery_reference_renders_through_the_learner_stub_test() {
  let e = squares_engine()
  let #(e2, _) = engine.step(e, engine.InputChanged(Name("n"), exec.VInt(3)))
  let assert Ok(prose_id) = find_prose_id(e2, "sure you have loops")
  assert engine.render(e2, prose_id) == "We are 50% sure you have loops."
}

fn find_prose_id(e: engine.Engine, needle: String) -> Result(BlockId, Nil) {
  let document = engine.document(e)
  find_prose_id_loop(document.blocks, needle)
}

fn find_prose_id_loop(
  blocks: List(doc.Block),
  needle: String,
) -> Result(BlockId, Nil) {
  case blocks {
    [] -> Error(Nil)
    [doc.Prose(id, text, _), ..rest] ->
      case string.contains(text, needle) {
        True -> Ok(id)
        False -> find_prose_id_loop(rest, needle)
      }
    [_, ..rest] -> find_prose_id_loop(rest, needle)
  }
}
