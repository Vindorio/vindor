import birdie
import lustre/element
import lustre/element/html
import ui_system/prose

fn body() {
  [
    html.h2([], [html.text("Title")]),
    html.p([], [html.text("Use "), html.code([], [html.text("gleam add")])]),
  ]
}

pub fn prose_default_test() {
  prose.prose([], body())
  |> element.to_string
  |> birdie.snap(title: "prose default")
}

pub fn prose_widths_test() {
  html.div([], [
    prose.prose([prose.narrow()], body()),
    prose.prose([prose.wide()], body()),
    prose.prose([prose.full()], body()),
    prose.of(html.article, [], body()),
  ])
  |> element.to_string
  |> birdie.snap(title: "prose widths")
}
