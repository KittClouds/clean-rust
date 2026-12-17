# Alex in R05: how a name becomes a speaker, and where it stops

Status: read-only write-up, untracked, not committed. Companion to [AUDIT.md](AUDIT.md), which covers the cast-to-TTS hops. This file goes deeper into Alex, the registry lexicon, and the speaker attribution built on it.

## 0. Summary

- **Alex** (`crates/phoenix-alex`) is the registry lexicon. It binds text only to entities the registry already holds. A surface that two entities claim at the same authority is reported as `Ambiguous`, never guessed.
- **Attribution** (`crates/phoenix-attribution`, rules v1) decides which character speaks each quote, from the narration next to it. It emits `Direct`, `ActionBeat` or `CarryForward`. Anything else goes to the narrator.
- The result is stored as `SpeakerEvidence` in the entity generation, then read back through `AppearanceIndex` as `AppearanceKind::Dialogue`.
- **The Reader uses it only through a voice ledger.** `entity_dialogue.rs` returns nothing for a character with no ledger voice. In the live R05 workspace `entity-media-v1.json` is absent, so every Alex speaker row is built and then dropped before the cast overlay. The Alex output never reaches TTS.
- The highest-risk code points are not the ones the frozen fixture guards. The speech-verb list can make a non-speech verb a `Direct` tag (§8, R2). Honorific labels lose their short forms (R4). Both were reproduced in a scratch copy (§11). The block rule is paragraph-wide, not per-quote as the module doc says (R3).

## 1. Scope and basis

| Item | Value |
|---|---|
| Source read | `C:\code land\phoenix-library-shell-integrated-20261203`, HEAD `5d16cb29` (clean) |
| Live data read | `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\` (read only) |
| Built or run | Nothing in the R05 tree. The tests in §11 ran in a scratch copy. Behaviour claims come from reading the code unless §11 says a probe reproduced them. |
| Line numbers | As read on 2026-12-06 from the source tree above. |
| Clean-rust | `C:\code land\clean-rust\phoenix-native\` is a different snapshot and does not contain this code. |

## 2. What "Alex" means here

Alex is the lexicon crate, named for the library of Alexandria. The repo memory from 2026-09-28 describes it as slice 1 of a five-slice plan (`memory/autocast-speaker-plan.md`). That memory is 69 days old, so I checked each claim against the source below.

| Crate | Role | Entry file |
|---|---|---|
| `phoenix-alex` | Surfaces (label, alias, derived short form) to entity ids, with `Unique` / `Ambiguous` | `crates/phoenix-alex/src/lib.rs` |
| `phoenix-attribution` | Quote to speaker, rules v1 (`ATTRIBUTION_VERSION = 1`) | `crates/phoenix-attribution/src/lib.rs` |
| `phoenix-graph-generation-v2` | Speaker evidence layout, rank, `effective_speakers` | `crates/phoenix-graph-generation-v2/src/speaker.rs` |
| `phoenix-entity-producer` | Stores speaker rows in the entity generation | `crates/phoenix-entity-producer/src/build.rs` |
| `phoenix-app-core` | Scene authority, `AppearanceIndex` | `crates/phoenix-app-core/src/scene_authority_v2.rs`, `appearances.rs` |
| Shell Reader | Ledger voice gate and cast overlay | `apps/phoenix-shell-proof/src/shell/reader/{entity_dialogue,entity_cast}.rs` |

The shell does not import `phoenix-alex` directly. Alex reaches the Reader only through app-core.

## 3. Commits in R05

Each of these is an ancestor of `5d16cb29`, so R05 contains them:

| Commit | Subject | What it added |
|---|---|---|
| `787d5a7c` | Resurrect Alex: registry lexicon with aliases and entity merge | `phoenix-alex` crate |
| `4d685e95` | Speaker attribution over Alex identities | `phoenix-attribution` v1 |
| `be3c2d1f` | Attribution: evidence ranges and a frozen labelled fixture | Evidence ranges; fixture with `MAX_FALSE_BINDINGS = 1` |
| `a300191e` | Speaker evidence in the graph: quote spans bound to their speakers | `EvidenceRole::Speaker` rows |
| `8a7b8792` | Registry merges reach the graph: one identity from mention to speaker | Merge handling in the producer |
| `d939c0f3` | Bind current Phoenix scenes to committed source authority | Revision and hash gate |

Slice 4 of the memory plan is only partly present. These parts are in the code:

- Entity-keyed cast members (`entity_cast.rs:152-154`).
- The revision gate on appearances (`appearances.rs:23-33`).
- The narrator fallback for partly covered segments (`entity_cast.rs:163-185`).

The quote-boundary planner split is not there. AUDIT.md records that `planner/segments.rs` has no quote split (AUDIT §1, R05 source).

## 4. The chain, hop by hop

| # | Hop | Where |
|---|---|---|
| 1 | Registry entities become a lexicon | `scene_authority_v2.rs:273-286` `registry_lexicon` |
| 2 | Document text becomes utterances, then speaker inputs | `scene_authority_v2.rs:319-339` `speaker_evidence` calls `attribute(text, lexicon)` |
| 3 | Speaker inputs reach the entity producer | `scene_authority_v2.rs:127-136` (`speaker_evidence: &speakers`) |
| 4 | Producer keeps only canonical, known speakers and stores rows | `build.rs:750-817` `append_speaker_evidence` |
| 5 | Entity generation file name carries the attribution and name versions | `scene_authority_v2.rs:341-356` `entity_file_name` |
| 6 | Appearance build gates on the active lease, revision and hash | `appearances.rs:22-41` `AppearanceKey::from_snapshot` |
| 7 | Speaker rows are re-resolved through merges, withdrawn rows kept | `appearances.rs:303-321` |
| 8 | One effective speaker per quote | `speaker.rs:144-166` `effective_speakers`, used at `appearances.rs:322-331` |
| 9 | Dialogue appearances go to the Reader, only for characters with a ledger voice | `entity_dialogue.rs:3-40` `linked_dialogue` |
| 10 | Overlay turns lines into cast members and assignments | `worker.rs:313-318` calls `entity_cast.rs:46-143` `overlay` |
| 11 | Turn assignments into the TTS job | AUDIT.md hops 14 to 25 |

Hop 8 also feeds the contextual selection through `scene_authority_v2.rs:530-536`, which builds `SpeakerTurn` values.

## 5. Code chunks

### 5.1 The lexicon: explicit surfaces outrank derived ones, and ambiguity is kept

```rust
// crates/phoenix-alex/src/lib.rs:133-147 and 148-187 (abridged)
let proper = proper_name(entry.kind);
let explicit = std::iter::once((entry.label.as_str(), SurfaceSource::Label)).chain(
    entry.aliases.iter().map(|a| (a.as_str(), SurfaceSource::Alias)),
);
let mut surfaces = explicit
    .map(|(text, source)| (normalize(text), source, starts_upper(text)))
    .collect::<Vec<_>>();
