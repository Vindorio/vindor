//// rde/graph: the dependency DAG. Declared, checked, ordered by the page (PRD section
//// 3): a used name resolves to the nearest provider above it in page order, so page
//// order is always a valid run order and edges always point up the page.
////
//// NOTE (deviation): no `redefines=` support (doc.gleam's `Cell` has no such field), so
//// a second provider of a name is always `Redefined`, never an allowed override. Variant
//// blocks are not graph nodes: they carry no data dependency, only a concept tag, which
//// is the learner model's concern (mocked elsewhere in this card).

import gleam/dict.{type Dict}
import gleam/list
import rde/doc.{
  type Block, type BlockId, type Document, type Name, type Ref, CellBlock,
  MasteryRef, NameRef, Prose, Variant,
}

pub type Problem {
  Undefined(name: Name)
  Redefined(name: Name, first: BlockId)
}

pub type NodeState {
  NeverRun
  Fresh
  Stale
  Errored(message: String)
  Disabled(problem: Problem)
}

pub opaque type Graph {
  Graph(
    // Page order: every input node, then every cell/prose node. The one valid run order.
    order: List(BlockId),
    provides: Dict(BlockId, List(Name)),
    uses: Dict(BlockId, List(Name)),
    // Resolved at build time: for each node, each used name's nearest provider above it.
    resolved: Dict(BlockId, List(#(Name, BlockId))),
    problems: List(#(BlockId, Problem)),
  )
}

pub fn build(document: Document) -> Graph {
  let input_nodes =
    list.map(document.inputs, fn(name) { #(input_block_id(name), [name], []) })
  let block_nodes = list.filter_map(document.blocks, block_node)
  let all = list.append(input_nodes, block_nodes)

  let #(provides, uses, resolved, problems, _providers_seen) =
    list.fold(
      all,
      #(dict.new(), dict.new(), dict.new(), [], dict.new()),
      fn(acc, node) {
        let #(provides, uses, resolved, problems, seen) = acc
        let #(id, node_provides, node_uses) = node

        let #(node_resolved, problems2) =
          list.fold(node_uses, #([], problems), fn(acc2, name) {
            let #(res, probs) = acc2
            case dict.get(seen, name) {
              Ok(provider) -> #([#(name, provider), ..res], probs)
              Error(_) -> #(res, list.append(probs, [#(id, Undefined(name))]))
            }
          })

        let #(seen2, problems3) =
          list.fold(node_provides, #(seen, problems2), fn(acc2, name) {
            let #(seen_acc, probs) = acc2
            case dict.get(seen_acc, name) {
              Ok(first) -> #(
                seen_acc,
                list.append(probs, [#(id, Redefined(name, first))]),
              )
              Error(_) -> #(dict.insert(seen_acc, name, id), probs)
            }
          })

        #(
          dict.insert(provides, id, node_provides),
          dict.insert(uses, id, node_uses),
          dict.insert(resolved, id, list.reverse(node_resolved)),
          problems3,
          seen2,
        )
      },
    )

  Graph(
    order: list.map(all, fn(n) { n.0 }),
    provides: provides,
    uses: uses,
    resolved: resolved,
    problems: problems,
  )
}

pub fn input_block_id(name: Name) -> BlockId {
  let doc.Name(n) = name
  doc.BlockId("input:" <> n)
}

fn block_node(block: Block) -> Result(#(BlockId, List(Name), List(Name)), Nil) {
  case block {
    CellBlock(id, cell) -> Ok(#(id, cell.provides, cell.uses))
    Prose(id, _, refs) -> Ok(#(id, [], name_refs(refs)))
    Variant(_, _, _, _) -> Error(Nil)
  }
}

fn name_refs(refs: List(Ref)) -> List(Name) {
  list.filter_map(refs, fn(ref) {
    case ref {
      NameRef(name) -> Ok(name)
      MasteryRef(_) -> Error(Nil)
    }
  })
}

pub fn problems(graph: Graph) -> List(#(BlockId, Problem)) {
  graph.problems
}

pub fn order(graph: Graph) -> List(BlockId) {
  graph.order
}

/// Resolved providers for one node's used names, in the order it declared them.
pub fn inputs_of(graph: Graph, node: BlockId) -> List(#(Name, BlockId)) {
  case dict.get(graph.resolved, node) {
    Ok(resolved) -> resolved
    Error(_) -> []
  }
}

pub fn provider_at(
  graph: Graph,
  at: BlockId,
  name: Name,
) -> Result(BlockId, Nil) {
  list.find(inputs_of(graph, at), fn(pair) { pair.0 == name })
  |> result_map_second
}

fn result_map_second(
  result: Result(#(Name, BlockId), Nil),
) -> Result(BlockId, Nil) {
  case result {
    Ok(#(_, id)) -> Ok(id)
    Error(_) -> Error(Nil)
  }
}

/// Every node whose used names resolve (directly or transitively) to `node`,
/// returned in page order.
pub fn dependents(graph: Graph, node: BlockId) -> List(BlockId) {
  let reachable = reachable_forward([node], [node], graph)
  graph.order
  |> list.filter(fn(id) { list.contains(reachable, id) && id != node })
}

fn reachable_forward(
  frontier: List(BlockId),
  visited: List(BlockId),
  graph: Graph,
) -> List(BlockId) {
  let direct =
    graph.order
    |> list.filter(fn(candidate) {
      !list.contains(visited, candidate)
      && list.any(inputs_of(graph, candidate), fn(pair) {
        list.contains(frontier, pair.1)
      })
    })
  case direct {
    [] -> visited
    _ -> reachable_forward(direct, list.append(visited, direct), graph)
  }
}

/// Every node that feeds `node`, directly or transitively (its upstream).
pub fn ancestors(graph: Graph, node: BlockId) -> List(BlockId) {
  let direct = list.map(inputs_of(graph, node), fn(pair) { pair.1 })
  let direct_unique = dedupe(direct)
  let transitive = list.flat_map(direct_unique, fn(id) { ancestors(graph, id) })
  dedupe(list.append(direct_unique, transitive))
}

fn dedupe(items: List(BlockId)) -> List(BlockId) {
  list.fold(items, [], fn(acc, item) {
    case list.contains(acc, item) {
      True -> acc
      False -> list.append(acc, [item])
    }
  })
}

/// Marks `changed` and its transitive dependents `Stale`, unless a node is `Disabled`
/// (a parse/graph problem stays until the document itself is fixed).
pub fn invalidate(
  graph: Graph,
  states: Dict(BlockId, NodeState),
  changed: BlockId,
) -> Dict(BlockId, NodeState) {
  let affected = [changed, ..dependents(graph, changed)]
  list.fold(affected, states, fn(acc, id) {
    case dict.get(acc, id) {
      Ok(Disabled(_)) -> acc
      _ -> dict.insert(acc, id, Stale)
    }
  })
}

/// Stale-or-never-run upstream of `targets`, then the targets themselves, in page
/// order, skipping disabled nodes. This is always a valid run order.
pub fn plan(
  graph: Graph,
  states: Dict(BlockId, NodeState),
  targets: List(BlockId),
) -> List(BlockId) {
  let upstream = list.flat_map(targets, fn(t) { ancestors(graph, t) })
  let candidates = dedupe(list.append(upstream, targets))
  graph.order
  |> list.filter(fn(id) {
    list.contains(candidates, id) && needs_run(dict.get(states, id))
  })
}

fn needs_run(state: Result(NodeState, Nil)) -> Bool {
  case state {
    Ok(Disabled(_)) -> False
    Ok(Fresh) -> False
    _ -> True
  }
}
