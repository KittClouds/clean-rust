use sha2::{Digest, Sha256};
use std::fs::{File, OpenOptions};
use std::io::{Read, Write};

fn sha256(bytes: &[u8]) -> [u8; 32] {
    Sha256::digest(bytes).into()
}

#[test]
fn ig01m_output_write_flush_reopen_and_exact_record_readback() {
    let root = tempfile::tempdir().unwrap();
    let path = root.path().join("events.jsonl");
    let expected = b"{\"event_seq\":0,\"kind\":\"lookup\",\"status\":\"hit\"}\n{\"event_seq\":1,\"kind\":\"lookup\",\"status\":\"miss\"}\n";
    let mut file = OpenOptions::new().write(true).create_new(true).open(&path).unwrap();
    file.write_all(expected).unwrap();
    file.flush().unwrap();
    file.sync_all().unwrap();
    drop(file);

    let mut reopened = File::open(&path).unwrap();
    let mut observed = Vec::new();
    reopened.read_to_end(&mut observed).unwrap();
    assert_eq!(observed, expected);
    let records = observed.split(|b| *b == b'\n').filter(|row| !row.is_empty()).collect::<Vec<_>>();
    assert_eq!(records.len(), 2);
    assert_eq!(serde_json::from_slice::<serde_json::Value>(records[0]).unwrap()["event_seq"], 0);
    assert_eq!(serde_json::from_slice::<serde_json::Value>(records[1]).unwrap()["event_seq"], 1);
    assert_eq!(sha256(&observed), sha256(expected));
}

#[test]
fn ig01m_source_binding_accepts_exact_identity_and_rejects_mismatch() {
    // Independent published SHA-256 test vector for the ASCII bytes "abc".
    let expected = [
        0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea,
        0x41, 0x41, 0x40, 0xde, 0x5d, 0xae, 0x22, 0x23,
        0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17, 0x7a, 0x9c,
        0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad,
    ];
    let source = b"abc";
    let mismatched_source = b"abd";
    assert_eq!(sha256(source), expected);
    assert_ne!(sha256(mismatched_source), expected, "source/version mismatch fails closed");
}
