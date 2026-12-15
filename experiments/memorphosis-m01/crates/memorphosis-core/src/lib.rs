pub mod anatomy;
pub mod gguf;
pub mod monoid;
pub mod physical_ir;
pub mod quant;
pub mod telemetry;

pub use monoid::{AttentionState, attention_reference_fp64};

pub use anatomy::{
    ExecutionPhase, LifetimeClass, MemoryAtlasSummary, ModelArchitecture, ObjectClassRecord,
    ResidencyTrajectoriesReport, ResidencyTrajectoryEntry, build_bonsai_memory_anatomy,
    build_residency_trajectories,
};
pub use gguf::{GgmlType, GgufFile, GgufTensorInfo, GgufValue, HadamardConfig};
pub use physical_ir::{
    ExecutionPlan, HardwareTarget, LifecyclePolicy, MutationRule, PhysicalObject, PhysicalOp,
    ResidencyTier, SufficiencyBoundary, WorkloadProfile, synthesize_execution_plan,
};
pub use quant::{
    PTQ1_0_BLOCK_BYTES, PTQ1_0_BLOCK_ELEMS, Q4_0_BLOCK_BYTES, Q4_0_BLOCK_ELEMS, Q8_1_BLOCK_BYTES,
    Q8_1_BLOCK_ELEMS, apply_gdn_v_perm, apply_hadamard_signs_1024,
    apply_inverse_hadamard_signs_1024, dequantize_ptq1_0_row, dequantize_q4_0_row,
    dot_ptq1_0_f32_scalar, fwht_1024_normalized, quantize_q4_0_row, quantize_q8_1_row,
    repack_ptq1_0_warp_coalesced,
};
pub use telemetry::{MachineAtlas, ParityReceipt, PredictionEntry, RawMeasurement};
