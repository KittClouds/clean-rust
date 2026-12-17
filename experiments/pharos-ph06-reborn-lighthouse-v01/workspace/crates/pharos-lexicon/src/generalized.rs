//! Pharos-owned generalized literal surface store and generation bundle (PH-03C).
//!
//! Resolves inherited semantic restriction S-9 without modifying protected `dragonfly-chrysalis`
//! or `dragonfly-alex` sources:
//! - Derives directly from Pharos's single authoritative mirror (no duplicate authority truth).
//! - Admits literal surfaces up to `profile.key_bytes` (256 bytes) regardless of token count.
//! - Uses qualified public `incremental_fst::IncrementalFstMap` to persist and verify the admitted
//!   surface-key population within `store_limits.max_live_keys` (200,000 keys).
//! - Compiles via qualified public `dragonfly_alex::Inventory::build` + `compile_with` (Dragonfly I R2),
//!   preserving structural automaton reuse on metadata/scope-only changes and explicitly tracking
//!   surfaces excluded from bounded phrase/anchor views (`ExcludedOverTokenBound`).

use crate::generation::put_vec;
use crate::profile::LexicalProfile;
use crate::unicode::{
    admit_generalized_surface, generate_auto_aliases_for_policy, PhraseEligibility,
};
use dragonfly_aho::Automaton;
use dragonfly_alex::{
    compile_with, Entry, Inventory, LexiconInput, Ref, Refused, ScopeKey, SurfaceRecord,
    SurfaceSource,
};
use dragonfly_chrysalis::generation::{BuildFailure, BuildLimits};
use dragonfly_chrysalis::store::{MutationReport, Outcome, StoreError, StoreLimits};
use dragonfly_chrysalis::EntryKey;
use incremental_fst::{FstConfigOptions, IncrementalFstMap};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;

#[derive(Clone, Debug)]
struct SurfaceSlot {
    surface_id: u64,
    refcount: usize,
    phrase: PhraseEligibility,
}

/// Entry-level summary of a surface excluded from bounded phrase/anchor views while still
/// admitted for exact literal recognition.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PhraseExcludedSurface {
    pub surface_id: u64,
    pub meaningful_tokens: usize,
    pub phrase_limit: usize,
}

/// Per-entry association record stored to enable O(1) incremental withdrawals/replaces without
/// re-scanning the entire mirror.
#[derive(Clone, Debug)]
struct EntrySurfaceBinding {
    scope: ScopeKey,
    /// `(pattern_bytes, source)` in deterministic deduplicated order for this entry.
    surfaces: Vec<(Vec<u8>, SurfaceSource)>,
}

/// Pharos-owned canonical admitted literal surface store backed by `incremental_fst::IncrementalFstMap`.
pub(crate) struct GeneralizedStore {
    fst: IncrementalFstMap,
    limits: StoreLimits,
    next_surface_id: u64,
    slots: BTreeMap<Vec<u8>, SurfaceSlot>,
    bindings: BTreeMap<String, EntrySurfaceBinding>,
}

impl GeneralizedStore {
    pub(crate) fn new(limits: StoreLimits) -> Result<Self, StoreError> {
        let opts = FstConfigOptions::new()
            .with_rebuild_adds_count(limits.max_live_keys.saturating_add(1).max(10_000));
        let fst =
            IncrementalFstMap::new(Some(opts)).map_err(|e| StoreError::Map(format!("{e:?}")))?;
        Ok(Self {
            fst,
            limits,
            next_surface_id: 1,
            slots: BTreeMap::new(),
            bindings: BTreeMap::new(),
        })
    }

    pub(crate) fn live_surface_count(&self) -> usize {
        self.slots.len()
    }

    pub(crate) fn fst_len(&self) -> Result<usize, StoreError> {
        self.fst
            .len()
            .map_err(|e| StoreError::Map(format!("{e:?}")))
    }

    pub(crate) fn fst_contains(&self, pattern: &[u8]) -> Result<bool, StoreError> {
        self.fst
            .get(pattern)
            .map(|v| v.is_some())
            .map_err(|e| StoreError::Map(format!("{e:?}")))
    }

