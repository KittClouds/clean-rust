//! 200,000-identity hot-path benchmark (measures prepare, recognise, select, metadata-only
//! mutation, and a single recognition-relevant mutation at full 200k consumer scale).

use dragonfly_alex::ScopeKey;
use pharos_lexicon::{
    AcquisitionBudget, AuthorityChangeSet, AuthorityEntry, AuthorityError, AuthorityInstance,
    AuthoritySnapshot, Change, IdentityAuthority, LexicalProfile, Lifecycle, PharosLexicon,
    PreparedSource, SourceBinding,
};
use std::time::{Duration, Instant};

struct FastAuthority {
    instance: AuthorityInstance,
    revision: u64,
    governs: Vec<String>,
    entries: Vec<AuthorityEntry>,
    log: Vec<AuthorityChangeSet>,
}

impl FastAuthority {
    fn new_populated(instance: AuthorityInstance, n: u64) -> Self {
        let entries: Vec<AuthorityEntry> = (1..=n)
            .map(|i| AuthorityEntry {
                local_id: i,
                label: format!("Entity {i:06} Archive"),
                aliases: Vec::new(),
                kind: None,
                scope: ScopeKey::default(),
                lifecycle: Lifecycle::Live,
            })
            .collect();
        Self {
            instance,
            revision: 1,
            governs: Vec::new(),
            entries,
            log: Vec::new(),
        }
    }

    fn commit(&mut self, changes: Vec<Change>) {
        let from = self.revision;
        for ch in &changes {
            match ch {
                Change::Upsert(e) => self.entries.push(e.clone()),
                Change::Govern(g) => self.governs = g.clone(),
                _ => {}
            }
        }
        self.revision += 1;
        self.log.push(AuthorityChangeSet {
            authority: self.instance.id.clone(),
            from_revision: from,
            to_revision: self.revision,
            changes,
        });
    }
}

impl IdentityAuthority for FastAuthority {
    fn instance(&self) -> &AuthorityInstance {
        &self.instance
    }

    fn snapshot(&self) -> Result<AuthoritySnapshot, AuthorityError> {
        Ok(AuthoritySnapshot {
            instance: self.instance.clone(),
            revision: self.revision,
            governs: self.governs.clone(),
            entries: self.entries.clone(),
            assertions: Vec::new(),
        })
    }

    fn changes_since(&self, revision: u64) -> Result<AuthorityChangeSet, AuthorityError> {
        let mut combined = Vec::new();
        for cs in &self.log {
            if cs.from_revision >= revision {
                combined.extend(cs.changes.iter().cloned());
            }
        }
        Ok(AuthorityChangeSet {
            authority: self.instance.id.clone(),
            from_revision: revision,
            to_revision: self.revision,
            changes: combined,
        })
    }
}

fn ms(d: Duration) -> f64 {
    d.as_secs_f64() * 1000.0
}

fn stats(mut samples: Vec<f64>) -> String {
    let n = samples.len();
    samples.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    format!(
        "{{\"median_ms\": {:.4}, \"min_ms\": {:.4}, \"max_ms\": {:.4}, \"observations\": {n}}}",
        samples[n / 2],
        samples[0],
        samples[n - 1]
    )
}

fn sample<F: FnMut() -> f64>(mut f: F) -> Vec<f64> {
    for _ in 0..3 {
        f();
    }
    (0..7).map(|_| f()).collect()
}

fn text_of_kib(identities: u64) -> String {
    let mut s = String::with_capacity(1100);
    let mut i = 0u64;
    while s.len() < 1024 {
        let id = ((i * 7919) % identities.max(1)) + 1;
        s.push_str(&format!("The Entity {id:06} Archive held records. "));
        i += 1;
    }
    s
}

fn main() {
    let n = 199_999u64; // leave 1 slot under 200,000 limit for recognition-relevant mutation
    let started = Instant::now();
    let registry =
        AuthorityInstance::new("registry-a", "phoenix.registry.entity/v1").expect("instance");
    let mut owner = FastAuthority::new_populated(registry, n);

    let t = Instant::now();
    let mut lex = PharosLexicon::new(LexicalProfile::v2()).expect("profile");
    lex.register(&owner).expect("register");
    let register_ms = ms(t.elapsed());

    let t = Instant::now();
    let gen = lex.build_generation().expect("build");
    let build_ms = ms(t.elapsed());

    let text = text_of_kib(n);
    let budget = AcquisitionBudget::FROZEN;
    let scope = ScopeKey::default();

    let prep = sample(|| {
        let t = Instant::now();
        let p = PreparedSource::prepare(&text);
        std::hint::black_box(p);
        ms(t.elapsed())
    });

    let recog = sample(|| {
        let t = Instant::now();
        let ev = lex
            .recognise_in(&gen, &text, &scope, &SourceBinding::Unbound, budget)
            .expect("recognise");
        std::hint::black_box(ev);
        ms(t.elapsed())
    });

    let ev = lex
        .recognise_in(&gen, &text, &scope, &SourceBinding::Unbound, budget)
        .expect("recognise");
    let select = sample(|| {
        let t = Instant::now();
        let s = lex.select(&ev).expect("select");
        std::hint::black_box(s);
        ms(t.elapsed())
    });

    let mut toggle = false;
    let metadata = sample(|| {
        toggle = !toggle;
        let governs = if toggle {
            vec!["coordinator-b".to_owned()]
        } else {
            Vec::new()
        };
        owner.commit(vec![Change::Govern(governs)]);
        let t = Instant::now();
        lex.sync(&owner).expect("sync");
        lex.build_generation().expect("rebuild");
        ms(t.elapsed())
    });

    // Single recognition-relevant mutation (199,999 -> 200,000 keys)
    owner.commit(vec![Change::Upsert(AuthorityEntry {
        local_id: 200_000,
        label: "Entity 200000 Archive".to_owned(),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
        lifecycle: Lifecycle::Live,
    })]);
    let t = Instant::now();
    lex.sync(&owner).expect("sync");
    let gen_after = lex.build_generation().expect("rebuild");
    let rel_mut_ms = ms(t.elapsed());

    let t = Instant::now();
    lex.resynchronise(&owner).expect("resync");
    lex.build_generation().expect("rebuild after resync");
    let resync_ms = ms(t.elapsed());

    println!(
        "{{\n  \"harness\": \"ph02_200k_hot\",\n  \"identities_initial\": {n},\n  \"identities_final\": {},\n  \"aggregate_elapsed_s\": {:.3},\n  \"register_ms_single\": {register_ms:.4},\n  \"generation_build_ms_single\": {build_ms:.4},\n  \"prepare_1kib\": {},\n  \"recognise_1kib\": {},\n  \"select_1kib\": {},\n  \"metadata_only_mutation\": {},\n  \"recognition_relevant_mutation_ms_single\": {rel_mut_ms:.4},\n  \"resynchronise_ms_single\": {resync_ms:.4}\n}}",
        gen_after.surface_count(),
        started.elapsed().as_secs_f64(),
        stats(prep),
        stats(recog),
        stats(select),
        stats(metadata),
    );
}