surfaces.extend(
    derived_aliases(&normalize(&entry.label), entry.kind)
        .into_iter()
        .map(|s| (s, SurfaceSource::Derived, true)),
);
for (surface, source, capitalized) in surfaces {
    // ...token and length checks...
    let needs_capital = proper && capitalized;
    let slot = table.entry(surface).or_insert((source, Vec::new(), needs_capital));
    if source < slot.0 {                       // a stronger source replaces the slot
        *slot = (source, Vec::new(), needs_capital);
    }
    if source == slot.0 {
        slot.1.push(entry.id);
        slot.2 &= needs_capital;
    }
}
// ...
let resolution = if ids.len() == 1 {
    Resolution::Unique(ids[0])
} else {
    Resolution::Ambiguous(ids.into_boxed_slice())
};
```

Why it matters: a label or alias from one entity replaces a derived short form from another. Two entities with the same explicit surface stay `Ambiguous` and bind nothing.

### 5.2 Scanning: whole words only, leftmost-longest, proper names need a capital

```rust
// crates/phoenix-alex/src/lib.rs:237-268 (abridged)
pub fn scan(&self, text: &str) -> Vec<Hit> {
    let (canon, offsets) = canonicalize(text);
    let bytes = canon.as_bytes();
    for m in matcher.find_iter(&canon) {          // MatchKind::LeftmostLongest
        let (start, end) = (m.start(), m.end());
        if !left_boundary(bytes, start) || !right_boundary(bytes, end) { continue; }
        let surface = &self.surfaces[m.pattern().as_usize()];
        // ...source offsets...
        if surface.needs_capital
            && !text[source_start as usize..].chars().next().is_some_and(char::is_uppercase)
        {
            continue;                              // "dad" in prose does not bind "Dad"
        }
        hits.push(Hit { start: source_start, end: source_end,
                        resolution: surface.resolution.clone(), source: surface.source });
    }
    hits
}
```

### 5.3 Boundaries: a possessive or a sentence dot ends a word, a hyphen does not

```rust
// crates/phoenix-alex/src/lib.rs:291-309 (abridged)
fn right_boundary(bytes: &[u8], end: usize) -> bool {
    match bytes.get(end) {
        None | Some(b' ') => true,
        Some(b'.') => matches!(bytes.get(end + 1), None | Some(b' ')),
        Some(b'\'') => match bytes.get(end + 1) {
            None | Some(b' ') => true,
            Some(b's') => matches!(bytes.get(end + 2), None | Some(b' ') | Some(b'.')),
            _ => false,
        },
        _ => false,
    }
}
```

### 5.4 Derived short forms: only for names with at least two identity tokens

```rust
// crates/phoenix-alex/src/lib.rs:318-333 (abridged)
fn derived_aliases(normalized_label: &str, kind: EntityKind) -> Vec<String> {
    let tokens = identity_tokens(normalized_label);
    if tokens.len() <= 1 {
        return Vec::new();                         // no short form for a one-token name
    }
    let first = tokens[0];
    let last = tokens[tokens.len() - 1];
    let mut aliases = Vec::new();
    match kind {
        EntityKind::Character | EntityKind::Npc => {
            if last.len() >= 3 { aliases.push(last.to_owned()); }
            if tokens.len() >= 3 { aliases.push(format!("{first} {last}")); }
            if first.len() >= 3 { aliases.push(first.to_owned()); }
        }
        // ...faction, location...
        _ => {}
    }
```

`identity_tokens` drops honorifics and articles (`normalize.rs:7-13, 72-78`). See R4 for what that does to "Dr. Mercer".

### 5.5 Normalisation: curly quotes act as word separators, and source offsets survive

```rust
// crates/phoenix-alex/src/normalize.rs:19-58 (abridged)
fn fold(ch: char) -> char {
    match ch {
        '\u{2019}' | '\u{2018}' => '\'',           // curly apostrophes fold to '
        '\u{2013}' | '\u{2014}' => '-',
        _ => ch.to_ascii_lowercase(),
    }
}
fn kept(ch: char) -> bool {
    ch.is_alphanumeric() || is_joiner(ch)        // “ ” are neither: they become spaces
}
pub fn canonicalize(text: &str) -> (String, Vec<u32>) {
    // each canonical byte keeps the source byte it came from
    // ...
}
```

The unit test `normalize.rs:86-88` checks that `“Hi,” said Ryan’s  friend.` canonicalises to `hi said ryan's friend.`. So `“Ryan` is found after its opening mark.

### 5.6 Quote spans: curly pairs by direction, straight quotes toggle

```rust
// crates/phoenix-attribution/src/quotes.rs:16-50 (abridged)
pub fn quote_spans(paragraph: &str) -> Vec<QuoteSpan> {
    // ...
    for (at, ch) in paragraph[..content_end].char_indices() {
        match (ch, open) {
            (OPEN, Some(start)) => {               // a new open while one is open: end the old one
                spans.push(QuoteSpan { start, end: at, closed: false });
                open = Some(at);
            }
            (OPEN, None) | ('"', None) => open = Some(at),
            (CLOSE, Some(start)) | ('"', Some(start)) => {
                spans.push(QuoteSpan { start, end: at + ch.len_utf8(), closed: true });
                open = None;
            }
            _ => {}
        }
    }
    // ...an open quote at paragraph end is kept as unclosed...
    spans.retain(|s| s.end > s.start + 1);
    spans
}
```

Single quotes (`‘ ’`) are not quote marks here. R9 covers that.

### 5.7 The paragraph: one speaker per quote, and one block switch for the whole paragraph

```rust
// crates/phoenix-attribution/src/lib.rs:297-307 (abridged)
// A tag for a speaker we cannot name ("he said", "Psyshock ranted")
// means someone else may own this paragraph: only direct tags bind.
if own.iter().any(|(_, blocked, _)| *blocked) {
    for (attribution, _, evidence) in &mut own {
        if matches!(attribution, Attribution::ActionBeat(_)) {
            *attribution = Attribution::Unresolved;
            *evidence = None;
        }
    }
    return own.into_iter().map(|(a, _, e)| (a, e)).collect();   // no carry-forward either
}
```

The module doc (`lib.rs:17-18`) says a blocked tag blocks "every weaker inference for that quote". The code blocks it for the whole paragraph. See R3.

### 5.8 Carry-forward: only when the paragraph has exactly one speaker and the narration between names nobody else

```rust
// crates/phoenix-attribution/src/lib.rs:318-337 (abridged)
let [speaker] = speakers[..] else { return out; };   // exactly one speaker in the paragraph
for i in 0..n {
    if out[i].0 != Attribution::Unresolved || own[i].1 { continue; }
    let nearest = (0..n)
        .filter(|&j| own[j].0.speaker() == Some(speaker))
        .min_by_key(|&j| j.abs_diff(i));
    let Some(j) = nearest else { continue };
    let (lo, hi) = (i.min(j), i.max(j));
    let clean = (lo + 1..=hi).all(|k| {
        let (from, to) = gap(k);
        self.only_speaker_named(from, to, speaker)
    });
    if clean {
        out[i] = (Attribution::CarryForward(speaker), own[j].2);
    }
}
```

### 5.9 Reading one narration sentence: tags, speech verbs and beats

```rust
// crates/phoenix-attribution/src/lib.rs:388-420 (abridged): tags
for (i, word) in words.iter().enumerate() {
    if !attached || !SPEECH_VERBS.contains(&word.lower.as_str()) { continue; }
    let before = i.checked_sub(1).and_then(|j| {
        self.speaker_ending_at(&speaker_hits, &words, j).or_else(|| {
            // Allow one adverb between subject and verb ("Ryan quickly said").
            // ...
        })
    });
    let inverted = after_quote && i == 0;           // "“…,” said Ryan" only
    let found = before.or_else(|| {
        words.get(i + 1).filter(|_| inverted)
            .and_then(|w| self.speaker_starting_at(&speaker_hits, w.start))
    });
    match found {
        Some(Some(id)) => direct.push((id, (start, end))),
        Some(None) => *blocked = true,              // named but ambiguous
        None => *blocked = true,                    // "he said": nothing nameable
    }
}
```

```rust
// crates/phoenix-attribution/src/lib.rs:440-458 (abridged): beats
if let Some(first) = words.first().filter(|_| beat_allowed) {
    if speaker_hits.len() == 1 {
        if let Some(Some(id)) = self.speaker_starting_at(&speaker_hits, first.start) {
            let reacting = after_quote && words.iter()
                .skip_while(|w| self.base + w.start < subject_end)
                .take(3)
                .any(|w| COGNITION_VERBS.contains(&w.lower.as_str()));
            if !reacting && !possessive_after(self.text, subject_end - self.base) {
                beats.push((id, (start, end)));
            }
        }
    }
}
```

The cognition guard (`COGNITION_VERBS`, `lib.rs:532-562`) applies to beats only. It does not apply to direct tags. R2 depends on this.

### 5.10 Who counts as a speaker, and the description guard

```rust
// crates/phoenix-attribution/src/lib.rs:176-181 and 480-494 (abridged)
fn is_speaker_kind(kind: EntityKind) -> bool {
    matches!(kind, EntityKind::Character | EntityKind::Npc | EntityKind::Creature)
}
fn unique_speaker(&self, hit: &Hit) -> Option<u64> {
    let before = self.text[..hit.start as usize - self.base].trim_end();
    let described = before.ends_with(char::is_alphanumeric)
        && before.rsplit(|c: char| !c.is_alphanumeric()).next()
            .is_some_and(|w| DETERMINERS.contains(&w.to_lowercase().as_str()));
    if described { return None; }                  // "the Genius said" is not "Genius"
    hit.resolution.unique()
        .filter(|id| self.lexicon.kind(*id).is_some_and(is_speaker_kind))
}
```

### 5.11 Deciding one quote from its evidence

```rust
// crates/phoenix-attribution/src/lib.rs:520-527 (abridged)
let (attribution, evidence) = match (direct.as_slice(), beats.as_slice()) {
    ([id], _) => (Attribution::Direct(*id), range(&self.direct, *id)),
    ([_, _, ..], _) => (Attribution::Ambiguous(direct.into_boxed_slice()), None),
    ([], _) if self.blocked => (Attribution::Unresolved, None),
    ([], [id]) => (Attribution::ActionBeat(*id), range(&self.beats, *id)),
    ([], [_, _, ..]) => (Attribution::Ambiguous(beats.into_boxed_slice()), None),
    ([], []) => (Attribution::Unresolved, None),
};
```

A single direct tag wins even when the same quote also has a block flag. That is the first match arm.

### 5.12 Storage: speaker evidence is an ordinary evidence row

```rust
// crates/phoenix-graph-generation-v2/src/speaker.rs:20-32, 59-60, 120-130 (abridged)
// SpeakerSource: Attribution = 1, User = 2, Learned = 3
// SpeakerClass:  Direct = 1, ActionBeat = 2, CarryForward = 3, Assigned = 4
const CLASS_SHIFT: u16 = 8;
const SOURCE_SHIFT: u16 = 12;

pub fn rank(&self) -> Option<u8> {
    match (self.source, self.class) {
        (SpeakerSource::User, _) => Some(0),
        (SpeakerSource::Attribution, SpeakerClass::Direct) => Some(1),
        (SpeakerSource::Attribution, SpeakerClass::ActionBeat) => Some(2),
        (SpeakerSource::Attribution, SpeakerClass::CarryForward) => Some(3),
        (SpeakerSource::Attribution, SpeakerClass::Assigned) | (SpeakerSource::Learned, _) => None,
    }
}
```

The row keeps the cue (the narration that decided it) in `mention_id` as `start << 32 | end`, and the attribution version in `reserved`. Other consumers, such as source scope and Reader Glow, read it as an ordinary `EvidenceRecord`.

### 5.13 Resolution: best rank wins, a tie between speakers leaves the quote to the narrator

```rust
// crates/phoenix-graph-generation-v2/src/speaker.rs:144-166 (abridged)
pub fn effective_speakers(evidence: &[EvidenceRecord]) -> Vec<EffectiveSpeaker> {
    let mut rows = evidence.iter()
        .filter_map(SpeakerEvidence::from_record)
        .filter_map(|e| e.rank().map(|rank| (e.quote, rank, e)))
        .collect::<Vec<_>>();
    rows.sort_unstable_by_key(|(quote, rank, e)| (*quote, *rank, e.entity_id, e.id));
    let mut out = Vec::new();
    for group in rows.chunk_by(|a, b| a.0 == b.0) {
        let best = group[0].1;
        let winners = group.iter().take_while(|(_, rank, _)| *rank == best);
        let mut entities = winners.clone().map(|(_, _, e)| e.entity_id);
        let first = entities.next();
        if let Some(entity_id) = first.filter(|id| entities.all(|other| other == *id)) {
            out.push(EffectiveSpeaker { quote: group[0].0, entity_id, evidence_id: group[0].2.id });
        }
    }
    out
}
```

### 5.14 Producer: unknown speakers are dropped, each quote goes in its smallest chunk

```rust
// crates/phoenix-entity-producer/src/build.rs:760-800 (abridged)
for speaker in input.speaker_evidence {
    let (start, end) = speaker.quote;
    validate_range(input.text, start, end)?;
    if !quotes.insert(speaker.quote) {
        return Err(EntityProducerError::IdentityCollision);   // one row per quote span
    }
    let entity_id = canonical_id(decisions, speaker.entity_id);
    if !canonical_ids.contains(&entity_id) {
        continue;                                             // unknown speaker: dropped, not an error
    }
    let chunk_id = source.chunks().iter().enumerate()
        .filter(|(_, chunk)| chunk.start <= start && end <= chunk.end)
        .min_by_key(|(ordinal, chunk)| (chunk.end - chunk.start, *ordinal))
        // ...fallback: the chunk where the quote starts...
        .map(|(_, chunk)| chunk.id)
        .ok_or(EntityProducerError::MissingStructuralBinding)?;
    let id = stable_id(b"speaker-evidence", &content_hash,
        &[entity_id.0, u64::from(start), u64::from(end), u64::from(speaker.attribution_version)]);
    // ...evidence.push(SpeakerEvidence { ... source: SpeakerSource::Attribution ... }.to_record())
}
```

### 5.15 Scene build: the lexicon comes from the registry, and a bad registry fails the build

```rust
// crates/phoenix-app-core/src/scene_authority_v2.rs:96-98 (abridged)
let lexicon = registry_lexicon(registry)?;            // a lexicon error returns from produce()
let speakers = speaker_evidence(&lexicon, &lease.content);
let registry_names = registry_name_mentions(&lexicon, &lease.content);
```

```rust
// crates/phoenix-app-core/src/scene_authority_v2.rs:273-286 (abridged)
fn registry_lexicon(registry: &EntityRegistry) -> Result<phoenix_alex::Lexicon, KernelError> {
    let entries = registry.entities().iter()
        .map(|entity| phoenix_alex::Entry {
            id: entity.id, label: entity.label.clone(),
            aliases: entity.aliases.clone(), kind: entity.kind,
        })
        .collect::<Vec<_>>();
    phoenix_alex::Lexicon::build(&entries)
        .map_err(|error| KernelError::EntityHighlightIndex(error.to_string()))   // R6: wrong variant name
}
```

```rust
// crates/phoenix-app-core/src/scene_authority_v2.rs:319-339 (abridged)
fn speaker_evidence(lexicon: &phoenix_alex::Lexicon, text: &str) -> Vec<SpeakerEvidenceInput> {
    attribute(text, lexicon).into_iter().filter_map(|utterance| {
        let (class, id) = match utterance.attribution {
            Attribution::Direct(id) => (SpeakerClass::Direct, id),
            Attribution::ActionBeat(id) => (SpeakerClass::ActionBeat, id),
            Attribution::CarryForward(id) => (SpeakerClass::CarryForward, id),
            Attribution::Ambiguous(_) | Attribution::Unresolved => return None,
        };
        Some(SpeakerEvidenceInput {
            entity_id: EntityId(id), quote: (utterance.start, utterance.end),
            cue: utterance.evidence, class, attribution_version: ATTRIBUTION_VERSION,
        })
    }).collect()
}
```

Mention rows use only `Label` and `Alias` surfaces (`scene_authority_v2.rs:300-305`). Speaker rows use any unique surface, derived ones included. R8.

### 5.16 Appearances: the gate, then the speaker rows

```rust
// crates/phoenix-app-core/src/appearances.rs:23-33 (abridged)
pub fn from_snapshot(snapshot: &KernelSnapshot, lease: &DocumentLease) -> Option<Self> {
    if snapshot.active_document_lease.as_ref()?.token() != lease.token() { return None; }
    let header = snapshot.graph_generation_v2.as_ref()?.header();
    if header.native_document_id != lease.entry_id.0
        || header.document_revision != lease.revision.0
        || header.content_hash != lease.content_hash.0
    {
        return None;                               // stale scene: no appearances at all
    }
    // ...
}
```

```rust
// crates/phoenix-app-core/src/appearances.rs:303-331 (abridged)
for row in evidence {
    let Some(mut speaker) = SpeakerEvidence::from_record(row) else { continue; };
    if !valid_range(source, speaker.quote.0, speaker.quote.1) { continue; }
    if let Some(entity) = resolve(speaker.entity_id) {
        speaker.entity_id = entity;                // merges applied here too
    } else {
        deleted.insert(speaker.id);                // withdrawn: kept so it cannot promote a weaker cue
    }
    classes.insert(speaker.id, speaker.class);
    speakers.push(speaker.to_record());
}
for winner in effective_speakers(&speakers) {
    if labels.contains_key(&winner.entity_id) && !deleted.contains(&winner.evidence_id) {
        rows.push(Appearance {
            entity: winner.entity_id, start: winner.quote.0, end: winner.quote.1,
            kind: AppearanceKind::Dialogue(classes[&winner.evidence_id]),
        });
    }
}
```

`labels` holds only `Character`, `Npc` and `Creature` entities (`appearances.rs:167-175`).

### 5.17 Reader: the ledger gate, the only place Alex output could become a voice

```rust
// apps/phoenix-shell-proof/src/shell/reader/entity_dialogue.rs:11-37 (abridged)
let Some(book) = snapshot.workspace.story_book_for(lease.entry_id) else { return Vec::new(); };
let Ok(media) = EntityMedia::load(workspace) else { return Vec::new(); };
let voices = media.voices_for_book(book, registry);
if voices.is_empty() {
    return Vec::new();                             // no ledger voice: Alex output is dropped here
}
let Some(index) = AppearanceIndex::build(snapshot, lease) else { return Vec::new(); };
let mut dialogue = Vec::new();
for character in index.characters.iter() {
    if let Some(&voice) = voices.get(&character.id) {
        dialogue.extend(character.dialogue().iter().map(|span| LinkedDialogue {
            range: ByteRange { start: span.start, end: span.end },
            entity: character.id,
            voice,
        }));
    }
}
```

### 5.18 Reader overlay: one line per segment, and an inferred member keyed by entity

```rust
// apps/phoenix-shell-proof/src/shell/reader/entity_cast.rs:163-185 (abridged)
fn eligible<'a>(lines: &'a [LinkedDialogue], segment: ByteRange, source: &str)
    -> Option<&'a LinkedDialogue>
{
    let mut overlaps = lines.iter()
        .take_while(|line| line.range.start < segment.end)
        .filter(|line| line.range.overlaps(segment));
    let line = overlaps.next()?;
    if overlaps.next().is_some() { return None; }   // two lines in one segment: narrator
    // only quote marks, Markdown and whitespace may surround the speech
    let padded = |start, end| start >= end || source.get(start as usize..end as usize)
        .is_some_and(|s| s.chars().all(|c| c.is_whitespace() || "\"'“”‘’*_~`".contains(c)));
    (padded(segment.start, line.range.start) && padded(line.range.end, segment.end)).then_some(line)
}
```

```rust
// apps/phoenix-shell-proof/src/shell/reader/entity_cast.rs:152-154 (abridged)
fn entity_key(entity: u64) -> [u8; 32] {
    blake3::derive_key("phoenix.reader.entity-character/v1", &entity.to_le_bytes())
}
// voices.rs:336 (manual casts, keyed by name)
let character = *blake3::hash(name.trim().to_lowercase().as_bytes()).as_bytes();
```

## 6. What binds and what does not

| Situation (in the narration next to a quote) | Result | Code |
|---|---|---|
| "Ryan said," with Ryan a unique Character | `Direct(Ryan)` | `lib.rs:388-420` |
| "“…,” said Ryan" (verb opens the clause after the quote) | `Direct(Ryan)` | `lib.rs:405` |
| "Ryan leaned in." before a quote, nothing else named | `ActionBeat(Ryan)` | `lib.rs:440-458` |
| After a quote, a beat counts only as the whole narration between two quotes | `ActionBeat` only then | `lib.rs:447-455, 292` |
| After a quote, "Ryan heard…" (cognition in the next three words) | No beat | `lib.rs:447-452` |
| "he said", or a tag whose name Alex does not know | Blocks beats and carry-forward in the **whole paragraph** | `lib.rs:297-307` |
| "the Genius said" (determiner before the name) | Blocked, not a speaker | `lib.rs:480-490` |
| Two different tagged speakers on one quote | `Ambiguous`, no evidence row | `lib.rs:522` |
| Location, Faction or Network named as speaker | Never a speaker | `lib.rs:176-181` |
| Alias "Mara" on A and derived "Mara" from B | A wins silently; B's surface is gone | `lib.rs:157-167` |
| Two entities sharing one alias, same authority | `Ambiguous`, binds nothing | `lib.rs:172-179` |
| Quote with no evidence, one speaker in the paragraph, clean narration between | `CarryForward` | `lib.rs:321-337` |
| Quote left open at paragraph end, next paragraph starts with a quote | `CarryForward` | `lib.rs:214-220` |
| Speaker row for a withdrawn entity | Kept in resolution, never shown | `appearances.rs:313-318` |

## 7. Live state in R05 (read only)

Data root: `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\`.

Doc 7 entity generations under `graph-authority-v2\generations\`:

| File | Note |
|---|---|
| `0000000000000007-r1-rr2-g2-3b481353738b15c8-a1-n2-entity-v2.pgg2` | Current naming (`-a1` attribution v1, `-n2` name version). This is the file the r05 code writes and looks up. |
| `0000000000000007-r1-rr2-g2-3b481353738b15c8-a1-n2-c3-semantic-v3.pgg2` | Current semantic generation. |
| `0000000000000007-r1-rr2-g2-3b481353738b15c8-entity-v2.pgg2` | Older naming with no `-a` or `-n` segment. The r05 code does not look this up. |
| `0000000000000007-r1-rr2-g2-3b481353738b15c8-semantic-v3.pgg2` | Same, older naming. |

What this shows: an attribution pass (`-a1`) ran on doc 7 at document revision 1, registry revision 2, content hash `3b481353738b15c8`. What it does not show: whether that hash is the document's current content, or how many speaker rows the file holds. I did not decode the file, and I did not check that `rr2` is still the current registry revision.

The ledger is absent. `entity-media-v1.json` is not in the workspace root. `entity_media.rs:142-163` treats a missing file as an empty ledger (AUDIT.md). `linked_dialogue` then returns no lines (`entity_dialogue.rs:18-21`). So for this workspace every `Dialogue` appearance from Alex is produced and then dropped before the overlay.

Consequence: the cast overlay in R05 gets no Alex lines. The book voice narrates all of doc 7, including the quotes Alex would have bound.

## 8. Risks, ranked

Each risk comes from reading the code. None of them was run. Each one ends with what would settle it.

**R1. The Alex output dead-ends at the Reader in the live R05 workspace.** High for the stated goal. Confirmed in the live data (§7). Settled once the ledger exists, or by an AUDIT.md copy-workspace check.

**R2. Non-speech verbs can bind as direct tags.** High. Candidate false binding, not proven.
- `SPEECH_VERBS` (`lib.rs:63-158`) includes verbs that are not speech: `began` (110), `continued` (93-94), `added` (91), `called` (86), `breathed` (132), `wondered` (133), `noted` (134), `observed` (135).
- A named subject before one of them is a direct tag, with no check of context (`lib.rs:388-420`). The cognition guard (`COGNITION_VERBS`) protects beats only.
- Constructed example, traced through `collect()`: `“Stop.” Kai began to run.` The sentence after the quote is attached and after-quote. "Kai" is a unique speaker ending right before "began". Result: `Direct(Kai)` for "Stop.", which outranks every other class (rank 1).
- The frozen fixture (`tests/fixtures/attribution-v1.json`) has seven uses of these verbs: `called` 3, `breathed` 1, `continued` 1, `noted` 1, `observed` 1. It has none of `began`, `added` or `wondered`. Its labelled budget is `MAX_FALSE_BINDINGS = 1` (`tests/fixture.rs:11`). So the guard does not cover this pattern.
- Reproduced on 2026-12-06 in a scratch copy (§11): `Kai began` and `Kai added` after a quote both bind `Direct(Kai)`. Still open: how often this happens on real prose.

**R3. The block rule is paragraph-wide in the code and per-quote in the doc.** Medium.
- Module doc (`lib.rs:17-18`): a blocked tag blocks "every weaker inference for that quote".
- Code (`lib.rs:297-307`): one blocked quote turns every action beat in the paragraph to `Unresolved`, and returns before carry-forward runs.
- Direction: it errs toward the narrator, so it is safe but silent. It cuts coverage with no record. Whether the fixture scores coverage is not checked here; `MAX_FALSE_BINDINGS` only bounds false bindings.
- Settled by: changing the doc or the code, then re-scoring the fixture.

**R4. Honorific labels lose their short forms.** Medium, a coverage gap.
- `identity_tokens` drops `dr`, `mr`, `mrs`, `sir`, `lord`, `lady`, `king`, `queen`, `prof` (`normalize.rs:7-13, 72-78`).
- `derived_aliases` returns nothing when a label has one identity token (`lib.rs:319-322`).
- So "Dr. Mercer" gets only its full surface. A later "Mercer said" does not bind. The same applies to "King Aldric".
- The unit test (`normalize.rs:99`) covers `identity_tokens` only, not the derived aliases.
- Reproduced on 2026-12-06 in a scratch copy (§11): `Dr. Mercer` gets no bare-surname surface, while `Ryan Quicksave` does. Still open: other honorifics such as `King` and `Lord`, and how often live labels use them.

**R5. Manual cast and Alex cast use different keys for the same person.** Medium, for when the ledger exists.
- Manual members are keyed by `blake3(lowercase name)` (`voices.rs:336`). Inferred members are keyed by `blake3(entity id)` (`entity_cast.rs:152-154`).
- Manual assignments win only on ranges they cover (`entity_cast.rs:91-93`). Elsewhere, an Alex line for the same character uses its ledger voice, not the manual choice.
- Result: a user who picks a voice for "Mara" by name can still hear a different voice for Mara's quotes.
- Settled by: a copy-workspace run with one manual cast member and a ledger entry for the same character.

**R6. A bad registry entry fails the whole scene build.** Medium, unverified downstream.
- `Lexicon::build` returns an error for: entry id `0`; empty label; label over 512 bytes; more than 64 aliases; a duplicate id; more than 100,000 entries (`lib.rs:19-22, 104-126`).
- `registry_lexicon(registry)?` at `scene_authority_v2.rs:96` returns from `produce()`. Its caller's handling is not traced.
- The error text uses `KernelError::EntityHighlightIndex` (`scene_authority_v2.rs:285`), which is the wrong variant for this failure. That makes it harder to diagnose.
- Settled by: tracing `produce()`'s caller, or adding a 65th alias to a copy of the registry.

**R7. An explicit surface silently shadows another entity's derived short form.** Low to medium, by design.
- Build rule `lib.rs:157-167`: a label or alias beats a derived surface. The derived surface of the other entity disappears with no record.
- Module doc (`lib.rs:7-8`) states this on purpose. The effect is that a wrong user alias reroutes speech without any sign.
- Settled by: a copy with an alias that collides with another entity's first name.

**R8. Speaker rows use derived names; mention rows do not.** Low.
- Attribution accepts any unique hit, derived included (`lib.rs:480-494`).
- Mention rows keep only `Label` and `Alias` surfaces (`scene_authority_v2.rs:300-305`).
- So a speech tag on a derived first name makes a `Dialogue` appearance with no mention row. The appearance code keeps dialogue spans separately, so this may be harmless. Not verified.
- Settled by: checking that `collect_appearances` never needs a mention row for a dialogue span.

**R9. Single quotes are invisible.** Low, a coverage gap.
- Only `“ ”` and `"` are quote marks (`quotes.rs:13-14, 32-33`). `‘ ’` speech is never attributed.
- The memory notes the corpora use curly double quotes. Whether any corpus uses single-quoted speech is not checked.

