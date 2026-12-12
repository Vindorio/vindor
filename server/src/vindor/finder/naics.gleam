//// Reference data: the Census Bureau's NAICS 2022 index, which maps about
//// twenty thousand plain phrases ("office cleaning services") to industry
//// codes, and the official title of each code.
////
//// This is how "what do you do?" becomes an industry code without the
//// searcher knowing what NAICS is. The files in `priv/reference/` are
//// converted from the spreadsheets at https://www.census.gov/naics/ and
//// loaded once, when the tables are empty.

import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import simplifile
import sqlight.{type Connection}

/// Load the two tables from `priv/reference` if they are empty.
pub fn ensure(conn: Connection, priv: String) -> Result(Nil, String) {
  use _ <- result.try(load(
    conn,
    table: "naics_index",
    insert: "insert into naics_index (code, phrase) values (?, ?)",
    path: priv <> "/reference/naics_index_2022.tsv",
  ))
  load(
    conn,
    table: "naics_titles",
    insert: "insert or ignore into naics_titles (code, title) values (?, ?)",
    path: priv <> "/reference/naics_titles_2022.tsv",
  )
}

fn load(
  conn: Connection,
  table table: String,
  insert insert: String,
  path path: String,
) -> Result(Nil, String) {
  let have =
    sqlight.query(
      "select count(*) from " <> table,
      on: conn,
      with: [],
      expecting: decode.at([0], decode.int),
    )
  case have {
    Ok([0]) -> {
      use contents <- result.try(
        simplifile.read(path) |> result.replace_error("cannot read " <> path),
      )
      let rows =
        string.split(contents, "\n")
        |> list.filter_map(string.split_once(_, "\t"))
      let _ = sqlight.exec("begin immediate", conn)
      let done =
        list.try_each(rows, fn(row) {
          sqlight.query(
            insert,
            on: conn,
            with: [sqlight.text(row.0), sqlight.text(string.trim(row.1))],
            expecting: decode.success(Nil),
          )
        })
      case done {
        Ok(Nil) -> {
          let _ = sqlight.exec("commit", conn)
          Ok(Nil)
        }
        Error(_) -> {
          let _ = sqlight.exec("rollback", conn)
          Error("cannot load " <> table)
        }
      }
    }
    Ok(_) -> Ok(Nil)
    Error(_) -> Error("cannot read " <> table)
  }
}

/// A full-text query for words, each matched as a prefix after stemming, so
/// "landscaping" also finds "landscape". Every word must be there.
pub fn all_words(terms: List(String)) -> String {
  words(terms, " AND ")
}

/// The same, but one word is enough.
pub fn any_word(terms: List(String)) -> String {
  words(terms, " OR ")
}

fn words(terms: List(String), joiner: String) -> String {
  terms
  |> list.map(fn(term) { "\"" <> string.replace(term, "\"", "") <> "\"*" })
  |> string.join(joiner)
}

/// Codes whose index phrases contain every word, most phrases first. When
/// no phrase has them all, the codes for the most specific single word (the
/// one fewest phrases mention).
pub fn indexed_codes(conn: Connection, terms: List(String)) -> List(String) {
  let lookup = fn(terms) {
    sqlight.query(
      "select code, count(*) from naics_index where naics_index match ?
       group by code order by 2 desc, 1 limit 8",
      on: conn,
      with: [sqlight.text(all_words(terms))],
      expecting: {
        use code <- decode.field(0, decode.string)
        use phrases <- decode.field(1, decode.int)
        decode.success(#(code, phrases))
      },
    )
    |> result.unwrap([])
  }
  case terms {
    [] -> []
    _ ->
      case lookup(terms), terms {
        [], [_, _, ..] ->
          terms
          |> list.map(fn(term) { lookup([term]) })
          |> list.filter(fn(rows) { rows != [] })
          |> list.sort(fn(a, b) { int.compare(phrases(a), phrases(b)) })
          |> list.first
          |> result.unwrap([])
          |> list.map(fn(row) { row.0 })
        all, _ -> list.map(all, fn(row) { row.0 })
      }
  }
}

fn phrases(rows: List(#(String, Int))) -> Int {
  list.fold(rows, 0, fn(acc, row) { acc + row.1 })
}

/// Pair each code with its official title (or the code itself if it has
/// none), keeping the order given.
pub fn titled(
  conn: Connection,
  codes: List(String),
) -> List(#(String, String)) {
  list.map(codes, fn(code) { #(code, title(conn, code) |> result.unwrap(code)) })
}

pub fn title(conn: Connection, code: String) -> Result(String, Nil) {
  sqlight.query(
    "select title from naics_titles where code = ?",
    on: conn,
    with: [sqlight.text(code)],
    expecting: decode.at([0], decode.string),
  )
  |> result.replace_error(Nil)
  |> result.try(list.first)
}
