//// Place a floating element next to an anchor: one of twelve placements with
//// a gap, flipped to the opposite side when it does not fit, shifted along
//// the side to stay inside the viewport, and kept in place on scroll and
//// resize while it is open.
////
//// The maths (`compute`) is pure Gleam. The DOM side (`start`, `stop`)
//// shows the floating element in the top layer with the native Popover API
//// (`popover="manual"` + `showPopover()`) where the browser has it, and falls
//// back to `position: fixed` otherwise. Overlay CSS should reset the
//// popover UA styles (`inset: auto; margin: 0`) and only `display` the
//// element while it is open.

import gleam/float
import gleam/int
import ui_system/placement.{type Placement}

/// A box in viewport coordinates (CSS pixels).
pub type Rect {
  Rect(x: Float, y: Float, width: Float, height: Float)
}

/// Where the floating element goes. `placement` is the one actually used
/// after flipping; `arrow` is where the anchor's centre falls along the
/// floating element's edge (from its left or top), for drawing an arrow.
pub type Position {
  Position(x: Float, y: Float, placement: Placement, arrow: Float)
}

/// How a floating element follows its anchor.
pub type Options {
  Options(
    placement: Placement,
    /// Distance between anchor and floating element, in px. A negative gap
    /// reads it from the floating element's CSS instead: its computed
    /// `column-gap` (so a panel can set `column-gap: var(--gap)`), or 8px if
    /// that is not a length.
    gap: Int,
    /// Give the floating element at least the anchor's width.
    equal_width: Bool,
  )
}

/// How close to the viewport edge a floating element may get.
pub const viewport_padding = 8.0

/// The side of the anchor a placement uses: "top", "right", "bottom" or
/// "left". Overlays expose it as `data-side` for transform origins and
/// arrows.
pub fn side_name(placement: Placement) -> String {
  case side(placement) {
    North -> "top"
    East -> "right"
    South -> "bottom"
    West -> "left"
  }
}

// PURE PLACEMENT --------------------------------------------------------------

type Side {
  North
  East
  South
  West
}

type Align {
  Start
  Middle
  End
}

fn side(placement: Placement) -> Side {
  case placement {
    placement.TopStart | placement.Top | placement.TopEnd -> North
    placement.RightStart | placement.Right | placement.RightEnd -> East
    placement.BottomStart | placement.Bottom | placement.BottomEnd -> South
    placement.LeftStart | placement.Left | placement.LeftEnd -> West
  }
}

fn align(placement: Placement) -> Align {
  case placement {
    placement.TopStart
    | placement.RightStart
    | placement.BottomStart
    | placement.LeftStart -> Start
    placement.Top | placement.Right | placement.Bottom | placement.Left ->
      Middle
    placement.TopEnd
    | placement.RightEnd
    | placement.BottomEnd
    | placement.LeftEnd -> End
  }
}

fn make(side: Side, align: Align) -> Placement {
  case side, align {
    North, Start -> placement.TopStart
    North, Middle -> placement.Top
    North, End -> placement.TopEnd
    East, Start -> placement.RightStart
    East, Middle -> placement.Right
    East, End -> placement.RightEnd
    South, Start -> placement.BottomStart
    South, Middle -> placement.Bottom
    South, End -> placement.BottomEnd
    West, Start -> placement.LeftStart
    West, Middle -> placement.Left
    West, End -> placement.LeftEnd
  }
}

fn opposite(side: Side) -> Side {
  case side {
    North -> South
    East -> West
    South -> North
    West -> East
  }
}

/// Room between the anchor and the viewport edge on one side, after the gap
/// and the viewport padding.
fn room(anchor: Rect, viewport: Rect, side: Side, gap: Float) -> Float {
  let space = case side {
    North -> anchor.y -. viewport.y
    South -> viewport.y +. viewport.height -. { anchor.y +. anchor.height }
    West -> anchor.x -. viewport.x
    East -> viewport.x +. viewport.width -. { anchor.x +. anchor.width }
  }
  space -. gap -. viewport_padding
}

fn needed(floating: Rect, side: Side) -> Float {
  case side {
    North | South -> floating.height
    East | West -> floating.width
  }
}

