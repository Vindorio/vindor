//// rde/engine: `step(Engine, Event) -> #(Engine, List(Effect))`, the one place state
//// changes happen (PRD section 4, "functional core, thin shell"). Holds the document,
//// its dependency graph, and the reactive store; runs cells through `rde/exec`; keeps
//// prose current through `render`.
////
//// NOTE (deviation): no visibility tracking, no timers/timeouts, no worker/kernel
//// messages — those are `rde_web`'s and the PRD's "Worker A" concerns. This engine runs
//// every stale node eagerly to a fixpoint on every event, which is fine for the small
//// prototype documents this card targets; the PRD's lazy-with-visible-staleness rule
//// is future work once there is a page to be lazy about.

import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/string
import rde/doc.{
  type Block, type BlockId, type Document, type Name, type Ref, CellBlock,
  MasteryRef, NameRef, Prose,
}
import rde/doc/parse
import rde/exec.{type Value}
import rde/graph.{type Graph}
import rde/learner_stub.{type Mastery}
import rde/store.{type Store}

pub opaque type Engine {
  Engine(document: Document, graph: Graph, store: Store, mastery: Mastery)
}

pub type Event {
  InputChanged(name: Name, value: Value)
  CellEdited(id: BlockId, source: String)
  CellReset(id: BlockId)
}

pub type Effect {
  Ran(id: BlockId, provided: Dict(Name, Value))
  Errored(id: BlockId, message: String)
}

pub fn new(document: Document) -> Engine {
  Engine(
    document: document,
    graph: graph.build(document),
    store: store.empty(),
    mastery: learner_stub.empty(),
  )
}

pub fn document(engine: Engine) -> Document {
  engine.document
}

pub fn graph(engine: Engine) -> Graph {
  engine.graph
}

pub fn store(engine: Engine) -> Store {
  engine.store
}

pub fn step(engine: Engine, event: Event) -> #(Engine, List(Effect)) {
  case event {
    InputChanged(name, value) -> {
      let id = graph.input_block_id(name)
      let states = graph.invalidate(engine.graph, engine.store.states, id)
      let states2 = dict.insert(states, id, graph.Fresh)
      let values2 = dict.insert(engine.store.values, #(id, name), value)
      let inputs2 = dict.insert(engine.store.inputs, name, value)
      let store2 =
        store.Store(
          ..engine.store,
          states: states2,
          values: values2,
          inputs: inputs2,
        )
      run_ready(Engine(..engine, store: store2))
    }
    CellEdited(id, source) -> {
      let edits2 = dict.insert(engine.store.edits, id, source)
      let states = graph.invalidate(engine.graph, engine.store.states, id)
      let store2 = store.Store(..engine.store, states: states, edits: edits2)
      run_ready(Engine(..engine, store: store2))
    }
    CellReset(id) -> {
      let edits2 = dict.delete(engine.store.edits, id)
      let states = graph.invalidate(engine.graph, engine.store.states, id)
      let store2 = store.Store(..engine.store, states: states, edits: edits2)
      run_ready(Engine(..engine, store: store2))
    }
  }
}

/// Runs every node whose state is `NeverRun` or `Stale` and whose upstream is
/// already `Fresh`, repeatedly, until no node makes progress (a fixpoint). Input
/// nodes never run here: they only become `Fresh` through `InputChanged`.
fn run_ready(engine: Engine) -> #(Engine, List(Effect)) {
  run_ready_loop(engine, [])
}

fn run_ready_loop(
  engine: Engine,
  effects: List(Effect),
) -> #(Engine, List(Effect)) {
  case find_runnable(engine) {
    Error(_) -> #(engine, effects)
    Ok(id) -> {
      let #(engine2, effect) = run_node(engine, id)
      run_ready_loop(engine2, list.append(effects, [effect]))
    }
  }
}

fn find_runnable(engine: Engine) -> Result(BlockId, Nil) {
  graph.order(engine.graph)
  |> list.find(fn(id) { is_runnable(engine, id) })
}

fn is_runnable(engine: Engine, id: BlockId) -> Bool {
  let state = store.state_of(engine.store, id)
  let waiting = case state {
    graph.NeverRun | graph.Stale -> True
    _ -> False
  }
  waiting
  && !is_input_node(engine.document, id)
  && list.all(graph.inputs_of(engine.graph, id), fn(pair) {
    store.state_of(engine.store, pair.1) == graph.Fresh
  })
}

fn is_input_node(document: Document, id: BlockId) -> Bool {
  list.any(document.inputs, fn(name) { graph.input_block_id(name) == id })
}

