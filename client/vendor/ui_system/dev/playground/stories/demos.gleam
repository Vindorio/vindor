//// Demo pages composed only from library parts: a Bluesky-style feed and
//// composer, and a TypeSafe-style typed answer.

import gleam/int
import gleam/string
import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import playground/story.{type Story, type Values, Story}
import ui_system/avatar
import ui_system/button
import ui_system/char_ring
import ui_system/chip
import ui_system/code_block
import ui_system/confidence
import ui_system/eyebrow
import ui_system/icon
import ui_system/meter
import ui_system/probability
import ui_system/role
import ui_system/schema
import ui_system/textarea

pub fn stories() -> List(Story) {
  [post_demo(), answer_demo()]
}

// BLUESKY FEED ----------------------------------------------------------------

fn post_demo() -> Story {
  Story(
    id: "demo-post",
    title: "Post & composer",
    group: story.Demos,
    summary: "A Bluesky-style feed built only from ui_system parts: avatar, buttons, icons, the character ring and a textarea. Liking is the decision here, so it uses the accent.",
    origin: "Bluesky",
    controls: [
      story.text(
        "draft",
        "Draft",
        "Shipping a Gleam design system today: Bluesky's palette, TypeSafe's precision.",
      ),
      story.check("liked", "Liked", False),
      story.check("reposted", "Reposted", False),
      story.check("following", "Following", False),
    ],
    render: fn(values) {
      html.div([class("demo-feed")], [
        composer(values),
        post(
          values,
          name: "Ada Lovelace",
          handle: "ada.example.com",
          time: "2m",
          body: "Typed questions, calibrated answers. The best UI for a probability is a bar you can read at a glance.",
          likes: 41,
          reposts: 7,
          replies: 3,
        ),
      ])
    },
    code: fn(_) {
      "html.div([class(\"post-actions\")], [
  button.button([button.ghost(), button.small(), role.base()], [
    icon.chat_bubble([]), html.text(\"3\"),
  ]),
  button.button([button.ghost(), button.small(), role.accent()], [
    icon.heart_filled([]), html.text(\"42\"),
  ]),
])"
    },
  )
}

fn composer(values: Values) -> Element(story.Event) {
  let draft = story.get(values, "draft")
  let count = string.length(draft)
  html.section([class("demo-composer")], [
    avatar.initials([avatar.medium()], name: "You There"),
    html.div([class("demo-composer-body")], [
      textarea.textarea(
        [
          textarea.auto_grow(),
          attribute.aria_label("Write a post"),
          attribute.placeholder("What's up?"),
          event.on_input(story.Set("draft", _)),
        ],
        draft,
      ),
      html.div([class("demo-composer-bar")], [
        button.button(
          [
            button.ghost(),
            button.icon(),
            button.small(),
            attribute.aria_label("Add image"),
          ],
          [icon.image([])],
        ),
        html.div([class("demo-composer-send")], [
          char_ring.char_ring([], count:, limit: 300),
          button.button(
            [
              button.small(),
              button.disabled(count == 0 || count > 300),
              event.on_click(story.Log(
                "posted " <> int.to_string(count) <> " characters",
              )),
            ],
            [html.text("Post")],
          ),
        ]),
      ]),
    ]),
  ])
}

fn post(
  values: Values,
  name name: String,
  handle handle: String,
  time time: String,
  body body: String,
  likes likes: Int,
  reposts reposts: Int,
  replies replies: Int,
) -> Element(story.Event) {
  let liked = story.is(values, "liked")
  let reposted = story.is(values, "reposted")
  let following = story.is(values, "following")
  let toggle = fn(key, on) {
    story.Set(key, case on {
      True -> "false"
      False -> "true"
    })
  }
  html.article([class("demo-post")], [
    avatar.initials([avatar.medium()], name:),
    html.div([class("demo-post-body")], [
      html.header([class("demo-post-head")], [
        html.strong([], [html.text(name)]),
        html.span([class("ui-muted")], [
          html.text("@" <> handle <> " · " <> time),
        ]),
        button.button(
          [
            button.tiny(),
            case following {
              True -> role.base()
              False -> attribute.none()
            },
            case following {
              True -> button.soft()
              False -> attribute.none()
            },
            event.on_click(toggle("following", following)),
          ],
          case following {
            True -> [icon.check([]), html.text("Following")]
            False -> [icon.plus([]), html.text("Follow")]
          },
        ),
      ]),
      html.p([class("demo-post-text")], [html.text(body)]),
      html.div([class("demo-post-actions")], [
        action(
          [role.base()],
          icon.chat_bubble([]),
          replies,
          "Reply",
          story.Log("reply"),
        ),
        action(
          [
            case reposted {
              True -> role.success()
              False -> role.base()
            },
          ],
          icon.loop([]),
          reposts + bool_int(reposted),
          "Repost",
          toggle("reposted", reposted),
        ),
        action(
          [
            case liked {
              True -> role.accent()
              False -> role.base()
            },
            attribute.aria_pressed(bool_string(liked)),
          ],
          case liked {
            True -> icon.heart_filled([])
            False -> icon.heart([])
          },
          likes + bool_int(liked),
          "Like",
          toggle("liked", liked),
        ),
        action([role.base()], icon.share_1([]), 0, "Share", story.Log("share")),
      ]),
    ]),
  ])
}

