//// Whether a group of matching names is one company: the one question a
//// model is asked, the cutoffs that read its answer, and the table that
//// turns the records and that answer into a suggestion.
////
//// "Are these one company?" is the decision, so no model is asked it. A
//// model judges the one thing a person can judge at a glance and code
//// cannot: whether the name is distinctive. Everything else is read from
//// the records by rule, and every suggestion says what it rests on. A
//// suggestion is a guess: only a person's answer joins two identifiers.

import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import vindor/stats/federal.{type Recipient}
import vindor_core/stats/doc.{type Suggestion, Suggestion}

/// The yes/no question a model answers about the field `company_name`.
/// Asked without criteria: on 20 other names from the same reports, labelled
/// by hand before any answer was read (2026-12-07), this wording called none
/// wrongly and left 5 open; with criteria it called one wrongly and left 6.
pub const question = "Is `company_name` a distinctive company name, one that two unrelated businesses would be unlikely to both choose?"

/// At or above `yes` the answer reads as yes; at or below `no`, as no;
/// between them the name is not called either way. These are the starting
/// points TypeSafe suggests, not values fitted to these names.
pub const yes = 0.7

pub const no = 0.3

pub const same = "Likely the same company"

pub const different = "Likely different companies"

pub const unsure = "Unsure"

/// The parent a record points to: the parent on record, or the company
/// itself when it is recorded as a parent. "" when there is neither.
pub fn parent_of(r: Recipient) -> String {
  case r.parent_uei, r.level {
    "", "P" -> r.uei
    parent, _ -> parent
  }
}

/// The legal form a registered name ends in: "Inc.", "LLC", "Co.", "Corp.",
/// "Ltd.", "LP" or "LLP". "" when it ends in none of them.
pub fn legal_form(name: String) -> String {
  let last =
    name
    |> string.uppercase
    |> string.replace(".", "")
    |> string.replace(",", " ")
    |> string.split(" ")
    |> list.filter(fn(word) { word != "" })
    |> list.last
  case last {
    Ok("INC") | Ok("INCORPORATED") -> "Inc."
    Ok("LLC") -> "LLC"
    Ok("CO") | Ok("COMPANY") -> "Co."
    Ok("CORP") | Ok("CORPORATION") -> "Corp."
    Ok("LTD") | Ok("LIMITED") -> "Ltd."
    Ok("LP") -> "LP"
    Ok("LLP") -> "LLP"
    _ -> ""
  }
}

/// What kind of entity a legal form names, where the form says so. "Co."
/// and "Ltd." fit more than one kind, so they say nothing here.
fn kind(form: String) -> String {
  case form {
    "Inc." | "Corp." -> "corporation"
    "LLC" -> "limited liability company"
    "LP" | "LLP" -> "partnership"
    _ -> ""
  }
}

/// The suggestion for one group, from the profiles found for it (`wanted`
/// is how many identifiers it has) and a model's probability that its name
/// is distinctive, with the model's name. The rows are tried top to bottom:
///
/// 1. a record has no profile: unsure, the evidence is missing;
/// 2. the records point to one parent company: likely the same;
/// 3. the names state different kinds of entity: likely different;
/// 4. one legal form, and the name reads as distinctive: likely the same;
/// 5. one legal form, and the name reads as common: unsure;
/// 6. a reading that settles nothing: unsure.
///
/// With no rule that fits and no reading there is nothing to suggest.
pub fn suggestion(
  found: List(Recipient),
  wanted: Int,
  reading: Result(#(Float, String), Nil),
) -> Result(Suggestion, Nil) {
  let missing = wanted - list.length(found)
  let parents = list.map(found, parent_of) |> list.unique
  let forms = list.map(found, fn(r) { legal_form(r.name) }) |> list.unique
  let kinds = list.map(forms, kind) |> list.unique
  let kinds_differ = !list.contains(kinds, "") && list.length(kinds) > 1
  let form_line = case forms {
    [""] -> "The registered names match, and none states a legal form."
    [form] ->
      "The registered names match, legal form included (" <> form <> ")."
    _ ->
      "The registered names end differently ("
      <> string.join(list.map(forms, shown), ", ")
      <> "), which does not settle it."
  }
  case missing, parents, kinds_differ, forms, reading {
    missing, _, _, _, _ if missing > 0 ->
      Ok(Suggestion(
        unsure,
        [
          case missing {
            1 -> "USAspending has no profile for one of these identifiers"
            n ->
              "USAspending has no profile for "
              <> int.to_string(n)
              <> " of these identifiers"
          }
          <> ", so the records cannot be compared.",
        ],
        "",
      ))
    _, [parent], _, _, _ if parent != "" ->
      Ok(Suggestion(
        same,
        [
          "The records point to the same parent company on record: "
          <> parent_name(found)
          <> " ("
          <> parent
          <> ").",
        ],
        "",
      ))
    _, _, True, _, _ ->
      Ok(Suggestion(
        different,
        [
          "The registered names state different kinds of company: "
          <> string.join(list.map(forms, shown), " and ")
          <> ".",
        ],
        "",
      ))
    _, _, _, [_], Ok(#(p, model)) if p >=. yes ->
      Ok(Suggestion(
        same,
        [
          form_line,
          "The model reads the name as distinctive ("
            <> percent(p)
            <> "), so two unrelated businesses are unlikely to share it.",
        ],
        model,
      ))
    _, _, _, [_], Ok(#(p, model)) if p <=. no ->
      Ok(Suggestion(
        unsure,
        [
          form_line,
          "The model reads the name as one that unrelated businesses could share ("
            <> percent(p)
            <> " distinctive).",
        ],
        model,
      ))
    _, _, _, _, Ok(#(p, model)) ->
      Ok(Suggestion(
        unsure,
        [
          form_line,
          "The model does not call the name distinctive or common ("
            <> percent(p)
            <> " distinctive).",
        ],
        model,
      ))
    _, _, _, _, Error(Nil) -> Error(Nil)
  }
}

fn shown(form: String) -> String {
  case form {
    "" -> "no legal form"
    form -> form
  }
}

/// The name of the parent the records share, as any of them gives it.
fn parent_name(found: List(Recipient)) -> String {
  list.find_map(found, fn(r) {
    case r.parent_name, r.level {
      "", "P" -> Ok(r.name)
      "", _ -> Error(Nil)
      name, _ -> Ok(name)
    }
  })
  |> result.unwrap("its name is not on record")
}

fn percent(p: Float) -> String {
  int.to_string(float.round(p *. 100.0)) <> "%"
}
