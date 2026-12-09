import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/table

pub fn table_test() {
  table.scroll([attribute.aria_label("Results")], [
    table.table([table.compact(), table.striped(), table.sticky_header()], [
      table.caption([], [html.text("Eval results")]),
      table.head([], [
        table.row([], [
          table.header([], [html.text("Model")]),
          table.header([table.numeric()], [html.text("Accuracy")]),
        ]),
      ]),
      table.body([], [
        table.row([table.selected(True)], [
          table.row_header([], [html.text("jev-2")]),
          table.cell([table.numeric()], [html.text("94.1%")]),
        ]),
        table.row([table.selected(False)], [
          table.row_header([], [html.text("jev-1")]),
          table.cell([table.numeric()], [html.text("90.2%")]),
        ]),
      ]),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "table compact striped sticky")
}

pub fn table_comfortable_test() {
  table.table([table.comfortable()], [
    table.body([], [table.row([], [table.cell([], [html.text("x")])])]),
  ])
  |> element.to_string
  |> birdie.snap(title: "table comfortable")
}
