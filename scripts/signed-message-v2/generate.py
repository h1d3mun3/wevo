#!/usr/bin/env python3
"""Generate the test vectors for the v2 signed message layout.

Written from "The v2 signed message layout" in Decision 0008 (wevo) and Decision 0006
(wevo-space), not from the app's code, so that the tests compare two implementations.
wevo-space uses a byte-for-byte copy of the output.

Usage, from the repository root (Python 3 standard library only):
    python3 scripts/signed-message-v2/generate.py WevoTests/TestVectors/signed-message-v2.json

Public keys and signatures come from keys-and-signatures.json, so the output is always the same.
CryptoKit made them once, from the seeds and messages here. Its signatures are randomized: making
them again gives others that are just as valid, so tests verify them and never compare them.

If a message or a key is new, add --sign (macOS 26 or later). It runs sign.swift for what is
missing and keeps the rest.

The layout is permanent once released: from then on, a different message or proposalHash means
that this script is wrong.
"""
import base64
import hashlib
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).parent


# ---- Keys and signatures made by CryptoKit ----

DATA_FILE = HERE / "keys-and-signatures.json"
SIGN = "--sign" in sys.argv
made = json.loads(DATA_FILE.read_text()) if DATA_FILE.exists() else {}
used = {}


def cryptokit(name, *arguments):
    """The entry `name` of the data file. With --sign, a missing one is made with sign.swift."""
    if name not in made:
        if not SIGN:
            sys.exit(f"{name} is not in {DATA_FILE.name}. Run again with --sign.")
        command = ["swift", str(HERE / "sign.swift"), *(argument.hex() for argument in arguments)]
        made[name] = subprocess.run(command, check=True, capture_output=True, text=True).stdout.strip()
    used[name] = made[name]
    return made[name]


# ---- The layout ----

def F(x):
    return len(x).to_bytes(4, "big") + x


def header(op, version="2"):
    return F(b"wevo") + F(version.encode()) + F(b"mldsa65-v1") + F(op.encode())


def proposed_message(propose, version="2"):
    counterparties = sorted(raw_key(jwk) for jwk in propose["counterpartyPublicKeys"])
    return (
        header("proposed", version)
        + F(bytes.fromhex(propose["proposeId"].replace("-", "")))
        + F(bytes.fromhex(propose["contentHash"]))
        + F(raw_key(propose["creatorPublicKey"]))
        + F(len(counterparties).to_bytes(4, "big"))
        + b"".join(F(key) for key in counterparties)
        + F(propose["createdAt"].encode())
    )


def transition_message(op, propose, signer, timestamp, version="2", proposal_hash=None):
    return (
        header(op, version)
        + F(bytes.fromhex(propose["proposeId"].replace("-", "")))
        + F(proposal_hash or hashlib.sha256(proposed_message(propose)).digest())
        + F(raw_key(signer))
        + F(timestamp.encode())
    )


# ---- Keys ----

def base64url(data):
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


def raw_key(jwk):
    """The bytes of a key, whatever their number. A P-256 key gives x and y, for a rejected case."""
    fields = json.loads(jwk)
    parts = [fields["pub"]] if "pub" in fields else [fields["x"], fields["y"]]
    return b"".join(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)) for part in parts)


def jwk_of(pub):
    return '{"alg":"ML-DSA-65","kty":"AKP","pub":"' + pub + '"}'


class TestKey:
    """A key made from a fixed seed. The seeds are public: never use these keys for real."""

    def __init__(self, seed_byte):
        self.seed = bytes([seed_byte]) * 32
        self.name = f"seed {seed_byte:02x}"
        self.pub = base64url(base64.b64decode(cryptokit(f"{self.name} public key", self.seed)))
        self.jwk = jwk_of(self.pub)

    def sign(self, message):
        return cryptokit(f"{self.name} signs {hashlib.sha256(message).hexdigest()}", self.seed, message)


