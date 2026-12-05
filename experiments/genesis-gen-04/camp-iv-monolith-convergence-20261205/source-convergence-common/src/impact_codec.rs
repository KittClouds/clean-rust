//! Developmental exact per-term palettes over channel-global IEEE-754 bit dictionaries.
//!
//! This codec stores only `u32` patterns. It performs no floating-point arithmetic and makes
//! no claim about which patterns the retrieval engine considers numerically admissible.

use std::convert::TryFrom;

#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
struct TermMeta {
    code_bit_offset: u32,
    palette_bit_offset: u32,
    posting_count: u32,
    palette_len: u16,
    code_width: u8,
    flags: u8,
}

const _: () = assert!(std::mem::size_of::<TermMeta>() == 16);

#[derive(Clone, Debug, Default)]
pub(crate) struct ImpactChannel {
    global_patterns: Box<[u32]>,
    terms: Box<[TermMeta]>,
    palette_ids: Box<[u8]>,
    posting_codes: Box<[u8]>,
    global_width: u8,
    palette_bit_len: u32,
    posting_code_bit_len: u32,
}

#[derive(Clone, Copy)]
pub(crate) struct ImpactTermDecoder<'a> {
    global_patterns: &'a [u32],
    palette_ids: &'a [u8],
    posting_codes: &'a [u8],
    posting_count: usize,
    code_bit_offset: usize,
    palette_bit_offset: usize,
    palette_len: usize,
    code_width: u8,
    global_width: u8,
}

impl ImpactChannel {
    pub(crate) fn empty() -> Self {
        Self::default()
    }

    pub(crate) fn from_rows(rows: Vec<Vec<u32>>) -> Result<Self, String> {
        let mut patterns = Vec::new();
        let total_postings: usize = rows.iter().map(Vec::len).sum();
        patterns.reserve(total_postings.min(1_000_000));
        for row in &rows {
            patterns.extend_from_slice(row);
        }
        patterns.sort_unstable();
        patterns.dedup();
        let global_width = width_for(patterns.len());
        if patterns.len() > u16::MAX as usize {
            return Err("channel dictionary exceeds u16 palette references".into());
        }

        let mut per_term: Vec<Vec<u32>> = Vec::with_capacity(rows.len());
        let mut total_palette_entries = 0usize;
        let mut total_code_bits = 0usize;
        for row in &rows {
            let mut local = row.clone();
            local.sort_unstable();
            local.dedup();
            let width = width_for(local.len());
            total_palette_entries = total_palette_entries
                .checked_add(local.len())
                .ok_or_else(|| "palette entry count overflow".to_string())?;
            total_code_bits = total_code_bits
                .checked_add(row.len().checked_mul(width as usize)
                    .ok_or_else(|| "posting code bit count overflow".to_string())?)
                .ok_or_else(|| "posting code bit count overflow".to_string())?;
            per_term.push(local);
        }
        let palette_bits = total_palette_entries
            .checked_mul(global_width as usize)
            .ok_or_else(|| "palette bit count overflow".to_string())?;
        let mut palette_ids = vec![0u8; bytes_for(palette_bits)];
        let mut posting_codes = vec![0u8; bytes_for(total_code_bits)];
        let mut terms = Vec::with_capacity(rows.len());
        let mut code_offset = 0usize;
        let mut palette_offset = 0usize;

        for (row, local) in rows.iter().zip(per_term.iter()) {
            let local_width = width_for(local.len());
            let palette_len = u16::try_from(local.len())
                .map_err(|_| "term palette exceeds u16 entries".to_string())?;
            let meta = TermMeta {
                code_bit_offset: u32::try_from(code_offset)
                    .map_err(|_| "posting code offset exceeds u32 bits".to_string())?,
                palette_bit_offset: u32::try_from(palette_offset)
                    .map_err(|_| "palette offset exceeds u32 bits".to_string())?,
                posting_count: u32::try_from(row.len())
                    .map_err(|_| "term posting count exceeds u32".to_string())?,
                palette_len,
                code_width: local_width,
                flags: 0,
            };
            for &bits in local {
                let global_id = patterns.binary_search(&bits)
                    .map_err(|_| "local pattern missing from global dictionary".to_string())?;
                put_bits(&mut palette_ids, palette_offset, global_id as u32, global_width)?;
                palette_offset += global_width as usize;
            }
            for &bits in row {
                let local_id = local.binary_search(&bits)
                    .map_err(|_| "posting pattern missing from term palette".to_string())?;
                put_bits(&mut posting_codes, code_offset, local_id as u32, local_width)?;
                code_offset += local_width as usize;
            }
            terms.push(meta);
        }
        Ok(Self {
            global_patterns: patterns.into_boxed_slice(),
            terms: terms.into_boxed_slice(),
            palette_ids: palette_ids.into_boxed_slice(),
            posting_codes: posting_codes.into_boxed_slice(),
            global_width,
            palette_bit_len: u32::try_from(palette_bits)
                .map_err(|_| "palette bit length exceeds u32".to_string())?,
            posting_code_bit_len: u32::try_from(total_code_bits)
                .map_err(|_| "posting code bit length exceeds u32".to_string())?,
        })
    }