**R10. Silent fallbacks in the overlay.** Low to medium.
- A speaker whose voice uses the other GPU engine is skipped (`entity_cast.rs:72-76, 105-113`).
- Members stop at 256 (`entity_cast.rs:120-122`).
- An overlay error logs a warning and falls back to the manual cast (`worker.rs:314-317`). The tracing subscriber writes to stdout (AUDIT.md), which the app does not show.
- Result: the user is not told when Alex lines were dropped.

## 9. Unverified, and what would settle each

| # | Item | What would settle it |
|---|---|---|
| U1 | How many speaker rows the live `a1-n2` entity file holds | Decode the file (the `speaker_report` example in `phoenix-graph-generation-v2` does this; it needs a build, which I did not run) |
| U2 | Whether `rr2` is still the live registry revision | Read the live registry file's revision |
| U3 | Whether R2 false bindings happen on real prose | Constructed case reproduced (§11). A count on the r05 corpus is still open |
| U4 | Whether R4 happens on real labels | `Dr. Mercer` reproduced (§11). Grep the live registry for honorific labels |
| U5 | How `produce()` failures are handled by its caller (R6) | Trace the caller |
| U6 | Whether every registry edit bumps the registry revision (the file name depends on it) | Trace the registry writer |
| U7 | Test results | Done on 2026-12-06 (§11): all pass, including the probes |