    /// Plans one `LexiconInput` under `profile`: deduplicating equal normalized patterns per entry
    /// (keeping lowest `SurfaceSource` rank) and collecting explicit refusals.
    #[allow(clippy::type_complexity)]
    fn plan_input(
        input: &LexiconInput,
        profile: &LexicalProfile,
    ) -> (
        Vec<(Vec<u8>, SurfaceSource, PhraseEligibility)>,
        Vec<Refused>,
    ) {
        let mut candidates: Vec<(String, SurfaceSource)> =
            vec![(input.label.clone(), SurfaceSource::Canonical)];
        candidates.extend(
            input
                .aliases
                .iter()
                .cloned()
                .map(|a| (a, SurfaceSource::Alias)),
        );
        candidates.extend(
            generate_auto_aliases_for_policy(
                &input.label,
                input.kind,
                profile.normalization_policy,
            )
            .into_iter()
            .map(|a| (a, SurfaceSource::AutoAlias)),
        );

        let mut by_pattern: BTreeMap<Vec<u8>, (SurfaceSource, PhraseEligibility)> = BTreeMap::new();
        let mut refused = Vec::new();

        for (surface, source) in candidates {
            match admit_generalized_surface(
                &surface,
                profile.normalization_policy,
                profile.key_bytes,
                profile.phrase_token_limit,
            ) {
                Ok(adm) => {
                    by_pattern
                        .entry(adm.pattern)
                        .and_modify(|(best_src, _)| {
                            if source < *best_src {
                                *best_src = source;
                            }
                        })
                        .or_insert((source, adm.phrase));
                }
                Err(refusal) => refused.push(Refused {
                    entity_id: input.entity_id.clone(),
                    surface,
                    source,
                    refusal,
                }),
            }
        }

        let admitted = by_pattern
            .into_iter()
            .map(|(pat, (src, phrase))| (pat, src, phrase))
            .collect();
        (admitted, refused)
    }

    pub(crate) fn upsert(
        &mut self,
        input: LexiconInput,
        profile: &LexicalProfile,
    ) -> Result<MutationReport, StoreError> {
        let key = EntryKey {
            entity_id: input.entity_id.clone(),
            scope: input.scope.clone(),
        };
        if self.bindings.contains_key(&key.entity_id) {
            return self.replace(&key, input, profile);
        }

        let (planned, refused) = Self::plan_input(&input, profile);
        let new_unique = planned
            .iter()
            .filter(|(pat, _, _)| !self.slots.contains_key(pat))
            .count();
        let projected = self.slots.len().saturating_add(new_unique);
        if projected > self.limits.max_live_keys {
            return Err(StoreError::KeyLimit {
                keys: projected,
                max: self.limits.max_live_keys,
            });
        }

        let mut inserted = 0usize;
        let mut binding_surfaces = Vec::with_capacity(planned.len());
        for (pat, src, phrase) in planned {
            if let Some(slot) = self.slots.get_mut(&pat) {
                slot.refcount += 1;
            } else {
                let id = self.next_surface_id;
                self.next_surface_id += 1;
                self.fst
                    .insert(&pat, id)
                    .map_err(|e| StoreError::Map(format!("{e:?}")))?;
                self.slots.insert(
                    pat.clone(),
                    SurfaceSlot {
                        surface_id: id,
                        refcount: 1,
                        phrase,
                    },
                );
                inserted += 1;
            }
            binding_surfaces.push((pat, src));
        }

        self.bindings.insert(
            input.entity_id,
            EntrySurfaceBinding {
                scope: input.scope,
                surfaces: binding_surfaces,
            },
        );
        Ok(MutationReport {
            outcome: Outcome::Applied,
            revision: 0,
            inserted,
            removed: 0,
            refused,
            deferred_rebuild: None,
        })
    }