CREATOR = TestKey(1)
# The raw keys start with 0a, 9c and e6, which base64url writes as "C", "n" and "5". So A, B, C
# is the order of the raw bytes, C, A, B that of the JWK text, and B, C, A that of signed bytes.
A, B, C = TestKey(2), TestKey(9), TestKey(3)

# The base point of P-256, written as a p256-v1 public key.
P256_JWK = (
    '{"crv":"P-256","kty":"EC"'
    ',"x":"axfR8uEsQkf4vOblY6RA8ncDfYEt6zOg9KE5RdiYwpY"'
    ',"y":"T-NC4v4af5uO5-tKfA-eFivOM1drMV7Oy7ZAaDe_UfU"}'
)


# ---- Accepted ----

def propose_vector(name, propose_id, content, counterparties, created_at):
    propose = {
        "name": name,
        "signatureVersion": 2,
        "proposeId": propose_id,
        "contentHash": hashlib.sha256(content.encode()).hexdigest(),
        "creatorPublicKey": CREATOR.jwk,
        "counterpartyPublicKeys": [key.jwk for key in counterparties],
        "createdAt": created_at,
    }
    message = proposed_message(propose)
    propose["message"] = message.hex()
    propose["proposalHash"] = hashlib.sha256(message).hexdigest()
    propose["signature"] = CREATOR.sign(message)
    return propose


def transition_vector(op, propose, signer, timestamp):
    message = transition_message(op, propose, signer.jwk, timestamp)
    return {
        "operation": op,
        "propose": propose["name"],
        "signerPublicKey": signer.jwk,
        "timestamp": timestamp,
        "message": message.hex(),
        "signature": signer.sign(message),
    }


ONE = propose_vector(
    "one counterparty",
    "6F9619FF-8B86-4D01-B42D-00C04FC964FF",
    "Return the book by Friday",
    [A],
    "2026-12-29T09:08:07.006Z",
)
THREE = propose_vector(
    "three counterparties, lowercase proposeId",
    "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d",
    "金曜日までに本を返す",
    [B, A, C],
    "2028-02-29T23:59:59.999Z",
)
TRANSITIONS = [
    transition_vector("signed", ONE, A, "2026-12-30T00:00:00.000Z"),
    transition_vector("honored", ONE, A, "2026-12-31T10:20:30.400Z"),
    transition_vector("parted", ONE, CREATOR, "2027-01-01T00:00:00.050Z"),
    transition_vector("dissolved", ONE, CREATOR, "2027-01-02T12:00:00.123Z"),
    transition_vector("signed", THREE, C, "2028-03-01T00:00:00.000Z"),
]