Test counts, from the 2026-12-06 run (§11): `phoenix-alex` has 10 unit tests, 8 in `src/tests.rs` and 2 in `normalize.rs`. `phoenix-attribution` has 11 unit tests in `src/tests.rs`, plus the fixture test. The counts of 12 and 15 that I gave earlier were wrong.

## 10. Method

- Found the subject: `grep -i alex` over `apps` (no hits) and `crates` (18 files, mostly `phoenix-alex`, `phoenix-attribution`, `scene_authority_v2`).
- Ancestry: `git merge-base --is-ancestor` for each commit in §3.
- Read the source for every chunk in §5 at HEAD `5d16cb29`.
- Live: file listing under `graph-authority-v2\generations` and a check for `entity-media-v1.json`. The fixture was read with `grep` for speech-verb uses. No live file was changed.
- Not done: no build or test in the R05 source tree (both ran in a scratch copy, §11), no decode of binary generation files, no changes to any tracked file, no commits, no Library or Custody calls.

## 11. Test run, 2026-12-06

Scope: the two risk probes (R2, R4) and the existing suites. The tests ran in a scratch copy. The R05 tree was not touched.

Setup:
- `git archive HEAD` from the R05 repo (read only) for `crates/phoenix-alex`, `crates/phoenix-attribution`, `crates/phoenix-scene-contract`, `crates/phoenix-scene-archive`, `crates/phoenix-scene-product-index`, `Cargo.toml` and `Cargo.lock`.
- The scratch root manifest lists only those five members. It keeps R05's `[workspace.package]` and `[workspace.dependencies]`.
- The `phoenix-workspace` dev-dependency is removed from the two crates. Only the examples use it, and `--lib --tests` does not build examples. This is the one deviation from R05.
- Command: `cargo test -p phoenix-alex -p phoenix-attribution --lib --tests --no-fail-fast`, with `CARGO_TARGET_DIR` in the scratchpad. Toolchain: cargo and rustc 1.96.0.
- The probes were appended to the scratch copies of `src/tests.rs` only.
- Full log: `C:\Users\shuga\AppData\Local\Temp\claude\s\322968885530\scratchpad\alex-test.log`. The scratchpad may be cleared.

