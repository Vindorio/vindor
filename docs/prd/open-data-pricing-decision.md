# Decision brief: price comparison and the no-pricing rule

Status: for the owner's decision, written 2026-12-25. Epic `T379` (`docs/prd/open-data-platform.md`,
§9 "Open questions for the owner", question 1; the section was "Decision needed from the owner: prices" in the 2026-12-22 draft). This brief frames the choice. It does not make it.

## The rule as it stands

- `docs/roadmap.md`, "Decisions that hold": "**No pricing.** Vindor is where companies meet and
  build a record. No price, rate or subcontracting-limit fields or features, public or private."
- `CLAUDE.md`, "Boundaries": "No prices: no price, rate or subcontracting-limit fields or
  features (docs/roadmap.md)."
- The members PRD says it most strongly: "Anything about prices. Not now, not later." The
  finder, entities, open-alternatives, open-candidates, onboarding, atproto and open-stream PRDs each restate
  it, and the open-data PRD's rule 7 adds "no price, rate, amount or dollar-total column in any
  dataset the platform publishes".

**The reason given.** The repo gives only "Vindor is where companies meet and build a record."
The fuller reason is in Claude's project notes (`vindor-no-pricing`, 2026-11-17), quoting the
owner: "We're not about pricing. This is a social platform." Vindor is the front office where
businesses meet and build a track record, and negotiation happens privately, off the platform.
The same note says this goes further than an earlier legal rule about keeping prices out of
public records. That earlier rule is not in this repo's history (it starts 2026-12-08), so its
exact wording could not be found.

**What already exists.** The rule has one exception in practice: the Stats pages read TxDOT
unit prices and bid totals and USAspending obligations (`stats.db`), with the source beside
every number. Everywhere else, amounts were removed when the code moved over: `price.gleam` was
not ported, and award notices and the contract graph store who won, not how much.

## Options

| | A. Keep the rule, no price comparison | B. Publish public amounts as read, no comparison | C. Price comparison as an exception | D. Defer to a later epic |
|---|---|---|---|---|
| **What it is** | No dollar column on `/data`. Stats tables appear as source cards (where TxDOT and USAspending publish them, how to rebuild), not downloads. The PRD proposes this | `stats.db` tables become downloads with their prices, as the pages already show them. Optionally, award amounts go back into the award and graph datasets. No page or dataset puts prices side by side | A page or dataset that sets prices for like items or like work beside each other (unit prices by item, award amounts by NAICS, PSC or agency) | D1 to D3 ship under rule 7 as written. Prices get their own epic with its own PRD, after D3 |
| **User value** | None added for prices. Users who need amounts get them from USAspending and TxDOT, linked from the source cards | Researchers and reporters can check the Stats numbers row by row. Rule 1 holds without a carve-out | The most value for bidders sizing a bid. This is the feature commercial tools sell | None now. Keeps the option open |
| **Product focus** | Holds the "social platform, front office" position | Mostly holds: the data is raw, and Vindor still does nothing with prices | Moves Vindor toward market intelligence, which the rule was written to avoid. Members who team up could read it as Vindor taking part in their negotiation | Holds for now. The question comes back |
| **Legal** | None new | Low: the sources are public government data, republished with the source on each row. TxDOT portal terms not yet read | Not checked by counsel. Comparing the prices of companies that also meet and team on Vindor raises a question about sharing competitor price information. Get advice before building | None new |
| **Data quality** | n/a | Amounts are as published: obligations are not prices, and ceilings and mods mislead if read as totals. Each dataset's page has to say so | Hard. "Like work" needs matching that NAICS and PSC are too coarse for. Per-day units (`$/D`) and mods already need special rules in Stats. A wrong comparison does harm | n/a |
| **Effort** | None beyond D1 (the source cards are one catalog entry each) | About 1 to 2 days inside D2c for `stats.db`. About 3 to 5 more days if award amounts go back into ingest and the graph rebuild. One sentence added to the rule | An epic of its own, 1 to 2 weeks, plus rewording the rule in `CLAUDE.md`, the roadmap, eight PRDs and the project note | None now |
| **Effect on the rest of `T379`** | None. Rule 1 needs a stated carve-out for Stats | Rule 7 is rewritten as "no price feature", not "no dollar column". D5 (MCP) and D6 would expose the same amounts | Rules 1 and 7 change. D4 keys, D5 MCP and the bid-writing model would each need a price stance written down. The PRD says "never the price volume" for that model today | Depends on D3 (below) |

**Note on D.** The D3 event log keeps every government record as it was fetched (rule 4). If
the raw log keeps the amount fields, unpublished, a later price epic has history to read. If
ingest keeps dropping them, deferring now means that history is lost, the same way old notice
versions are lost today.

## Questions for the owner

1. When you mentioned price comparison on 2026-12-12, did you mean comparing prices (option C),
   or publishing the public amounts so others can compare them (option B)?
2. Does "no pricing" cover dollar amounts the government already publishes, or only prices
   Vindor shows, works out or collects from members?
3. Should the Stats pages stay the only place on Vindor with amounts? If yes, are their tables
   downloadable (B) or source cards only (A)?
4. If B: only the `stats.db` tables, or award amounts in the award notices and the graph as well?
5. If C: is it worth getting legal advice first, and which comparison would you build first?
6. If D: should the D3 raw log keep amount fields (stored, not published) so the history exists
   when the question comes back?

## Recommendation (separate from the options)

A, with question 6 answered yes. A keeps every rule in the repo true as written and keeps the
reason the rule exists. Nothing in the open-data PRD's "Who it is for" needs a price. Keeping
raw amounts in the unpublished log costs little and keeps B or C possible later without losing
history. If the owner's answer to question 1 is "publish, not compare", B is the smaller step
and should go in D2c as one rule sentence, not an exception to the rule.