    pub(crate) fn replace(
        &mut self,
        old_key: &EntryKey,
        input: LexiconInput,
        profile: &LexicalProfile,
    ) -> Result<MutationReport, StoreError> {
        let Some(prev) = self.bindings.get(&old_key.entity_id) else {
            return Err(StoreError::Map(format!(
                "unknown entry {:?}",
                old_key.entity_id
            )));
        };
        if prev.scope != old_key.scope {
            return Err(StoreError::Map(format!(
                "scope mismatch for {:?}",
                old_key.entity_id
            )));
        }

        let (planned, refused) = Self::plan_input(&input, profile);
        let new_set: BTreeSet<&[u8]> = planned.iter().map(|(p, _, _)| p.as_slice()).collect();
        let old_set: BTreeSet<&[u8]> = prev.surfaces.iter().map(|(p, _)| p.as_slice()).collect();

        let additions = new_set
            .iter()
            .filter(|&&p| !old_set.contains(p) && !self.slots.contains_key(p))
            .count();
        let removals = old_set
            .iter()
            .filter(|&&p| {
                !new_set.contains(p) && self.slots.get(p).is_some_and(|s| s.refcount <= 1)
            })
            .count();
        let projected = self.slots.len() + additions - removals;
        if projected > self.limits.max_live_keys {
            return Err(StoreError::KeyLimit {
                keys: projected,
                max: self.limits.max_live_keys,
            });
        }

        let prev_owned = self
            .bindings
            .remove(&old_key.entity_id)
            .expect("checked present");
        let mut removed = 0usize;
        for (pat, _) in prev_owned.surfaces {
            if let Some(slot) = self.slots.get_mut(&pat) {
                slot.refcount -= 1;
                if slot.refcount == 0 {
                    self.slots.remove(&pat);
                    self.fst
                        .remove(&pat)
                        .map_err(|e| StoreError::Map(format!("{e:?}")))?;
                    removed += 1;
                }
            }
        }

        let mut inserted = 0usize;
        let mut binding_surfaces = Vec::with_capacity(planned.len());
        for (pat, src, phrase) in planned {
            if let Some(slot) = self.slots.get_mut(&pat) {
                slot.refcount += 1;
            } else {
                let id = self.next_surface_id;
                self.next_surface_id += 1;
                self.fst
                    .insert(&pat, id)
                    .map_err(|e| StoreError::Map(format!("{e:?}")))?;
                self.slots.insert(
                    pat.clone(),
                    SurfaceSlot {
                        surface_id: id,
                        refcount: 1,
                        phrase,
                    },
                );
                inserted += 1;
            }
            binding_surfaces.push((pat, src));
        }

        self.bindings.insert(
            input.entity_id,
            EntrySurfaceBinding {
                scope: input.scope,
                surfaces: binding_surfaces,
            },
        );
        Ok(MutationReport {
            outcome: Outcome::Applied,
            revision: 0,
            inserted,
            removed,
            refused,
            deferred_rebuild: None,
        })
    }

    pub(crate) fn remove(&mut self, key: &EntryKey) -> Result<MutationReport, StoreError> {
        let Some(prev) = self.bindings.get(&key.entity_id) else {
            return Err(StoreError::Map(format!(
                "unknown entry {:?}",
                key.entity_id
            )));
        };
        if prev.scope != key.scope {
            return Err(StoreError::Map(format!(
                "scope mismatch for {:?}",
                key.entity_id
            )));
        }
        let prev_owned = self.bindings.remove(&key.entity_id).expect("checked");
        let mut removed = 0usize;
        for (pat, _) in prev_owned.surfaces {
            if let Some(slot) = self.slots.get_mut(&pat) {
                slot.refcount -= 1;
                if slot.refcount == 0 {
                    self.slots.remove(&pat);
                    self.fst
                        .remove(&pat)
                        .map_err(|e| StoreError::Map(format!("{e:?}")))?;
                    removed += 1;
                }
            }
        }
        Ok(MutationReport {
            outcome: Outcome::Applied,
            revision: 0,
            inserted: 0,
            removed,
            refused: Vec::new(),
            deferred_rebuild: None,
        })
    }

    /// Single-pass bulk load enforcing `limits.max_live_keys` atomically via pre-scan before
    /// touching `self.fst` or `self.slots`.
    pub(crate) fn bulk_upsert(
        &mut self,
        inputs: Vec<LexiconInput>,
        profile: &LexicalProfile,
    ) -> Result<MutationReport, StoreError> {
        let mut planned_all = Vec::with_capacity(inputs.len());
        let mut all_refused = Vec::new();
        let mut pending_new_keys: BTreeSet<Vec<u8>> = BTreeSet::new();

        for input in inputs {
            let (planned, refused) = Self::plan_input(&input, profile);
            all_refused.extend(refused);
            for (pat, _, _) in &planned {
                if !self.slots.contains_key(pat) {
                    pending_new_keys.insert(pat.clone());
                }
            }
            planned_all.push((input.entity_id, input.scope, planned));
        }

        let projected = self.slots.len().saturating_add(pending_new_keys.len());
        if projected > self.limits.max_live_keys {
            return Err(StoreError::KeyLimit {
                keys: projected,
                max: self.limits.max_live_keys,
            });
        }

        let mut bulk_pairs: Vec<(Vec<u8>, u64)> = Vec::with_capacity(pending_new_keys.len());
        let mut inserted = 0usize;
        let mut removed = 0usize;

        for (entity_id, scope, planned) in planned_all {
            if let Some(prev) = self.bindings.remove(&entity_id) {
                for (pat, _) in prev.surfaces {
                    if let Some(slot) = self.slots.get_mut(&pat) {
                        slot.refcount -= 1;
                        if slot.refcount == 0 {
                            self.slots.remove(&pat);
                            self.fst
                                .remove(&pat)
                                .map_err(|e| StoreError::Map(format!("{e:?}")))?;
                            removed += 1;
                        }
                    }
                }
            }
            let mut binding_surfaces = Vec::with_capacity(planned.len());
            for (pat, src, phrase) in planned {
                if let Some(slot) = self.slots.get_mut(&pat) {
                    slot.refcount += 1;
                } else {
                    let id = self.next_surface_id;
                    self.next_surface_id += 1;
                    self.slots.insert(
                        pat.clone(),
                        SurfaceSlot {
                            surface_id: id,
                            refcount: 1,
                            phrase,
                        },
                    );
                    bulk_pairs.push((pat.clone(), id));
                    inserted += 1;
                }
                binding_surfaces.push((pat, src));
            }
            self.bindings.insert(
                entity_id,
                EntrySurfaceBinding {
                    scope,
                    surfaces: binding_surfaces,
                },
            );
        }

        if !bulk_pairs.is_empty() {
            self.fst
                .bulk_insert(bulk_pairs.iter().map(|(k, v)| (k.as_slice(), *v)))
                .map_err(|e| StoreError::Map(format!("{e:?}")))?;
            let _ = self
                .fst
                .force_rebuild()
                .map_err(|e| StoreError::Map(format!("{e:?}")))?;
        }

        Ok(MutationReport {
            outcome: Outcome::Applied,
            revision: 0,
            inserted,
            removed,
            refused: all_refused,
            deferred_rebuild: None,
        })
    }

