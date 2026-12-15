use std::sync::Arc;

use anyhow::{Result, bail};
use memorphosis_cpu::{CpuKvFormat, CpuPrefixKvCache, HEAD_DIM, N_FULL_LAYERS, N_KV_HEADS};
use memorphosis_cuda::{CudaApi, CudaStream, DevMem};

pub const DELTANET_CONV_FLOATS: usize = 3 * 10240; // 122,880 B/layer
pub const DELTANET_SSM_FLOATS: usize = 48 * 128 * 128; // 3,145,728 B/layer

pub struct LayerDeltaState {
    pub conv: DevMem, // [3, 10240] f32
    pub ssm: DevMem,  // [48, 128, 128] f32
}

pub struct LayerKvCache {
    pub k_f16: DevMem, // [max_gpu_kv, 4, 256] u16
    pub v_f16: DevMem, // [max_gpu_kv, 4, 256] u16
}

/// GPU/Host staged transactional snapshot of rolling DeltaNet + Conv states (`156.6 MB`) + sequence cursors.
pub struct GpuStageSnapshot {
    pub conv_stage: Vec<DevMem>,
    pub ssm_stage: Vec<DevMem>,
    pub mtp_k_stage: Option<DevMem>,
    pub mtp_v_stage: Option<DevMem>,
    pub committed_pos: usize,
    pub gpu_kv_len: usize,
    pub cpu_prefix_len: usize,
}

/// Host-RAM serialized session state for instant RAM checkpointing & cold resume parity.
#[derive(Clone)]
pub struct HostSessionSnapshot {
    pub committed_pos: usize,
    pub cpu_prefix_len: usize,
    pub conv_bytes: Vec<u8>,
    pub ssm_bytes: Vec<u8>,
    pub k_f16_bytes: Vec<u8>,
    pub v_f16_bytes: Vec<u8>,
}

pub struct InferenceState {
    pub api: Arc<CudaApi>,
    pub deltas: Vec<LayerDeltaState>,      // 48 layers
    pub kvs: Vec<LayerKvCache>,            // 16 layers
    pub mtp_kv: Option<LayerKvCache>,      // optional blk.64 KV
    pub max_gpu_kv: usize,
    pub pos: usize,
    pub gpu_kv_len: usize,
    pub cpu_prefix: Option<CpuPrefixKvCache>,
    pub stage: Option<GpuStageSnapshot>,
    pub total_state_vram_bytes: usize,
}

impl InferenceState {
    pub fn alloc(
        api: Arc<CudaApi>,
        max_gpu_kv: usize,
        alloc_mtp_kv: bool,
        alloc_gpu_stage: bool,
        cpu_prefix_fmt: Option<CpuKvFormat>,
    ) -> Result<Self> {
        let conv_bytes = DELTANET_CONV_FLOATS * 4;
        let ssm_bytes = DELTANET_SSM_FLOATS * 4;
        let kv_bytes = max_gpu_kv.max(1) * N_KV_HEADS * HEAD_DIM * 2;
        let mut total_vram = 0usize;

        let mut deltas = Vec::with_capacity(48);
        for _ in 0..48 {
            let conv = DevMem::alloc(Arc::clone(&api), conv_bytes)?;
            let ssm = DevMem::alloc(Arc::clone(&api), ssm_bytes)?;
            total_vram += conv_bytes + ssm_bytes;
            deltas.push(LayerDeltaState { conv, ssm });
        }

        let mut kvs = Vec::with_capacity(N_FULL_LAYERS);
        for _ in 0..N_FULL_LAYERS {
            let k_f16 = DevMem::alloc(Arc::clone(&api), kv_bytes)?;
            let v_f16 = DevMem::alloc(Arc::clone(&api), kv_bytes)?;
            total_vram += kv_bytes * 2;
            kvs.push(LayerKvCache { k_f16, v_f16 });
        }

        let mtp_kv = if alloc_mtp_kv {
            let k_f16 = DevMem::alloc(Arc::clone(&api), kv_bytes)?;
            let v_f16 = DevMem::alloc(Arc::clone(&api), kv_bytes)?;
            total_vram += kv_bytes * 2;
            Some(LayerKvCache { k_f16, v_f16 })
        } else {
            None
        };

        let stage = if alloc_gpu_stage {
            let mut conv_stage = Vec::with_capacity(48);
            let mut ssm_stage = Vec::with_capacity(48);
            for _ in 0..48 {
                conv_stage.push(DevMem::alloc(Arc::clone(&api), conv_bytes)?);
                ssm_stage.push(DevMem::alloc(Arc::clone(&api), ssm_bytes)?);
                total_vram += conv_bytes + ssm_bytes;
            }
            let (mtp_k_stage, mtp_v_stage) = if alloc_mtp_kv {
                total_vram += kv_bytes * 2;
                (
                    Some(DevMem::alloc(Arc::clone(&api), kv_bytes)?),
                    Some(DevMem::alloc(Arc::clone(&api), kv_bytes)?),
                )
            } else {
                (None, None)
            };
            Some(GpuStageSnapshot {
                conv_stage,
                ssm_stage,
                mtp_k_stage,
                mtp_v_stage,
                committed_pos: 0,
                gpu_kv_len: 0,
                cpu_prefix_len: 0,
            })
        } else {
            None
        };

        let cpu_prefix = cpu_prefix_fmt.map(|fmt| CpuPrefixKvCache::new(fmt, N_FULL_LAYERS, N_KV_HEADS, HEAD_DIM));

        Ok(Self {
            api,
            deltas,
            kvs,
            mtp_kv,
            max_gpu_kv,
            pos: 0,
            gpu_kv_len: 0,
            cpu_prefix,
            stage,
            total_state_vram_bytes: total_vram,
        })
    }

