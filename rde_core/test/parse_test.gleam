//// Tests for `rde/doc/parse`: turning the PRD's document grammar into
//// prose, code, concept, and variant blocks.

import fixtures
import gleam/list
import gleam/string
import rde/doc.{BlockId, CellBlock, ConceptId, Name, Prose}
import rde/doc/parse

pub fn the_sample_document_parses_test() {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  assert document.id == "squares"
  assert document.title == "Squares, the prototype way"
  assert document.inputs == [Name("n")]
  assert list.length(document.concepts) == 2
}

pub fn a_concepts_requires_edge_parses_test() {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  let assert Ok(loops) =
    list.find(document.concepts, fn(c) { c.id == ConceptId("loops") })
  assert loops.requires == [ConceptId("lists")]
}

pub fn every_cell_in_the_sample_parses_with_its_declarations_test() {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  let assert Ok(CellBlock(_, cell)) =
    list.find(document.blocks, fn(b) {
      doc.block_id(b) == BlockId("loop-squares")
    })
  assert cell.uses == [Name("n")]
  assert cell.provides == [Name("squares")]
}

pub fn a_hidden_cell_is_marked_hidden_test() {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  let assert Ok(CellBlock(_, cell)) =
    list.find(document.blocks, fn(b) {
      doc.block_id(b) == BlockId("sum-squares")
    })
  assert cell.hidden == True
}

pub fn prose_interpolations_are_found_test() {
  let assert Ok(document) = parse.parse(fixtures.squares_doc)
  let assert Ok(Prose(_, _, refs)) =
    list.find(document.blocks, fn(b) {
      case b {
        Prose(_, text, _) -> string.contains(text, "add up to")
        _ -> False
      }
    })
  assert list.length(refs) == 2
}

pub fn a_document_without_front_matter_is_a_parse_error_test() {
  assert parse.parse("no front matter here") != Ok(dummy())
}

fn dummy() -> doc.Document {
  doc.Document(id: "", title: "", concepts: [], inputs: [], blocks: [])
}
