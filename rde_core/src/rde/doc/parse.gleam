//// rde/doc/parse: file text → `doc.Document`.
////
//// NOTE (deviation): the PRD's format is TOML front matter + CommonMark + MyST colon
//// fences. This prototype keeps the same three-part shape (front matter, prose,
//// fenced/colon blocks) but with a hand-rolled, line-oriented grammar instead of a real
//// TOML parser and a real Markdown renderer — `tom` and `mork` are not vendored here and
//// pulling them in was out of this card's scope. Front matter only supports the fields
//// this prototype's `doc.Document` has (`id`, `title`, `[[concept]]` with `id`/`name`/
//// `requires`, `[[input]]` with `id`). Any PRD attribute not listed in `doc.gleam` is
//// simply not recognised.

import gleam/int
import gleam/list
import gleam/string
import rde/doc.{
  type Block, type Concept, type Document, type Ref, Advanced, Cell, CellBlock,
  Concept, ConceptId, Document, Intro, MasteryRef, Name, NameRef, Prose,
  Standard, Variant,
}

pub type ParseError {
  ParseError(line: Int, message: String)
}

pub fn parse(text: String) -> Result(Document, List(ParseError)) {
  let lines = string.split(text, "\n")
  use #(front_matter, body_lines, body_start) <- try(split_front_matter(lines))
  use #(id, title, concepts, inputs) <- try(parse_front_matter(front_matter))
  use blocks <- try(parse_body(body_lines, body_start))
  Ok(Document(
    id: id,
    title: title,
    concepts: concepts,
    inputs: inputs,
    blocks: blocks,
  ))
}

fn try(
  result: Result(a, List(ParseError)),
  next: fn(a) -> Result(b, List(ParseError)),
) -> Result(b, List(ParseError)) {
  case result {
    Error(e) -> Error(e)
    Ok(v) -> next(v)
  }
}

fn split_front_matter(
  lines: List(String),
) -> Result(#(List(String), List(String), Int), List(ParseError)) {
  case lines {
    ["+++", ..rest] -> find_closing_fence(rest, [], 2)
    _ -> Error([ParseError(1, "document must start with +++ front matter")])
  }
}

fn find_closing_fence(
  lines: List(String),
  acc: List(String),
  line_no: Int,
) -> Result(#(List(String), List(String), Int), List(ParseError)) {
  case lines {
    [] -> Error([ParseError(line_no, "front matter is never closed with +++")])
    ["+++", ..rest] -> Ok(#(list.reverse(acc), rest, line_no + 1))
    [line, ..rest] -> find_closing_fence(rest, [line, ..acc], line_no + 1)
  }
}

// --- front matter: id, title, [[concept]], [[input]] --------------------------------

fn parse_front_matter(
  lines: List(String),
) -> Result(#(String, String, List(Concept), List(doc.Name)), List(ParseError)) {
  parse_front_matter_loop(lines, "", "", [], [], Fields)
}

type FrontSection {
  Fields
  InConcept(id: String, name: String, requires: List(String))
  InInput(id: String)
}

fn parse_front_matter_loop(
  lines: List(String),
  id: String,
  title: String,
  concepts: List(Concept),
  inputs: List(doc.Name),
  section: FrontSection,
) -> Result(#(String, String, List(Concept), List(doc.Name)), List(ParseError)) {
  case lines {
    [] -> {
      let #(concepts2, inputs2) = flush_section(section, concepts, inputs)
      Ok(#(id, title, concepts2, inputs2))
    }
    [line, ..rest] -> {
      let trimmed = string.trim(line)
      case trimmed {
        "" ->
          parse_front_matter_loop(rest, id, title, concepts, inputs, section)
        "[[concept]]" -> {
          let #(concepts2, inputs2) = flush_section(section, concepts, inputs)
          parse_front_matter_loop(
            rest,
            id,
            title,
            concepts2,
            inputs2,
            InConcept("", "", []),
          )
        }
        "[[input]]" -> {
          let #(concepts2, inputs2) = flush_section(section, concepts, inputs)
          parse_front_matter_loop(
            rest,
            id,
            title,
            concepts2,
            inputs2,
            InInput(""),
          )
        }
        _ ->
          case string.split_once(trimmed, "=") {
            Error(_) ->
              parse_front_matter_loop(
                rest,
                id,
                title,
                concepts,
                inputs,
                section,
              )
            Ok(#(key, value)) -> {
              let key = string.trim(key)
              let value = unquote(string.trim(value))
              case section {
                Fields ->
                  case key {
                    "id" ->
                      parse_front_matter_loop(
                        rest,
                        value,
                        title,
                        concepts,
                        inputs,
                        section,
                      )
                    "title" ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        value,
                        concepts,
                        inputs,
                        section,
                      )
                    _ ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        section,
                      )
                  }
                InConcept(cid, cname, requires) ->
                  case key {
                    "id" ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        InConcept(value, cname, requires),
                      )
                    "name" ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        InConcept(cid, value, requires),
                      )
                    "requires" ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        InConcept(cid, cname, split_list(value)),
                      )
                    _ ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        InConcept(cid, cname, requires),
                      )
                  }
                InInput(_) ->
                  case key {
                    "id" ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        InInput(value),
                      )
                    _ ->
                      parse_front_matter_loop(
                        rest,
                        id,
                        title,
                        concepts,
                        inputs,
                        section,
                      )
                  }
              }
            }
          }
      }
    }
  }
}

