//// What /api/monitor sends, as the Monitor tab reads it. The server's
//// encoder is checked against this decoder in vindor-server's api_test.

import gleam/dynamic/decode
import gleam/option.{type Option, None}
import vindor_core/api/wire.{number}

pub type Monitor {
  Monitor(
    jev: JevStats,
    vectors: VectorStats,
    health: Health,
    alerts: Alerts,
    events: List(Event),
  )
}

/// The daily alert: what is waiting, how mail is set up, the last runs.
pub type Alerts {
  Alerts(
    /// "live", or why it is a dry run.
    mail: String,
    live: Bool,
    to: String,
    /// New notices since the last alert.
    waiting: Int,
    tracked: Int,
    emailed: Int,
    open: Int,
    min_rank: Float,
    max_items: Int,
    pool: Int,
    ingest: Option(Ingest),
    last: List(AlertRun),
  )
}

pub type Ingest {
  Ingest(at: String, ok: Bool, summary: String)
}

pub type AlertRun {
  AlertRun(
    at: String,
    status: String,
    subject: String,
    items: Int,
    reminders: Int,
    detail: String,
  )
}

pub type JevStats {
  JevStats(
    state: String,
    answered_by: String,
    calls: Int,
    live: Int,
    cached: Int,
    failed: Int,
    hit_rate: Float,
    tokens_spent: Int,
    tokens_saved: Int,
    cost_usd: Float,
    p50: Int,
    p95: Int,
    latencies: List(Int),
    last_error: Option(LastError),
    cache_rows: Int,
    last_run: Option(Run),
  )
}

pub type LastError {
  LastError(at: String, summary: String, current: Bool)
}

pub type Run {
  Run(
    at: String,
    ms: Int,
    business: String,
    contracts: Int,
    by_jev: Int,
    by_rules: Int,
    agree: Int,
    prime: Int,
    team: Int,
    pass: Int,
  )
}

