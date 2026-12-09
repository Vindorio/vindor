import birdie
import lustre/element
import lustre/element/html
import ui_system/char_ring
import ui_system/role

pub fn char_ring_state_test() {
  assert char_ring.state(count: 0, limit: 300) == char_ring.Normal
  assert char_ring.state(count: 269, limit: 300) == char_ring.Normal
  assert char_ring.state(count: 270, limit: 300) == char_ring.Warning
  assert char_ring.state(count: 300, limit: 300) == char_ring.Warning
  assert char_ring.state(count: 301, limit: 300) == char_ring.Over
}

pub fn char_ring_progress_test() {
  assert char_ring.progress(count: 150, limit: 300) == 0.5
  assert char_ring.progress(count: 400, limit: 300) == 1.0
  assert char_ring.progress(count: 5, limit: 0) == 0.0
}

pub fn char_ring_states_test() {
  html.div([], [
    char_ring.char_ring([], count: 0, limit: 300),
    char_ring.char_ring([role.accent()], count: 120, limit: 300),
    char_ring.char_ring([char_ring.small()], count: 280, limit: 300),
    char_ring.char_ring([], count: 320, limit: 300),
  ])
  |> element.to_string
  |> birdie.snap(title: "char_ring states")
}
