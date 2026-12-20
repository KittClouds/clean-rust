//! Embed admitted query texts through the existing live encoder pipe (same EmbedQuery path the
//! Workbench numerical lane uses). Sequential, one request at a time, to protect the live service.
//! Also embeds the same texts with the Document role as a role-shift control.
//!
//! Usage: embed_queries <pipe_name> <expected_space_hex> <queries.json> <out_dir>
use phoenix_embed_wire::{
    decode_reply, encode_request, Dim, Reply, ReplyShape, Request, Role, SpaceId, HEADER_LEN,
    PROTOCOL_VERSION,
};
use std::fs::OpenOptions;
use std::io::{Read, Write};
use std::time::{Duration, Instant};

fn open(path: &str) -> std::fs::File {
    let deadline = Instant::now() + Duration::from_secs(5);
    loop {
        match OpenOptions::new().read(true).write(true).open(path) {
            Ok(f) => return f,
            Err(e) if Instant::now() < deadline => {
                let _ = e;
                std::thread::sleep(Duration::from_millis(15))
            }
            Err(e) => panic!("cannot open pipe {path}: {e}"),
        }
    }
}

fn call(path: &str, id: u64, req: &Request, count: usize) -> Reply {
    let mut f = open(path);
    f.write_all(&encode_request(id, req).expect("encode")).unwrap();
    let mut header = [0u8; HEADER_LEN];
    f.read_exact(&mut header).unwrap();
    let declared = u32::from_le_bytes(header[16..20].try_into().unwrap()) as usize;
    let mut frame = header.to_vec();
    frame.resize(HEADER_LEN + declared, 0);
    f.read_exact(&mut frame[HEADER_LEN..]).unwrap();
    let (echo, reply) = decode_reply(req.opcode(), &frame, ReplyShape { dim: Dim::D768, count })
        .expect("decode");
    assert_eq!(echo, id, "mismatched reply id");
    reply
}

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let path = format!(r"\\.\pipe\{}", a[1]);
    let expected = &a[2];
    let queries: Vec<serde_json::Value> =
        serde_json::from_slice(&std::fs::read(&a[3]).unwrap()).unwrap();
    let out = std::path::Path::new(&a[4]);
    let Reply::Handshake(hs) =
        call(&path, 1, &Request::Handshake { protocol_version: PROTOCOL_VERSION }, 1)
    else {
        panic!("no handshake")
    };
    // Recompute the space id from the passport exactly as the Workbench plug does.
    let mut h = blake3::Hasher::new();
    h.update(b"memory-ascent-vector/numerical-space/v1");
    h.update(&(hs.passport.len() as u64).to_le_bytes());
    h.update(hs.passport.as_bytes());
    let recomputed = hex(h.finalize().as_bytes());
    let space = hex(&hs.space_id.0);
    assert_eq!(recomputed, space, "passport does not hash to its space id");
    assert_eq!(&space, expected, "live encoder space differs from the admitted population space");
    let sid = SpaceId(hs.space_id.0);
    let (mut qv, mut dv) = (Vec::<u8>::new(), Vec::<u8>::new());
    let started = Instant::now();
    let mut id = 2u64;
    for q in &queries {
        let text = q["text"].as_str().unwrap().to_owned();
        id += 1;
        let Reply::EmbedQuery { vector } =
            call(&path, id, &Request::EmbedQuery { space_id: sid, dim: Dim::D768, text: text.clone() }, 1)
        else {
            panic!("query refused")
        };
        id += 1;
        let Reply::EmbedBatch { values, .. } = call(
            &path,
            id,
            &Request::EmbedBatch { space_id: sid, role: Role::Document, dim: Dim::D768, items: vec![text] },
            1,
        ) else {
            panic!("document refused")
        };
        assert_eq!(vector.len(), 768);
        assert_eq!(values.len(), 768);
        for v in vector {
            qv.extend_from_slice(&v.to_le_bytes());
        }
        for v in values {
            dv.extend_from_slice(&v.to_le_bytes());
        }
        std::thread::sleep(Duration::from_millis(2));
    }
    std::fs::write(out.join("queries.query-role.f32"), &qv).unwrap();
    std::fs::write(out.join("queries.document-role.f32"), &dv).unwrap();
    let receipt = serde_json::json!({
        "pipe": a[1], "space_id": space, "passport": hs.passport, "ep_kind": hs.ep_kind,
        "queries": queries.len(), "elapsed_ms": started.elapsed().as_millis() as u64,
        "roles": ["query (EmbedQuery)", "document (EmbedBatch role=Document)"],
    });
    std::fs::write(out.join("embed-receipt.json"), serde_json::to_vec_pretty(&receipt).unwrap())
        .unwrap();
    println!("{}", serde_json::to_string(&receipt).unwrap());
}