Results:

| Suite | Result |
|---|---|
| `phoenix-alex` unit tests | 12 passed (10 original, 2 probes) |
| `phoenix-attribution` unit tests | 15 passed (11 original, 4 probes) |
| `phoenix-attribution` fixture (`tests/fixture.rs`) | 1 passed |

Probes:

| Risk | Input | Expected | Result |
|---|---|---|---|
| R2 | `“Stop.” Kai began to run.` | `Direct(Kai)` | pass |
| R2 | `“Stop.” Kai added a log to the fire.` | `Direct(Kai)` | pass |
| R2 control | `“Stop.” Kai shouted.` | `Direct(Kai)` | pass |
| R2 control | `“Stop.” Kai turned away.` | `Unresolved` | pass |
| R2 control | `“Stop.” He began to run.` | `Unresolved` | pass |
| R4 | label `Dr. Mercer`, text `Dr. Mercer said.` | full label, id 1 | pass |
| R4 | label `Dr. Mercer`, text `“Hi,” Mercer said.` | no hit | pass |
| R4 control | label `Ryan Quicksave`, text `“Hi,” Ryan said.` | `Ryan`, id 1 | pass |

Both risks reproduce as traced. The R2 controls isolate the cause to the verb: with the same sentence shape, `shouted` binds and `turned` does not. This confirms the constructed cases only. The rate on real prose (U3) and the other honorifics such as `King` and `Lord` are still open.

Frozen fixture (`tests/fixtures/attribution-v1.json`, 200 quotes), as printed by the run:
- Bound 112 (56.0%), precision 99.1%, false bindings 1. This matches the 2026-09-28 figures in the repo memory.
- The one false binding is q030, an `action_beat` bound to "Ryan". Its gold label is "unknown". The memory records this as the kept radio-broadcast case.
- Stratum `ambiguous_identity`: 15 quotes, 3 bound, 1 false binding.
- The fixture has seven uses of the R2 verbs: `called` 3, `breathed` 1, `continued` 1, `noted` 1, `observed` 1. It has no `began`, `added` or `wondered`.
