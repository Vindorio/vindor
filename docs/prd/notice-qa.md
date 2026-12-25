# Gap: asking a question and seeing amendments on a notice

Status: gap analysis, no epic yet (written 2026-12-24) · Source: tour of `/notices/:id` against
the Tangled study (`T366`/`T369` family, `docs/prd/atproto.md`)

## The gap

`/notices/:id` (`vindor-server/src/vindor/finder/http.gleam:96`, `notice_page`) is read-only: it
renders the SAM.gov notice text as-is, plus `board.posts(conn, Some(id))` — teaming posts
("I'm looking for a sub"), not Q&A — and similar awards. There is no comment box and no
amendment section. The data model backs this up: `data/notices.jsonl` keeps one flat JSON
snapshot per notice `id` with no amendment number, no `previous_id`, no history. If a notice is
reposted as an amendment, Vindor has no way to tell it apart from a new one, let alone show what
changed.

So two things are missing, not one:

1. **A place to ask a question about a specific opportunity.** Members have no way to discuss a
   notice with each other on Vindor.
2. **A clear view of what the government changed.** When SAM.gov issues an amendment, a member
   has to reread the whole notice and spot the diff themselves.

## What "ask a question" can and can't mean

SAM.gov has no API for submitting a question to a contracting officer, and never will: by
regulation, questions go to the CO's email (or, on some notices, a Q&A portal the agency runs
itself), and the CO's answers come back as a government-issued amendment or a Q&A document
attached to the notice. **Vindor cannot put a question in front of the CO.** Any "ask a
question" feature here is a *member* Q&A board on a notice — companies trading questions and
answers with each other, the way a form RFI thread would — not a channel to the government. The
card title's "Q&A with the CO" is the mental model Tangled's ticket thread suggests, but the
real feature is member-to-member discussion plus a clear read of the CO's actual answers once
the government publishes them as an amendment.

That reframes the two gaps as:

1. **Member Q&A thread per notice.** Tangled shape: `org.tangled.track.ticket.comment` — an
   open thread, visible to anyone, append-only.
2. **Amendment history as a diff, not a wall of text.** Tangled shape:
   `org.tangled.review.patch` — each amendment is an immutable "round"; the view is "here is
   what changed since the last round," not the full text again.

## Proposed design

### 1. Member Q&A thread

A new record lexicon next to `io.vindor.teaming.*` (same account-owns-their-post model as
`lookingFor.json`, `interest.json`):

- `io.vindor.teaming.question` — `{ notice: noticeRef, body: string, createdAt }`. A question,
  not an answer; anyone can post one.
- `io.vindor.teaming.answer` — `{ question: strongRef, body: string, createdAt }`. A reply to a
  question, from any member — this is peer answering, explicitly not CO answering, and the UI
  must say so to avoid the reading a CO would actually see this.

Both fold into new `net_questions` / `net_answers` tables the same way `board.project` folds
`net_looking_for` today (`vindor-server/src/vindor/atproto/board.gleam:77`). `notice_page`
grows a `questions:` field next to `posts:`.

**Open for the owner:** does a question need its own moderation path (teaming posts are
low-stakes; a bad answer on a live solicitation is a different risk)? Is this worth building
before `T372`/`T373` (the finder-and-graph stage) land, or does it wait for them?

### 2. Amendment history as a diff

This needs a data-pipeline change before any UI: `scripts/pull-notices.sh` and
`data/notices.jsonl` would need to keep every version of a notice by SAM.gov notice ID plus
amendment number (SAM.gov's own opportunity API carries `solicitationNumber` and an amendment
indicator; today's pull keeps only the latest snapshot). Then:

- Each stored version is a `round`, the Tangled `review.patch` shape: immutable once written,
  ordered, each one diffable against the last.
- The notice page shows the latest round's text as now, with a collapsed "N amendments" control
  that expands to a text diff between consecutive rounds — not three re-pasted copies of the
  full notice.

**Open for the owner:** is amendment history worth the storage and pull-script rework before
`T373` (open data platform) settles how notices are stored generally? This may be cheaper to
build once, there, than twice.

## Why this is a gap write-up, not a build

Both pieces touch a decision the owner makes per `docs/roadmap.md` ("Decisions that hold") —
new record lexicons, and a change to how notices are pulled and stored — so this is filed as a
gap, not built. If the owner wants either piece, it is sized as its own epic: the Q&A thread is
small (a lexicon, two tables, a page section, on the pattern already in `board.gleam`); the
amendment diff is bigger (a pull-script rework plus storage plus a diff view) and should not
start until `T373` settles.
