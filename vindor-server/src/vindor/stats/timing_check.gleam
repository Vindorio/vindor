//// `make stats-timing-check`: a person answers the item timing question for
//// a sample of the items the model labelled, so the page can say how often
//// the model agrees with a person.
////
//// The person sees the item and the question with its options, never the
//// model's answer. The sample is the same every time: the items are taken
//// in the order of a hash of their description and unit, skipping those
//// already answered. Nothing is sent anywhere.

import gleam/bit_array
import gleam/crypto
import gleam/int
import gleam/io
import gleam/list
import gleam/result
import gleam/set
import gleam/string
import sqlight.{type Connection}
import vindor/stats/store.{type ItemTiming}
import vindor/stats/timing
import vindor_core/clock

/// The most items one sample holds.
pub const size = 50

/// Up to `size` items with a used label that no person has answered, in a
/// fixed order: by the SHA-256 of `description|unit`.
pub fn sample(
  timings: List(ItemTiming),
  checks: List(#(String, String, String)),
) -> List(ItemTiming) {
  let answered = list.map(checks, fn(c) { #(c.0, c.1) }) |> set.from_list
  list.filter(timings, fn(t) {
    result.is_ok(timing.label(t))
    && !set.contains(answered, #(t.description, t.unit))
  })
  |> list.map(fn(t) { #(order(t), t) })
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.map(fn(pair) { pair.1 })
  |> list.take(size)
}

fn order(t: ItemTiming) -> String {
  crypto.hash(
    crypto.Sha256,
    bit_array.from_string(t.description <> "|" <> t.unit),
  )
  |> bit_array.base16_encode
}

/// The answer a typed letter stands for.
fn answer(letter: String) -> Result(String, Nil) {
  case string.lowercase(string.trim(letter)) {
    "e" -> Ok("early")
    "l" -> Ok("late")
    "t" -> Ok("throughout")
    "u" -> Ok("unclear")
    _ -> Error(Nil)
  }
}

pub fn main() -> Nil {
  let outcome =
    store.with(fn(conn) {
      let items = sample(store.timings(conn), store.timing_checks(conn))
      io.println(
        int.to_string(list.length(items))
        <> " items to check. For each, answer the question as you read the item. Type e, l, t or u; s skips; q stops.",
      )
      io.println("")
      io.println(timing.instructions)
      list.each(timing.options(), fn(o) {
        io.println(
          "  " <> string.slice(o.0, 0, 1) <> " = " <> o.0 <> ": " <> o.1,
        )
      })
      ask_each(conn, items)
      let #(agree, checked) =
        timing.agreement(store.timings(conn), store.timing_checks(conn))
      io.println("")
      io.println(case checked {
        0 -> "No item has been checked yet."
        _ ->
          int.to_string(checked)
          <> " checked so far; the model agrees on "
          <> int.to_string(agree)
          <> " ("
          <> timing.percent(int.to_float(agree) /. int.to_float(checked))
          <> ")."
      })
    })
  case outcome {
    Ok(Nil) -> Nil
    Error(message) -> io.println_error("failed: " <> message)
  }
}

fn ask_each(conn: Connection, items: List(ItemTiming)) -> Nil {
  case items {
    [] -> Nil
    [item, ..rest] -> {
      io.println("")
      io.println(item.description <> "   (paid by " <> item.unit <> ")")
      case read_line("e / l / t / u, s skips, q stops: ") {
        Error(Nil) -> Nil
        Ok(line) ->
          case string.lowercase(string.trim(line)) {
            "q" -> Nil
            "s" -> ask_each(conn, rest)
            typed ->
              case answer(typed) {
                Ok(given) -> {
                  store.set_timing_check(
                    conn,
                    item.description,
                    item.unit,
                    given,
                    clock.now(),
                  )
                  ask_each(conn, rest)
                }
                Error(Nil) -> {
                  io.println("Type e, l, t or u (s skips, q stops).")
                  ask_each(conn, [item, ..rest])
                }
              }
          }
      }
    }
  }
}

@external(erlang, "vindor_stats_ffi", "read_line")
fn read_line(prompt: String) -> Result(String, Nil)
