import birdie
import lustre/element
import lustre/element/html
import ui_system/layout/aside

fn side() {
  html.nav([], [html.text("Links")])
}

fn main() {
  html.div([], [html.text("Content")])
}

pub fn aside_default_test() {
  aside.aside([], side(), main())
  |> element.to_string
  |> birdie.snap(title: "aside default")
}

pub fn aside_variants_test() {
  html.div([], [
    aside.aside(
      [aside.content_first(), aside.min_width(60), aside.side_width("14rem")],
      side(),
      main(),
    ),
    aside.aside([aside.content_last(), aside.align_start()], side(), main()),
    aside.aside([aside.align_centre(), aside.packed()], side(), main()),
    aside.aside([aside.align_end(), aside.tight()], side(), main()),
    aside.aside([aside.stretch(), aside.relaxed()], side(), main()),
    aside.aside([aside.loose(), aside.space("1rem")], side(), main()),
    aside.of(html.section, [], side(), main()),
    aside.aside([aside.min_width(5)], side(), main()),
    aside.aside([aside.min_content_width("20rem")], side(), main()),
  ])
  |> element.to_string
  |> birdie.snap(title: "aside variants")
}

pub fn min_width_clamps_test() {
  assert aside.min_width(5) == aside.min_content_width("10%")
  assert aside.min_width(95) == aside.min_content_width("90%")
  assert aside.min_width(60) == aside.min_content_width("60%")
}
