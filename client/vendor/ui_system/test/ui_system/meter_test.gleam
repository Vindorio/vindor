import birdie
import lustre/element
import lustre/element/html
import ui_system/meter

pub fn meter_default_test() {
  meter.meter([], value: 0.43, max: 1.0)
  |> element.to_string
  |> birdie.snap(title: "meter default")
}

pub fn meter_variants_test() {
  html.div([], [
    meter.labelled(
      [meter.segments(10), meter.accent()],
      label: "Confidence",
      value: 72.0,
      max: 100.0,
    ),
    meter.meter([meter.smooth(), meter.solid()], value: 3.0, max: 4.0),
    meter.meter([], value: 12.0, max: 10.0),
  ])
  |> element.to_string
  |> birdie.snap(title: "meter variants")
}
