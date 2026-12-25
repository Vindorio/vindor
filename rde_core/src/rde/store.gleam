//// rde/store: the reactive store (PRD section 4), trimmed to the state this card's
//// runtime actually needs: node states, the kernel's per-cell outputs, input values,
//// and cell-source edits. Answers, hints, pins and mastery-as-logged are the learner
//// model's concern (stubbed in `rde/learner_stub`) and are out of scope here.

import gleam/dict.{type Dict}
import rde/doc.{type BlockId, type Name}
import rde/exec.{type Value}
import rde/graph.{type NodeState}

pub type Store {
  Store(
    states: Dict(BlockId, NodeState),
    // The kernel's output for each name a node provides — rebuilt by re-running on
    // reload, per the PRD; never itself saved.
    values: Dict(#(BlockId, Name), Value),
    // User-set input values. Saved.
    inputs: Dict(Name, Value),
    // Edited cell source, keyed by cell id. Saved.
    edits: Dict(BlockId, String),
  )
}

pub fn empty() -> Store {
  Store(
    states: dict.new(),
    values: dict.new(),
    inputs: dict.new(),
    edits: dict.new(),
  )
}

pub fn state_of(store: Store, id: BlockId) -> NodeState {
  case dict.get(store.states, id) {
    Ok(state) -> state
    Error(_) -> graph.NeverRun
  }
}

pub fn value_of(
  store: Store,
  provider: BlockId,
  name: Name,
) -> Result(Value, Nil) {
  dict.get(store.values, #(provider, name))
}

/// The source a cell actually runs: the reader's edit if there is one, else the
/// author's original.
pub fn source_of(store: Store, id: BlockId, original: String) -> String {
  case dict.get(store.edits, id) {
    Ok(edited) -> edited
    Error(_) -> original
  }
}