fn run_node(engine: Engine, id: BlockId) -> #(Engine, Effect) {
  case find_block(engine.document, id) {
    Error(_) -> #(engine, Errored(id, "unknown node"))
    Ok(Prose(_, _, _)) -> {
      // Prose does no computation: once its upstream is Fresh, it is Fresh too.
      let states2 = dict.insert(engine.store.states, id, graph.Fresh)
      let store2 = store.Store(..engine.store, states: states2)
      #(Engine(..engine, store: store2), Ran(id, dict.new()))
    }
    Ok(CellBlock(_, cell)) -> {
      let env = env_for(engine, id)
      let source = store.source_of(engine.store, id, cell.source)
      case exec.run(doc.Cell(..cell, source: source), env) {
        exec.Executed(values) -> {
          let values2 =
            dict.fold(values, engine.store.values, fn(acc, name, value) {
              dict.insert(acc, #(id, name), value)
            })
          let states2 = dict.insert(engine.store.states, id, graph.Fresh)
          let store2 =
            store.Store(..engine.store, states: states2, values: values2)
          #(Engine(..engine, store: store2), Ran(id, values))
        }
        exec.Failed(message) -> {
          let states2 =
            dict.insert(engine.store.states, id, graph.Errored(message))
          let blocked =
            graph.dependents(engine.graph, id)
            |> list.fold(states2, fn(acc, dep) {
              case dict.get(acc, dep) {
                Ok(graph.Disabled(_)) -> acc
                _ ->
                  dict.insert(
                    acc,
                    dep,
                    graph.Errored("blocked by " <> block_id_text(id)),
                  )
              }
            })
          let store2 = store.Store(..engine.store, states: blocked)
          #(Engine(..engine, store: store2), Errored(id, message))
        }
      }
    }
    Ok(doc.Variant(_, _, _, _)) -> #(engine, Ran(id, dict.new()))
  }
}

fn env_for(engine: Engine, id: BlockId) -> Dict(Name, Value) {
  graph.inputs_of(engine.graph, id)
  |> list.fold(dict.new(), fn(acc, pair) {
    let #(name, provider) = pair
    case store.value_of(engine.store, provider, name) {
      Ok(value) -> dict.insert(acc, name, value)
      Error(_) -> acc
    }
  })
}

fn find_block(document: Document, id: BlockId) -> Result(Block, Nil) {
  list.find(document.blocks, fn(b) { doc.block_id(b) == id })
}

fn block_id_text(id: BlockId) -> String {
  let doc.BlockId(text) = id
  text
}

/// Renders a prose block's current text: every `{{ ref }}` swapped for its current
/// formatted value, or `"…"` while its provider has not run (or failed) yet —
/// PRD's "nothing the reader sees is stale without saying so".
pub fn render(engine: Engine, id: BlockId) -> String {
  case find_block(engine.document, id) {
    Ok(Prose(_, markdown, _)) -> substitute(engine, id, markdown)
    _ -> ""
  }
}

fn substitute(engine: Engine, at: BlockId, text: String) -> String {
  case string.split_once(text, "{{") {
    Error(_) -> text
    Ok(#(before, after)) ->
      case string.split_once(after, "}}") {
        Error(_) -> text
        Ok(#(inside, rest)) -> {
          let ref = parse.parse_ref(string.trim(inside))
          before <> resolve(engine, at, ref) <> substitute(engine, at, rest)
        }
      }
  }
}

fn resolve(engine: Engine, at: BlockId, ref: Ref) -> String {
  case ref {
    NameRef(name) ->
      case graph.provider_at(engine.graph, at, name) {
        Error(_) -> "<undefined>"
        Ok(provider) ->
          case store.state_of(engine.store, provider) {
            graph.Fresh ->
              case store.value_of(engine.store, provider, name) {
                Ok(value) -> value_text(value)
                Error(_) -> "…"
              }
            _ -> "…stale…"
          }
      }
    MasteryRef(concept) ->
      percent(learner_stub.mastery(engine.mastery, concept))
  }
}

fn value_text(value: Value) -> String {
  case value {
    exec.VInt(n) -> int.to_string(n)
    exec.VText(t) -> t
    exec.VBool(True) -> "true"
    exec.VBool(False) -> "false"
    exec.VList(items) ->
      "[" <> string.join(list.map(items, value_text), ", ") <> "]"
  }
}

fn percent(value: Float) -> String {
  int.to_string(float.round(value *. 100.0)) <> "%"
}
