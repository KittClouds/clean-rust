#ifndef BIONIC_AUDIO_COMMON_GLSL
#define BIONIC_AUDIO_COMMON_GLSL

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

layout(buffer_reference, scalar, buffer_reference_align = 4) readonly buffer CBufI32 {
    int32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) buffer BufU32 {
    uint32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) readonly buffer CBufU32 {
    uint32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufU16 {
    uint16_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 8) readonly buffer CBufU64 {
    uint64_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) buffer BufQ8_1 {
    float16_t d;
    float16_t s;
    int8_t    qs[32];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufQ8_0 {
    float16_t d;
    int8_t    qs[32];
};

uint load_u32_a2(uint64_t addr) {
    CBufU16 p = CBufU16(addr);
    return uint(p.v[0]) | (uint(p.v[1]) << 16);
}

uint load_u32_a4(uint64_t addr) {
    CBufU32 p = CBufU32(addr);
    return p.v[0];
}

int pack4_u8(uint b0, uint b1, uint b2, uint b3) {
    return int((b0 & 0xFFu) | ((b1 & 0xFFu) << 8) | ((b2 & 0xFFu) << 16) | ((b3 & 0xFFu) << 24));
}

#endif
