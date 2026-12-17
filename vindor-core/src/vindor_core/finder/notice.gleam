//// A notice as the finder sees it: the contract every other part of the app
//// uses, plus the facts only the finder and the public pages need.

import gleam/json.{type Json}
import gleam/list
import vindor_core/contract.{type Contract}
import vindor_core/finder/setaside
import vindor_core/finder/signals.{type Signals}

pub type Notice {
  Notice(
    contract: Contract,
    /// The day SAM.gov posted this version, YYYY-MM-DD. "" when not known.
    posted: String,
    solicitation: String,
    /// Where the work is done.
    city: String,
    /// Product or service code.
    psc: String,
    signals: Signals,
  )
}

/// A notice we know only as a contract: the signals come from the stored
/// description.
pub fn from_contract(c: Contract) -> Notice {
  Notice(
    contract: c,
    posted: "",
    solicitation: "",
    city: "",
    psc: "",
    signals: signals.detect(c.title <> " " <> c.description),
  )
}

/// The shape of `io.vindor.teaming.defs#notice`. A fact we don't have is
/// left out, not sent empty.
pub fn to_json(n: Notice) -> Json {
  let c = n.contract
  let opt = fn(name, value) {
    case value {
      "" -> []
      _ -> [#(name, json.string(value))]
    }
  }
  json.object(
    list.flatten([
      [
        #("noticeId", json.string(c.id)),
        #("title", json.string(c.title)),
        #("type", json.string(c.kind)),
      ],
      opt("solicitationNumber", n.solicitation),
      opt("agency", c.agency),
      opt("office", c.office),
      opt("naics", c.naics),
      case setaside.normalize(c.set_aside) {
        Ok(code) -> [#("setAside", json.string(code))]
        Error(Nil) -> []
      },
      opt("state", c.state),
      opt("city", n.city),
      opt("responseDeadline", c.deadline),
      opt("postedDate", n.posted),
      opt("link", c.link),
    ]),
  )
}
