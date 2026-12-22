//// Stories for the app-shell pieces: the stepper (pursuit stages) and the
//// app bar.

import gleam/int
import gleam/list
import gleam/string
import lustre/attribute
import lustre/element/html
import playground/stories/actions
import playground/story.{type Story, Story}
import ui_system/app_bar
import ui_system/badge
import ui_system/role
import ui_system/stepper.{type Step, Current, Done, Skipped, Step, Upcoming}

pub fn stories() -> List(Story) {
  [stepper_story(), app_bar_story()]
}

/// The preview width: the full pane, or a narrow box that shows the
/// container-query layout.
fn width(name: String) -> attribute.Attribute(msg) {
  case name {
    "narrow" -> attribute.style("width", "min(100%, 360px)")
    _ -> attribute.style("width", "100%")
  }
}

// STEPPER ---------------------------------------------------------------------

const stages = ["Tracking", "Pursuing", "Bid ready", "Submitted"]

/// The pursuit stages for an outcome. A lost pursuit keeps the stages it
/// reached (up to and including `stage`) and skips the rest.
fn pursuit(outcome: String, stage: Int) -> List(Step) {
  case outcome {
    "won" ->
      list.append(list.map(stages, Step(_, Done)), [Step("Won", Current)])
    "lost" ->
      list.append(
        list.index_map(stages, fn(label, index) {
          Step(label, case index <= stage {
            True -> Done
            False -> Skipped
          })
        }),
        [Step("Lost", Current)],
      )
    _ ->
      list.append(stepper.progress(stages, current: stage), [
        Step("Won", Upcoming),
      ])
  }
}

fn outcome_role(outcome: String) -> String {
  case outcome {
    "won" -> "success"
    "lost" -> "danger"
    _ -> "primary"
  }
}

fn state_code(state: stepper.State) -> String {
  case state {
    Done -> "stepper.Done"
    Current -> "stepper.Current"
    Upcoming -> "stepper.Upcoming"
    Skipped -> "stepper.Skipped"
  }
}

fn stepper_story() -> Story {
  Story(
    id: "stepper",
    title: "Stepper",
    group: story.DataDisplay,
    summary: "Where something is in a fixed run of stages: an <ol> of dots and labels joined by a 1px line. Done steps show a check, the current step has aria-current=\"step\" and takes the role's colour (danger for a lost pursuit, success for a won one), skipped steps are struck through behind a dashed line. Below 520px of container width it stacks vertically.",
    origin: "Vindor",
    controls: [
      story.select("outcome", "Outcome", ["open", "won", "lost"]),
      story.range("stage", "Stage reached", 0, 3, 2),
      story.check("compact", "Compact", False),
      story.select("width", "Container", ["full", "narrow"]),
    ],
    render: fn(values) {
      let outcome = story.get(values, "outcome")
      html.div([width(story.get(values, "width"))], [
        stepper.stepper(
          [
            attribute.aria_label("Pursuit stage"),
            actions.role_attr(outcome_role(outcome)),
            case story.is(values, "compact") {
              True -> stepper.compact()
              False -> attribute.none()
            },
          ],
          pursuit(outcome, story.int(values, "stage")),
        ),
      ])
    },
    code: fn(values) {
      let outcome = story.get(values, "outcome")
      let attrs =
        list.flatten([
          ["attribute.aria_label(\"Pursuit stage\")"],
          actions.role_code(outcome_role(outcome)),
          story.when(story.is(values, "compact"), "stepper.compact()"),
        ])
      let steps =
        pursuit(outcome, story.int(values, "stage"))
        |> list.map(fn(step) {
          "  stepper.Step("
          <> story.quote(step.label)
          <> ", "
          <> state_code(step.state)
          <> "),"
        })
      "stepper.stepper("
      <> story.attrs(attrs)
      <> ", [\n"
      <> string.join(steps, "\n")
      <> "\n])"
    },
  )
}

// APP BAR ---------------------------------------------------------------------

const pages = ["Pursuits", "Search", "Settings"]

fn app_bar_story() -> Story {
  Story(
    id: "app-bar",
    title: "App bar",
    group: story.Actions,
    summary: "A sticky <header> on the surface colour with a 1px bottom border: the brand, a <nav aria-label=\"Main\"> of plain <a href> links (the current one has aria-current=\"page\" and a 2px underline in the role's colour) and trailing chips or counts. Under 640px of width the links move to a second row that scrolls sideways; no menu button, no JavaScript.",
    origin: "Vindor",
    controls: [
      story.select("current", "Current page", pages),
      story.check("trailing", "Trailing items", True),
      story.range("count", "Count", 0, 150, 3),
      story.select("role", "Role", actions.roles),
      story.select("width", "Container", ["full", "narrow"]),
    ],
    render: fn(values) {
      let current = story.get(values, "current")
      // Links point back at this story so clicking them keeps you here.
      let href = "#/app-bar"
      html.div([width(story.get(values, "width"))], [
        app_bar.app_bar(
          [actions.role_attr(story.get(values, "role"))],
          brand: html.a([attribute.href(href)], [html.text("Vindor")]),
          links: list.map(pages, fn(page) {
            app_bar.link(href, page, current: page == current)
          }),
          trailing: case story.is(values, "trailing") {
            True -> [
              badge.badge([badge.soft(), role.success()], [
                badge.indicator([]),
                html.text("Synced"),
              ]),
              badge.count([role.danger()], story.int(values, "count")),
            ]
            False -> []
          },
        ),
      ])
    },
    code: fn(values) {
      let current = story.get(values, "current")
      let links =
        list.map(pages, fn(page) {
          "    app_bar.link("
          <> story.quote("/" <> string.lowercase(page))
          <> ", "
          <> story.quote(page)
          <> ", current: "
          <> case page == current {
            True -> "True"
            False -> "False"
          }
          <> "),"
        })
      let trailing = case story.is(values, "trailing") {
        True ->
          "[\n    badge.badge([badge.soft(), role.success()], [\n      badge.indicator([]),\n      html.text(\"Synced\"),\n    ]),\n    badge.count([role.danger()], "
          <> int.to_string(story.int(values, "count"))
          <> "),\n  ]"
        False -> "[]"
      }
      "app_bar.app_bar(\n  "
      <> story.attrs(actions.role_code(story.get(values, "role")))
      <> ",\n  brand: html.a([attribute.href(\"/\")], [html.text(\"Vindor\")]),\n  links: [\n"
      <> string.join(links, "\n")
      <> "\n  ],\n  trailing: "
      <> trailing
      <> ",\n)"
    },
  )
}
