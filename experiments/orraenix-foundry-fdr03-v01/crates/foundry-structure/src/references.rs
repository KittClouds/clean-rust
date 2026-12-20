/// 28-byte compact C-layout reference occurrence with explicit resolution level.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ReferenceRecord {
    pub name_id: u32,
    pub qualifier_id: u32,
    pub enclosing_symbol_id: u32,
    pub content_id: u32,
    pub start_byte: u32,
    pub end_byte: u32,
    pub kind: u8,
    pub resolution: u8,
    pub _reserved: u16,
}
const _: () = assert!(std::mem::size_of::<ReferenceRecord>() == 28);

/// 20-byte compact C-layout relationship candidate for downstream Pharos graph construction.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RelationCandidateRecord {
    pub src_symbol_id: u32,
    pub target_name_id: u32,
    pub qualifier_id: u32,
    pub content_id: u32,
    pub kind: u16,
    pub resolution: u8,
    pub _reserved: u8,
}
const _: () = assert!(std::mem::size_of::<RelationCandidateRecord>() == 20);
