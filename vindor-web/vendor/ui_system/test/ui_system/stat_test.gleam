import birdie
import lustre/element
import lustre/element/html
import ui_system/stat

pub fn stat_direction_test() {
  assert stat.direction(4.2) == stat.Up
  assert stat.direction(-0.3) == stat.Down
  assert stat.direction(0.04) == stat.Flat
  assert stat.direction(-0.04) == stat.Flat
}

pub fn stat_sparkline_points_test() {
  assert stat.sparkline_points([0.0, 1.0, 0.5]) == "0,30 50,2 100,16"
  assert stat.sparkline_points([2.0, 2.0]) == "0,16 100,16"
}

pub fn stat_tile_test() {
  stat.stat([], label: "Evals run", value: "12,480", footer: [
    stat.delta([], change: 4.2),
    stat.sparkline([], [3.0, 5.0, 4.0, 7.0]),
  ])
  |> element.to_string
  |> birdie.snap(title: "stat tile")
}

pub fn stat_deltas_test() {
  html.div([], [
    stat.delta([stat.inverted()], change: -12.25),
    stat.delta([], change: 0.0),
    stat.stat([], label: "p50", value: "182 ms", footer: []),
  ])
  |> element.to_string
  |> birdie.snap(title: "stat deltas")
}
