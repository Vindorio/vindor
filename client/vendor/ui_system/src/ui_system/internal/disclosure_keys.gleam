//// Keyboard helpers shared by the disclosure widgets (accordion, tabs,
//// toggle group): turning arrow/Home/End keys into a move, and working out
//// which index a move lands on.

import gleam/dynamic/decode
import gleam/list
import lustre/attribute.{type Attribute}
import lustre/event

/// Which arrow keys move between items.
pub type Orientation {
  /// ArrowLeft / ArrowRight.
  Horizontal
  /// ArrowUp / ArrowDown.
  Vertical
  /// All four arrows.
  Both
}

/// Where a key asks focus to go.
pub type Move {
  Next
  Prev
  First
  Last
}

/// The move a key stands for, if any. Home and End work in every orientation.
pub fn key_to_move(key: String, orientation: Orientation) -> Result(Move, Nil) {
  case key, orientation {
    "Home", _ -> Ok(First)
    "End", _ -> Ok(Last)
    "ArrowRight", Horizontal | "ArrowRight", Both -> Ok(Next)
    "ArrowLeft", Horizontal | "ArrowLeft", Both -> Ok(Prev)
    "ArrowDown", Vertical | "ArrowDown", Both -> Ok(Next)
    "ArrowUp", Vertical | "ArrowUp", Both -> Ok(Prev)
    _, _ -> Error(Nil)
  }
}

/// The index a move lands on in a list of `count` items. With `loop`, Next on
/// the last item wraps to the first (and Prev on the first to the last);
/// without it, the index stays put at the ends.
pub fn step(from: Int, count: Int, move: Move, loop: Bool) -> Int {
  case count <= 0 {
    True -> 0
    False ->
      case move {
        First -> 0
        Last -> count - 1
        Next if from >= count - 1 ->
          case loop {
            True -> 0
            False -> count - 1
          }
        Next -> from + 1
        Prev if from <= 0 ->
          case loop {
            True -> count - 1
            False -> 0
          }
        Prev -> from - 1
      }
  }
}

/// Like `step`, but skips items whose flag in `disabled` is `True`. Returns
/// `from` when every other item is disabled.
pub fn step_enabled(
  from: Int,
  disabled: List(Bool),
  move: Move,
  loop: Bool,
) -> Int {
  let count = list.length(disabled)
  let is_disabled = fn(index) {
    case list.drop(disabled, index) {
      [flag, ..] -> flag
      [] -> True
    }
  }
  // Home/End start from the far end and walk inwards; Next/Prev walk from
  // where focus is. Either way, give up after `count` tries.
  let #(start, walk) = case move {
    First -> #(0, Next)
    Last -> #(count - 1, Prev)
    _ -> #(step(from, count, move, loop), move)
  }
  find_enabled(start, walk, count, loop, is_disabled, count, from)
}

fn find_enabled(
  index: Int,
  walk: Move,
  count: Int,
  loop: Bool,
  is_disabled: fn(Int) -> Bool,
  tries: Int,
  fallback: Int,
) -> Int {
  case tries <= 0, is_disabled(index) {
    True, _ -> fallback
    False, False -> index
    False, True -> {
      let next = step(index, count, walk, loop)
      case next == index {
        True -> fallback
        False ->
          find_enabled(
            next,
            walk,
            count,
            loop,
            is_disabled,
            tries - 1,
            fallback,
          )
      }
    }
  }
}

/// A `keydown` listener for arrow/Home/End navigation. It only fires for those
/// keys (without Ctrl, Alt or Meta held) and stops the page scrolling for them;
/// every other key passes through untouched.
pub fn on_navigate(
  orientation: Orientation,
  handler: fn(Move) -> msg,
) -> Attribute(msg) {
  event.advanced("keydown", {
    use key <- decode.field("key", decode.string)
    use ctrl <- decode.optional_field("ctrlKey", False, decode.bool)
    use alt <- decode.optional_field("altKey", False, decode.bool)
    use meta <- decode.optional_field("metaKey", False, decode.bool)
    case ctrl || alt || meta, key_to_move(key, orientation) {
      False, Ok(move) ->
        decode.success(event.handler(
          dispatch: handler(move),
          prevent_default: True,
          stop_propagation: False,
        ))
      _, _ -> decode.failure(event.handler(handler(First), False, False), "key")
    }
  })
}
