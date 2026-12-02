//! collector ABS/synthetic-input SHA256_MANIFEST ABS/private-new-draft
use std::path::Path;
use rp02_projection_synthetic::{cli_exit, collect, install_bounded_panic_hook, io,
    refusal_receipt, source_filename, Result, SourceInput, MAX_SOURCE_BYTES};

fn operation() -> Result<()> {
    let args = io::positional_args(3)?;
    let root = io::ReadRoot::open(Path::new(&args[0]), Some(io::INPUT_ROOT_NAME))?;
    let bound = io::manifest(&root, &args[1])?;
    let output = Path::new(&args[2]);
    let result = (|| {
        let available: Vec<_> = bound.manifest().sources.iter().filter(|s| s.input_id.is_some()).collect();
        let mut slots = Vec::with_capacity(available.len() + 1);
        slots.push(io::MANIFEST_SLOT.to_owned());
        slots.extend(available.iter().map(|s| source_filename(s.source_key)));
        root.require_inventory(&slots)?;
        let mut storage = Vec::with_capacity(available.len());
        for spec in &available {
            storage.push((spec.source_key, root.read_slot(&source_filename(spec.source_key), MAX_SOURCE_BYTES)?));
        }
        let inputs: Vec<_> = storage.iter().map(|(key, bytes)| SourceInput { source_key: *key, bytes }).collect();
        let draft = collect(&bound, &inputs)?;
        io::stage_private(output, &[("payload.json", &draft.payload), ("receipt.json", &draft.receipt)])
    })();
    if let Err(code) = result {
        // Receipt contains only approved manifest identities + fixed status; never raw errors.
        // A preexisting/partly written private slot stays untouched after an output failure.
        if !output.exists() {
            let refusal = refusal_receipt(&bound, code)?;
            io::stage_private(output, &[("refusal.json", &refusal)])?;
        }
        return Err(code);
    }
    Ok(())
}

fn main() { install_bounded_panic_hook(); cli_exit(operation()); }