    pub fn reset(&mut self, stream: &CudaStream) -> Result<()> {
        for d in &self.deltas {
            unsafe {
                memorphosis_cuda::driver::check_cuda(
                    (self.api.cuda_memset_async)(d.conv.ptr, 0, d.conv.bytes, stream.raw),
                    "memset conv",
                )?;
                memorphosis_cuda::driver::check_cuda(
                    (self.api.cuda_memset_async)(d.ssm.ptr, 0, d.ssm.bytes, stream.raw),
                    "memset ssm",
                )?;
            }
        }
        stream.sync()?;
        self.pos = 0;
        self.gpu_kv_len = 0;
        if let Some(cpu) = &mut self.cpu_prefix {
            cpu.truncate(0);
        }
        Ok(())
    }

    /// Snapshots all 48 DeltaNet + Conv states and sequence cursors to GPU staging buffers (~0.22 ms D2D).
    pub fn snapshot_to_stage(&mut self, stream: &CudaStream) -> Result<()> {
        let Some(stage) = &mut self.stage else {
            bail!("GPU transactional stage not allocated");
        };
        for (i, d) in self.deltas.iter().enumerate() {
            stage.conv_stage[i].copy_d2d_async(d.conv.ptr, d.conv.bytes, stream.raw)?;
            stage.ssm_stage[i].copy_d2d_async(d.ssm.ptr, d.ssm.bytes, stream.raw)?;
        }
        stage.committed_pos = self.pos;
        stage.gpu_kv_len = self.gpu_kv_len;
        stage.cpu_prefix_len = self.cpu_prefix.as_ref().map(|c| c.n_tokens).unwrap_or(0);
        stream.sync()
    }

    /// Restores exact byte-identical DeltaNet + Conv + KV cursors from GPU staging (`0` or partial verify accept).
    pub fn restore_from_stage(&mut self, stream: &CudaStream) -> Result<()> {
        let Some(stage) = &self.stage else {
            bail!("GPU transactional stage not allocated");
        };
        for (i, d) in self.deltas.iter().enumerate() {
            d.conv.copy_d2d_async(stage.conv_stage[i].ptr, d.conv.bytes, stream.raw)?;
            d.ssm.copy_d2d_async(stage.ssm_stage[i].ptr, d.ssm.bytes, stream.raw)?;
        }
        self.pos = stage.committed_pos;
        self.gpu_kv_len = stage.gpu_kv_len;
        if let Some(cpu) = &mut self.cpu_prefix {
            cpu.truncate(stage.cpu_prefix_len);
        }
        stream.sync()
    }

