import birdie
import lustre/attribute
import lustre/element
import lustre/element/html
import ui_system/button
import ui_system/card

pub fn card_default_test() {
  card.card([], [
    card.header([], [
      card.eyebrow([], [html.text("Guide")]),
      card.title([], [html.text("Layout")]),
    ]),
    card.content([], [html.text("Stacks and clusters.")]),
    card.footer([], [button.button([button.small()], [html.text("Read")])]),
  ])
  |> element.to_string
  |> birdie.snap(title: "card default")
}

pub fn card_interactive_test() {
  card.card([card.interactive()], [
    card.header([], [
      card.title_link([attribute.href("/guides/layout")], [html.text("Layout")]),
    ]),
    card.content([], [html.text("Stacks and clusters.")]),
  ])
  |> element.to_string
  |> birdie.snap(title: "card interactive")
}

pub fn card_variants_test() {
  html.div([], [
    card.card([card.soft(), card.round()], [html.text("Soft")]),
    card.card([card.raised(), card.square()], [html.text("Raised")]),
    card.of(html.article, [], [
      card.header([], [card.title_of(html.h2, [], [html.text("Post")])]),
    ]),
  ])
  |> element.to_string
  |> birdie.snap(title: "card variants")
}

pub fn card_css_variables_test() {
  card.card(
    [
      card.background("white"),
      card.border("black"),
      card.border_width("2px"),
      card.padding("1rem", "2rem"),
      card.padding_x("1rem"),
      card.padding_y("2rem"),
      card.radius("0"),
    ],
    [card.content([], [html.text("Custom")])],
  )
  |> element.to_string
  |> birdie.snap(title: "card css variables")
}