fn flush_section(
  section: FrontSection,
  concepts: List(Concept),
  inputs: List(doc.Name),
) -> #(List(Concept), List(doc.Name)) {
  case section {
    Fields -> #(concepts, inputs)
    InConcept(cid, cname, requires) -> #(
      list.append(concepts, [
        Concept(ConceptId(cid), cname, list.map(requires, ConceptId)),
      ]),
      inputs,
    )
    InInput(iid) -> #(concepts, list.append(inputs, [Name(iid)]))
  }
}

fn split_list(value: String) -> List(String) {
  value
  |> string.replace("[", "")
  |> string.replace("]", "")
  |> string.split(",")
  |> list.map(string.trim)
  |> list.map(unquote)
  |> list.filter(fn(s) { s != "" })
}

fn unquote(value: String) -> String {
  value
  |> drop_wrapping("\"")
}

fn drop_wrapping(value: String, quote: String) -> String {
  case string.starts_with(value, quote) && string.ends_with(value, quote) {
    True ->
      value
      |> string.drop_start(string.length(quote))
      |> string.drop_end(string.length(quote))
    False -> value
  }
}

// --- body: prose paragraphs, ```cell fences, :::variant fences -----------------------

pub fn body_blocks(document: Document) -> List(Block) {
  document.blocks
}

fn parse_body(
  lines: List(String),
  line_no: Int,
) -> Result(List(Block), List(ParseError)) {
  parse_body_loop(lines, line_no, [], 0, [])
}

fn parse_body_loop(
  lines: List(String),
  line_no: Int,
  para_acc: List(String),
  anon_counter: Int,
  blocks: List(Block),
) -> Result(List(Block), List(ParseError)) {
  case lines {
    [] -> {
      let blocks2 = flush_paragraph(para_acc, anon_counter, blocks)
      Ok(blocks2)
    }
    [line, ..rest] -> {
      let trimmed = string.trim(line)
      case string.starts_with(trimmed, "```cell") {
        True -> {
          let blocks1 = flush_paragraph(para_acc, anon_counter, blocks)
          use #(cell_block, rest2, line_no2) <- try(parse_cell(
            trimmed,
            rest,
            line_no + 1,
          ))
          parse_body_loop(
            rest2,
            line_no2,
            [],
            anon_counter + 1,
            list.append(blocks1, [cell_block]),
          )
        }
        False ->
          case string.starts_with(trimmed, ":::variant") {
            True -> {
              let blocks1 = flush_paragraph(para_acc, anon_counter, blocks)
              use #(variant_block, rest2, line_no2) <- try(parse_variant(
                trimmed,
                rest,
                line_no + 1,
              ))
              parse_body_loop(
                rest2,
                line_no2,
                [],
                anon_counter + 1,
                list.append(blocks1, [variant_block]),
              )
            }
            False ->
              case trimmed {
                "" -> {
                  let blocks1 = flush_paragraph(para_acc, anon_counter, blocks)
                  let anon2 = case para_acc {
                    [] -> anon_counter
                    _ -> anon_counter + 1
                  }
                  parse_body_loop(rest, line_no + 1, [], anon2, blocks1)
                }
                _ ->
                  parse_body_loop(
                    rest,
                    line_no + 1,
                    list.append(para_acc, [line]),
                    anon_counter,
                    blocks,
                  )
              }
          }
      }
    }
  }
}

fn flush_paragraph(
  para: List(String),
  anon_counter: Int,
  blocks: List(Block),
) -> List(Block) {
  case para {
    [] -> blocks
    _ -> {
      let text = string.join(para, "\n")
      list.append(blocks, [
        Prose(
          doc.BlockId("prose-" <> int.to_string(anon_counter)),
          text,
          refs_in(text),
        ),
      ])
    }
  }
}

