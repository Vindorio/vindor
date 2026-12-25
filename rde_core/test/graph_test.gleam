//// Tests for `rde/graph`: dependency resolution, invalidation, and the
//// re-execution plan built from the DAG of cells and their references.

import fixtures
import gleam/dict
import rde/doc.{BlockId, Name}
import rde/doc/parse
import rde/graph

fn squares_graph() -> graph.Graph {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  graph.build(document)
}

pub fn the_sample_document_has_no_graph_problems_test() {
  assert graph.problems(squares_graph()) == []
}

pub fn a_cell_resolves_its_used_name_to_the_nearest_provider_above_it_test() {
  let g = squares_graph()
  assert graph.provider_at(g, BlockId("loop-squares"), Name("n"))
    == Ok(BlockId("input:n"))
  assert graph.provider_at(g, BlockId("sum-squares"), Name("squares"))
    == Ok(BlockId("loop-squares"))
}

pub fn an_undefined_name_is_a_problem_test() {
  let document =
    doc.Document(id: "d", title: "t", concepts: [], inputs: [], blocks: [
      doc.CellBlock(
        BlockId("c1"),
        doc.Cell(
          source: "y = x",
          provides: [Name("y")],
          uses: [Name("x")],
          hidden: False,
        ),
      ),
    ])
  let g = graph.build(document)
  assert graph.problems(g) == [#(BlockId("c1"), graph.Undefined(Name("x")))]
}

pub fn a_second_provider_without_redefines_is_a_problem_test() {
  let document =
    doc.Document(id: "d", title: "t", concepts: [], inputs: [], blocks: [
      doc.CellBlock(
        BlockId("c1"),
        doc.Cell(
          source: "x = 1",
          provides: [Name("x")],
          uses: [],
          hidden: False,
        ),
      ),
      doc.CellBlock(
        BlockId("c2"),
        doc.Cell(
          source: "x = 2",
          provides: [Name("x")],
          uses: [],
          hidden: False,
        ),
      ),
    ])
  let g = graph.build(document)
  assert graph.problems(g)
    == [#(BlockId("c2"), graph.Redefined(Name("x"), BlockId("c1")))]
}

pub fn changing_an_input_invalidates_every_transitive_dependent_test() {
  let g = squares_graph()
  let states = dict.new()
  let states2 = graph.invalidate(g, states, BlockId("input:n"))
  assert dict.get(states2, BlockId("loop-squares")) == Ok(graph.Stale)
  assert dict.get(states2, BlockId("sum-squares")) == Ok(graph.Stale)
  // nums has no dependency on n, so it is untouched.
  assert dict.get(states2, BlockId("make-nums")) == Error(Nil)
}

pub fn plan_returns_stale_upstream_then_targets_in_page_order_test() {
  let g = squares_graph()
  let states =
    dict.from_list([
      #(BlockId("input:n"), graph.Fresh),
      #(BlockId("loop-squares"), graph.Stale),
      #(BlockId("sum-squares"), graph.Stale),
    ])
  let plan = graph.plan(g, states, [BlockId("sum-squares")])
  assert plan == [BlockId("loop-squares"), BlockId("sum-squares")]
}

pub fn a_disabled_node_never_appears_in_a_plan_test() {
  let g = squares_graph()
  let states =
    dict.from_list([
      #(BlockId("input:n"), graph.Fresh),
      #(BlockId("loop-squares"), graph.Disabled(graph.Undefined(Name("n")))),
      #(BlockId("sum-squares"), graph.Stale),
    ])
  let plan = graph.plan(g, states, [BlockId("sum-squares")])
  assert plan == [BlockId("sum-squares")]
}
