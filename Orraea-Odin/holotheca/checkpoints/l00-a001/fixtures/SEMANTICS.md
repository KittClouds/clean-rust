# HOLOTHECA L00 semantics

This page defines what the engine means. It does not say how anything is stored. An engine written from this page alone
must give the same answers as the native one, and the same state digest after every commit.

## Values

| Thing | Rule |
| --- | --- |
| Record ID | Integer, 1 to 4294967294. 0 is never valid. The engine issues them in order: 1, 2, 3, ... |
| Kind | 1 = entity, 2 = relation. A record never changes kind. |
| Key | 1 to 255 bytes. No two live records share a key, whatever their kinds. |
| Payload | 0 to 1048576 bytes. |
| Revision | The empty database is revision 0. Each commit that changed something adds 1. |
| Triple | (subject, relation, object), all record IDs. The relation must be a relation record. Subject and object may be any live record, and may be the same one. |
| Born | The revision of the commit that inserted a triple. |

Triples are a **set**: a triple is there or it is not. (triple, born) names one association for all time: delete a triple and
insert it again, and born differs. In the same way, (record ID, revision) names one version of a record.

## IDs are never reused

`issued` is the number of IDs handed out so far. An ID above `issued` is `UNKNOWN`. An ID at or below it that is not live is
`RETIRED`: deleted, or issued in a transaction that was rolled back.

Rollback does **not** give IDs back while the database stays open. A program that kept an ID from a rolled-back transaction
gets `RETIRED`, not somebody else's record. The next commit saves the count. If the database closes before that, IDs that
only a rolled-back transaction ever used can be issued again, so do not store an ID outside the database before its commit.

## Transactions

- One writer, one open transaction. Mutations outside a transaction give `NO_TRANSACTION`.
- Reads inside a transaction see its own changes. Reads outside see the committed state.
- `STATE_DIGEST`, `VERIFY` and the `VERIFY_*` operations always look at the **committed** state.
- A refused operation changes nothing, and the transaction stays open. (A refused insert issues no ID.)
- A record inserted or updated in a transaction, and a triple inserted in it, carry the revision the commit will have.
- `COMMIT` with no successful mutation gives `UNCHANGED`: no new revision, nothing written. Any successful mutation counts,
  even if a later one undoes it.
- `UPDATE_RECORD` and `UPSERT_RECORD` with the payload already stored give `UNCHANGED` and are not mutations.
- Adding or removing a triple does not change the revision of the records in it.

## Checking an ID

Wherever an operation takes an ID: 0 gives `INVALID`, above `issued` gives `UNKNOWN`, not live gives `RETIRED`.
Triple operations check subject, then relation, then object (`REVERSE`: object, then relation). After all IDs pass, a relation
that is an entity record gives `WRONG_KIND`.

## Operations

Checks happen in the order listed; the first that fails gives the status. `[x]` is an optional field.

| Operation | Checks in order, then result |
| --- | --- |
| `BEGIN` | `TRANSACTION_OPEN`; `OK` |
| `INSERT_RECORD kind key payload` | `NO_TRANSACTION`; `INVALID` kind or key length; `TOO_LARGE` payload; `EXISTS id` key is live; `CAPACITY`; `OK id` |
| `UPDATE_RECORD id expected payload` | `NO_TRANSACTION`; `TOO_LARGE`; ID check; `STALE` if expected is not 0 and not the record's revision; `UNCHANGED`; `OK` |
| `DELETE_RECORD id expected` | `NO_TRANSACTION`; ID check; `STALE`; `IN_USE` if any triple mentions it in any position; `OK` |
| `UPSERT_RECORD kind key payload` | `NO_TRANSACTION`; `INVALID`; `TOO_LARGE`; key live: `WRONG_KIND` if the kind differs, `UNCHANGED id`, or `OK id 0` (updated); key not live: `CAPACITY`, or `OK id 1` (inserted) |
| `INSERT_TRIPLE s r o` | `NO_TRANSACTION`; ID checks; `WRONG_KIND`; `EXISTS`; `CAPACITY`; `OK` |
| `DELETE_TRIPLE s r o` | `NO_TRANSACTION`; ID checks; `WRONG_KIND`; `ABSENT`; `OK` |
| `GET_RECORD id` | ID check; `OK kind revision key payload` |
| `FIND_RECORD key` | `INVALID` key length; `ABSENT`; `OK id` |
| `HAS_TRIPLE s r o` | ID checks; `WRONG_KIND`; `ABSENT`; `OK born` |
| `FORWARD s r` | ID checks; `WRONG_KIND`; `OK count o1 o2 ...` in rising order |
| `REVERSE o r` | ID checks; `WRONG_KIND`; `OK count s1 s2 ...` in rising order |
| `COMMIT` | `NO_TRANSACTION`; `UNCHANGED revision`; `OK revision` |
| `ROLLBACK` | `NO_TRANSACTION`; `OK revision` |
| `CHECKPOINT` | `TRANSACTION_OPEN`; `OK revision` |
| `REOPEN` | Drops any open transaction, closes, and recovers from disk; `OK revision` |
| `STATE_DIGEST` | `OK revision digest` |
| `VERIFY` | `OK revision` after a full audit, else `CORRUPT` |
| `VERIFY_RECORD id expected` | see below |
| `VERIFY_TRIPLE s r o expected_born` | see below |
| `VERIFY_ANSWER s r c1 c2 ...` | see below |

