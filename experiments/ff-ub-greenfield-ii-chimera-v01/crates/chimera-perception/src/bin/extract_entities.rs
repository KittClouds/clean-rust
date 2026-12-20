use chimera_core::jsonl::MappedJsonl;
use chimera_perception::{GlinerPerceptor, SourceDocument};
use gliner25_fast_runner::fast_engine::{DeviceKind, FastConfig, FastPrecision};
use serde_json::json;
use std::collections::HashMap;
use std::path::PathBuf;

fn main() {
    if let Err(error) = run() {
        eprintln!("chimera-extract-entities: {error}");
        std::process::exit(2);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args = parse_args()?;
    let input_path = required(&args, "input")?;
    let model_dir = PathBuf::from(required(&args, "model-dir")?);
    let labels: Vec<String> = required(&args, "labels")?
        .split(',')
        .map(str::trim)
        .filter(|label| !label.is_empty())
        .map(ToOwned::to_owned)
        .collect();
    if labels.is_empty() {
        return Err("--labels must contain at least one comma-separated label".into());
    }
    let device = match args.get("device").map(String::as_str).unwrap_or("cpu") {
        "cpu" => DeviceKind::Cpu,
        "cuda" => DeviceKind::Cuda,
        other => return Err(format!("unsupported --device {other}; use cpu or cuda").into()),
    };
    let batch_size = args
        .get("batch-size")
        .map(|value| value.parse::<usize>())
        .transpose()?
        .unwrap_or(16)
        .max(1);
    let threshold = args
        .get("threshold")
        .map(|value| value.parse::<f32>())
        .transpose()?
        .unwrap_or(0.5);
    if !threshold.is_finite() || !(0.0..=1.0).contains(&threshold) {
        return Err("--threshold must be a finite value in [0, 1]".into());
    }

    let mapped = MappedJsonl::open(input_path)?;
    let rows: Vec<_> = mapped.records().collect::<Result<_, _>>()?;
    let query = args.get("query");
    let mut documents: Vec<SourceDocument<'_>> = rows
        .iter()
        .map(|row| SourceDocument {
            source_id: row.source_id,
            revision: row.revision,
            text: row.text,
        })
        .collect();
    if let Some(query) = query {
        documents.push(SourceDocument {
            source_id: "__chimera_query__",
            revision: "request-v1",
            text: query,
        });
    }

    let precision = match device {
        DeviceKind::Cpu => FastPrecision::Fp32,
        DeviceKind::Cuda => FastPrecision::Fp16EncFp32Head,
    };
    let config = FastConfig {
        model_dir,
        device,
        device_id: 0,
        precision,
        tf32: false,
        io_binding: device == DeviceKind::Cuda,
        cuda_graph: false,
        intra_threads: 2,
        batch_size,
        threshold,
        use_abstention: true,
        profile_dir: None,
    };
    let mut perceptor = GlinerPerceptor::load(config, "chimera-entities-v01")?;
    let model_dir = perceptor.runner_config().model_dir.display().to_string();
    let (occurrences, timings) = perceptor.extract_entities(&documents, &labels)?;
    let doc_outputs: Vec<_> = rows
        .iter()
        .enumerate()
        .map(|(index, row)| {
            json!({
                "source_id": row.source_id,
                "revision": row.revision,
                "occurrences": &occurrences[index],
            })
        })
        .collect();
    let query_occurrences = if query.is_some() {
        occurrences.last().cloned().unwrap_or_default()
    } else {
        Vec::new()
    };
    let output = json!({
        "format": "CHIMERA_NATIVE_GLINER_EXTRACTION_V1",
        "model_family": "fastino/gliner2.5-small-v1",
        "model_revision": "b5d42bf7dc7d01c40304ae4ed43c2f13c325a75b",
        "model_dir": model_dir,
        "threshold": threshold,
        "device": if device == DeviceKind::Cpu { "cpu" } else { "cuda:0" },
        "documents": doc_outputs,
        "query_occurrences": query_occurrences,
        "timings": timings,
    });
    serde_json::to_writer(std::io::stdout().lock(), &output)?;
    Ok(())
}

fn parse_args() -> Result<HashMap<String, String>, Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    let mut parsed = HashMap::new();
    while let Some(key) = args.next() {
        let Some(key) = key.strip_prefix("--") else {
            return Err(format!("unexpected positional argument {key}").into());
        };
        let value = args
            .next()
            .ok_or_else(|| format!("missing value for --{key}"))?;
        parsed.insert(key.to_owned(), value);
    }
    Ok(parsed)
}

fn required<'a>(args: &'a HashMap<String, String>, key: &str) -> Result<&'a str, String> {
    args.get(key)
        .map(String::as_str)
        .ok_or_else(|| format!("missing required --{key}"))
}
