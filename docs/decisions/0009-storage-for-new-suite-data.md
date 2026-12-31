# Decision 0009: New-Suite Data Is Stored Beside P-256 Data in the Same Store

## Status

Accepted — 2026-12-31

## Context

[Decision 0008](0008-signature-suites-and-post-quantum-migration.md) keeps new-suite
proposes, contacts and private keys apart from P-256 data, so that old builds cannot see or
overwrite them. It left the names open, and did not say whether the new SwiftData models go
into the existing store ([wevo#153](https://www.github.com/h1d3mun3/wevo/issues/153)).

- Releases 1.0.0 to 3.0.0 all write the `SchemaV3` store in the app group, mirrored to the
  iCloud container `iCloud.h1d3mun3.Wevo`. If the store cannot be opened, the app stops.
- Old builds treat every item of the existing Keychain services as a P-256 identity. A 32-byte
  ML-DSA seed is also a valid P-256 private key.

## Decision

### Same store, same iCloud container

`SchemaV4` adds two models to the existing store. The V3 models do not change, and the
migration from V3 only adds the new tables.

The alternative was a second store with its own iCloud container. It would leave the existing
store untouched and avoid the first three risks below, but it needs a container that can never
be deleted and a second sync setup. There are few users today, so we accept the risks instead.

### Permanent names

These cannot be renamed once the CloudKit production schema has them, or once a release has
written them. CloudKit's production schema only allows additions.

| What | Name |
|---|---|
| Propose model | `TaggedPropose` |
| Contact model | `TaggedContact` |
| Private keys (`kSecAttrService`) | `com.wevo.identitykeys.tagged.privatekey` |
| Identity metadata (`kSecAttrService`) | `com.wevo.identitykeys.tagged.metadata` |

"Tagged" because every record there names its suite. The existing models and services hold
untagged data, which is `p256-v1`. All later suites use the same tagged models and services.

Metadata is separate too. In the existing service an old build would list a new-suite identity,
drop fields it does not know when renaming it, and leave the private key behind when deleting it.

### Records that cannot be verified

A tagged record is **read-only** and shown as "Cannot verify" when this build does not know its
suite, its suite does not fit its keys or `signatureVersion`, or its message does not match the
stored hash.

- This is worked out on every read and never stored, so a later build can use the same record.
- Nothing in it is recomputed or rewritten. The user can delete it, after a confirmation.
- Records in the existing models and services are not affected, whatever their keys are.

## Consequences

- **Every user's store is migrated**, including those who only use P-256.
- **Going back to an old build is not supported.** A build that only knows V3 cannot open a V4
  store, so it stops at launch. The data stays in the store.
- **Running a debug build migrates real data.** On a Mac or device that has Wevo's real store, a
  normal run of a build with `SchemaV4` migrates that store, with no way back: the released app no
  longer opens it. Use a simulator, or a Mac user account without Wevo data. Unit tests are not
  affected; they run on an in-memory store.
- **A device that is updated late may miss records.** Its old build may pass over records of a
  model it does not know and not fetch them again after the update. This was reported for older
  iOS versions and has not been checked on current ones; the check is part of
  [wevo#156](https://www.github.com/h1d3mun3/wevo/issues/156).
- **An old build can clear a Space's default identity.** Spaces are shared with old builds. If
  the default is a new-suite identity, 3.0.0 does not find it, and saving an edit to that Space
  clears it. The user has to choose it again.
- The new models must be in the CloudKit production schema before a build that writes them is
  released, TestFlight included ([wevo#156](https://www.github.com/h1d3mun3/wevo/issues/156)).
