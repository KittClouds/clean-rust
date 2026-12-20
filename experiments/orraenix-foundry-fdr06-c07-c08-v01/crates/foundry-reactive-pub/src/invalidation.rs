use std::collections::{BTreeMap, BTreeSet, HashMap};

use foundry_resolution::{CodeNodeKind, ResolvedFileUnit, scope::EdgeCertainty};
use serde::{Deserialize, Serialize};

use crate::fingerprints::{FileChangeTier, FileFingerprintBundle};

pub type FileKey = (String, String); // (worktree_id, normalized_file_path)

/// Positive & negative reverse-dependency indexes enabling safe, sound partition reuse (Camp 08-B).
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct DependencyIndex {
    /// Positive dependency: file_key of target symbol -> dependent file_keys holding resolved edges into it
    pub reverse_file_dependents: HashMap<FileKey, BTreeSet<FileKey>>,
    /// Symbol short/qualified names referenced -> files whose resolution depends on namespace population of that name:
    /// covers ALL of:
    /// 1) Negative unresolved dependencies (`UnresolvedRef` waiting for a new def with name X)
    /// 2) Unique resolved dependencies (adding a competing X or trait impl downgrades uniqueness to `Candidate`)
    /// 3) Existing `Candidate` edges on X (deleting a competing X upgrades remaining `Candidate` to `StructurallyResolved`)
    pub negative_and_name_watchers: HashMap<String, BTreeSet<FileKey>>,
    /// Trait names referenced or implemented -> dependent files (`trait_impl_methods`)
    pub trait_watchers: HashMap<String, BTreeSet<FileKey>>,
    /// Module path imports (`crate::foo` / `foo.bar`) -> dependent files importing from that module
    pub module_import_watchers: HashMap<String, BTreeSet<FileKey>>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct InvalidationReport {
    pub directly_changed_files: Vec<FileKey>,
    pub affected_files: BTreeSet<FileKey>,
    pub positive_dep_propagations: usize,
    pub negative_dep_propagations: usize,
    pub whitespace_witness_only_files: usize,
    pub signature_or_export_invalidations: usize,
    pub environment_invalidations: usize,
}

impl DependencyIndex {
    /// Builds dependency index from per-file resolved units + edge resolution reasons.
    pub fn record_unit_watches(&mut self, unit: &ResolvedFileUnit, resolved_targets: &[(FileKey, String, EdgeCertainty)]) {
        let caller_key: FileKey = (unit.worktree_id.0.clone(), unit.file_path.clone());

        for (target_fk, target_name, cert) in resolved_targets {
            if *target_fk != caller_key && !target_fk.1.starts_with('<') {
                self.reverse_file_dependents
                    .entry(target_fk.clone())
                    .or_default()
                    .insert(caller_key.clone());
            }
            // Watch short name + qualified tail for ALL `Unresolved`, `Candidate`, and non-same-file resolved lookups
            // so adding or deleting a competing definition anywhere invalidates affected dependents!
            let short = target_name.rsplit("::").next().unwrap_or(target_name).rsplit('.').next().unwrap_or(target_name);
            if matches!(
                cert,
                EdgeCertainty::Unresolved | EdgeCertainty::Candidate | EdgeCertainty::StructurallyResolved
            ) {
                self.negative_and_name_watchers
                    .entry(short.to_owned())
                    .or_default()
                    .insert(caller_key.clone());
                if short != target_name {
                    self.negative_and_name_watchers
                        .entry(target_name.clone())
                        .or_default()
                        .insert(caller_key.clone());
                }
            }
        }

        // Also register module & import path watches + trait watches from AST refs
        for imp_path in unit.imports.values() {
            self.module_import_watchers
                .entry(imp_path.clone())
                .or_default()
                .insert(caller_key.clone());
            if let Some((mod_prefix, _)) = imp_path.rsplit_once("::") {
                self.module_import_watchers
                    .entry(mod_prefix.to_owned())
                    .or_default()
                    .insert(caller_key.clone());
            }
        }
        for n in &unit.nodes {
            if n.kind == CodeNodeKind::Impl
                && let Some(tr) = &n.implemented_trait
            {
                let tr_short = tr.split('<').next().unwrap_or(tr).trim().to_owned();
                self.trait_watchers
                    .entry(tr_short)
                    .or_default()
                    .insert(caller_key.clone());
            }
        }
        for rf in &unit.refs {
            self.negative_and_name_watchers
                .entry(rf.target_name.clone())
                .or_default()
                .insert(caller_key.clone());
        }
        for cue in &unit.cross_lang_cues {
            if let Some(sub) = &cue.subcommand {
                self.negative_and_name_watchers
                    .entry(sub.clone())
                    .or_default()
                    .insert(caller_key.clone());
            }
        }
    }

    /// Computes exact sound invalidation closure across all 16 Camp 08-B mutation classes.
    pub fn compute_invalidation_closure(
        &self,
        changed: &[(FileKey, Option<&ResolvedFileUnit>, Option<&ResolvedFileUnit>)],
        old_fps: &BTreeMap<FileKey, FileFingerprintBundle>,
        new_fps: &BTreeMap<FileKey, FileFingerprintBundle>,
    ) -> InvalidationReport {
        let mut rep = InvalidationReport::default();

        for (fk, old_u_opt, new_u_opt) in changed {
            rep.directly_changed_files.push(fk.clone());
            rep.affected_files.insert(fk.clone());

            let tier = match (old_fps.get(fk), new_fps.get(fk)) {
                (Some(ofp), Some(nfp)) => ofp.classify_change(nfp),
                _ => FileChangeTier::EnvironmentChanged, // addition or deletion
            };

            match tier {
                FileChangeTier::NoOp => continue,
                FileChangeTier::WhitespaceOrOffsetOnly => {
                    // Witness byte offsets shifted ONLY in this file; zero downstream invalidation!
                    rep.whitespace_witness_only_files += 1;
                    continue;
                }
                FileChangeTier::BodyLocalOnly => {
                    // Body calls changed locally cleanly inside `fk` without touching exports/sigs/traits;
                    // no downstream caller's resolution changes!
                    continue;
                }
                FileChangeTier::EnvironmentChanged => {
                    rep.environment_invalidations += 1;
                }
                FileChangeTier::InternalSignatureOrImport | FileChangeTier::ExportedSurfaceChanged => {
                    rep.signature_or_export_invalidations += 1;
                }
            }

            // 1 & 2. Exact symbol multiset symmetric difference (`old_syms Δ new_syms`)
            // Only symbols/traits/modules added, removed, deleted, or whose signature changed invalidate watchers!
            let sym_bag = |u: &ResolvedFileUnit| -> BTreeMap<(u16, String, String, Option<String>, String), usize> {
                let mut m = BTreeMap::new();
                for n in &u.nodes {
                    if n.kind != CodeNodeKind::File {
                        let k = (
                            n.kind as u16,
                            n.name.clone(),
                            n.qualified_name.clone(),
                            n.implemented_trait.clone(),
                            n.signature.clone(),
                        );
                        *m.entry(k).or_insert(0) += 1;
                    }
                }
                m
            };

            let old_bag = old_u_opt.map(sym_bag).unwrap_or_default();
            let new_bag = new_u_opt.map(sym_bag).unwrap_or_default();
            let mut any_removed_or_changed = old_u_opt.is_some() && new_u_opt.is_none();
            let mut touched_names: BTreeSet<String> = BTreeSet::new();
            let mut touched_traits: BTreeSet<String> = BTreeSet::new();
            let mut touched_mods: BTreeSet<String> = BTreeSet::new();

            for (k, &old_c) in &old_bag {
                if new_bag.get(k).copied().unwrap_or(0) != old_c {
                    any_removed_or_changed = true;
                    touched_names.insert(k.1.clone());
                    touched_names.insert(k.2.clone());
                    if let Some(tr) = &k.3 {
                        touched_traits.insert(tr.split('<').next().unwrap_or(tr).trim().to_owned());
                    }
                }
            }
            for (k, &new_c) in &new_bag {
                if old_bag.get(k).copied().unwrap_or(0) != new_c {
                    touched_names.insert(k.1.clone());
                    touched_names.insert(k.2.clone());
                    if let Some(tr) = &k.3 {
                        touched_traits.insert(tr.split('<').next().unwrap_or(tr).trim().to_owned());
                    }
                }
            }
            if let (Some(ou), Some(nu)) = (old_u_opt, new_u_opt) {
                if ou.module_path != nu.module_path {
                    any_removed_or_changed = true;
                    touched_mods.insert(ou.module_path.clone());
                    touched_mods.insert(nu.module_path.clone());
                }
            } else if let Some(u) = old_u_opt.or(*new_u_opt) {
                touched_mods.insert(u.module_path.clone());
            }

            if any_removed_or_changed
                && let Some(deps) = self.reverse_file_dependents.get(fk)
            {
                for dfk in deps {
                    if rep.affected_files.insert(dfk.clone()) {
                        rep.positive_dep_propagations += 1;
                    }
                }
            }

            for nm in touched_names {
                if let Some(watchers) = self.negative_and_name_watchers.get(&nm) {
                    for wfk in watchers {
                        if rep.affected_files.insert(wfk.clone()) {
                            rep.negative_dep_propagations += 1;
                        }
                    }
                }
            }
            for tr in touched_traits {
                if let Some(watchers) = self.trait_watchers.get(&tr) {
                    for wfk in watchers {
                        if rep.affected_files.insert(wfk.clone()) {
                            rep.negative_dep_propagations += 1;
                        }
                    }
                }
            }
            for mp in touched_mods {
                if let Some(watchers) = self.module_import_watchers.get(&mp) {
                    for wfk in watchers {
                        if rep.affected_files.insert(wfk.clone()) {
                            rep.negative_dep_propagations += 1;
                        }
                    }
                }
            }
        }

        rep
    }
}
