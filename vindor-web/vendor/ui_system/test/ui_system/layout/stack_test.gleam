import birdie
import lustre/element
import lustre/element/html
import ui_system/layout/stack

fn items() {
  [html.p([], [html.text("One")]), html.p([], [html.text("Two")])]
}

pub fn stack_default_test() {
  stack.stack([], items())
  |> element.to_string
  |> birdie.snap(title: "stack default")
}

pub fn stack_variants_test() {
  html.div([], [
    stack.stack([stack.packed()], items()),
    stack.stack([stack.tight(), stack.align_start()], items()),
    stack.stack([stack.relaxed(), stack.align_centre()], items()),
    stack.stack([stack.loose(), stack.align_end()], items()),
    stack.stack([stack.space("2.5rem"), stack.stretch()], items()),
    stack.of(html.ul, [stack.tight()], [html.li([], [html.text("Item")])]),
  ])
  |> element.to_string
  |> birdie.snap(title: "stack variants")
}
