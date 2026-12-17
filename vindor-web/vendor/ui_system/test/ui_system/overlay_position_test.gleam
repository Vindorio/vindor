import gleam/list
import ui_system/internal/overlay_position.{Position, Rect}
import ui_system/placement

const viewport = Rect(0.0, 0.0, 1000.0, 800.0)

// A 100×40 button in the middle of the viewport.
const anchor = Rect(450.0, 380.0, 100.0, 40.0)

const panel = Rect(0.0, 0.0, 200.0, 120.0)

fn place(anchor, floating, preferred) {
  overlay_position.compute(
    anchor:,
    floating:,
    viewport:,
    placement: preferred,
    gap: 8.0,
  )
}

pub fn bottom_placements_test() {
  assert place(anchor, panel, placement.BottomStart)
    == Position(
      x: 450.0,
      y: 428.0,
      placement: placement.BottomStart,
      arrow: 50.0,
    )
  assert place(anchor, panel, placement.Bottom)
    == Position(x: 400.0, y: 428.0, placement: placement.Bottom, arrow: 100.0)
  assert place(anchor, panel, placement.BottomEnd)
    == Position(
      x: 350.0,
      y: 428.0,
      placement: placement.BottomEnd,
      arrow: 150.0,
    )
}

pub fn top_and_side_placements_test() {
  assert place(anchor, panel, placement.Top)
    == Position(x: 400.0, y: 252.0, placement: placement.Top, arrow: 100.0)
  assert place(anchor, panel, placement.RightStart)
    == Position(
      x: 558.0,
      y: 380.0,
      placement: placement.RightStart,
      arrow: 20.0,
    )
  assert place(anchor, panel, placement.Left)
    == Position(x: 242.0, y: 340.0, placement: placement.Left, arrow: 60.0)
  assert place(anchor, panel, placement.LeftEnd)
    == Position(x: 242.0, y: 300.0, placement: placement.LeftEnd, arrow: 100.0)
}

pub fn flips_when_no_room_test() {
  // Near the bottom edge: bottom does not fit, top does.
  let low = Rect(450.0, 740.0, 100.0, 40.0)
  let position = place(low, panel, placement.BottomStart)
  assert position.placement == placement.TopStart
  assert position.y == 612.0

  // Near the left edge: left does not fit, right does.
  let left = Rect(20.0, 380.0, 100.0, 40.0)
  assert place(left, panel, placement.Left).placement == placement.Right
}

pub fn keeps_side_when_neither_fits_better_test() {
  // A panel taller than the room on both sides stays on the preferred side
  // when the opposite one is not roomier.
  let tall = Rect(0.0, 0.0, 200.0, 500.0)
  assert place(anchor, tall, placement.Bottom).placement == placement.Bottom
}

pub fn shifts_inside_viewport_test() {
  // Anchor at the right edge: a centred panel would overflow, so it shifts
  // left to stay 8px inside, and the arrow still points at the anchor.
  let edge = Rect(940.0, 100.0, 40.0, 30.0)
  let position = place(edge, panel, placement.Bottom)
  assert position.x == 792.0
  assert position.arrow == 168.0

  let corner = Rect(0.0, 100.0, 40.0, 30.0)
  assert place(corner, panel, placement.BottomEnd).x == 8.0
}

pub fn arrow_is_clamped_test() {
  // The anchor centre is outside the panel's edge: the arrow stays 12px in.
  let wide_anchor = Rect(100.0, 100.0, 600.0, 30.0)
  let position = place(wide_anchor, panel, placement.BottomStart)
  assert position.arrow == 188.0
}

pub fn placement_names_round_trip_test() {
  list.each(placement.all, fn(p) {
    assert placement.from_string(placement.to_string(p)) == Ok(p)
  })
  assert placement.parse("nowhere", placement.Top) == placement.Top
  assert overlay_position.side_name(placement.RightEnd) == "right"
}
