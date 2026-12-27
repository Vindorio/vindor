//// Validate-on-read decoders for the `io.vindor.build.*` lexicons (see
//// `lexicons/io/vindor/build/`), and the wall of failed government
//// projects from We Could've Built That (WCBT, `wecouldhavebuiltthat
//// .github.io`) that a member can follow and post links and updates about.
//// "Joining" a build is an `io.vindor.alternatives.follow` record with
//// `intent: "build"` (`vindor_core/atproto/teaming`), not a record here.
////
//// "There is no lexicon police": any app can write records into these
//// collections, so every record is untrusted input. A record that fails
//// validation is ignored, never "fixed up".
////
//// The wall is six projects, copied from WCBT's own entries in its own
//// words: title, agency, and its one-line status sentence. No new claims,
//// no cost figures (standing rule: no prices anywhere in Vindor).

import gleam/bit_array
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string
import gleam/time/timestamp

/// A link the member posts about their build: repo, issue, demo, or doc.
pub const nsid_link = "io.vindor.build.link"

/// A short status update the member posts about their build.
pub const nsid_update = "io.vindor.build.update"

/// The `intent` an `io.vindor.alternatives.follow` record uses for "I'm
/// building this": joining a build is a follow, not a record of its own.
pub const follow_intent = "build"

pub const collections = [nsid_link, nsid_update]

/// Kinds the UI understands for a link. `knownValues` is an open set, so a
/// link with another kind still decodes; the page just can't group it.
pub const known_kinds = ["repo", "issue", "demo", "doc"]

/// The longest an update's text can be, in graphemes.
pub const update_max_graphemes = 300

pub type Link {
  Link(
    subject: String,
    url: String,
    title: Option(String),
    kind: String,
    created_at: String,
  )
}

pub type Update {
  Update(subject: String, text: String, created_at: String)
}

pub fn link(data: Dynamic) -> Result(Link, Nil) {
  run(data, link_decoder())
}

pub fn update(data: Dynamic) -> Result(Update, Nil) {
  run(data, update_decoder())
}

fn link_decoder() -> decode.Decoder(Link) {
  use subject <- decode.field("subject", wcbt_url())
  use url <- decode.field("url", uri())
  use title <- optional("title", text(max_bytes: 400, max_graphemes: 100))
  use kind <- decode.field("kind", short_string(32))
  use created_at <- decode.field("createdAt", datetime())
  decode.success(Link(subject:, url:, title:, kind:, created_at:))
}

fn update_decoder() -> decode.Decoder(Update) {
  use subject <- decode.field("subject", wcbt_url())
  use text <- decode.field(
    "text",
    text(max_bytes: 3000, max_graphemes: update_max_graphemes),
  )
  use created_at <- decode.field("createdAt", datetime())
  decode.success(Update(subject:, text:, created_at:))
}

// --- the wall --------------------------------------------------------------

/// A failed government project listed on We Could've Built That, open to
/// collaborate on inside Vindor.
pub type Project {
  Project(
    slug: String,
    title: String,
    agency: String,
    status: String,
    wcbt_url: String,
  )
}

const wcbt_site = "https://wecouldhavebuiltthat.github.io"

/// We Could've Built That's own site.
pub const wcbt = wcbt_site

