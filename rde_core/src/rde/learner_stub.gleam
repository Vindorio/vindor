//// rde/learner_stub: a mock standing in for the PRD's `rde/learner` (section 6),
//// which another worker builds in parallel against the real evidence log and BKT
//// update. This card only needed the *shape* of the interface so `rde/engine` and
//// prose rendering (`{{ mastery(x) }}`, `{{ status(x) }}`) have something to call.
////
//// NOT a BKT implementation: `mastery` and `status` return a constant regardless of
//// any evidence, and there is no `observe`/evidence log here at all. Swap this module
//// for the real `rde/learner` once it lands; `rde/engine` only calls `mastery` and
//// `status` through this module's names, so the swap should be a one-module change.

import rde/doc.{
  type ConceptId, type MasteryStatus, Mastered, NotReady, Ready, Unknown,
}

pub opaque type Mastery {
  MasteryStub
}

pub fn empty() -> Mastery {
  MasteryStub
}

/// Stub: every concept reads as 0.5, no matter what evidence has happened.
pub fn mastery(_mastery: Mastery, _concept: ConceptId) -> Float {
  0.5
}

/// Stub: every concept reads as `Ready`, the PRD's "not yet mastered, not yet a
/// concern" status, which is the one closest to the constant 0.5 above.
pub fn status(_mastery: Mastery, _concept: ConceptId) -> MasteryStatus {
  Ready
}

pub fn status_to_string(status: MasteryStatus) -> String {
  case status {
    Unknown -> "unknown"
    NotReady -> "not_ready"
    Ready -> "ready"
    Mastered -> "mastered"
  }
}
