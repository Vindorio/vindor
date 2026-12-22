//// Where a floating element (popover, menu, tooltip) sits next to the thing
//// that opened it: a side, then an alignment along that side.
////
//// ```gleam
//// popover.popover([popover.placement(placement.BottomStart)], trigger, content)
//// ```
////
//// The side flips to the opposite one when there is not enough room, and the
//// element shifts along the side to stay inside the viewport.

import gleam/list
import gleam/result

pub type Placement {
  TopStart
  Top
  TopEnd
  RightStart
  Right
  RightEnd
  BottomStart
  Bottom
  BottomEnd
  LeftStart
  Left
  LeftEnd
}

/// Every placement, clockwise from the top-left corner.
pub const all = [
  TopStart,
  Top,
  TopEnd,
  RightStart,
  Right,
  RightEnd,
  BottomStart,
  Bottom,
  BottomEnd,
  LeftStart,
  Left,
  LeftEnd,
]

/// The kebab-case name: `"bottom-start"`. This is the attribute value the
/// overlay elements read.
pub fn to_string(placement: Placement) -> String {
  case placement {
    TopStart -> "top-start"
    Top -> "top"
    TopEnd -> "top-end"
    RightStart -> "right-start"
    Right -> "right"
    RightEnd -> "right-end"
    BottomStart -> "bottom-start"
    Bottom -> "bottom"
    BottomEnd -> "bottom-end"
    LeftStart -> "left-start"
    Left -> "left"
    LeftEnd -> "left-end"
  }
}

/// Parse a name made by `to_string`.
pub fn from_string(name: String) -> Result(Placement, Nil) {
  list.find(all, fn(placement) { to_string(placement) == name })
}

/// Parse a name, falling back to `default` for anything unknown.
pub fn parse(name: String, default: Placement) -> Placement {
  from_string(name) |> result.unwrap(default)
}

/// The Gleam constructor's name, for code snippets: `"BottomStart"`.
pub fn constructor_name(placement: Placement) -> String {
  case placement {
    TopStart -> "TopStart"
    Top -> "Top"
    TopEnd -> "TopEnd"
    RightStart -> "RightStart"
    Right -> "Right"
    RightEnd -> "RightEnd"
    BottomStart -> "BottomStart"
    Bottom -> "Bottom"
    BottomEnd -> "BottomEnd"
    LeftStart -> "LeftStart"
    Left -> "Left"
    LeftEnd -> "LeftEnd"
  }
}