fn action(
  attrs,
  glyph,
  count: Int,
  label: String,
  msg,
) -> Element(story.Event) {
  button.button(
    [
      button.ghost(),
      button.small(),
      attribute.aria_label(label),
      event.on_click(msg),
      ..attrs
    ],
    [
      glyph,
      case count {
        0 -> element.none()
        n -> html.span([class("ui-tabular")], [html.text(int.to_string(n))])
      },
    ],
  )
}

fn bool_int(value: Bool) -> Int {
  case value {
    True -> 1
    False -> 0
  }
}

fn bool_string(value: Bool) -> String {
  case value {
    True -> "true"
    False -> "false"
  }
}

// TYPESAFE ANSWER -------------------------------------------------------------

fn answer_demo() -> Story {
  Story(
    id: "demo-answer",
    title: "Typed answer",
    group: story.Demos,
    summary: "A TypeSafe-style decision: the typed question as a schema, the call as code, and the answer as a confidence chart, probability rows and a segmented meter. Only the winner gets the accent.",
    origin: "TypeSafe",
    controls: [
      story.range("positive", "Positive", 0, 100, 72),
      story.range("neutral", "Neutral", 0, 100, 20),
      story.range("negative", "Negative", 0, 100, 8),
    ],
    render: fn(values) {
      let options = [
        #("Positive", int.to_float(story.int(values, "positive"))),
        #("Neutral", int.to_float(story.int(values, "neutral"))),
        #("Negative", int.to_float(story.int(values, "negative"))),
      ]
      html.div([class("demo-answer")], [
        html.section([class("demo-answer-left")], [
          eyebrow.eyebrow([], [html.text("Question type")]),
          schema.schema([], [
            schema.field(
              name: "tone",
              type_: "Choice(Tone)",
              required: True,
              description: "The overall tone of the review.",
              children: [
                schema.field(
                  name: "options",
                  type_: "List(String)",
                  required: True,
                  description: "Positive, Neutral, Negative",
                  children: [],
                ),
                schema.field(
                  name: "context",
                  type_: "Option(String)",
                  required: False,
                  description: "Extra instructions for the model.",
                  children: [],
                ),
              ],
            ),
          ]),
          code_block.new(
            "let answer =
  classify.choice(review, options: [\"Positive\", \"Neutral\", \"Negative\"])

case answer.confidence >. 0.7 {
  True -> publish(review)
  False -> send_to_human(review)
}",
          )
            |> code_block.language("gleam")
            |> code_block.filename("decide.gleam")
            |> code_block.highlight([4])
            |> code_block.view([]),
        ]),
        html.section([class("demo-answer-right")], [
          confidence.confidence(
            [],
            question: "What is the tone of this review?",
            options:,
          ),
          probability.probability([], options),
          html.div([class("demo-answer-meter")], [
            chip.chip([chip.mono()], [html.text("Classifier.Confidence")]),
            meter.meter(
              [meter.accent()],
              value: int.to_float(max3(values)),
              max: int.to_float(
                story.int(values, "positive")
                + story.int(values, "neutral")
                + story.int(values, "negative")
                |> int.max(1),
              ),
            ),
          ]),
        ]),
      ])
    },
    code: fn(values) { "confidence.confidence([],
  question: \"What is the tone of this review?\",
  options: [
    #(\"Positive\", " <> int.to_string(story.int(values, "positive")) <> ".0),
    #(\"Neutral\", " <> int.to_string(story.int(values, "neutral")) <> ".0),
    #(\"Negative\", " <> int.to_string(story.int(values, "negative")) <> ".0),
  ],
)" },
  )
}

fn max3(values: Values) -> Int {
  story.int(values, "positive")
  |> int.max(story.int(values, "neutral"))
  |> int.max(story.int(values, "negative"))
}