    /// Exports full rolling + KV state to host RAM (`Pinned/HostSessionSnapshot`) for session suspend/park.
    pub fn export_host_snapshot(&self, stream: &CudaStream) -> Result<HostSessionSnapshot> {
        stream.sync()?;
        let conv_per = DELTANET_CONV_FLOATS * 4;
        let ssm_per = DELTANET_SSM_FLOATS * 4;
        let mut conv_bytes = vec![0u8; 48 * conv_per];
        let mut ssm_bytes = vec![0u8; 48 * ssm_per];
        for (i, d) in self.deltas.iter().enumerate() {
            d.conv.copy_d2h(&mut conv_bytes[i * conv_per..(i + 1) * conv_per])?;
            d.ssm.copy_d2h(&mut ssm_bytes[i * ssm_per..(i + 1) * ssm_per])?;
        }
        let used_kv_bytes = self.gpu_kv_len * N_KV_HEADS * HEAD_DIM * 2;
        let mut k_f16_bytes = vec![0u8; N_FULL_LAYERS * used_kv_bytes];
        let mut v_f16_bytes = vec![0u8; N_FULL_LAYERS * used_kv_bytes];
        if used_kv_bytes > 0 {
            for (i, kv) in self.kvs.iter().enumerate() {
                unsafe {
                    memorphosis_cuda::driver::check_cuda(
                        (self.api.cuda_memcpy)(
                            k_f16_bytes[i * used_kv_bytes..].as_mut_ptr() as *mut std::ffi::c_void,
                            kv.k_f16.ptr,
                            used_kv_bytes,
                            memorphosis_cuda::driver::CUDA_MEMCPY_DEVICE_TO_HOST,
                        ),
                        "export k_f16",
                    )?;
                    memorphosis_cuda::driver::check_cuda(
                        (self.api.cuda_memcpy)(
                            v_f16_bytes[i * used_kv_bytes..].as_mut_ptr() as *mut std::ffi::c_void,
                            kv.v_f16.ptr,
                            used_kv_bytes,
                            memorphosis_cuda::driver::CUDA_MEMCPY_DEVICE_TO_HOST,
                        ),
                        "export v_f16",
                    )?;
                }
            }
        }
        Ok(HostSessionSnapshot {
            committed_pos: self.pos,
            cpu_prefix_len: self.cpu_prefix.as_ref().map(|c| c.n_tokens).unwrap_or(0),
            conv_bytes,
            ssm_bytes,
            k_f16_bytes,
            v_f16_bytes,
        })
    }

    pub fn import_host_snapshot(&mut self, snap: &HostSessionSnapshot, stream: &CudaStream) -> Result<()> {
        let conv_per = DELTANET_CONV_FLOATS * 4;
        let ssm_per = DELTANET_SSM_FLOATS * 4;
        for (i, d) in self.deltas.iter().enumerate() {
            d.conv.copy_h2d(&snap.conv_bytes[i * conv_per..(i + 1) * conv_per])?;
            d.ssm.copy_h2d(&snap.ssm_bytes[i * ssm_per..(i + 1) * ssm_per])?;
        }
        self.gpu_kv_len = snap.committed_pos.saturating_sub(snap.cpu_prefix_len);
        if self.gpu_kv_len > self.max_gpu_kv {
            bail!("snapshot gpu_kv_len {} exceeds max_gpu_kv {}", self.gpu_kv_len, self.max_gpu_kv);
        }
        let used_kv_bytes = self.gpu_kv_len * N_KV_HEADS * HEAD_DIM * 2;
        if used_kv_bytes > 0 {
            for (i, kv) in self.kvs.iter().enumerate() {
                unsafe {
                    memorphosis_cuda::driver::check_cuda(
                        (self.api.cuda_memcpy)(
                            kv.k_f16.ptr,
                            snap.k_f16_bytes[i * used_kv_bytes..].as_ptr() as *const std::ffi::c_void,
                            used_kv_bytes,
                            memorphosis_cuda::driver::CUDA_MEMCPY_HOST_TO_DEVICE,
                        ),
                        "import k_f16",
                    )?;
                    memorphosis_cuda::driver::check_cuda(
                        (self.api.cuda_memcpy)(
                            kv.v_f16.ptr,
                            snap.v_f16_bytes[i * used_kv_bytes..].as_ptr() as *const std::ffi::c_void,
                            used_kv_bytes,
                            memorphosis_cuda::driver::CUDA_MEMCPY_HOST_TO_DEVICE,
                        ),
                        "import v_f16",
                    )?;
                }
            }
        }
        self.pos = snap.committed_pos;
        stream.sync()
    }
}
