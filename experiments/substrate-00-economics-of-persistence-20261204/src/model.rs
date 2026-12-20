use sha2::{Digest, Sha256};

#[derive(Clone, Debug)]
pub struct Record {
    pub id: String,
    pub family: u32,
    pub revision: u8,
    pub payload: String,
    pub sha256: String,
}

#[derive(Clone, Debug)]
pub struct Edge {
    pub src: String,
    pub dst: String,
    pub kind: &'static str,
}

pub fn digest(bytes: &[u8]) -> String {
    let hash = Sha256::digest(bytes);
    hash.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn dataset(families: u32) -> (Vec<Record>, Vec<Edge>) {
    let mut rows = Vec::with_capacity((families * 4 + 1) as usize);
    let mut edges = Vec::with_capacity((families * 5) as usize);
    for family in 0..families {
        for revision in 0..4u8 {
            let id = format!("f{family:04}/r{revision}");
            let payload = format!(
                "# Engineering record {family:04}\r\n\
                 Owner: Élodie / 山田 🦊\r\n\
                 Status: {}\r\n\
                 Revision: {revision}\r\n\
                 Scope: component-{family:04}; effective only after release approval.\r\n\
                 Notes: preserve prior evidence; rollback-safe marker orchard{family:04}.\r\n\
                 Detail: {}\r\n",
                if revision < 3 { "draft" } else { "released" },
                "bounded synthetic source text; UTF-8 and CRLF are intentional; ".repeat(5)
            );
            let sha256 = digest(payload.as_bytes());
            rows.push(Record { id: id.clone(), family, revision, payload, sha256 });
            if revision > 0 {
                edges.push(Edge { src: id.clone(), dst: format!("f{family:04}/r{}", revision - 1), kind: "SUPERSEDES" });
            }
        }
        if family > 0 {
            edges.push(Edge { src: format!("f{family:04}/r3"), dst: format!("f{:04}/r3", family - 1), kind: "DEPENDS_ON" });
        }
    }
    let mut duplicate = rows[0].clone();
    duplicate.id = "independent-copy-of-first-payload".into();
    duplicate.family = u32::MAX;
    rows.push(duplicate);
    (rows, edges)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn workload_is_repeatable_and_keeps_utf8_bytes() {
        let (a, ea) = dataset(3);
        let (b, eb) = dataset(3);
        assert_eq!(a.len(), 13);
        assert_eq!(ea.len(), 11);
        assert_eq!(a.iter().map(|r| &r.sha256).collect::<Vec<_>>(), b.iter().map(|r| &r.sha256).collect::<Vec<_>>());
        assert_eq!(ea.len(), eb.len());
        assert!(a[0].payload.contains(r#"Élodie / 山田 🦊"#));
        assert!(a[0].payload.as_bytes().windows(2).any(|w| w == b"\r\n"));
    }

    #[test]
    fn identical_payloads_remain_distinct_observations() {
        let (rows, _) = dataset(1);
        assert_eq!(rows.len(), 5);
        assert_ne!(rows[0].id, rows[4].id);
        assert_eq!(rows[0].payload, rows[4].payload);
        assert_eq!(rows[0].sha256, rows[4].sha256);
    }
}
