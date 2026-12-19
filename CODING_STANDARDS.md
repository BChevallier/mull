# Coding standards

Read during review. Mechanical rules live in `scripts/check.sh` (format, strings, build, tests);
these are the judgement calls a script can't make.

## Failures leave work retryable

When a network call, decode or write fails, the record stays in the state that makes the work
run again later. A "done" flag, version or timestamp is set only after the work succeeded.

Seen: book enrichment set `enrichmentTried` even when Open Library was unreachable, so those books
were never looked up again.

## Changes to stored data handle the data people already have

A change to what's stored, or to how it's read, covers journals that exist today: old records,
leftover state from the previous behaviour, fields that are now empty. Ask what an existing
journal looks like after the change, and test it on an older fixture
(`Tests/JournalCoreTests/StoreUpgradeTests.swift`).

Seen: switching the pane to continuous saving left drafts from the Save-button era displayed as
saved but never written.

## Behaviour lives in JournalCore

Views render what `Journal` returns and pass edits back to it. Logic that decides something
(what's shown, when, in what order, what counts) goes in JournalCore, where `Journal` tests reach
it; pure view rules that can't live there (hit-testing, layout choices) get their own small type
with tests in `MullTests`.