/// Finds every `{{ ref }}` in prose text. `mastery(x)` becomes `MasteryRef`; anything
/// else becomes `NameRef`.
fn refs_in(text: String) -> List(Ref) {
  case string.split_once(text, "{{") {
    Error(_) -> []
    Ok(#(_, after)) ->
      case string.split_once(after, "}}") {
        Error(_) -> []
        Ok(#(inside, rest)) -> {
          let ref = parse_ref(string.trim(inside))
          list.append([ref], refs_in(rest))
        }
      }
  }
}

pub fn parse_ref(text: String) -> Ref {
  case string.starts_with(text, "mastery(") && string.ends_with(text, ")") {
    True -> {
      let inner =
        text
        |> string.drop_start(8)
        |> string.drop_end(1)
      MasteryRef(ConceptId(string.trim(inner)))
    }
    False -> NameRef(Name(text))
  }
}

fn parse_cell(
  header: String,
  rest: List(String),
  line_no: Int,
) -> Result(#(Block, List(String), Int), List(ParseError)) {
  let attrs = parse_attrs(header)
  use #(source_lines, rest2, line_no2) <- try(
    read_until_fence(rest, line_no, []),
  )
  let id = case attr(attrs, "id") {
    Error(_) -> Error([ParseError(line_no, "every cell must have an id")])
    Ok(v) -> Ok(v)
  }
  use id_value <- try(id)
  let cell =
    Cell(
      source: string.join(source_lines, "\n"),
      provides: list.map(split_list(attr_or(attrs, "provides", "")), Name),
      uses: list.map(split_list(attr_or(attrs, "uses", "")), Name),
      hidden: attr(attrs, "hidden") |> result_is_ok,
    )
  Ok(#(CellBlock(doc.BlockId(id_value), cell), rest2, line_no2))
}

fn parse_variant(
  header: String,
  rest: List(String),
  line_no: Int,
) -> Result(#(Block, List(String), Int), List(ParseError)) {
  let attrs = parse_attrs(header)
  use #(body_lines, rest2, line_no2) <- try(
    read_until_colon_fence(rest, line_no, []),
  )
  use id_value <- try(case attr(attrs, "id") {
    Error(_) -> Error([ParseError(line_no, "every variant must have an id")])
    Ok(v) -> Ok(v)
  })
  use concept_value <- try(case attr(attrs, "concept") {
    Error(_) ->
      Error([ParseError(line_no, "every variant must declare concept=")])
    Ok(v) -> Ok(v)
  })
  let level = case attr_or(attrs, "level", "standard") {
    "intro" -> Intro
    "advanced" -> Advanced
    _ -> Standard
  }
  Ok(#(
    Variant(
      doc.BlockId(id_value),
      ConceptId(concept_value),
      level,
      string.join(body_lines, "\n"),
    ),
    rest2,
    line_no2,
  ))
}

fn read_until_fence(
  lines: List(String),
  line_no: Int,
  acc: List(String),
) -> Result(#(List(String), List(String), Int), List(ParseError)) {
  case lines {
    [] -> Error([ParseError(line_no, "``` cell is never closed")])
    ["```", ..rest] -> Ok(#(acc, rest, line_no + 1))
    [line, ..rest] ->
      read_until_fence(rest, line_no + 1, list.append(acc, [line]))
  }
}

fn read_until_colon_fence(
  lines: List(String),
  line_no: Int,
  acc: List(String),
) -> Result(#(List(String), List(String), Int), List(ParseError)) {
  case lines {
    [] -> Error([ParseError(line_no, ":::variant is never closed")])
    [":::", ..rest] -> Ok(#(acc, rest, line_no + 1))
    [line, ..rest] ->
      read_until_colon_fence(rest, line_no + 1, list.append(acc, [line]))
  }
}

fn result_is_ok(result: Result(a, b)) -> Bool {
  case result {
    Ok(_) -> True
    Error(_) -> False
  }
}

// --- attribute lists: `key=value key2="a, b" flag` on a fence header line -----------

fn parse_attrs(header: String) -> List(#(String, String)) {
  header
  |> string.split(" ")
  |> list.filter(fn(tok) {
    tok != "" && !string.starts_with(tok, "```") && tok != ":::variant"
  })
  |> list.map(fn(tok) {
    case string.split_once(tok, "=") {
      Ok(#(k, v)) -> #(k, unquote(v))
      Error(_) -> #(tok, "true")
    }
  })
}

fn attr(attrs: List(#(String, String)), key: String) -> Result(String, Nil) {
  list.find(attrs, fn(pair) { pair.0 == key })
  |> result_map_first
}

fn result_map_first(
  result: Result(#(String, String), Nil),
) -> Result(String, Nil) {
  case result {
    Ok(#(_, v)) -> Ok(v)
    Error(_) -> Error(Nil)
  }
}

fn attr_or(
  attrs: List(#(String, String)),
  key: String,
  default: String,
) -> String {
  case attr(attrs, key) {
    Ok(v) -> v
    Error(_) -> default
  }
}
