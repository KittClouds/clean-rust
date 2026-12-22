#ifndef BIONIC_NLI_COMMON_GLSL
#define BIONIC_NLI_COMMON_GLSL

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

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufU16 {
    uint16_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 1) readonly buffer CBufU8 {
    uint8_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 1) readonly buffer CBufI8 {
    int8_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) readonly buffer CBufU32 {
    uint32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 4) readonly buffer CBufI32 {
    int32_t v[];
};

layout(buffer_reference, scalar, buffer_reference_align = 2) readonly buffer CBufQ8_0 {
    float16_t d;
    int8_t    qs[32];
};

// Shared-memory 256-point FWHT helper (1/sqrt(256) = 1/16 scaling).
// Must operate DIRECTLY on a `shared` array (NEVER `inout float s[256]`, which is copy-in/copy-out in GLSL!).
#define FWHT_256_SHARED_INPLACE(SBUF, TID) \
    do { \
        for (uint _h = 1u; _h < 256u; _h <<= 1) { \
            if ((TID) < 128u) { \
                uint _pair = ((TID) & ~(_h - 1u)) * 2u + ((TID) & (_h - 1u)); \
                float _a = (SBUF)[_pair]; \
                float _b = (SBUF)[_pair + _h]; \
                (SBUF)[_pair]      = _a + _b; \
                (SBUF)[_pair + _h] = _a - _b; \
            } \
            barrier(); \
        } \
        (SBUF)[TID] *= 0.0625; \
        barrier(); \
    } while (false)

#endif
