#extension GL_EXT_shader_explicit_arithmetic_types_int64 : require
#extension GL_KHR_shader_subgroup_arithmetic : require
// Shared by the four games: the same numbers as src/reference.odin. The counts of a subgroup are added up first, so that
// thousands of worlds do not queue for one address.
layout(local_size_x = 64) in;
layout(std430, binding = 0) readonly buffer Wires { uint wires[]; }; // 14 units for size * 2 + wiring
layout(std430, binding = 1) readonly buffer Unused { uint unused_in[]; };
layout(std430, binding = 2) buffer Tally { uint tally[]; };         // good, covered, uncovered, digest, worlds per cell
layout(push_constant) uniform PC { uint n, id, factors, base, slot, p4, p5, p6; } pc;

uint64_t state;
uint64_t fmix(uint64_t z) {
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL;
    return z ^ (z >> 31);
}
uint64_t next() { state += 0x9E3779B97F4A7C15UL; return fmix(state); }
uint below(uint n) { return uint(((next() >> 32) * uint64_t(n)) >> 32); }
uint other(uint n, uint taken) { uint l; do { l = below(n); } while (((taken >> l) & 1u) != 0u); return l; }
uint many(uint64_t v) { uvec2 p = unpack32(v); return uint(bitCount(p.x) + bitCount(p.y)); }
uint64_t wrong_labels(uint level) {
    if (level == 0u) return 0UL;
    uint64_t a = next(), b = next();
    if (level == 2u) return a & b;
    uint64_t c = next();
    return level == 1u ? a & b & c : a & (b | c);
}
uint factor(uint i) { return (pc.factors >> (4u * i)) & 15u; }

bool good = false, covered = false;
uint extra = 0u;
void game();

void main() {
    uint i = gl_GlobalInvocationID.x;
    uint world = pc.base + i;
    bool on = i < pc.n;
    uint digest = 0u;
    if (on) {
        state = fmix(((uint64_t(pc.id) << 32) | uint64_t(world)) + 0x4E41504B494E3031UL);
        game();
        digest = uint(fmix((uint64_t(world) << 32) | uint64_t((extra << 1) | uint(good))) & 0xFFFFFFFFUL);
    }
    uint g = subgroupAdd(uint(good)), c = subgroupAdd(uint(covered)), u = subgroupAdd(uint(COUNTS_COVER && good && !covered));
    uint d = subgroupAdd(digest), w = subgroupAdd(uint(on));
    if (subgroupElect()) {
        uint at = pc.slot * 5u;
        atomicAdd(tally[at], g); atomicAdd(tally[at + 1u], c); atomicAdd(tally[at + 2u], u);
        atomicAdd(tally[at + 3u], d); atomicAdd(tally[at + 4u], w);
    }
}
