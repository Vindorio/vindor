//// rde/doc: the parsed document. Pure data, no I/O.
////
//// NOTE (deviation from docs/prd/reactive-doc-engine.md section 6): this is a trimmed
//// subset of the PRD's full block/attribute grammar, scoped to what this card asked for
//// (execution + reactivity). It keeps the PRD's names (`BlockId`, `ConceptId`, `Name`,
//// `Document`, `Concept`) and its four block kinds (prose, code/cell, concept, variant),
//// but drops inputs, checks, hints, sections, headings and the `when`/`else` conditional
//// blocks, and the full attribute language. A second worker owns the learner model
//// (`rde/learner`); `rde/learner_stub` here is a mock standing in for it.

pub type BlockId {
  BlockId(String)
}

pub type ConceptId {
  ConceptId(String)
}

pub type Name {
  Name(String)
}

pub type Document {
  Document(
    id: String,
    title: String,
    concepts: List(Concept),
    // Declared external inputs (PRD's `:::input`, trimmed to just a name here: no
    // kind/min/max/default UI concerns, which belong to rde_web in the full PRD).
    // Each is a graph node ahead of every block, providing its own name.
    inputs: List(Name),
    // Page order; this is the only valid run order (PRD section 3).
    blocks: List(Block),
  )
}

pub type Concept {
  Concept(id: ConceptId, name: String, requires: List(ConceptId))
}

/// One inline `{{ name }}` reference inside a prose block.
pub type Ref {
  NameRef(Name)
  MasteryRef(ConceptId)
}

pub type Block {
  /// Plain text with zero or more `{{ ref }}` interpolations.
  Prose(id: BlockId, markdown: String, refs: List(Ref))
  /// A runnable code cell.
  CellBlock(id: BlockId, cell: Cell)
  /// One explanation variant for a concept (PRD's `::::explain` / `:::variant`,
  /// flattened to one block per variant for this prototype).
  Variant(id: BlockId, concept: ConceptId, level: Level, body: String)
}

pub type Level {
  Intro
  Standard
  Advanced
}

/// Learner status (PRD section 5). Lives here, not in the learner module, so
/// `rde/doc` and the learner model can share it without an import cycle — matching
/// the PRD's own reason for putting `MasteryStatus` in `rde/doc`.
pub type MasteryStatus {
  Unknown
  NotReady
  Ready
  Mastered
}

pub type Cell {
  Cell(
    source: String,
    provides: List(Name),
    uses: List(Name),
    // Runs but is not shown in the rendered page.
    hidden: Bool,
  )
}

pub fn block_id(block: Block) -> BlockId {
  case block {
    Prose(id, _, _) -> id
    CellBlock(id, _) -> id
    Variant(id, _, _, _) -> id
  }
}
