# Decision 0008: Signature Suites and Post-Quantum Migration

## Status

Accepted — 2026-12-29

## Context

Wevo signatures are long-lived records of promises. No public attack on P-256 is known,
but a future break would allow forging past ones, so we migrate proactively
([wevo#147](https://www.github.com/h1d3mun3/wevo/issues/147); this record is
[#151](https://www.github.com/h1d3mun3/wevo/issues/151)).

The server record is "Signature Suites and Post-Quantum Migration", Decision 0006 in
[`wevo-space`](https://www.github.com/h1d3mun3/wevo-space), accepted in
[wevo-space#67](https://www.github.com/h1d3mun3/wevo-space/pull/67). Both sides build and
verify the same bytes, so the wire formats in the two records must match. A change to one
needs the same change to the other. This record builds on Decisions
[0001](0001-forward-and-backward-compatibility-requirement.md),
[0002](0002-versioning-and-backward-compatibility.md) and
[0005](0005-signature-scheme-version-must-be-signed.md).

### Where the client is today

- Identity keys are software P-256 keys in the Keychain, synced through iCloud Keychain.
- A signature is ECDSA P-256 with SHA-256, DER encoded, then standard Base64, with no
  suite identifier.
- Signed messages are the v1 strings of Decision 0005. They have no field boundaries, do
  not contain `signatureVersion`, and include public keys as whole JWK text. The server
  record lists each message.
- `createdAt` is stored as a date value and rendered again each time v1 is rebuilt.
- New proposes are always written with `signatureVersion` 1, and verifiers use the v1
  layout without looking at it.

## Decision

### Suites

- The next suite is **ML-DSA-65 alone**, ID `mldsa65-v1`. P-384 is not adopted: it is
  still elliptic-curve cryptography and would only force a second migration. A hybrid may
  be added later as a separate suite; users would then create new identities and exchange
  contacts again.
- **Suites are replaceable.** A suite covers key generation, the public key, signing,
  verification and the fingerprint. The suite is derived from the public key, and one
  identity has one suite.
- **A key or record without a tag is `p256-v1`. Existing keys and records are never
  rewritten.** An unknown key is rejected with an explicit error.
- **v1 is P-256 only and frozen. New suites sign the v2 message layout**
  (`signatureVersion = 2`).
- There is no bridging between old and new identities (no cross-signing or key
  succession). A succession record signed by a P-256 key would inherit P-256's weakness.
  Users create new identities and exchange contacts again out-of-band, comparing
  fingerprints.

### Participants

- **Both participants of a propose use the same suite.** When the user creates a propose,
  only contacts of the same suite as the chosen identity are offered.
- A mixed-suite propose is rejected when creating and when importing. The server rejects
  it too, on client writes and on peer sync.
- **The creator cannot be one of the counterparties.** Self-agreement is not supported.
  The client is to block it ([#161](https://www.github.com/h1d3mun3/wevo/issues/161)). The
  server rejects it, on client writes and on peer sync, only after the app that blocks it
  has shipped. How to treat self-agreements that already exist is **not decided**.

### Public key and signature format for `mldsa65-v1`

Public key: a JWK of key type `AKP`
([RFC 9964](https://www.rfc-editor.org/rfc/rfc9964)), written in exactly one form —
these three members, in this order, without whitespace:

```json
{"alg":"ML-DSA-65","kty":"AKP","pub":"<base64url, no padding>"}
```

- `alg` and `pub` are required, `priv` must not appear in a public key, and `alg` is
  `ML-DSA-65` (RFC 9964 sections 3 and 5).
- `pub` is the 1,952-byte FIPS 204 public key: 2,603 base64url characters.
- Rejecting any other spelling is our rule, not the RFC's. It keeps one key from
  having two spellings, which would count as two identities.

Fingerprint: the same method as for `p256-v1` — SHA-256 of the raw public key (the
decoded `pub`), first 16 bytes, uppercase hex joined by `:`. The RFC 9964 JWK thumbprint
is not used, because interoperability with other software is not a goal.

Signature:

- Pure ML-DSA (not HashML-DSA) with an **empty context string**, as RFC 9964 requires for
  JOSE. 3,309 raw bytes.
- Carried as **standard Base64** (4,412 characters), like v1. The RFC's base64url rule is
  for JWS, which Wevo does not use.
- Signing may be randomized, so implementations must not compare signature bytes to
  decide whether two records are the same act.

For the server record, the RFC text was checked against two copies of `rfc9964.txt` kept in
unrelated GitHub repositories (identical SHA-256
`8c42035b948301b197d431de8b3f40019bdaa3bb40150dc523306923948f34cf`), because
rfc-editor.org could not be resolved. It has not been compared with the official copy,
which still could not be reached when that record was accepted. This record did not repeat
the check and is accepted without that comparison.

### Private keys

- The client handles a private key as `PrivateKeyMaterial`, a suite ID and bytes
  ([#152](https://www.github.com/h1d3mun3/wevo/issues/152)), and reads existing Keychain
  keys as `p256-v1`.
- For `mldsa65-v1`, the stored bytes are CryptoKit's **integrity-checked representation**
  (64 bytes), not the 32-byte seed that RFC 9964 defines as `priv`.

### The v2 signed message layout

Permanent once released.

#### Notation

- `||` is concatenation. `F(x)` = the length of `x` in bytes as a 4-byte big-endian
  unsigned integer, followed by `x`. Every field, without exception, is written as `F(x)`.
- A string in quotes is its ASCII bytes, without a terminator.

#### Messages

```
header(op) = F("wevo") F("2") F("mldsa65-v1") F(op)

proposed   = header("proposed")
             F(proposeId)
             F(contentHash)
             F(creatorPublicKey)
             F(counterpartyCount)
             F(counterpartyPublicKey 1) … F(counterpartyPublicKey n)
             F(createdAt)

signed     = header("signed")    T
honored    = header("honored")   T
parted     = header("parted")    T
dissolved  = header("dissolved") T

T          = F(proposeId)
             F(proposalHash)
             F(signerPublicKey)
             F(timestamp)
```

#### Fields

| Field | Signed bytes | Form in requests and responses |
|---|---|---|
| proposeId | 16 bytes, the UUID in the order it is written (RFC 9562) | 36-character `8-4-4-4-12` string, either case |
| contentHash | 32 raw bytes | 64 lowercase hex characters |
| creator / counterparty / signer public key | 1,952 raw bytes (the decoded `pub`) | the canonical JWK above |
| counterpartyCount | 4-byte big-endian unsigned integer, 1 to 64 | not sent; the length of the array |
| createdAt, timestamp | 24 ASCII bytes | `YYYY-MM-DDTHH:MM:SS.sssZ` |
| proposalHash | 32 bytes: SHA-256 of the complete `proposed` message | not sent; each side computes it |

Rules:

- Counterparties are signed in ascending order of their raw public key bytes, compared as
  unsigned bytes. The order of the array in a request does not matter. Duplicates are
  rejected.
- createdAt and timestamp are signed exactly as transmitted: digits where the pattern has
  letters, three fraction digits, UTC with `Z`. An implementation that stores them as date
  values must be able to reproduce the same string. How the client does that for
  `createdAt` is under "`createdAt` in the client" below.
- Implementations may differ on whether they accept dates before 1582-10-15 (the change
  from the Julian to the Gregorian calendar). No limit is imposed, and signatures are
  unaffected because the signed bytes are the string as sent.
- Any value that does not have the form above is rejected before verification.
- The message is passed to pure ML-DSA as is, without pre-hashing.
- `proposalHash` binds every transition to the creator, the counterparties, the content
  and `createdAt`. `contentHash` is therefore not repeated in transitions.

With one counterparty: `proposed` is 4,043 bytes; `signed` and `parted` 2,077,
`honored` 2,078, `dissolved` 2,080. Test vectors shared by both sides will pin the bytes
([wevo#157](https://www.github.com/h1d3mun3/wevo/issues/157)).

#### Why this layout

It is unambiguous by construction, needs no escaping or canonicalization, and is only
byte appends, so Apple platforms and Linux have nothing to disagree about. The cost: it
is not readable in logs, and the `String`-based sign and verify APIs on both sides have
to take `Data`.

Considered and not chosen: newline-delimited text (safe only while no field can contain a
newline) and canonical JSON (Apple and Linux JSON encoders can produce different bytes).

### Choosing and checking the layout

- `signatureVersion` 1 goes with `p256-v1` keys only, and 2 with new-suite keys only. A
  propose whose declared or defaulted version (absent means 1) does not fit its keys is
  rejected. The other operations use the version stored with the propose.
- Every verifier selects the layout from the record's `signatureVersion`, rejects a
  version that does not fit the key's suite, and never falls back to v1 (Decision 0005).
- v1 bytes do not change, including how `createdAt` is rendered.

### `createdAt` in the client

`createdAt` stays a `Date`, as for P-256, on these conditions:

- It is rendered only through the existing shared formatter,
  `ProposeAPIClient.iso8601String`, which is not changed.
- For v2, a received string that does not come back identical after parsing and rendering
  again is rejected.
- Tests pin the round trip.
- A new v2 propose gets a `createdAt` rounded to whole milliseconds
  ([#154](https://www.github.com/h1d3mun3/wevo/issues/154)). Every v2 signature depends on it
  through `proposalHash`, so a store or sync that cut off a finer value could change the string
  and make them all fail to verify. v1 proposes keep their finer value.
- Before the production schema is deployed, a check in the CloudKit development environment has to
  show that `createdAt` survives sync ([#156](https://www.github.com/h1d3mun3/wevo/issues/156)).
  If it does not, the string is stored in the model instead.

### Matching the same propose

- In a new suite, import and server-signature merging decide that two records are the same
  propose by **comparing `proposalHash`**, not only the keys and content hash.
- v1 behaviour is unchanged.

### Talking to servers

- The routes stay under `/v1`. `POST /v1/proposes` gains an optional `signatureVersion`
  (absent means 1), an additive change in the sense of Decision 0002.
- Before sending, the client checks which suites each server supports. It never falls back
  to P-256 silently. If no server supports the suite, the record stays on the device and
  the app says so.
- A server reports the suites that it supports in `/info`
  ([wevo-space#77](https://www.github.com/h1d3mun3/wevo-space/pull/77)). The field is
  `signatureSuites`, an array of suite IDs. A server without it supports `p256-v1` only, and IDs
  that the client does not know are ignored.

### Storage

- New-suite proposes and contacts use **separate SwiftData models**, and new-suite private
  keys use a **separate Keychain service** (`kSecAttrService`), so that old builds cannot
  see or overwrite them. The existing private key service holds P-256 keys only, and old
  builds assume that. Names and the choice of store are in
  [Decision 0009](0009-storage-for-new-suite-data.md).
- Deleting all identities also covers the new service.
- A record of a suite the build does not know is **kept read-only** and shown as "cannot
  verify". Nothing in it is recomputed or rewritten.
- Existing records stay where and as they are.

### Trust

- `TrustPolicy` is a **default level per suite, built into the app**, separate from
  verification. Each device decides how far to trust a suite, and the UI presents the
  level as this device's own evaluation. Users setting levels is out of scope.
- **No per-record trust level is stored.** A note that a propose is not signed with a
  post-quantum suite is optional.
- Old suites stay usable. Timestamps and device clocks are not a basis for trust.
- The levels themselves and their wording are **not decided**
  ([#155](https://www.github.com/h1d3mun3/wevo/issues/155)).

### File formats

- **Any change to a file format raises its `version`**, so older builds can ask the user
  to update.
- For propose, contact and identity files, `version` follows the content: **1 for P-256,
  2 for a new suite**.
- **2 means `mldsa65-v1` only. The next suite gets 3**
  ([#154](https://www.github.com/h1d3mun3/wevo/issues/154)), so that a build that does not know it
  asks the user to update.
- New-suite identities can be **exported and imported in the encrypted form** (file
  `version` 2).
- Version 2 files have the **same fields as version 1**, and no field for the suite: `version` alone
  names it. In a version 2 identity file, the encrypted private key is the 64-byte representation
  under "Private keys" above.

### Release

**All post-quantum work ships in one app release.**

## Consequences

- Nothing that exists breaks: v1 bytes, records, keys and verification are unchanged.
  One exception, accepted in [#152](https://www.github.com/h1d3mun3/wevo/issues/152): a v1
  propose with a participant key that is not a P-256 key, because a contact could hold any
  text as its key. The record is kept as it is, but signing, honoring, parting, dissolving,
  importing and merging server signatures are refused. The Dissolve button is still offered
  for an open one, and fails with a message. The verified status badge shows such a record as
  proposed even if its creator dissolved or parted it, while the lists, which go by the
  signatures present, still show it as dissolved or parted. No such record is known to be in
  use.
- **Older builds** cannot verify new-suite data. Raising a file version helps only where
  the reader checks it. Propose import gains that check in
  [wevo#158](https://www.github.com/h1d3mun3/wevo/pull/158)
  ([#150](https://www.github.com/h1d3mun3/wevo/issues/150)). Because all post-quantum
  work, including that check, ships in one release, builds released before it do not have
  it: 3.0.0, for example, does not import a new-suite propose and shows no message, only
  logging the failure.
- **Older servers** cannot hold new-suite records, and the client does not send them any.
  A server release that adds a suite clears its peer-sync checkpoints once and refetches
  ([wevo-space#59](https://www.github.com/h1d3mun3/wevo-space/issues/59)).
- The new SwiftData models have to be deployed to the CloudKit production schema, and
  sync between an old and a new build tested
  ([#156](https://www.github.com/h1d3mun3/wevo/issues/156)).
- Records grow from about 1 KB to tens of KB (two keys of 2.6 KB and 4.4 KB per
  signature), which affects contact exchange and request sizes.
- CryptoKit `MLDSA65` needs iOS / macOS 26 or later; the app's deployment target is 27.
- Test vectors shared by both sides pin the v2 bytes
  ([#157](https://www.github.com/h1d3mun3/wevo/issues/157)).
- ML-KEM is not needed: Wevo does not encrypt between parties.