    pub(crate) fn decode(&self, term: usize, ordinal: usize, posting_count: usize) -> Result<u32, String> {
        self.term_decoder(term, posting_count)?.decode(ordinal)
    }

    pub(crate) fn term_decoder(
        &self,
        term: usize,
        posting_count: usize,
    ) -> Result<ImpactTermDecoder<'_>, String> {
        let meta = *self.terms.get(term).ok_or_else(|| "term outside impact metadata".to_string())?;
        if posting_count != meta.posting_count as usize {
            return Err("declared posting count does not match term metadata".into());
        }
        if meta.flags != 0 {
            return Err("unknown term metadata flags".into());
        }
        let code_bits = (meta.posting_count as usize)
            .checked_mul(meta.code_width as usize)
            .ok_or_else(|| "posting code range overflow".to_string())?;
        let code_end = (meta.code_bit_offset as usize)
            .checked_add(code_bits)
            .ok_or_else(|| "posting code range overflow".to_string())?;
        if code_end > self.posting_code_bit_len as usize {
            return Err("declared posting code range exceeds exact bit length".into());
        }
        let palette_bits = (meta.palette_len as usize)
            .checked_mul(self.global_width as usize)
            .ok_or_else(|| "palette range overflow".to_string())?;
        let palette_end = (meta.palette_bit_offset as usize)
            .checked_add(palette_bits)
            .ok_or_else(|| "palette range overflow".to_string())?;
        if palette_end > self.palette_bit_len as usize {
            return Err("declared palette range exceeds exact bit length".into());
        }
        if meta.code_width == 0 && meta.palette_len != 1 {
            return Err("zero-width term code does not have a singleton palette".into());
        }
        if self.global_width == 0 {
            if self.global_patterns.len() != 1 || meta.palette_len != 1 {
                return Err("zero-width global dictionary is not singleton".into());
            }
        }
        crate::qs_access::decoder_init(meta.code_width, posting_count);
        Ok(ImpactTermDecoder {
            global_patterns: &self.global_patterns,
            palette_ids: &self.palette_ids,
            posting_codes: &self.posting_codes,
            posting_count,
            code_bit_offset: meta.code_bit_offset as usize,
            palette_bit_offset: meta.palette_bit_offset as usize,
            palette_len: meta.palette_len as usize,
            code_width: meta.code_width,
            global_width: self.global_width,
        })
    }

    pub(crate) fn retained_bytes(&self) -> usize {
        self.global_patterns.len() * std::mem::size_of::<u32>()
            + self.terms.len() * std::mem::size_of::<TermMeta>()
            + self.palette_ids.len()
            + self.posting_codes.len()
    }

    pub(crate) fn allocation_rows(&self, name: &str) -> Vec<(String, usize, usize)> {
        let entries = [
            ("global_patterns", self.global_patterns.len() * 4),
            ("term_metadata", self.terms.len() * std::mem::size_of::<TermMeta>()),
            ("palette_ids", self.palette_ids.len()),
            ("posting_codes", self.posting_codes.len()),
        ];
        entries.into_iter().map(|(component, bytes)| {
            (format!("impact_{name}_{component}"), bytes, bytes)
        }).collect()
    }
}

impl ImpactTermDecoder<'_> {
    #[inline]
    pub(crate) fn decode(&self, ordinal: usize) -> Result<u32, String> {
        if ordinal >= self.posting_count {
            return Err("posting ordinal outside term list".into());
        }
        let local_id = if self.code_width == 0 {
            0
        } else {
            let bit = self.code_bit_offset + ordinal * self.code_width as usize;
            get_bits(self.posting_codes, bit, self.code_width)? as usize
        };
        crate::qs_access::decode(self.code_width, self.code_width != 0);
        if local_id >= self.palette_len {
            return Err("posting code refers outside local palette".into());
        }
        let global_id = if self.global_width == 0 {
            0
        } else {
            let bit = self.palette_bit_offset + local_id * self.global_width as usize;
            crate::qs_access::palette_id_read();
            get_bits(self.palette_ids, bit, self.global_width)? as usize
        };
        crate::qs_access::global_dictionary_read();
        self.global_patterns.get(global_id).copied()
            .ok_or_else(|| "palette entry refers outside global dictionary".into())
    }
}

#[derive(Clone, Debug, Default)]
pub(crate) struct ImpactStore {
    channels: [ImpactChannel; 5],
}

impl ImpactStore {
    pub(crate) fn new(channels: [ImpactChannel; 5]) -> Self {
        Self { channels }
    }

    pub(crate) fn decode(&self, channel: usize, term: usize, ordinal: usize, count: usize) -> Result<u32, String> {
        self.channels.get(channel).ok_or_else(|| "channel outside impact store".to_string())?
            .decode(term, ordinal, count)
    }