    /// Builds a `GeneralizedBundle` directly from `self.slots` and `self.bindings`, reusing
    /// `previous.automaton` when `inventory_digest`, `profile`, and `kernel_limits` agree.
    pub(crate) fn build_bundle(
        &self,
        profile: &LexicalProfile,
        limits: BuildLimits,
        previous: Option<&GeneralizedBundle>,
    ) -> Result<GeneralizedBundle, BuildFailure> {
        if self.slots.len() > limits.max_surfaces {
            return Err(BuildFailure::ResourceRefused {
                surfaces: self.slots.len(),
                max: limits.max_surfaces,
            });
        }

        // Accumulate references per pattern in deterministic entity_id order (`BTreeMap`).
        let mut refs_by_pattern: BTreeMap<&[u8], Vec<Ref>> = BTreeMap::new();
        for (entity_id, binding) in &self.bindings {
            for (pat, source) in &binding.surfaces {
                refs_by_pattern
                    .entry(pat.as_slice())
                    .or_default()
                    .push(Ref {
                        entity_id: entity_id.clone(),
                        scope: binding.scope.clone(),
                        source: *source,
                    });
            }
        }

        let mut records = Vec::with_capacity(self.slots.len());
        let mut phrase_excluded = Vec::new();
        for (pat, slot) in &self.slots {
            let mut refs = refs_by_pattern.remove(pat.as_slice()).unwrap_or_default();
            refs.sort();
            let phrase_key = match &slot.phrase {
                PhraseEligibility::Admitted { phrase_key } => phrase_key.clone(),
                PhraseEligibility::ExcludedOverTokenBound { tokens, limit } => {
                    phrase_excluded.push(PhraseExcludedSurface {
                        surface_id: slot.surface_id,
                        meaningful_tokens: *tokens,
                        phrase_limit: *limit,
                    });
                    String::new()
                }
            };
            records.push(SurfaceRecord {
                surface_id: slot.surface_id,
                pattern: pat.clone(),
                phrase_key,
                refs,
            });
        }

        let inventory = Inventory::build(&records).map_err(BuildFailure::Inventory)?;
        let inventory_digest = compute_generalized_inventory_digest(&inventory);
        let (automaton, automaton_reused) = match previous {
            Some(prior)
                if prior.inventory_digest == inventory_digest
                    && prior.profile == profile.normalization
                    && prior.kernel_limits == limits.kernel =>
            {
                (Arc::clone(&prior.automaton), true)
            }
            _ => (
                Arc::new(compile_with(&inventory, limits.kernel).map_err(BuildFailure::Kernel)?),
                false,
            ),
        };
        let bundle_digest = compute_generalized_bundle_digest(
            &inventory,
            &inventory_digest,
            &profile.normalization,
            limits.kernel,
            &phrase_excluded,
        );

        Ok(GeneralizedBundle {
            profile: profile.normalization.clone(),
            kernel_limits: limits.kernel,
            surface_count: inventory.surfaces.len(),
            inventory_digest,
            bundle_digest,
            automaton_reused,
            automaton,
            inventory: Arc::new(inventory),
            phrase_excluded: Arc::new(phrase_excluded),
        })
    }
}

