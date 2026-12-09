import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/select
import ui_system/slider

pub fn slider_test() {
  html.div([], [
    slider.slider([
      slider.min(0),
      slider.max(200),
      slider.step(5),
      slider.value(50),
      slider.fill(50, min: 0, max: 200),
      attribute.aria_label("Volume"),
    ]),
    slider.with_ticks([slider.value(1), slider.fill(1, min: 0, max: 3)], [
      "Low",
      "",
      "",
      "High",
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "slider variants")
}

pub fn fill_percent_test() {
  assert slider.fill_percent(50, 0, 200) == 25.0
  assert slider.fill_percent(1, 0, 3) == 33.33
  assert slider.fill_percent(-5, 0, 10) == 0.0
  assert slider.fill_percent(15, 0, 10) == 100.0
  assert slider.fill_percent(3, 3, 3) == 0.0
  assert slider.fill_percent(0, -10, 10) == 50.0
}

pub fn select_test() {
  html.div([], [
    select.select([attribute.aria_label("Language")], [
      select.placeholder("Pick one"),
      select.option("en", "English", selected: False),
      select.option("ja", "日本語", selected: True),
    ]),
    select.select([select.small(), select.invalid(True)], []),
  ])
  |> element.to_string
  |> birdie.snap(title: "select variants")
}
