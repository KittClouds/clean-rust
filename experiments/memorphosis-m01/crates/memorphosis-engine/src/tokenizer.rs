use std::collections::HashMap;

use memorphosis_core::GgufFile;

/// Minimal GPT-2 byte-level BPE tokenizer populated directly from GGUF metadata.
pub struct BpeTokenizer {
    pub tokens: Vec<String>,
    pub token_to_id: HashMap<String, u32>,
    pub merge_ranks: HashMap<(String, String), usize>,
    pub byte_to_unicode: [char; 256],
    pub unicode_to_byte: HashMap<char, u8>,
    pub eos_id: u32,
    pub add_bos: bool,
    pub bos_id: Option<u32>,
}

fn gpt2_bytes_to_unicode() -> ([char; 256], HashMap<char, u8>) {
    let mut bs: Vec<u8> = Vec::new();
    for b in b'!'..=b'~' {
        bs.push(b);
    }
    for b in 161u8..=172u8 {
        bs.push(b);
    }
    for b in 174u8..=255u8 {
        bs.push(b);
    }
    let mut cs: Vec<u32> = bs.iter().map(|&b| b as u32).collect();
    let mut n = 0u32;
    for b in 0u8..=255u8 {
        if !bs.contains(&b) {
            bs.push(b);
            cs.push(256 + n);
            n += 1;
        }
    }
    let mut arr = ['\0'; 256];
    let mut rev = HashMap::with_capacity(256);
    for (&b, &c) in bs.iter().zip(cs.iter()) {
        let ch = char::from_u32(c).unwrap();
        arr[b as usize] = ch;
        rev.insert(ch, b);
    }
    (arr, rev)
}

impl BpeTokenizer {
    pub fn from_gguf(gguf: &GgufFile) -> Self {
        let tokens = gguf.vocab_tokens.clone();
        let mut token_to_id = HashMap::with_capacity(tokens.len());
        for (i, t) in tokens.iter().enumerate() {
            token_to_id.insert(t.clone(), i as u32);
        }
        let mut merge_ranks = HashMap::with_capacity(gguf.vocab_merges.len());
        for (rank, m) in gguf.vocab_merges.iter().enumerate() {
            if let Some((a, b)) = m.split_once(' ') {
                merge_ranks.insert((a.to_owned(), b.to_owned()), rank);
            }
        }
        let (byte_to_unicode, unicode_to_byte) = gpt2_bytes_to_unicode();
        let eos_id = gguf
            .kv
            .get("tokenizer.ggml.eos_token_id")
            .and_then(|v| v.as_u32())
            .unwrap_or(248044);
        let add_bos = gguf
            .kv
            .get("tokenizer.ggml.add_bos_token")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let bos_id = gguf
            .kv
            .get("tokenizer.ggml.bos_token_id")
            .and_then(|v| v.as_u32());
        Self {
            tokens,
            token_to_id,
            merge_ranks,
            byte_to_unicode,
            unicode_to_byte,
            eos_id,
            add_bos,
            bos_id,
        }
    }

    /// GPT-2 byte-level BPE encoding (splits around simple whitespace/punctuation words for compatibility).
    pub fn encode(&self, text: &str) -> Vec<u32> {
        let mut out = Vec::new();
        if self.add_bos
            && let Some(b) = self.bos_id
        {
            out.push(b);
        }
        // Check exact special tokens first or run standard GPT-2 pre-tokenization chunks
        let chunks = split_gpt2_chunks(text);
        for chunk in chunks {
            if let Some(&special) = self.token_to_id.get(&chunk)
                && chunk.starts_with("<|")
                && chunk.ends_with("|>")
            {
                out.push(special);
                continue;
            }
            let mapped: String = chunk
                .as_bytes()
                .iter()
                .map(|&b| self.byte_to_unicode[b as usize])
                .collect();
            let mut word: Vec<String> = mapped.chars().map(|c| c.to_string()).collect();
            loop {
                if word.len() < 2 {
                    break;
                }
                let mut best_idx = None;
                let mut best_rank = usize::MAX;
                for i in 0..word.len() - 1 {
                    if let Some(&r) = self.merge_ranks.get(&(word[i].clone(), word[i + 1].clone()))
                        && r < best_rank
                    {
                        best_rank = r;
                        best_idx = Some(i);
                    }
                }
                let Some(idx) = best_idx else {
                    break;
                };
                let merged = format!("{}{}", word[idx], word[idx + 1]);
                word[idx] = merged;
                word.remove(idx + 1);
            }
            for piece in word {
                if let Some(&id) = self.token_to_id.get(&piece) {
                    out.push(id);
                }
            }
        }
        out
    }

    pub fn decode_token(&self, id: u32) -> String {
        let Some(s) = self.tokens.get(id as usize) else {
            return String::new();
        };
        if s.starts_with("<|") && s.ends_with("|>") {
            return s.clone();
        }
        let mut bytes = Vec::with_capacity(s.len());
        for ch in s.chars() {
            if let Some(&b) = self.unicode_to_byte.get(&ch) {
                bytes.push(b);
            } else {
                bytes.extend_from_slice(ch.to_string().as_bytes());
            }
        }
        String::from_utf8_lossy(&bytes).into_owned()
    }

    pub fn decode(&self, ids: &[u32]) -> String {
        let mut s = String::new();
        for &id in ids {
            s.push_str(&self.decode_token(id));
        }
        s
    }
}

fn split_gpt2_chunks(text: &str) -> Vec<String> {
    let mut chunks = Vec::new();
    let bytes = text.as_bytes();
    let mut i = 0usize;
    while i < text.len() {
        let rest = &text[i..];
        if rest.starts_with("<|")
            && let Some(end) = rest.find("|>")
        {
            chunks.push(rest[..end + 2].to_owned());
            i += end + 2;
            continue;
        }
        // Contraction or single leading space + letters/digits or newline run or punctuation
        let mut end = i;
        let first = bytes[i];
        if first == b' ' {
            end += 1;
            if end < bytes.len() && bytes[end].is_ascii_alphabetic() {
                while end < bytes.len() && bytes[end].is_ascii_alphabetic() {
                    end += 1;
                }
            } else if end < bytes.len() && bytes[end].is_ascii_digit() {
                while end < bytes.len() && bytes[end].is_ascii_digit() {
                    end += 1;
                }
            } else if end < bytes.len() && bytes[end] == b' ' {
                while end < bytes.len() && bytes[end] == b' ' {
                    end += 1;
                }
            } else if end < bytes.len() {
                // space + 1 punctuation
                let ch_len = text[end..].chars().next().map(|c| c.len_utf8()).unwrap_or(1);
                end += ch_len;
            }
        } else if first.is_ascii_alphabetic() {
            while end < bytes.len() && bytes[end].is_ascii_alphabetic() {
                end += 1;
            }
        } else if first.is_ascii_digit() {
            end += 1;
        } else if first == b'\n' || first == b'\r' {
            while end < bytes.len() && (bytes[end] == b'\n' || bytes[end] == b'\r') {
                end += 1;
            }
        } else {
            let ch_len = rest.chars().next().map(|c| c.len_utf8()).unwrap_or(1);
            end += ch_len;
        }
        chunks.push(text[i..end].to_owned());
        i = end;
    }
    chunks
}
