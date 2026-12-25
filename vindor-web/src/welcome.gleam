//// The welcome card a first sign-in lands on (`/welcome`): your new
//// account's handle and its account ID (the DID), and why that ID is not
//// your UEI. Then on to your company, or skip to Matches.

import lustre/attribute.{class}
import lustre/element.{type Element}
import lustre/element/html
import ui/kit
import ui_system/alert
import ui_system/button
import ui_system/card
import ui_system/copy_button
import ui_system/layout/cluster
import ui_system/role
import vindor_core/api/account.{type Me}

/// The card for a signed-in member. With `public_accounts` the account can
/// be looked up from outside, so it links to an outside viewer.
pub fn view(me: Me, public_accounts public_accounts: Bool) -> Element(msg) {
  html.div([class("welcome-page")], [
    kit.page_head("Welcome", "Your account is ready", "", []),
    card.of(html.section, [class("welcome-card")], [
      card.content([], [
        html.dl([class("welcome-rows")], [
          row("Handle", [html.text("@" <> me.handle)], [
            html.text("Your company's name on the network. You can change it."),
          ]),
          row(
            "Account ID",
            [
              html.code([class("welcome-did")], [html.text(me.did)]),
              copy_button.copy_button([], text: me.did),
            ],
            [
              html.text(
                "Permanent. It stays the same if you change your handle or "
                <> "move servers.",
              ),
            ],
          ),
        ]),
        case public_accounts {
          True ->
            html.p([class("small")], [
              html.a(
                [
                  attribute.href("https://pdsls.dev/at://" <> me.did),
                  attribute.target("_blank"),
                  attribute.rel("noopener"),
                ],
                [html.text("See your account on pdsls.dev")],
              ),
            ])
          False -> element.none()
        },
        alert.of(html.section, [role.primary(), class("welcome-not-uei")], [
          alert.title([], [html.text("This is not your UEI")]),
          alert.content([], [
            html.p([], [
              html.text(
                "SAM.gov gives your business its UEI. The network gives your "
                <> "account this ID. You'll add your UEI next, and it's saved "
                <> "in your account as a record.",
              ),
            ]),
          ]),
        ]),
      ]),
      card.footer([], [
        cluster.cluster([], [
          button.link([attribute.href("/welcome/company")], [
            html.text("Next: add your company"),
          ]),
          html.a([attribute.href("/matches")], [html.text("Skip for now")]),
        ]),
      ]),
    ]),
  ])
}

fn row(
  label: String,
  value: List(Element(msg)),
  note: List(Element(msg)),
) -> Element(msg) {
  html.div([class("welcome-row")], [
    html.dt([], [html.text(label)]),
    html.dd([], [
      html.div([class("welcome-value")], value),
      html.p([class("muted small")], note),
    ]),
  ])
}
