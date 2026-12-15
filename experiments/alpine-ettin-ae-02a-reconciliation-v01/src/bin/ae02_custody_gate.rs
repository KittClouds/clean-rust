use alpine_ettin_ae02a::{
    audit_capsule_hmac_domain, audit_pre_freeze_custody, hex_encode, verify_confirm_unlock,
    CustodyVaultPolicy, AE01_EXPOSED_CONFIRM_SHA256,
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process;

const DEFAULT_AE02_CUSTODY: &str = r"D:\Kinetic-Kammi\Research-Banks\AE-02\confirm_custody";
const DEFAULT_AE01_CONFIRM: &str =
    r"D:\Kinetic-Kammi\Research-Banks\AE-01\populations\confirm_custody\ae_confirm.jsonl";
const DEFAULT_HMAC_KEY: &[u8; 32] = b"ae01-research-hold-dev-hmac-v001";

fn flag_val<'a>(args: &'a [String], flag: &str) -> Option<&'a str> {
    args.windows(2).find(|w| w[0] == flag).map(|w| w[1].as_str())
}

#[derive(Serialize)]
struct VaultInitReceipt {
    schema: String,
    ae02_custody_dir: String,
    policy_path: String,
    policy_sha256: String,
    ae01_exposed_lock_path: String,
}

fn init_vault(bank_root: &Path, ae01_confirm_path: &Path) -> Result<(), String> {
    let custody_dir = bank_root.join("confirm_custody");
    let reg_dir = bank_root.join("regression_exposed");
    let cap_dir = bank_root.join("capsules");
    fs::create_dir_all(&custody_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&reg_dir).map_err(|e| e.to_string())?;
    fs::create_dir_all(&cap_dir).map_err(|e| e.to_string())?;

    let policy = CustodyVaultPolicy {
        schema: "ae02.confirm_custody_policy/1".into(),
        stage: "AE-02A_PRE_FREEZE".into(),
        ae02_confirm_status: "UNMATERIALIZED_PRE_FREEZE_ISOLATED".into(),
        pre_freeze_nonexistence_required: true,
        ae01_confirm_classification: "EXPOSED_REGRESSION_EVIDENCE".into(),
        ae01_confirm_sha256: AE01_EXPOSED_CONFIRM_SHA256.into(),
        required_verifier_seed_min_bytes: 16,
    };
    let policy_path = custody_dir.join("CUSTODY-VAULT-POLICY.json");
    if policy_path.exists() {
        let mut perms = fs::metadata(&policy_path)
            .map_err(|e| e.to_string())?
            .permissions();
        perms.set_readonly(false);
        let _ = fs::set_permissions(&policy_path, perms);
    }
    let policy_json = serde_json::to_string_pretty(&policy).map_err(|e| e.to_string())?;
    fs::write(&policy_path, &policy_json).map_err(|e| e.to_string())?;
    let mut perms = fs::metadata(&policy_path)
        .map_err(|e| e.to_string())?
        .permissions();
    perms.set_readonly(true);
    fs::set_permissions(&policy_path, perms).map_err(|e| e.to_string())?;

    let reg_lock_path = reg_dir.join("AE01-EXPOSED-REGRESSION-LOCK.json");
    let reg_lock = serde_json::json!({
        "schema": "ae02a.exposed_regression_lock/1",
        "classification": "EXPOSED_REGRESSION_EVIDENCE",
        "source_path": ae01_confirm_path.to_string_lossy(),
        "sha256": AE01_EXPOSED_CONFIRM_SHA256,
        "episode_groups": 1200,
        "permitted_use": "Regression diagnostics and exclusion-set hashing only; strictly prohibited as unseen AE-02 confirmation."
    });
    fs::write(
        &reg_lock_path,
        serde_json::to_string_pretty(&reg_lock).map_err(|e| e.to_string())?,
    )
    .map_err(|e| e.to_string())?;

    let pol_sha = hex_encode(&Sha256::digest(policy_json.as_bytes()));
    let receipt = VaultInitReceipt {
        schema: "ae02a.custody_vault_init/1".into(),
        ae02_custody_dir: custody_dir.to_string_lossy().to_string(),
        policy_path: policy_path.to_string_lossy().to_string(),
        policy_sha256: pol_sha,
        ae01_exposed_lock_path: reg_lock_path.to_string_lossy().to_string(),
    };
    println!(
        "{}",
        serde_json::to_string_pretty(&receipt).map_err(|e| e.to_string())?
    );
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!("Usage: ae02_custody_gate <init-vault|audit-pre-freeze|check-confirm-unlock|verify-capsule-hmac-domain> [flags]");
        process::exit(2);
    }
    let res: Result<(), String> = match args[1].as_str() {
        "init-vault" => {
            let bank = PathBuf::from(
                flag_val(&args, "--bank-root").unwrap_or(r"D:\Kinetic-Kammi\Research-Banks\AE-02"),
            );
            let ae01 = PathBuf::from(flag_val(&args, "--ae01-confirm").unwrap_or(DEFAULT_AE01_CONFIRM));
            init_vault(&bank, &ae01)
        }
        "audit-pre-freeze" => {
            let custody_dir = PathBuf::from(flag_val(&args, "--custody-dir").unwrap_or(DEFAULT_AE02_CUSTODY));
            let ae01 = PathBuf::from(flag_val(&args, "--ae01-confirm").unwrap_or(DEFAULT_AE01_CONFIRM));
            audit_pre_freeze_custody(&custody_dir, &ae01)
                .map(|rep| {
                    println!("{}", serde_json::to_string_pretty(&rep).unwrap());
                })
                .map_err(|e| e.to_string())
        }
        "check-confirm-unlock" => {
            let custody_dir = PathBuf::from(flag_val(&args, "--custody-dir").unwrap_or(DEFAULT_AE02_CUSTODY));
            let pre = PathBuf::from(flag_val(&args, "--precommit").unwrap_or(""));
            let frz = PathBuf::from(flag_val(&args, "--freeze").unwrap_or(""));
            let ex = PathBuf::from(flag_val(&args, "--exclusion").unwrap_or(""));
            let seed = flag_val(&args, "--verifier-seed")
                .map(str::to_string)
                .or_else(|| env::var("AE02_CONFIRM_VERIFIER_SEED").ok())
                .unwrap_or_default();
            let nonce = flag_val(&args, "--pass-nonce").unwrap_or("");
            verify_confirm_unlock(&custody_dir, &pre, &frz, &ex, &seed, nonce)
                .map(|digest| {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&serde_json::json!({
                            "unlocked": true,
                            "lock_digest_sha256": digest
                        }))
                        .unwrap()
                    );
                })
                .map_err(|e| e.to_string())
        }
        "verify-capsule-hmac-domain" => {
            let cap_path = match flag_val(&args, "--capsule") {
                Some(p) => PathBuf::from(p),
                None => {
                    eprintln!("--capsule <path> required");
                    process::exit(2);
                }
            };
            fs::read(&cap_path)
                .map_err(|e| e.to_string())
                .and_then(|bytes| {
                    audit_capsule_hmac_domain(&bytes, DEFAULT_HMAC_KEY).map_err(|e| e.to_string())
                })
                .map(|audit| {
                    println!("{}", serde_json::to_string_pretty(&audit).unwrap());
                })
        }
        other => Err(format!("unknown subcommand `{other}`")),
    };

    if let Err(err) = res {
        eprintln!("ERROR: {err}");
        process::exit(1);
    }
}