/// Work out where `floating` (only its size is used) goes next to `anchor`
/// inside `viewport`.
///
/// - The preferred side flips to the opposite side when the floating element
///   does not fit and the opposite side has more room.
/// - Along the side, the element is shifted to stay `viewport_padding` away
///   from the viewport edges.
pub fn compute(
  anchor anchor: Rect,
  floating floating: Rect,
  viewport viewport: Rect,
  placement preferred: Placement,
  gap gap: Float,
) -> Position {
  let wanted = side(preferred)
  let side = case
    needed(floating, wanted) >. room(anchor, viewport, wanted, gap)
    && room(anchor, viewport, opposite(wanted), gap)
    >. room(anchor, viewport, wanted, gap)
  {
    True -> opposite(wanted)
    False -> wanted
  }
  let align = align(preferred)

  // Cross axis: where along the side the element starts.
  let #(anchor_start, anchor_size, size, view_start, view_size) = case side {
    North | South -> #(
      anchor.x,
      anchor.width,
      floating.width,
      viewport.x,
      viewport.width,
    )
    East | West -> #(
      anchor.y,
      anchor.height,
      floating.height,
      viewport.y,
      viewport.height,
    )
  }
  let cross = case align {
    Start -> anchor_start
    Middle -> anchor_start +. { anchor_size -. size } /. 2.0
    End -> anchor_start +. anchor_size -. size
  }
  let low = view_start +. viewport_padding
  let high = view_start +. view_size -. viewport_padding -. size
  let cross = case high <. low {
    True -> low
    False -> float.clamp(cross, low, high)
  }

  // Main axis: which side of the anchor.
  let main = case side {
    North -> anchor.y -. gap -. floating.height
    South -> anchor.y +. anchor.height +. gap
    West -> anchor.x -. gap -. floating.width
    East -> anchor.x +. anchor.width +. gap
  }

  let edge = float.min(12.0, size /. 2.0)
  let arrow =
    float.clamp(anchor_start +. anchor_size /. 2.0 -. cross, edge, size -. edge)

  case side {
    North | South ->
      Position(x: cross, y: main, placement: make(side, align), arrow:)
    East | West ->
      Position(x: main, y: cross, placement: make(side, align), arrow:)
  }
}

// DOM -------------------------------------------------------------------------

/// A DOM element.
pub type Node

/// Show `floating` next to `anchor` and keep it there on scroll, resize and
/// size changes until `stop` is called. Calling it again for a floating
/// element that is already shown just re-positions it with the new options.
pub fn start(anchor: Node, floating: Node, options: Options) -> Nil {
  track(anchor, floating, fn() { reposition(anchor, floating, options) })
}

/// Hide `floating` and stop following its anchor.
pub fn stop(floating: Node) -> Nil {
  untrack(floating)
}

fn reposition(anchor: Node, floating: Node, options: Options) -> Nil {
  let #(ax, ay, aw, ah) = measure(anchor)
  set_min_width(floating, case options.equal_width {
    True -> aw
    False -> -1.0
  })
  let #(fw, fh) = size(floating)
  let #(vx, vy, vw, vh) = viewport()
  let position =
    compute(
      anchor: Rect(ax, ay, aw, ah),
      floating: Rect(0.0, 0.0, fw, fh),
      viewport: Rect(vx, vy, vw, vh),
      placement: options.placement,
      gap: case options.gap < 0 {
        True -> css_gap(floating, 8.0)
        False -> int.to_float(options.gap)
      },
    )
  place(
    floating,
    position.x,
    position.y,
    placement.to_string(position.placement),
    side_name(position.placement),
    position.arrow,
  )
}

@external(javascript, "./overlay_position.ffi.mjs", "track")
fn track(anchor: Node, floating: Node, reposition: fn() -> Nil) -> Nil

@external(javascript, "./overlay_position.ffi.mjs", "untrack")
fn untrack(floating: Node) -> Nil

@external(javascript, "./overlay_position.ffi.mjs", "measure")
fn measure(node: Node) -> #(Float, Float, Float, Float)

@external(javascript, "./overlay_position.ffi.mjs", "size")
fn size(node: Node) -> #(Float, Float)

@external(javascript, "./overlay_position.ffi.mjs", "viewport")
fn viewport() -> #(Float, Float, Float, Float)

@external(javascript, "./overlay_position.ffi.mjs", "css_gap")
fn css_gap(node: Node, fallback: Float) -> Float

@external(javascript, "./overlay_position.ffi.mjs", "set_min_width")
fn set_min_width(node: Node, width: Float) -> Nil

@external(javascript, "./overlay_position.ffi.mjs", "place")
fn place(
  node: Node,
  x: Float,
  y: Float,
  placement: String,
  side: String,
  arrow: Float,
) -> Nil
