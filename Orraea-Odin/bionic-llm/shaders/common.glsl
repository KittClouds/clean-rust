#ifndef BIONIC_LLM_COMMON_GLSL
#define BIONIC_LLM_COMMON_GLSL

#extension GL_EXT_buffer_reference : require
#extension GL_EXT_buffer_reference2 : require
#extension GL_EXT_scalar_block_layout : require
#extension GL_EXT_shader_explicit_arithmetic_types_float16 : require
#extension GL_EXT_shader_explicit_arithmetic_types_int8 : require
#extension GL_EXT_shader_explicit_arithmetic_types_int16 : require
#extension GL_EXT_shader_explicit_arithmetic_types_int32 : require
#extension GL_EXT_shader_explicit_arithmetic_types_int64 : require
#extension GL_EXT_shader_8bit_storage : require
#extension GL_EXT_shader_16bit_storage : require
#extension GL_EXT_integer_dot_product : require
#extension GL_KHR_shader_subgroup_basic : require
#extension GL_KHR_shader_subgroup_arithmetic : require

layout(buffer_reference, scalar, buffer_reference_align = 4) buffer BufF32 {
    float v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) readonly buffer CBufF32 {
    float v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufF16 {
    float16_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) buffer BufI32 {
    int32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) readonly buffer CBufU32 {
    uint32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufU16 {
    uint16_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 1) readonly buffer CBufU8 {
    uint8_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 1) readonly buffer CBufI8 {
    int8_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) buffer BufQ8_1 {
    float16_t d;
    float16_t s;
    int8_t    qs[32];
};

// GGML block structs (packed scalar layout, byte-exact)
layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufQ8_0 {
    float16_t d;
    int8_t    qs[32];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufQ4_0 {
    float16_t d;
    uint8_t   qs[16];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufQ4_K {
    float16_t d;
    float16_t dmin;
    uint8_t   scales[12];
    uint8_t   qs[128];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufQ6_K {
    uint8_t   ql[128];
    uint8_t   qh[64];
    int8_t    scales[16];
    float16_t d;
};

// Read a little-endian uint32 from an arbitrary 2-byte aligned address safely.
uint load_u32_a2(uint64_t addr) {
    CBufU16 p = CBufU16(addr);
    return uint(p.v[0]) | (uint(p.v[1]) << 16);
}

// Read a little-endian uint32 from a 4-byte aligned address.
uint load_u32_a4(uint64_t addr) {
    CBufU32 p = CBufU32(addr);
    return p.v[0];
}

// Pack 4 signed/unsigned byte lanes into int32 for dotPacked4x8EXT.
int pack4_u8(uint b0, uint b1, uint b2, uint b3) {
    return int((b0 & 0xFFu) | ((b1 & 0xFFu) << 8) | ((b2 & 0xFFu) << 16) | ((b3 & 0xFFu) << 24));
}

// Exact GGML Q4_K 6-bit scale & min unpacking (j in 0..7).
void get_scale_min_k4(uint j, uint64_t scales_addr, out uint sc, out uint m) {
    CBufU8 s = CBufU8(scales_addr);
    if (j < 4u) {
        sc = uint(s.v[j]) & 63u;
        m  = uint(s.v[j + 4u]) & 63u;
    } else {
        sc = (uint(s.v[j + 4u]) & 0x0Fu) | ((uint(s.v[j - 4u]) >> 6) << 4);
        m  = (uint(s.v[j + 4u]) >> 4)    | ((uint(s.v[j])      >> 6) << 4);
    }
}

#endif
