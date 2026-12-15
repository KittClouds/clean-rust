//! `forge <command> <experiments-dir> <out-dir> <population,...> [repeats]`
//!
//! `forge transfer <experiments-dir> <out-dir> <set,...> [repeats]`, where a set is `name=tasks.jsonl`
//! `compositions=<seed>` or `familiar=<seed>`; `check-tasks` only loads the sets.

use std::fs;
use std::io::Write;
use std::path::Path;

use grimoire_forge::{accept, aligned, arms, controls, cross, develop, discrepancy, forensics, grow, knowledge, living, recruit, study, territories, transfer};
use grimoire_forge::populations::population;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    assert!(args.len() >= 4, "forge <command> <experiments-dir> <out-dir> <population,...> [repeats]");
    let root = Path::new(&args[1]);
    let out = Path::new(&args[2]);
    fs::create_dir_all(out).expect("out dir");
    if args[0] == "discrepancy" {
        let tasks = match args[3].strip_prefix("familiar:") {
            Some(seed) => transfer::familiar(seed.parse().expect("seed")),
            None => transfer::load_file(&args[3]),
        };
        let (_, libraries, _) = controls::libraries();
        let library = &libraries.iter().find(|l| l.name == "H109").expect("H109").library;
        for (name, rows) in [
            ("interval.jsonl", discrepancy::interval_against_reference(&tasks)),
            ("wrong-selections.jsonl", discrepancy::wrong_selections(&tasks, library)),
        ] {
            let mut f = fs::File::create(out.join(name)).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    // `forge acquire <root> <out> <history,...>`: every rung V acquisition arm on those histories.
    if args[0] == "acquire" {
        let histories: Vec<_> = args[3].split(',').map(transfer::load_file).collect();
        let (_, notes) = develop::libraries(&histories, true);
        let mut f = fs::File::create(out.join("acquire.jsonl")).expect("create");
        notes.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        return;
    }
    // `forge invocation <root> <out>`: per-definition cost of the lazy cost-one step on the recorded library.
    if args[0] == "invocation-variants" {
        grimoire_forge::invocation::variants(&args[1], &args[2]);
        return;
    }
    // `forge invocation-fresh <root> <out> <name=path|compositions=seed|familiar=seed,...>`
    if args[0] == "invocation-fresh" {
        grimoire_forge::invocation::variants_on(&args[1], &args[2], &args[3]);
        return;
    }
    if args[0] == "invocation" {
        grimoire_forge::invocation::run(&args[1], &args[2]);
        return;
    }
    // `forge grow <root> <out> <history,...> <name=tasks|compositions=seed,...> <curves|episodes|taught,...>`
    if args[0] == "grow" {
        let histories: Vec<_> = args[3].split(',').map(transfer::load_file).collect();
        let sets: Vec<(&str, Vec<transfer::Loaded>)> = args[4]
            .split(',')
            .map(|s| {
                let (name, source) = s.split_once('=').expect("name=source");
                let tasks = match name {
                    "compositions" => transfer::compositions(source.parse().expect("seed"), 16),
                    _ => transfer::load_file(source),
                };
                (name, tasks)
            })
            .collect();
        let stream = grow::Stream::new(sets);
        eprintln!("stream {}", stream.sizes());
        for what in args[5].split(',') {
            let rows = match what {
                "curves" => grow::curves(&histories, &stream, &[6, 12, 24, 48, 96, 192]),
                "episodes" => grow::episodes(&histories, &stream),
                "taught" => grow::taught(&histories, &stream),
                other => panic!("unknown study {other}"),
            };
            let mut f = fs::File::create(out.join(format!("{what}.jsonl"))).expect("create");
            writeln!(f, "{}", serde_json::json!({"stream": stream.sizes()})).expect("write");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    if args[0] == "cross-probe" {
        return cross_probe(&args[3]);
    }
    if args[0] == "retention" {
        return retention(args[3].parse().expect("copies"));
    }
    if ["transfer", "check-tasks", "living-transfer", "confirm", "cross", "curves", "cross-post", "cross-repair", "knowledge", "sweep", "aligned", "bodies", "measure", "recruit", "accept", "identify", "developed"].contains(&args[0].as_str()) {
        return transfer_command(&args, out);
    }
    let config = root.join("grimoire-gr04r-invocation-rescue-v01/config/exposed-populations.json");
    let exposed: serde_json::Value = serde_json::from_str(&fs::read_to_string(config).expect("config")).expect("json");
    let repeats: usize = args.get(4).map_or(5, |s| s.parse().expect("repeats"));
    // Optional sixth argument: the arms to run, for single-arm memory measurements.
    let chosen: Vec<&str> = args.get(5).map_or_else(|| arms::ARMS.to_vec(), |s| s.split(',').collect());
    let mut rows = Vec::new();
    if args[0] == "family-synthetic" {
        rows = territories::family_synthetic();
    }
    for name in args[3].split(',').filter(|_| args[0] != "family-synthetic") {
        let mut p = population(name, &exposed);
        match args[0].as_str() {
            "decompose" => rows.extend(forensics::decompose(&p, repeats)),
            "support" => rows.extend(forensics::support_stats(&p, 2_000_000)),
            "lost" => rows.push(forensics::lost_case(&p, "template-or-literal-08")),
            "arms" => rows.extend(arms::run_population(&p, &chosen, repeats)),
            "acquisition" => rows.push(territories::acquisition(&p, repeats)),
            "family" => rows.extend(territories::family(&p)),
            "obstructions" => rows.extend(territories::obstructions(&p)),
            "placebo" => rows.extend(territories::placebo_control(name, &exposed, repeats)),
            "semantic" => rows.extend(territories::semantic(&p)),
            "queries" => rows.extend(territories::queries(name, &exposed)),
            "living" => rows.extend(territories::incremental(&mut p)),
            other => panic!("unknown command {other}"),
        }
        eprintln!("{} {name} done", args[0]);
    }
    let mut f = fs::File::create(out.join(format!("{}.jsonl", args[0]))).expect("create");
    for r in rows {
        writeln!(f, "{r}").expect("write");
    }
}

fn transfer_command(args: &[String], out: &Path) {
    let repeats: usize = args.get(4).map_or(3, |s| s.parse().expect("repeats"));
    let sets: Vec<(String, Vec<transfer::Loaded>)> = args[3]
        .split(',')
        .filter(|spec| *spec != "none")
        .map(|spec| {
            let (name, source) = spec.split_once('=').expect("name=source");
            let tasks = if let Some(exposed) = source.strip_prefix("exposed:") {
                // Already examined tasks, for checking the runner only.
                population(exposed, &serde_json::Value::Null)
                    .tasks
                    .into_iter()
                    .step_by(9)
                    .map(|task| transfer::Loaded { task, stratum: "exposed".into(), family: exposed.into() })
                    .collect()
            } else if name == "familiar" {
                transfer::familiar(source.parse().expect("seed"))
            } else if name == "compositions" {
                transfer::compositions(source.parse().expect("seed"), 16)
            } else {
                transfer::load_file(source)
            };
            (name.to_string(), tasks)
        })
        .collect();
    for (name, tasks) in &sets {
        let mut strata = std::collections::BTreeMap::new();
        tasks.iter().for_each(|t| *strata.entry(t.stratum.clone()).or_insert(0) += 1);
        eprintln!("{name}: {} tasks {strata:?}", tasks.len());
    }
    if args[0] == "check-tasks" {
        return;
    }
    // `forge bodies <root> <out> none 1 <history,...> <libraries.jsonl> <stream,...> <familiar> <compositions>`
    if args[0] == "bodies" {
        let histories: Vec<_> = args[5].split(',').map(transfer::load_file).collect();
        let stream: Vec<&str> = args[7].split(',').collect();
        let seed = |i: usize| args[i].parse().expect("seed");
        let notes = recruit::bodies(&histories, &args[6], &stream, seed(8), seed(9));
        let mut f = fs::File::create(out.join("libraries.jsonl")).expect("create");
        notes.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        return;
    }
    // `forge measure <root> <out> <set,...> <repeats> <history,...> <libraries.jsonl> <rule,...> <source,...>`
    if args[0] == "measure" {
        let histories: Vec<_> = args[5].split(',').map(transfer::load_file).collect();
        let rules: Vec<&str> = args[7].split(',').collect();
        let sources: Vec<&str> = args[8].split(',').collect();
        let (libraries, _) = aligned::reload(&histories, &args[6], &rules, &sources);
        for (name, tasks) in &sets {
            let rows = recruit::measure(name, tasks, &libraries, repeats);
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    // `forge recruit <root> <out> <set,...> <repeats> <history,...> <libraries.jsonl> <arm-list>`
    if args[0] == "recruit" {
        let histories: Vec<_> = args[5].split(',').map(transfer::load_file).collect();
        let arms = recruit::arms(&fs::read_to_string(&args[7]).expect("arm list"), histories.len());
        // Every body an arm names, loaded from the recorded identifiers.
        let mut rules: Vec<&str> = arms
            .iter()
            .flat_map(|a| a.trim_end_matches('*').split_once(':').map_or(a.trim_end_matches('*'), |x| x.1).split(','))
            .map(|body| body.split_once('.').expect("source.rule").1)
            .collect();
        rules.sort_unstable();
        rules.dedup();
        let (libraries, notes) = aligned::reload(&histories, &args[6], &rules, &[]);
        let mut f = fs::File::create(out.join("libraries.jsonl")).expect("create");
        notes.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        let mut all = vec!["N0".to_string(), "N0b".to_string()];
        all.extend(arms.iter().cloned());
        eprintln!("{} arms", all.len());
        for (name, tasks) in &sets {
            let rows = transfer::run_exact(name, tasks, &libraries, &all, repeats, true);
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    if args[0] == "knowledge" || args[0] == "aligned" {
        return knowledge_command(args, out, &sets, repeats);
    }
    // `forge sweep <experiments-dir> <out-dir> <set,...> <repeats> <history> <rule> <size,...>`
    if args[0] == "sweep" {
        let sizes: Vec<usize> = args[7].split(',').map(|s| s.parse().expect("size")).collect();
        let libraries = knowledge::prefixes(&transfer::load_file(&args[5]), &args[6], &sizes);
        let mut arms = vec!["N0".to_string(), "N0b".to_string()];
        arms.extend(libraries.iter().map(|l| format!("{}*", l.name)));
        for (name, tasks) in &sets {
            let rows = transfer::run_exact(name, tasks, &libraries, &arms, repeats, true);
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    if ["cross", "curves", "cross-post", "cross-repair"].contains(&args[0].as_str()) {
        // Arguments five and six: the environment B history, then more of it for the larger points.
        let first = transfer::load_file(args.get(5).expect("history"));
        let (libraries, notes) = if args[0] == "cross-repair" {
            study::repair_libraries(&first)
        } else if args[0] == "cross-post" {
            study::post_libraries(&first)
        } else if args[0] == "cross" {
            study::libraries(&first)
        } else {
            let mut all = first;
            all.extend(transfer::load_file(args.get(6).expect("more history")));
            study::curve_libraries(&all)
        };
        let write = |file: &str, rows: &[serde_json::Value]| {
            let mut f = fs::File::create(out.join(file)).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        };
        write("libraries.jsonl", &notes);
        eprintln!("{} libraries", libraries.len());
        let mut base = vec!["S0".to_string(), "N0".to_string()];
        if args[0] == "cross-post" || args[0] == "cross-repair" {
            base.extend(libraries.iter().map(|l| format!("{}*", l.name)));
        }
        let base: Vec<&str> = base.iter().map(String::as_str).collect();
        for (name, tasks) in &sets {
            let rows = transfer::run_arms(name, tasks, &libraries, &base, repeats, true);
            write(&format!("{name}.jsonl"), &rows);
        }
        return;
    }
    // `forge identify <root> <out> <set,...>`: every consistent program within the bound, by meaning.
    if args[0] == "identify" {
        for (name, tasks) in &sets {
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            for (t, loaded) in tasks.iter().enumerate() {
                writeln!(f, "{}", accept::identify(name, loaded)).expect("write");
                if t % 32 == 31 {
                    eprintln!("{name} {}/{}", t + 1, tasks.len());
                }
            }
        }
        return;
    }
    // `forge accept <root> <out> <set,...> <repeats> <history,...> <libraries.jsonl>`.
    if args[0] == "accept" {
        let histories: Vec<_> = args[5].split(',').map(transfer::load_file).collect();
        let (libraries, _) = aligned::reload(&histories, &args[6], &["preq", "util", "archive"], &[]);
        let plan = accept::plan(&libraries, &histories);
        for (name, tasks) in &sets {
            let rows = accept::run_tasks(name, tasks, &plan, repeats);
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    // `forge developed <root> <out> <set,...> <repeats> <history,...> <rung III libraries.jsonl>`.
    if args[0] == "developed" {
        let histories: Vec<_> = args[5].split(',').map(transfer::load_file).collect();
        let (recorded, _) = aligned::reload(&histories, &args[6], &["preq", "util", "archive"], &[]);
        let (mut libraries, _) = develop::libraries(&histories, false);
        // The flat rule recomputed here is the one recorded at rung III.
        for named in &recorded {
            let ids = |l: &grimoire_abstraction::def::Library| l.defs().iter().map(|d| d.id.clone()).collect::<Vec<_>>();
            if let Some(mine) = libraries.iter().find(|l| l.name == named.name) {
                assert_eq!(ids(&mine.library), ids(&named.library), "{}", named.name);
            }
        }
        libraries.extend(recorded.into_iter().filter(|l| l.name.ends_with(".util") || l.name.ends_with(".archive")));
        let plan = develop::plan(&libraries, &histories);
        for (name, tasks) in &sets {
            let rows = accept::run_tasks(name, tasks, &plan, repeats);
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    if args[0] == "confirm" {
        for (name, tasks) in &sets {
            let rows: Vec<serde_json::Value> = tasks.iter().map(transfer::confirm_cost).collect();
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    if args[0] == "living-transfer" {
        for (name, mut tasks) in sets {
            let mut rows = Vec::new();
            // Every program up to cost five is held, so only tasks with at most 42 atoms are used.
            let narrow: Vec<usize> =
                (0..tasks.len()).filter(|&t| tasks[t].task.universe.atoms(0).len() <= 42).collect();
            for &t in narrow.iter().step_by(narrow.len() / 5 + 1) {
                for bits in [1usize, 4, 8, 16, 64] {
                    // Each trial changes its task's evidence, so it starts from a fresh load.
                    let spec = args[3].split(',').find(|s| s.starts_with(&format!("{name}="))).expect("set");
                    tasks = transfer::load_file(spec.split_once('=').expect("source").1);
                    let task = &mut tasks[t].task;
                    let r = living::trial(task, 5, bits, 15, 0x6704_B200 + t as u64);
                    rows.push(serde_json::json!({"set": name, "task": task.id, "atoms": task.universe.atoms(0).len(),
                        "bits": r.bits, "programs": r.programs, "build_us": r.build_us, "repair_us": r.repair_us,
                        "recompute_us": r.recompute_us, "mismatches": r.mismatches,
                        "stale_certificate_refused": r.stale_refused, "k0_agrees_on_sample": r.k0_agrees}));
                }
                eprintln!("living {name} {t}");
            }
            let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
            rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
        }
        return;
    }
    let (history, libraries, notes) = controls::libraries();
    let write = |file: &str, rows: &[serde_json::Value]| {
        let mut f = fs::File::create(out.join(file)).expect("create");
        rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
    };
    let mut described: Vec<serde_json::Value> = libraries.iter().map(|l| controls::describe(l, &history)).collect();
    described.extend(notes);
    described.push(transfer::acquisition_cost(&history, 5));
    write("libraries.jsonl", &described);
    for (name, tasks) in &sets {
        let rows = transfer::run_tasks(name, tasks, &libraries, repeats, true);
        write(&format!("{name}.jsonl"), &rows);
    }
}

/// `forge knowledge <experiments-dir> <out-dir> <set,...|none> <repeats> <history,...> <rule,...>
/// [source,...] [every]`. Libraries holding the same definitions are run as one arm. The optional
/// seventh argument keeps only libraries whose source (`A`, `B0`, `AB3`, ...) is listed; the eighth
/// keeps every n-th task of each set.
fn knowledge_command(args: &[String], out: &Path, sets: &[(String, Vec<transfer::Loaded>)], repeats: usize) {
    let histories: Vec<_> = args[5].split(',').map(transfer::load_file).collect();
    let rules: Vec<&str> = args[6].split(',').collect();
    let sources: Option<Vec<&str>> = args.get(7).filter(|s| *s != "all").map(|s| s.split(',').collect());
    // `forge aligned` takes three more: the B scoring files and the familiar and composition seeds.
    // In their place, `load:<libraries.jsonl>` takes the libraries an earlier selection recorded.
    let (libraries, mut notes) = if let Some(path) = args.get(9).and_then(|a| a.strip_prefix("load:")) {
        aligned::reload(&histories, path, &rules, sources.as_deref().unwrap_or(&[]))
    } else if args[0] == "aligned" {
        let files: Vec<&str> = args[9].split(',').collect();
        let seed = |i: usize| args[i].parse().expect("seed");
        let scoring = aligned::prepare(&files, seed(10), seed(11), &histories[0]);
        aligned::libraries(&histories, &rules, &scoring, sources.as_deref().unwrap_or(&[]))
    } else {
        knowledge::libraries(&histories, &rules)
    };
    let mut unique: Vec<controls::Named> = Vec::new();
    let mut held: std::collections::BTreeMap<Vec<String>, String> = Default::default();
    for named in libraries {
        let source = named.name.split('.').next().expect("source");
        if sources.as_ref().is_some_and(|s| !s.contains(&source)) {
            continue;
        }
        let ids: Vec<String> = named.library.defs().iter().map(|d| d.id.clone()).collect();
        let arm = held.entry(ids).or_insert_with(|| named.name.clone()).clone();
        notes.push(serde_json::json!({"library": named.name, "arm": format!("{arm}*")}));
        if arm == named.name {
            unique.push(named);
        }
    }
    let mut f = fs::File::create(out.join("libraries.jsonl")).expect("create");
    notes.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
    eprintln!("{} distinct libraries", unique.len());
    let mut arms = vec!["S0".to_string(), "N0".to_string(), "N0b".to_string()];
    arms.extend(unique.iter().map(|l| format!("{}*", l.name)));
    let every: usize = args.get(8).map_or(1, |s| s.parse().expect("every"));
    for (name, tasks) in sets {
        let kept: Vec<_> = if every == 1 {
            None
        } else {
            Some(args[3].split(',').find(|s| s.starts_with(&format!("{name}="))).expect("set"))
        }
        .map_or_else(Vec::new, |spec| {
            let (_, source) = spec.split_once('=').expect("source");
            transfer::load_file(source).into_iter().step_by(every).collect()
        });
        let tasks = if every == 1 { tasks } else { &kept };
        let rows = transfer::run_exact(name, tasks, &unique, &arms, repeats, true);
        let mut f = fs::File::create(out.join(format!("{name}.jsonl"))).expect("create");
        rows.iter().for_each(|r| writeln!(f, "{r}").expect("write"));
    }
}

/// Holds `copies` separately admitted libraries of every history candidate, then waits, so that the
/// working set can be read from outside.
fn retention(copies: usize) {
    let (history, libraries, _) = controls::libraries();
    let every = &libraries.iter().find(|l| l.name == "H109").expect("H109").library;
    let held: Vec<_> = (0..copies)
        .map(|_| grimoire_abstraction::def::Library::from_defs(every.defs(), &history.signatures).expect("library"))
        .collect();
    println!("held {}", held.len());
    let mut line = String::new();
    std::io::stdin().read_line(&mut line).expect("stdin");
    drop(held);
}

/// Development only: what each acquisition history yields.
fn cross_probe(files: &str) {
    let programs: Vec<_> =
        files.split(',').flat_map(transfer::load_file).map(|l| l.task.hidden).collect();
    let cheap: Vec<_> = programs.iter().filter(|p| p.cost() <= 4).cloned().collect();
    for (name, set) in [("all", &programs), ("cost<=4", &cheap)] {
        for n in [24, 48, 96, 192, 384] {
            if n > set.len() && n / 2 >= set.len() {
                continue;
            }
            let started = std::time::Instant::now();
            let h = cross::history_from(&cross::spread(set, n));
            let found = started.elapsed().as_secs_f64();
            let mut params = [0; 9];
            h.candidates.iter().for_each(|d| params[d.params.len()] += 1);
            let mdl = cross::select(&h, &[], &h.candidates, usize::MAX, 14);
            println!(
                "{name} n={} candidates={} params={params:?} find_s={found:.2} kept={} bits {}->{} select_s={:.1}",
                h.programs.len(), h.candidates.len(), mdl.new.len(), mdl.bits_before, mdl.bits_after, mdl.micros / 1e6
            );
        }
    }
}
