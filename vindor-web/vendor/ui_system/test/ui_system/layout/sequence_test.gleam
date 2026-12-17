import birdie
import lustre/element
import lustre/element/html
import ui_system/layout/sequence

fn items() {
  [html.div([], [html.text("A")]), html.div([], [html.text("B")])]
}

pub fn sequence_default_test() {
  sequence.sequence([], items())
  |> element.to_string
  |> birdie.snap(title: "sequence default")
}

pub fn sequence_variants_test() {
  html.div([], [
    sequence.sequence(
      [sequence.breakpoint("40rem"), sequence.split(3)],
      items(),
    ),
    sequence.sequence([sequence.split(0), sequence.packed()], items()),
    sequence.sequence([sequence.split(20), sequence.tight()], items()),
    sequence.sequence([sequence.relaxed()], items()),
    sequence.sequence([sequence.loose(), sequence.space("3px")], items()),
    sequence.of(html.section, [], items()),
  ])
  |> element.to_string
  |> birdie.snap(title: "sequence variants")
}