`CAPACITY` has three limits that do not depend on storage: live records, live triples, and IDs ever issued. They are set when
the database opens. (The native engine also refuses when it runs out of the memory it was given.)

## Verification outcomes

These look at the committed state only. An ID above the committed count, or 0, is `INVALID_IDENTITY`. So is an entity used as
the relation.

- `VERIFY_RECORD id expected`: `INVALID_IDENTITY`; `VERIFIED_ABSENT` not live; `STALE_REVISION` if expected is not 0 and
  differs; `VERIFIED_MEMBER revision`.
- `VERIFY_TRIPLE s r o expected_born`: `INVALID_IDENTITY`; `VERIFIED_ABSENT` (also when a named record is not live, since
  no triple can mention it); `STALE_REVISION` if expected_born is not 0 and differs; `VERIFIED_MEMBER born`.
- `VERIFY_ANSWER s r c1 c2 ...` checks a proposed answer to `FORWARD s r`. The result is
  `COMPLETENESS members wrong repeated missing`. `members` counts distinct right candidates, `repeated` counts candidates
  seen before, `wrong` counts distinct candidates that are not in the answer, and `missing` counts right answers nobody proposed.
  COMPLETENESS is `COMPLETE` if nothing is missing, else `INCOMPLETE`. Wrong candidates do not make an answer incomplete:
  whether each candidate is right and whether the list is whole are separate questions. If s or r is invalid the
  result is `INVALID_IDENTITY`; if either is not live, `VERIFIED_ABSENT`.

The native engine has two more outcomes, which a trace on healthy data never shows: `CORRUPT_STATE` (its indexes disagree)
and `UNRESOLVED` (the revision asked about is no longer held).

## State digest

SHA-256 of these bytes. All integers are little-endian.

```text
"HOLOST01"  revision:u64  issued:u32  0:u32  records:u64  triples:u64
each live record, by ID:       id:u32 payload_len:u32 revision:u64 kind:u8 key_len:u8 0:u16 key payload
each triple, by (s, r, o):     s:u32 r:u32 o:u32 born:u64
```

`issued` here is the count saved by the last commit.

## Trace format

One operation per line: name, then fields, separated by one space. Integers are decimal. Keys and payloads are lowercase hex; an
empty payload is `-`. Lines that start with `#` and empty lines are skipped. The result is one line per operation:
line number, status, result fields.

```text
BEGIN                              1 OK
INSERT_RECORD 1 6d6172 -           2 OK 1
INSERT_RECORD 2 6b6e6f7773 00ff    3 OK 2
INSERT_TRIPLE 1 2 1                4 OK
FORWARD 1 2                        5 OK 1 1
COMMIT                             6 OK 1
```

Run a trace with `holotheca trace <folder> <trace file> [name=value ...]`. Limits: `max_records`, `max_triples`, `max_ids`.
`sync=0` skips the disk flush at each commit. `report=1` says on the error stream what recovery found when the folder was opened.
