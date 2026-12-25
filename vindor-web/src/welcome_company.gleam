//// The second welcome screen (`/welcome/company`): your company's legal
//// name, UEI, CAGE code, NAICS codes and website, saved as a record in
//// your own account (`io.vindor.bid.company/self`). Only the name is
//// needed. After a save it shows the record's address, the receipt.
////
//// On the public copy the working profile lives in this browser; a save
//// fills its empty name and NAICS codes there too, so Matches uses them.

import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import local
import lustre/attribute.{class}
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import remote.{describe}
import rsvp
import site
import ui/kit
import ui_system/alert
import ui_system/button
import ui_system/card
import ui_system/field
import ui_system/input
import ui_system/layout/cluster
import ui_system/layout/stack
import ui_system/role
import vindor_core/api/company.{type Company, Company}
import vindor_core/api/matches.{Profile}
import vindor_core/uei

/// The form as typed. NAICS codes stay raw text until save.
pub type Draft {
  Draft(
    legal_name: String,
    uei: String,
    cage: String,
    naics: String,
    website: String,
  )
}

pub type Model {
  Model(
    /// Whether the saved company has been asked for (and answered).
    asked: Bool,
    loaded: Bool,
    draft: Draft,
    /// A save is on its way.
    busy: Bool,
    error: String,
    /// Where the saved record lives, once this form has saved it.
    saved: Option(String),
  )
}

pub fn init() -> Model {
  Model(
    asked: False,
    loaded: False,
    draft: Draft("", "", "", "", ""),
    busy: False,
    error: "",
    saved: None,
  )
}

pub type Msg {
  ApiReturnedCompany(Result(Option(Company), rsvp.Error(String)))
  UserEditedLegalName(String)
  UserEditedUei(String)
  UserEditedCage(String)
  UserEditedNaics(String)
  UserEditedWebsite(String)
  UserClickedSave
  ApiSavedCompany(Result(Option(Company), rsvp.Error(String)))
}

/// Ask for the saved company once, to fill the form.
pub fn enter(model: Model) -> #(Model, Effect(Msg)) {
  case model.asked {
    True -> #(model, effect.none())
    False -> #(
      Model(..model, asked: True),
      rsvp.get(
        "/api/company",
        rsvp.expect_json(company.answer_decoder(), ApiReturnedCompany),
      ),
    )
  }
}

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  let edit = fn(change: fn(Draft) -> Draft) {
    #(Model(..model, draft: change(model.draft), error: ""), effect.none())
  }
  case msg {
    ApiReturnedCompany(Ok(Some(c))) -> #(
      Model(..model, loaded: True, draft: to_draft(c)),
      effect.none(),
    )
    // Nothing saved yet, or signed out: the form starts empty.
    ApiReturnedCompany(Ok(None)) | ApiReturnedCompany(Error(_)) -> #(
      Model(..model, loaded: True),
      effect.none(),
    )
    UserEditedLegalName(text) -> edit(fn(d) { Draft(..d, legal_name: text) })
    UserEditedUei(text) -> edit(fn(d) { Draft(..d, uei: text) })
    UserEditedCage(text) -> edit(fn(d) { Draft(..d, cage: text) })
    UserEditedNaics(text) -> edit(fn(d) { Draft(..d, naics: text) })
    UserEditedWebsite(text) -> edit(fn(d) { Draft(..d, website: text) })
    UserClickedSave ->
      case from_draft(model.draft) {
        Error(why) -> #(Model(..model, error: why), effect.none())
        Ok(c) -> #(
          Model(..model, busy: True, error: "", saved: None),
          rsvp.post(
            "/api/company",
            company.company_to_json(c),
            rsvp.expect_json(company.answer_decoder(), ApiSavedCompany),
          ),
        )
      }
    ApiSavedCompany(Ok(Some(c))) -> #(
      Model(..model, busy: False, draft: to_draft(c), saved: c.at_uri),
      fill_kept_profile(c),
    )
    ApiSavedCompany(Ok(None)) -> #(
      Model(..model, busy: False, error: "The server didn't say what it saved."),
      effect.none(),
    )
    ApiSavedCompany(Error(e)) -> #(
      Model(..model, busy: False, error: describe(e)),
      effect.none(),
    )
  }
}

fn to_draft(c: Company) -> Draft {
  Draft(
    legal_name: c.legal_name,
    uei: option.unwrap(c.uei, ""),
    cage: option.unwrap(c.cage, ""),
    naics: string.join(c.naics, ", "),
    website: option.unwrap(c.website, ""),
  )
}