# The sizes stated in the decision records.
assert len(ONE["message"]) // 2 == 4043
assert [len(t["message"]) // 2 for t in TRANSITIONS[:4]] == [2077, 2078, 2077, 2080]


# ---- Rejected ----
#
# A case is only useful if nothing else rejects it. So "input" cases carry a signature over the
# bytes that an implementation without the check would build: it verifies there, and only the
# missing check makes the difference. "signature" cases have valid inputs, and their signature
# is over other bytes than the right ones, or by another key.

def v1_proposed(propose):
    """The frozen v1 string, which a verifier must not fall back to."""
    return "".join([
        "proposed.", propose["proposeId"], propose["contentHash"], propose["creatorPublicKey"],
        *sorted(propose["counterpartyPublicKeys"]), propose["createdAt"],
    ]).encode()


def v1_transition(op, propose, signer, timestamp):
    return "".join([op, ".", propose["proposeId"], propose["contentHash"], signer, timestamp]).encode()


def reject(name, by, signed_over, signature=None, **replace):
    """An accepted vector with these values replaced. Without a signature it keeps its own."""
    if signature:
        replace["signature"] = signature
    return {"name": name, "rejectedBy": by, "signedOver": signed_over, "replace": replace}


def reject_signed(name, signed_over, **replace):
    """The propose with these values, signed as if they were allowed."""
    signature = CREATOR.sign(proposed_message({**ONE, **replace}))
    return reject(name, "input", signed_over, signature, **replace)


# 1,952 bytes leave two unused bits in the last character. This sets one of them, so a lenient
# decoder reads the same key.
ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"


def with_spare_bit(key):
    pub = key.pub[:-1] + ALPHABET[ALPHABET.index(key.pub[-1]) + 1]
    assert raw_key(jwk_of(pub)) == raw_key(key.jwk)
    return jwk_of(pub)


UNCHANGED = "the message of the accepted vector, which a lenient reading of the value gives too"
AS_GIVEN = "the v2 message with the value as given"

REJECTED_PROPOSES = [
    reject("signatureVersion 1, signed as v2", "input", "the v2 message", signatureVersion=1),
    reject("signatureVersion 1, signed as v1", "input", "the v1 string",
           CREATOR.sign(v1_proposed(ONE)), signatureVersion=1),
    reject("signatureVersion 1 inside the v2 layout", "input", "the v2 message with version 1 in its header",
           CREATOR.sign(proposed_message(ONE, "1")), signatureVersion=1),
    reject("signatureVersion 3, signed as v2", "input", "the v2 message", signatureVersion=3),
    reject("signatureVersion 3 inside the v2 layout", "input", "the v2 message with version 3 in its header",
           CREATOR.sign(proposed_message(ONE, "3")), signatureVersion=3),
    reject("signatureVersion 2, signed as v1", "signature", "the v1 string", CREATOR.sign(v1_proposed(ONE))),
    reject("signatureVersion 2, but the message says 3", "signature",
           "the v2 message with version 3 in its header", CREATOR.sign(proposed_message(ONE, "3"))),
    reject("signed by the counterparty", "signature", "the v2 message", A.sign(proposed_message(ONE))),
    reject("proposeId without hyphens", "input", UNCHANGED, proposeId=ONE["proposeId"].replace("-", "")),
    reject("contentHash in uppercase", "input", UNCHANGED, contentHash=ONE["contentHash"].upper()),
    reject_signed("contentHash too short", AS_GIVEN, contentHash=ONE["contentHash"][:-2]),
    reject("key with members in another order", "input", UNCHANGED,
           creatorPublicKey='{"kty":"AKP","alg":"ML-DSA-65","pub":"' + CREATOR.pub + '"}'),
    reject("key with whitespace", "input", UNCHANGED, creatorPublicKey=CREATOR.jwk.replace(",", ", ")),
    reject("key with an extra member", "input", UNCHANGED,
           creatorPublicKey=CREATOR.jwk[:-1] + ',"use":"sig"}'),
    reject("key with padding in pub", "input", UNCHANGED, creatorPublicKey=jwk_of(CREATOR.pub + "=")),
    reject("key with spare bits set in pub", "input", UNCHANGED, creatorPublicKey=with_spare_bit(CREATOR)),
    reject("counterparty key with spare bits set in pub", "input", UNCHANGED,
           counterpartyPublicKeys=[with_spare_bit(A)]),
    reject_signed("counterparty key one byte too short", AS_GIVEN,
                  counterpartyPublicKeys=[jwk_of(base64url(raw_key(A.jwk)[:-1]))]),
    reject_signed("counterparty of another suite", "the v2 message with x and y as the raw key",
                  counterpartyPublicKeys=[P256_JWK]),
    reject_signed("no counterparty", "the v2 message with a count of 0", counterpartyPublicKeys=[]),
    reject_signed("duplicate counterparty, signed twice", "the v2 message with a count of 2",
                  counterpartyPublicKeys=[A.jwk, A.jwk]),
    reject("duplicate counterparty, signed once", "input", "the v2 message with a count of 1",
           counterpartyPublicKeys=[A.jwk, A.jwk]),
    reject_signed("creator is also a counterparty", AS_GIVEN, counterpartyPublicKeys=[A.jwk, CREATOR.jwk]),
]

SIGNED = TRANSITIONS[0]
TIMESTAMP = SIGNED["timestamp"]
# The same agreement in every way that v1 can see.
ONE_LATER = {**ONE, "createdAt": "2026-12-29T09:08:07.007Z"}
REJECTED_TRANSITIONS = [
    reject("wrong operation", "signature", "the signed message", operation="honored"),
    reject("proposalHash of a propose with another createdAt", "signature",
           "the message with that proposalHash", A.sign(transition_message("signed", ONE_LATER, A.jwk, TIMESTAMP))),
    reject("contentHash instead of proposalHash", "signature", "the message with contentHash in its place",
           A.sign(transition_message("signed", ONE, A.jwk, TIMESTAMP,
                                     proposal_hash=bytes.fromhex(ONE["contentHash"])))),
    reject("signed as v1", "signature", "the v1 string",
           A.sign(v1_transition("signed", ONE, A.jwk, TIMESTAMP))),
    reject("the message says version 3", "signature", "the message with version 3 in its header",
           A.sign(transition_message("signed", ONE, A.jwk, TIMESTAMP, version="3"))),
    reject("signed with another key than signerPublicKey", "signature", "the right message",
           C.sign(transition_message("signed", ONE, A.jwk, TIMESTAMP))),
    reject("signer is not a participant", "input", "the message with that signer",
           C.sign(transition_message("signed", ONE, C.jwk, TIMESTAMP)), signerPublicKey=C.jwk),
    reject("signer key with whitespace", "input", UNCHANGED, signerPublicKey=A.jwk.replace(",", ", ")),
    reject("signer key with spare bits set in pub", "input", UNCHANGED, signerPublicKey=with_spare_bit(A)),
]


def reject_time(name, value):
    return {
        "name": name,
        "value": value,
        "createdAtSignature": CREATOR.sign(proposed_message({**ONE, "createdAt": value})),
        "timestampSignature": A.sign(transition_message("signed", ONE, A.jwk, value)),
    }


REJECTED_TIMES = [
    reject_time("no milliseconds", "2026-12-29T09:08:07Z"),
    reject_time("two fraction digits", "2026-12-29T09:08:07.00Z"),
    reject_time("offset instead of Z", "2026-12-29T09:08:07.006+00:00"),
    reject_time("lowercase letters", "2026-12-29t09:08:07.006z"),
    reject_time("impossible day", "2026-02-30T09:08:07.006Z"),
    reject_time("February 29 outside a leap year", "2027-02-29T09:08:07.006Z"),
    reject_time("impossible month", "2026-13-01T09:08:07.006Z"),
    reject_time("hour 24", "2026-12-29T24:00:00.000Z"),
    reject_time("leap second", "2026-12-31T23:59:60.000Z"),
]

VECTORS = {
    "description": [
        "Test vectors for the v2 signed message layout. Inputs are written as they are sent. "
        "message and proposalHash are hex.",
        "The signatures were made once and are randomized: verify them, do not compare them.",
        "A rejected propose is the first of proposes, and a rejected transition the first of "
        "transitions, with the values in replace.",
        "rejectedBy input: the signature verifies over the bytes in signedOver, which an "
        "implementation without the check would build. Reject the case before verifying.",
        "rejectedBy signature: the inputs are valid, and the signature must not verify.",
        "rejectedTimes are rejected by input too. createdAtSignature is for the propose with value "
        "as createdAt, timestampSignature for the transition with value as timestamp.",
        "The seeds are public and for tests only.",
    ],
    "suite": "mldsa65-v1",
    "keys": [{"seed": key.seed.hex(), "publicKey": key.jwk} for key in (CREATOR, A, B, C)],
    "proposes": [ONE, THREE],
    "transitions": TRANSITIONS,
    "rejectedProposes": REJECTED_PROPOSES,
    "rejectedTransitions": REJECTED_TRANSITIONS,
    "rejectedTimes": REJECTED_TIMES,
}


def write_json(path, value):
    with open(path, "w", encoding="ascii", newline="\n") as file:
        json.dump(value, file, indent=2)
        file.write("\n")


if __name__ == "__main__":
    paths = [argument for argument in sys.argv[1:] if argument != "--sign"]
    if len(paths) != 1:
        sys.exit(__doc__)
    write_json(paths[0], VECTORS)
    if SIGN:
        write_json(DATA_FILE, used)