    pub(crate) fn term_decoder(
        &self,
        channel: usize,
        term: usize,
        count: usize,
    ) -> Result<ImpactTermDecoder<'_>, String> {
        self.channels.get(channel).ok_or_else(|| "channel outside impact store".to_string())?
            .term_decoder(term, count)
    }

    pub(crate) fn retained_bytes(&self) -> usize {
        self.channels.iter().map(ImpactChannel::retained_bytes).sum()
    }

    pub(crate) fn allocation_rows(&self) -> Vec<(String, usize, usize)> {
        let names = ["lexical", "alias", "morph", "stem", "compound"];
        self.channels.iter().zip(names).flat_map(|(store, name)| store.allocation_rows(name)).collect()
    }
}

fn width_for(cardinality: usize) -> u8 {
    if cardinality <= 1 { 0 } else { (usize::BITS - (cardinality - 1).leading_zeros()) as u8 }
}

fn bytes_for(bits: usize) -> usize {
    bits.saturating_add(7) / 8
}

fn put_bits(out: &mut [u8], offset: usize, value: u32, width: u8) -> Result<(), String> {
    if width > 32 || (width < 32 && value >= (1u32 << width)) {
        return Err("value does not fit declared bit width".into());
    }
    for bit in 0..width as usize {
        if value & (1 << bit) != 0 {
            let at = offset.checked_add(bit).ok_or_else(|| "bit offset overflow".to_string())?;
            let byte = out.get_mut(at / 8).ok_or_else(|| "truncated destination bit stream".to_string())?;
            *byte |= 1 << (at % 8);
        }
    }
    Ok(())
}

fn get_bits(input: &[u8], offset: usize, width: u8) -> Result<u32, String> {
    if width > 32 { return Err("declared bit width exceeds u32".into()); }
    if width == 0 {
        return Ok(0);
    }
    let start = offset / 8;
    let shift = offset % 8;
    let end_bit = offset
        .checked_add(width as usize)
        .ok_or_else(|| "bit offset overflow".to_string())?;
    let end = end_bit.div_ceil(8);
    let bytes = input.get(start..end).ok_or_else(|| "truncated bit stream".to_string())?;
    let mut word = 0u64;
    for (index, &byte) in bytes.iter().enumerate() {
        word |= u64::from(byte) << (index * 8);
    }
    let mask = (1u64 << width) - 1;
    Ok(((word >> shift) & mask) as u32)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrips_arbitrary_exact_float_patterns_and_partial_words() {
        let rows = vec![
            vec![0x0000_0000, 0x8000_0000, 0x0000_0001, 0x7f80_0000, 0xff80_0000,
                 0x7fc0_0001, 0x7fc0_0002, 0x3f80_0000, 0x3f80_0001, 0x3f80_0000],
            vec![0xdead_beef],
            vec![],
        ];
        let codec = ImpactChannel::from_rows(rows.clone()).unwrap();
        for (term, row) in rows.iter().enumerate() {
            for (ordinal, &bits) in row.iter().enumerate() {
                assert_eq!(codec.decode(term, ordinal, row.len()).unwrap(), bits);
            }
        }
        assert_eq!(std::mem::size_of::<TermMeta>(), 16);
        assert_eq!(codec.decode(1, 1, 1).unwrap_err(), "posting ordinal outside term list");
    }

    #[test]
    fn rejects_invalid_local_palette_reference_and_truncated_codes() {
        let rows = vec![vec![0x3f80_0000, 0x4000_0000, 0x3f80_0000]];
        let mut codec = ImpactChannel::from_rows(rows).unwrap();
        codec.terms[0].palette_len = 1;
        assert!(codec.decode(0, 1, 3).is_err());
        let mut truncated = ImpactChannel::from_rows(vec![vec![0x3f80_0000, 0x4000_0000]]).unwrap();
        truncated.posting_codes = Box::new([]);
        assert!(truncated.decode(0, 1, 2).is_err());
    }

    #[test]
    fn rejects_invalid_global_palette_reference() {
        let rows = vec![vec![0x3f80_0000, 0x4000_0000]];
        let mut codec = ImpactChannel::from_rows(rows).unwrap();
        codec.global_patterns = vec![codec.global_patterns[0]].into_boxed_slice();
        assert!(codec.decode(0, 1, 2).is_err());
    }

    #[test]
    fn rejects_mismatched_declared_lengths_and_exact_bit_boundaries() {
        let rows = vec![vec![0x3f80_0000, 0x4000_0000, 0x3f80_0000], vec![0x3f80_0000]];
        let mut codec = ImpactChannel::from_rows(rows).unwrap();
        assert!(codec.decode(0, 0, 4).is_err());

        codec.terms[0].code_bit_offset = u32::MAX;
        assert!(codec.decode(0, 0, 3).is_err());

        let mut truncated = ImpactChannel::from_rows(vec![vec![0x3f80_0000, 0x4000_0000]]).unwrap();
        truncated.posting_code_bit_len -= 1;
        assert!(truncated.decode(0, 1, 2).is_err());
    }
}