/// The company to send, or why not. The server checks the same things;
/// checking here first saves a round trip.
pub fn from_draft(d: Draft) -> Result(Company, String) {
  let given = fn(text) {
    case string.trim(text) {
      "" -> None
      text -> Some(text)
    }
  }
  let checked = case given(d.uei) {
    None -> Ok(None)
    Some(text) ->
      uei.check(text)
      |> result.map(fn(u) { Some(uei.to_string(u)) })
      |> result.map_error(uei.problem_message)
  }
  case string.trim(d.legal_name), checked {
    "", _ -> Error("Your company's legal name is needed.")
    _, Error(why) -> Error(why)
    name, Ok(uei) ->
      Ok(Company(
        legal_name: name,
        uei:,
        cage: given(d.cage),
        naics: company.split_naics(d.naics),
        website: given(d.website),
        at_uri: None,
      ))
  }
}

/// On the public copy, a profile kept in this browser takes the company's
/// name and NAICS codes where it has none. The server fills its own copy.
fn fill_kept_profile(c: Company) -> Effect(Msg) {
  use _dispatch <- effect.from
  case site.readonly(), local.saved_profile() {
    True, Ok(p) ->
      local.save_profile_locally(
        Profile(
          ..p,
          name: case string.trim(p.name) {
            "" -> c.legal_name
            _ -> p.name
          },
          naics: case p.naics {
            [] -> c.naics
            _ -> p.naics
          },
        ),
      )
    _, _ -> Nil
  }
}

pub fn view(model: Model) -> Element(Msg) {
  let d = model.draft
  html.div([class("welcome-page")], [
    kit.page_head("Welcome", "Add your company", "", []),
    card.of(html.section, [class("welcome-card")], [
      card.content([], [
        stack.stack([class("company-form")], [
          text_field(
            "company-name",
            "Legal name",
            d.legal_name,
            "As registered in SAM.gov",
            [],
            UserEditedLegalName,
          ),
          text_field(
            "company-uei",
            "UEI (optional)",
            d.uei,
            "12 letters and numbers",
            [
              html.text(
                "SAM.gov's ID for your business. It is not your account ID.",
              ),
            ],
            UserEditedUei,
          ),
          text_field(
            "company-cage",
            "CAGE code (optional)",
            d.cage,
            "",
            [],
            UserEditedCage,
          ),
          text_field(
            "company-naics",
            "NAICS codes (optional)",
            d.naics,
            "541512, 541519",
            [],
            UserEditedNaics,
          ),
          text_field(
            "company-website",
            "Website (optional)",
            d.website,
            "https://",
            [],
            UserEditedWebsite,
          ),
        ]),
        case model.saved {
          Some(uri) ->
            alert.of(html.section, [role.success(), class("company-saved")], [
              alert.content([], [
                html.p([], [
                  html.text("Saved to your account: "),
                  html.code([class("welcome-did")], [html.text(uri)]),
                ]),
              ]),
            ])
          None -> element.none()
        },
        case model.error {
          "" -> element.none()
          why ->
            alert.alert([role.danger(), class("failure")], [
              alert.content([], [html.text(why)]),
            ])
        },
      ]),
      card.footer([], [
        cluster.cluster([], [
          button.button(
            [
              attribute.disabled(model.busy || !model.loaded),
              event.on_click(UserClickedSave),
            ],
            [
              html.text(case model.busy {
                True -> "Saving…"
                False -> "Save"
              }),
            ],
          ),
          case model.saved {
            Some(_) ->
              button.link([button.outline(), attribute.href("/matches")], [
                html.text("Go to Matches"),
              ])
            None ->
              html.a([attribute.href("/matches")], [html.text("Skip for now")])
          },
        ]),
      ]),
    ]),
  ])
}

fn text_field(
  id: String,
  label: String,
  value: String,
  placeholder: String,
  help: List(Element(Msg)),
  on_input: fn(String) -> Msg,
) -> Element(Msg) {
  field.wired(
    [],
    id:,
    label: [html.text(label)],
    help:,
    error: [],
    control: fn(wiring) {
      input.input(
        list.flatten([
          [attribute.value(value), event.on_input(on_input)],
          case placeholder {
            "" -> []
            _ -> [attribute.placeholder(placeholder)]
          },
          wiring,
        ]),
      )
    },
  )
}