pub type VectorStats {
  VectorStats(
    recipe: String,
    dims: Int,
    contract: Int,
    partner: Int,
    stale: Int,
    zero: Int,
    missing: Int,
    db_bytes: Int,
    searches: Int,
    p50: Int,
    p95: Int,
    latencies: List(Int),
    last_embed: Option(#(String, String)),
  )
}

pub type Health {
  Health(status: String, fake_mode: String, checks: List(Check))
}

pub type Check {
  Check(
    name: String,
    status: String,
    ms: Int,
    detail: String,
    history: List(Beat),
  )
}

/// One past result of a health check.
pub type Beat {
  Beat(status: String, ms: Int, at: String)
}

pub type Event {
  Event(
    id: Int,
    at: String,
    kind: String,
    ok: Bool,
    ms: Int,
    cached: Bool,
    tokens: Int,
    summary: String,
  )
}

pub fn monitor_decoder() -> decode.Decoder(Monitor) {
  use jev <- decode.field("jev", jev_stats_decoder())
  use vectors <- decode.field("vectors", vector_stats_decoder())
  use health <- decode.field("health", health_decoder())
  // A server from before the alert has no such section.
  use alerts <- decode.optional_field(
    "alerts",
    Alerts("", False, "", 0, 0, 0, 0, 0.0, 0, 0, None, []),
    alerts_decoder(),
  )
  use events <- decode.field("events", decode.list(event_decoder()))
  decode.success(Monitor(jev:, vectors:, health:, alerts:, events:))
}

pub fn alerts_decoder() -> decode.Decoder(Alerts) {
  use mail <- decode.field("mail", decode.string)
  use live <- decode.field("live", decode.bool)
  use to <- decode.field("to", decode.string)
  use waiting <- decode.field("waiting", decode.int)
  use tracked <- decode.field("tracked", decode.int)
  use emailed <- decode.field("emailed", decode.int)
  use open <- decode.field("open", decode.int)
  use min_rank <- decode.field("min_rank", number())
  use max_items <- decode.field("max_items", decode.int)
  use pool <- decode.field("pool", decode.int)
  use ingest <- decode.field(
    "ingest",
    decode.optional({
      use at <- decode.field("at", decode.string)
      use ok <- decode.field("ok", decode.bool)
      use summary <- decode.field("summary", decode.string)
      decode.success(Ingest(at:, ok:, summary:))
    }),
  )
  use last <- decode.field(
    "last",
    decode.list({
      use at <- decode.field("at", decode.string)
      use status <- decode.field("status", decode.string)
      use subject <- decode.field("subject", decode.string)
      use items <- decode.field("items", decode.int)
      use reminders <- decode.field("reminders", decode.int)
      use detail <- decode.field("detail", decode.string)
      decode.success(AlertRun(
        at:,
        status:,
        subject:,
        items:,
        reminders:,
        detail:,
      ))
    }),
  )
  decode.success(Alerts(
    mail:,
    live:,
    to:,
    waiting:,
    tracked:,
    emailed:,
    open:,
    min_rank:,
    max_items:,
    pool:,
    ingest:,
    last:,
  ))
}

pub fn jev_stats_decoder() -> decode.Decoder(JevStats) {
  use state <- decode.field("state", decode.string)
  use answered_by <- decode.field("answered_by", decode.string)
  use calls <- decode.field("calls", decode.int)
  use live <- decode.field("live", decode.int)
  use cached <- decode.field("cached", decode.int)
  use failed <- decode.field("failed", decode.int)
  use hit_rate <- decode.field("hit_rate", number())
  use tokens_spent <- decode.field("tokens_spent", decode.int)
  use tokens_saved <- decode.field("tokens_saved", decode.int)
  use cost_usd <- decode.field("cost_usd", number())
  use p50 <- decode.field("p50", decode.int)
  use p95 <- decode.field("p95", decode.int)
  use latencies <- decode.field("latencies", decode.list(decode.int))
  use last_error <- decode.field(
    "last_error",
    decode.optional({
      use at <- decode.field("at", decode.string)
      use summary <- decode.field("summary", decode.string)
      use current <- decode.field("current", decode.bool)
      decode.success(LastError(at:, summary:, current:))
    }),
  )
  use cache_rows <- decode.field("cache_rows", decode.int)
  use last_run <- decode.field("last_run", decode.optional(run_decoder()))
  decode.success(JevStats(
    state:,
    answered_by:,
    calls:,
    live:,
    cached:,
    failed:,
    hit_rate:,
    tokens_spent:,
    tokens_saved:,
    cost_usd:,
    p50:,
    p95:,
    latencies:,
    last_error:,
    cache_rows:,
    last_run:,
  ))
}

pub fn run_decoder() -> decode.Decoder(Run) {
  use at <- decode.field("at", decode.string)
  use ms <- decode.field("ms", decode.int)
  use business <- decode.field("business", decode.string)
  use contracts <- decode.field("contracts", decode.int)
  use by_jev <- decode.field("by_jev", decode.int)
  use by_rules <- decode.field("by_rules", decode.int)
  use agree <- decode.field("agree", decode.int)
  use prime <- decode.field("prime", decode.int)
  use team <- decode.field("team", decode.int)
  use pass <- decode.field("pass", decode.int)
  decode.success(Run(
    at:,
    ms:,
    business:,
    contracts:,
    by_jev:,
    by_rules:,
    agree:,
    prime:,
    team:,
    pass:,
  ))
}

pub fn vector_stats_decoder() -> decode.Decoder(VectorStats) {
  use recipe <- decode.field("recipe", decode.string)
  use dims <- decode.field("dims", decode.int)
  use contract <- decode.field("contract", decode.int)
  use partner <- decode.field("partner", decode.int)
  use stale <- decode.field("stale", decode.int)
  use zero <- decode.field("zero", decode.int)
  use missing <- decode.field("missing", decode.int)
  use db_bytes <- decode.field("db_bytes", decode.int)
  use searches <- decode.field("searches", decode.int)
  use p50 <- decode.field("p50", decode.int)
  use p95 <- decode.field("p95", decode.int)
  use latencies <- decode.field("latencies", decode.list(decode.int))
  use last_embed <- decode.field(
    "last_embed",
    decode.optional({
      use at <- decode.field("at", decode.string)
      use summary <- decode.field("summary", decode.string)
      decode.success(#(at, summary))
    }),
  )
  decode.success(VectorStats(
    recipe:,
    dims:,
    contract:,
    partner:,
    stale:,
    zero:,
    missing:,
    db_bytes:,
    searches:,
    p50:,
    p95:,
    latencies:,
    last_embed:,
  ))
}

pub fn health_decoder() -> decode.Decoder(Health) {
  use status <- decode.field("status", decode.string)
  use fake_mode <- decode.field("fake_mode", decode.string)
  use checks <- decode.field(
    "checks",
    decode.list({
      use name <- decode.field("name", decode.string)
      use status <- decode.field("status", decode.string)
      use ms <- decode.field("ms", decode.int)
      use detail <- decode.field("detail", decode.string)
      use history <- decode.field(
        "history",
        decode.list({
          use status <- decode.field("status", decode.string)
          use ms <- decode.field("ms", decode.int)
          use at <- decode.field("at", decode.string)
          decode.success(Beat(status:, ms:, at:))
        }),
      )
      decode.success(Check(name:, status:, ms:, detail:, history:))
    }),
  )
  decode.success(Health(status:, fake_mode:, checks:))
}

pub fn event_decoder() -> decode.Decoder(Event) {
  use id <- decode.field("id", decode.int)
  use at <- decode.field("at", decode.string)
  use kind <- decode.field("kind", decode.string)
  use ok <- decode.field("ok", decode.bool)
  use ms <- decode.field("ms", decode.int)
  use cached <- decode.field("cached", decode.bool)
  use tokens <- decode.field("tokens", decode.int)
  use summary <- decode.field("summary", decode.string)
  decode.success(Event(id:, at:, kind:, ok:, ms:, cached:, tokens:, summary:))
}