/// Compiled literal recognition bundle for `AdmissionPolicy::Generalized` (`v3`).
pub struct GeneralizedBundle {
    pub(crate) profile: String,
    pub(crate) kernel_limits: dragonfly_aho::Limits,
    pub(crate) surface_count: usize,
    pub(crate) inventory_digest: [u8; 32],
    pub(crate) bundle_digest: [u8; 32],
    pub(crate) automaton_reused: bool,
    pub(crate) automaton: Arc<Automaton>,
    pub(crate) inventory: Arc<Inventory>,
    pub(crate) phrase_excluded: Arc<Vec<PhraseExcludedSurface>>,
}

impl GeneralizedBundle {
    pub fn automaton(&self) -> &Arc<Automaton> {
        &self.automaton
    }

    pub fn inventory(&self) -> &Arc<Inventory> {
        &self.inventory
    }

    pub fn automaton_reused(&self) -> bool {
        self.automaton_reused
    }

    pub fn inventory_digest(&self) -> [u8; 32] {
        self.inventory_digest
    }

    pub fn bundle_digest(&self) -> [u8; 32] {
        self.bundle_digest
    }

    pub fn phrase_excluded(&self) -> &[PhraseExcludedSurface] {
        &self.phrase_excluded
    }
}

pub(crate) fn compute_generalized_inventory_digest(inventory: &Inventory) -> [u8; 32] {
    let mut buf = Vec::with_capacity(64 + inventory.surfaces.len() * 32);
    buf.extend_from_slice(b"pharos.generalized-inventory/v3\0");
    buf.extend_from_slice(&(inventory.surfaces.len() as u64).to_le_bytes());
    for s in &inventory.surfaces {
        buf.extend_from_slice(&s.surface_id.to_le_bytes());
        put_vec(&mut buf, &s.pattern);
    }
    *blake3::hash(&buf).as_bytes()
}

pub(crate) fn compute_generalized_bundle_digest(
    inventory: &Inventory,
    inventory_digest: &[u8; 32],
    profile: &str,
    limits: dragonfly_aho::Limits,
    phrase_excluded: &[PhraseExcludedSurface],
) -> [u8; 32] {
    let mut buf = Vec::with_capacity(256 + inventory.surfaces.len() * 24);
    buf.extend_from_slice(b"pharos.generalized-bundle/v3\0");
    buf.extend_from_slice(inventory_digest);
    put_vec(&mut buf, profile.as_bytes());
    buf.extend_from_slice(&(limits.max_pattern_bytes as u64).to_le_bytes());
    buf.extend_from_slice(&(limits.max_patterns as u64).to_le_bytes());
    buf.extend_from_slice(&(limits.max_total_pattern_bytes as u64).to_le_bytes());
    buf.extend_from_slice(&(limits.max_states as u64).to_le_bytes());
    buf.extend_from_slice(&(inventory.buckets.len() as u64).to_le_bytes());
    for b in &inventory.buckets {
        put_vec(&mut buf, b.phrase_key.as_bytes());
        buf.extend_from_slice(&(b.entries.len() as u64).to_le_bytes());
        for e in &b.entries {
            put_vec(&mut buf, e.entity_id.as_bytes());
        }
    }
    buf.extend_from_slice(&(phrase_excluded.len() as u64).to_le_bytes());
    for ex in phrase_excluded {
        buf.extend_from_slice(&ex.surface_id.to_le_bytes());
        buf.extend_from_slice(&(ex.meaningful_tokens as u64).to_le_bytes());
    }
    *blake3::hash(&buf).as_bytes()
}

/// Derives `Entry` list of pattern bytes for verification.
pub(crate) fn collect_expected_patterns(
    inputs: &[LexiconInput],
    profile: &LexicalProfile,
) -> BTreeSet<Vec<u8>> {
    let mut patterns = BTreeSet::new();
    for input in inputs {
        let _ = Entry::clone;
        if let Ok(adm) = admit_generalized_surface(
            &input.label,
            profile.normalization_policy,
            profile.key_bytes,
            profile.phrase_token_limit,
        ) {
            patterns.insert(adm.pattern);
        }
        for alias in &input.aliases {
            if let Ok(adm) = admit_generalized_surface(
                alias,
                profile.normalization_policy,
                profile.key_bytes,
                profile.phrase_token_limit,
            ) {
                patterns.insert(adm.pattern);
            }
        }
        for auto in
            generate_auto_aliases_for_policy(&input.label, input.kind, profile.normalization_policy)
        {
            if let Ok(adm) = admit_generalized_surface(
                &auto,
                profile.normalization_policy,
                profile.key_bytes,
                profile.phrase_token_limit,
            ) {
                patterns.insert(adm.pattern);
            }
        }
    }
    patterns
}
