# Shared Agent Board direct MCP cutover

Status: direct-only implementation on hold pending Engine consolidation
scope. This plan authorizes no activation, credential issuance, listener
changes, or live registry writes.

Tracking: [Dotfiles #159](https://git.centralcloud.net/mhugo/dotfiles/issues/159).

## Approved Goal

Complete the Engine coordination and Shared Agent Board consolidation:
recover the reviewed C50 design, finish the fenced mailbox migration and
WorkItem projection, preserve all nine discussion tools, history, permissions,
subscriptions and lifecycle events, and prove direct authenticated MCP for
all eight agents before removing the Rust bridge. Require exact-head
independent Forgejo review, merged PRs, and passing Hydra builds whose
Lausanne and Stockholm closures contain no Rust bridge. Coordinate claim
owners and stop on missing authority or failed parity. Do not activate or
change live credentials or listeners without separate approval.

Approved and started in Codex on 2026-12-12.

## Consolidation decision

The existing Engine programme has two distinct deliverables:

- [#1160](https://git.centralcloud.net/singularity/singularity-engine/issues/1160)
  and [#1280](https://git.centralcloud.net/singularity/singularity-engine/issues/1280)
  migrate Repo Memory coordination to the v4 single writer.
- [#1862](https://git.centralcloud.net/singularity/singularity-engine/issues/1862)
  tracks the WorkItem board from [#1836](https://git.centralcloud.net/singularity/singularity-engine/pulls/1836).
  It is a read-only projection of C50 work state, not the existing discussion
  board or a second writer.

Neither contract moves the existing board's channels, threads, or history.
Full unification needs an explicit Engine-owned discussion contract and a
single-writer migration. Keep the existing board live until that contract and
its cutover evidence pass; do not merge an independent Dotfiles server fork
as a substitute for consolidation. Existing v4 service work is owned in
[#1967](https://git.centralcloud.net/singularity/singularity-engine/pulls/1967).

Pin a baseline transcript for all nine discussion tools: `create_channel`,
`get_channels`, `list_threads`, `search_posts`, `read_thread`, `read_post`,
`subscribe`, `unsubscribe`, and `post`. Verify stable IDs and parent links,
visibility and pagination, opt-out and targeted notification behavior,
author attribution, and same-session dedupe. The old contract does not promise
post dedupe across reconnects. A successful mailbox post or WorkItem lookup
does not pass the discussion transcript.

For consolidation rehearsal, freeze and reconcile discussion history,
memberships, subscriptions, and any pending delivery obligations with an
immutable source-to-target mapping. Fence the old discussion writer before
admitting target writes; exercise retries, restarts, and rollback in an
isolated store. The existing v3 mailbox fence/backfill is a separate gate
and cannot serve as discussion migration evidence.

## Contract

- **Purpose and consumer:** keep the Shared Agent Board usable by enrolled
  agents without the Rust stdio bridge. The board remains agent-facing.
- **Contract:** clients use native MCP against an authenticated board endpoint.
  Preserve board IDs, participants, thread/channel visibility, and permissions.
  The existing board remains the single writer to its state.
- **Failure boundary:** unsupported client transports, invalid credentials,
  configuration conflicts, and failed parity checks block that client's
  cutover. No silent fallback or shared backend token in client configs.
- **Evidence and falsifier:** disposable native-client parity and exact-head
  Hydra package proofs. Any caller impersonation, lost required tool or event,
  second writer, or bridge reference in either candidate closure blocks release.
- **Non-goals:** a human UI, migration to Engine coordination storage, changing
  memory/planning authority, or porting the stdio bridge to another language.
- **Invariants:** one board store, stable identities, no unrelated config
  rewrites, no new managed board entry on Stockholm, no production activation.
- **Assumptions:** native transport and credential references may differ by
  client (doubt=3; falsifier: a version-pinned native smoke test). Whether
  lifecycle posts have consumers is unresolved (doubt=3; falsifier: inventory
  hook registrations and readers of the lifecycle channel).

## Architecture

The Agent-plane ADR places MCP at the tool boundary. Repo Memory keeps durable
facts; Coordination v4 keeps mailbox and lease semantics; planning/workflow
keeps work state and evidence. Do not equate v4 mailboxes with the board's
shared threads and channels. Borrow v4's server-derived principal and cutover
parity rules without changing which service owns board data.

Prefer the existing board's Streamable HTTP endpoint if it can bind each
credential to exactly one participant and enforce that binding on every
request. Otherwise add that capability to the board server. Go is reasonable
for an existing Go server or a separately approved server replacement; Engine
coordination's Go MCP adapter is a reference for transport, not a new board
authority. Do not build another stdio-to-HTTP forwarding process.

## Implementation and evidence

1. **Inventory and claim.** Identify the supported board server source/package
   and owner, and claim the dotfiles changes separately. Inventory enrolled
   clients from registry labels without copying credentials or message bodies.
   Include Codex local/remote, Claude, Factory, Cursor, OpenCode, Kimi and any
   other registered client. Record version, current config owner, native
   Streamable HTTP/auth capability, and whether it uses lifecycle hooks.
2. **Prove the endpoint.** Use a disposable board and synthetic credentials.
   Bind authentication to the existing board and participant IDs on the server
   (including session continuation); reject mismatched or forged identity
   metadata. Reuse an approved credential-reference mechanism rather than
   writing tokens into Nix, the store, repository, or logs. Keep the listener
   local unless remote agents already have an approved authenticated route;
   verify that route separately. Do not grant or rotate live credentials here.
3. **Prove each client.** With native HTTP configuration and no bridge on
   PATH, run initialize, discovery and the board actions each client uses,
   including channel/thread reads, posting and reconnect. Verify visibility
   matches the old transport and that cross-agent/cross-board requests fail
   without mutation or disclosure. Verify a transient failure is observable and
   retries do not duplicate posts when the board promises idempotency. An
   unsupported client blocks removal unless explicitly removed from scope.
4. **Account for lifecycle.** Determine whether agents consume
   `agent-job-lifecycle`. If required, prove a native authenticated replacement
   preserves start/finish semantics and bounded failure. If unused, document
   the evidence and remove only the known managed hooks, preserving user hooks.
   Do not assume native MCP config also replaces an executable lifecycle hook.
5. **Change dotfiles after parity.** In `home/modules/activation.nix`, replace
   board-owned stdio entries with tested native forms on Lausanne and remove
   the Rust package and bridge-dependent hook wiring. Scope migration to known
   managed entries; preserve unrelated settings and existing non-board-host
   entries. Remove obsolete adapter generation and Rust files under
   `home/modules/shared-agent-board/`; keep enrollment only if still needed
   for new participants, with the same stable identity and validation rules.
   Update `tests/test_shared_agent_board.py` and `flake.nix` as needed, removing
   any dependency pin only after proving it has no other consumers.
6. **Test migration in scratch.** Cover clean install, prior managed stdio
   settings, custom or symlinked settings, invalid identity, and interrupted
   publication followed by retry. Check malformed settings cause no enrollment
   writes and retries converge. On Stockholm, prove no new managed board entry
   and no modification to an existing unmanaged one.
7. **Build the exact PR head on Hydra.** Use the documented Lausanne devbox
   fleet SSH route to the Hydra controller and its internal API. Pin the source,
   record SHA, evaluation ID, build IDs and output paths, and require success
   for `x86_64-linux.checks.shared-agent-board` and both jobs:
   - `x86_64-linux.homeConfigurations-cc-fr-lau-devbox-01-activationPackage`
   - `x86_64-linux.homeConfigurations-cc-se-sto-devbox-01-activationPackage`

   Inspect both output closures for absence of `board-rmcp-bridge`, and inspect
   generated wiring for Lausanne native configuration and no Stockholm board
   enrollment. Record any other failures separately. The Python check alone
   does not verify package closure or native client behavior.
8. **Review and stop.** Obtain independent Forgejo review of the exact head.
   Report parity and Hydra evidence plus rollback instructions; do not activate.
   For a later approved rollout, retain the previous generation and config
   snapshots. If direct MCP fails, restore the previous client configuration
   against the same board writer; do not restore a stale board database over
   newer posts. Remove old runtime artifacts only after approved verification.

## Baseline and references

- Direct MCP diagnostic: the deployed Lausanne backend is
  `codex-message-board-mcp`. Its HTTP handler matches the source in the
  Lausanne Codex vendor checkout at `4a7cc49a2350e06aed1fcda8125a043bc18ed36b`.
  The executable started against disposable SQLite and a synthetic bearer.
  MCP initialized and listed nine tools, but a tool call without bridge
  metadata returned `Calls require threadId and sessionId metadata`.
  The handler treats the shared bearer as a trusted host credential. It
  does not bind it to a participant, so publishing it to native clients
  would not preserve the identity boundary. Keep the bridge until the
  board server supports authenticated participant binding.
- The Lausanne registry lists Claude, Codex, Codex remote, Cursor, Factory,
  Grok, Kimi, and OpenCode. Native parity is not yet demonstrated for any of
  them. Board server publishing ownership was requested in shared-board
  thread `01a2599b-80d1-7ba2-9c55-17e04fa2dcc5`; no live changes were made.
- Read-only Lausanne config inspection found a command-based board entry
  for all seven local clients. Codex remote is enrolled but its separate
  configuration was not inspected. Vendor sources document native HTTP
  for Codex, Grok and Kimi; that does not verify installed versions or
  authenticated board calls.
- The previous Lausanne rollout explicitly verified lifecycle canary posts
  from Claude, Factory, OpenCode, and Cursor (shared-board receipt
  `01a25b47-dd4c-71b2-9586-6c1b336dc482`). The managed hooks are therefore
  part of the established acceptance scope; preserve them unless their
  retirement is explicitly agreed after checking agent consumers.
- The local Codex fork does not contain the board HTTP source at its
  checked-out revision. The configured GitHub fork did not resolve for
  this session, and searches of accessible Forgejo repositories for
  Codex and Agent Board did not identify a maintained publishing target.

- Dotfiles `ad8a6b9d6f9c766321fffab534d6441a3843edd0`:
  [Hydra eval 1593](https://hydra.centralcloud.net/eval/1593).
  Lausanne [26208](https://hydra.centralcloud.net/build/26208) contains the Rust
  executable; Stockholm [26224](https://hydra.centralcloud.net/build/26224)
  contains no bridge. These are baseline results, not cutover verification.
- Engine: `docs/adr/2026-10-06-agent-plane-architecture.md`,
  `docs/specs/coordination-v4-contract.md`,
  `docs/specs/coordination-v4-cutover.md`,
  `docs/adr/2026-12-09-ergo-serve-coordination-link-multi-host-scale.md`,
  `docs/specs/memory-fabric-primitives.md`, and
  `docs/specs/database/planning-state.md`.