/// The six seeded projects, copied from WCBT's own `title`, `agency` and
/// `status` fields in `src/content/projects/*.md`, in WCBT's own words.
pub const wall = [
  Project(
    slug: "baltimore-workday-payroll",
    title: "Baltimore's Workday payroll system",
    agency: "City of Baltimore",
    status: "Still Baltimore's payroll system as of February 2025, when the city's Inspector General told WBAL-TV that Workday \"is our payroll computer system.\"",
    wcbt_url: "https://wecouldhavebuiltthat.github.io/projects/baltimore-workday-payroll/",
  ),
  Project(
    slug: "cal-access-replacement",
    title: "Cal-Access replacement: California's campaign finance website, due in 2019 and still not live",
    agency: "California Secretary of State",
    status: "Not live. In October 2026 the Secretary of State postponed go-live to February 16, 2027; its go-live page lists the status as \"In Development\"",
    wcbt_url: "https://wecouldhavebuiltthat.github.io/projects/cal-access-replacement/",
  ),
  Project(
    slug: "california-edd-fraud",
    title: "California EDD: an estimated $20 billion lost to unemployment fraud, by EDD's own count, while real claimants waited months",
    agency: "California Employment Development Department (EDD)",
    status: "EDD remains on the California State Auditor's high-risk agency list as of its December 2025 report, which found EDD's rate of fraudulent payments still above its pre-pandemic (2019) level, with more than $500 million in fraud in 2024 alone, and found EDD had still not met the federal standard for timely first UI payments in all but one month since January 2013.",
    wcbt_url: "https://wecouldhavebuiltthat.github.io/projects/california-edd-fraud/",
  ),
  Project(
    slug: "empowersf",
    title: "EMPowerSF: the San Francisco school district payroll system",
    agency: "San Francisco Unified School District (SFUSD)",
    status: "Dropped. SFist reported on March 1, 2024 that the district had announced it would replace EMPower with a system from Frontline Education. The move to the new system was supposed to take 18 months.",
    wcbt_url: "https://wecouldhavebuiltthat.github.io/projects/empowersf/",
  ),
  Project(
    slug: "florida-connect",
    title: "CONNECT: Florida's unemployment-benefits system",
    agency: "Florida Department of Economic Opportunity (DEO)",
    status: "As of the last source checked for this entry (March 2021), DEO's executive director told a Florida Senate committee the agency needed $244 million over five years to fix CONNECT and said a new system could be running as early as July 2023. This entry could not confirm, from a source that would load, whether that replacement happened or what system Florida uses today.",
    wcbt_url: "https://wecouldhavebuiltthat.github.io/projects/florida-connect/",
  ),
  Project(
    slug: "tenncare-connect",
    title: "TennCare Connect: Tennessee's Medicaid eligibility system",
    agency: "Tennessee's Division of TennCare, the state's Medicaid agency",
    status: "Still operating as of the August 2024 ruling. That month, a federal judge ruled that TennCare had violated the plaintiff class's rights under the Medicaid Act and the Due Process Clause, and a disability subclass's rights under the Americans with Disabilities Act, and said an appropriate order would follow.",
    wcbt_url: "https://wecouldhavebuiltthat.github.io/projects/tenncare-connect/",
  ),
]

/// Find a seeded project by its slug.
pub fn by_slug(slug: String) -> Result(Project, Nil) {
  list.find(wall, fn(p) { p.slug == slug })
}

/// The WCBT page URL a follow/link/update record for this project uses as
/// `subject`.
pub fn subject_of(slug: String) -> Result(String, Nil) {
  case by_slug(slug) {
    Ok(p) -> Ok(p.wcbt_url)
    Error(_) -> Error(Nil)
  }
}

/// The slug for a project's `subject` URL (the reverse of `subject_of`).
pub fn slug_of(subject: String) -> Result(String, Nil) {
  list.find(wall, fn(p) { p.wcbt_url == subject })
  |> result.map(fn(p) { p.slug })
}

// --- primitives --------------------------------------------------------------
// Copied from `teaming.gleam`: each module keeps its own small decoders
// rather than sharing a decode-helpers module.

fn run(data: Dynamic, decoder: decode.Decoder(a)) -> Result(a, Nil) {
  case decode.run(data, decoder) {
    Ok(v) -> Ok(v)
    Error(_) -> Error(Nil)
  }
}

fn optional(
  name: String,
  inner: decode.Decoder(a),
  next: fn(Option(a)) -> decode.Decoder(b),
) -> decode.Decoder(b) {
  decode.optional_field(name, None, decode.map(inner, Some), next)
}

fn text(
  max_bytes max_bytes: Int,
  max_graphemes max_graphemes: Int,
) -> decode.Decoder(String) {
  use s <- decode.then(decode.string)
  case utf8_bytes(s) <= max_bytes && string.length(s) <= max_graphemes {
    True -> decode.success(s)
    False -> decode.failure(s, "string within length limits")
  }
}

fn short_string(max_bytes: Int) -> decode.Decoder(String) {
  use s <- decode.then(decode.string)
  case s != "" && utf8_bytes(s) <= max_bytes {
    True -> decode.success(s)
    False -> decode.failure(s, "non-empty short string")
  }
}

fn datetime() -> decode.Decoder(String) {
  use s <- decode.then(decode.string)
  case timestamp.parse_rfc3339(s) {
    Ok(_) -> decode.success(s)
    Error(_) -> decode.failure(s, "RFC 3339 datetime")
  }
}

fn uri() -> decode.Decoder(String) {
  use s <- decode.then(decode.string)
  case string.contains(s, ":") && utf8_bytes(s) <= 2000 {
    True -> decode.success(s)
    False -> decode.failure(s, "uri")
  }
}

/// A WCBT project page: an `https://wecouldhavebuiltthat.github.io/` URL.
fn wcbt_url() -> decode.Decoder(String) {
  use s <- decode.then(decode.string)
  case string.starts_with(s, wcbt_site <> "/") && utf8_bytes(s) <= 2048 {
    True -> decode.success(s)
    False -> decode.failure(s, "We Could've Built That page URL")
  }
}

fn utf8_bytes(s: String) -> Int {
  bit_array.byte_size(bit_array.from_string(s))
}
