//! Lazy engine enrollment: a CPU-only session never requires a Breeze model.
use super::{voices::VoiceSpec, Config};
use phoenix_reader_session::{NarrationPlan, VoiceChoice};
use phoenix_tts_native::{
    supertonic::{SupertonicBundle, SupertonicProvider},
    Bundle, Cancellation, Engine, NativeProvider, VoiceAsset,
};
use std::{path::PathBuf, time::Duration};
#[derive(serde::Deserialize)]
pub struct CpuConfig {
    pub runner: PathBuf,
    pub models: PathBuf,
}
#[derive(Clone, serde::Deserialize)]
pub struct QwenConfig {
    pub worker: PathBuf,
    pub talker: PathBuf,
    pub codec: PathBuf,
}
impl QwenConfig {
    fn open(&self, cancel: &Cancellation) -> anyhow::Result<Bundle> {
        Ok(Bundle::open_qwen(
            &self.worker,
            &self.talker,
            &self.codec,
            cancel,
        )?)
    }
}
pub struct Bundles {
    pub gpu: Option<Bundle>,
    pub cpu: Option<SupertonicBundle>,
}
impl Bundles {
    pub fn open(
        config: &Config,
        used: &[&VoiceSpec],
        cancel: &Cancellation,
    ) -> anyhow::Result<Self> {
        let gpu = match gpu_engine_for(used)? {
            Some(Engine::Qwen) => Some(
                config
                    .qwen
                    .as_ref()
                    .ok_or_else(|| anyhow::anyhow!("Install the Qwen runtime to use this voice"))?
                    .open(cancel)?,
            ),
            Some(Engine::Breeze) => Some(Bundle::open_cancellable(
                &config.worker,
                &config.model,
                &config.dll_directory,
                cancel,
            )?),
            None => None,
        };
        let cpu = if used.iter().any(|v| v.supertonic_style.is_some()) {
            let cpu = config.supertonic.as_ref().ok_or_else(|| {
                anyhow::anyhow!("Install the Supertonic CPU runtime to use this voice")
            })?;
            Some(SupertonicBundle::open(&cpu.runner, &cpu.models, cancel)?)
        } else {
            None
        };
        Ok(Self { gpu, cpu })
    }
    pub fn for_plan(
        config: &Config,
        plan: &NarrationPlan,
        selected: Option<VoiceChoice>,
        cancel: &Cancellation,
    ) -> anyhow::Result<Self> {
        let narrator = selected
            .or_else(|| config.cast.as_ref().map(|c| c.narrator))
            .unwrap_or(VoiceChoice::of(&config.voices[0].profile)?);
        let mut used = Vec::new();
        let choices = config
            .voices
            .iter()
            .map(|v| VoiceChoice::of(&v.profile))
            .collect::<Result<Vec<_>, _>>()?;
        for segment in &plan.spec().segments {
            let choice = config
                .cast
                .as_ref()
                .map(|c| {
                    c.resolve_with_narrator(segment.source, narrator)
                        .map(|(voice, _)| voice)
                })
                .transpose()?
                .unwrap_or(narrator);
            let index = choices
                .iter()
                .position(|c| *c == choice)
                .ok_or_else(|| anyhow::anyhow!("An assigned voice is missing"))?;
            let spec = &config.voices[index];
            if !used.iter().any(|v: &&VoiceSpec| std::ptr::eq(*v, spec)) {
                used.push(spec);
            }
        }
        Self::open(config, &used, cancel)
    }
    pub fn identity(
        &self,
        spec: &VoiceSpec,
        instruction: &str,
        asset: Option<&VoiceAsset>,
    ) -> anyhow::Result<phoenix_tts_contract::SynthesisIdentity> {
        if let Some(style) = &spec.supertonic_style {
            anyhow::ensure!(
                asset.is_none() && spec.profile.reference.is_none(),
                "CPU voices cannot use Breeze references"
            );
            Ok(self
                .cpu
                .as_ref()
                .ok_or_else(|| anyhow::anyhow!("CPU engine not enrolled"))?
                .identity(style, 1_440_000)?)
        } else {
            let bundle = self
                .gpu
                .as_ref()
                .ok_or_else(|| anyhow::anyhow!("GPU engine not enrolled"))?;
            anyhow::ensure!(
                bundle.engine()
                    == if spec.qwen {
                        Engine::Qwen
                    } else {
                        Engine::Breeze
                    },
                "Voice engine does not match the enrolled GPU provider"
            );
            if spec.qwen {
                anyhow::ensure!(
                    asset.is_some() && instruction.is_empty(),
                    "Qwen voices require a saved clone and do not accept directions"
                );
            }
            Ok(match asset {
                Some(asset) => asset.identity(bundle, instruction, spec.profile.seed, 1_440_000)?,
                None => bundle.identity(instruction, spec.profile.seed, 1_440_000)?,
            })
        }
    }
}

fn gpu_engine_for(used: &[&VoiceSpec]) -> anyhow::Result<Option<Engine>> {
    anyhow::ensure!(
        used.iter()
            .all(|voice| !(voice.qwen && voice.supertonic_style.is_some())),
        "Voice cannot use both Qwen and Supertonic"
    );
    let uses_breeze = used
        .iter()
        .any(|voice| voice.supertonic_style.is_none() && !voice.qwen);
    let uses_qwen = used.iter().any(|voice| voice.qwen);
    anyhow::ensure!(
        !(uses_breeze && uses_qwen),
        "This book mixes Breeze and Qwen voices. Use one GPU engine per book."
    );
    Ok(if uses_qwen {
        Some(Engine::Qwen)
    } else if uses_breeze {
        Some(Engine::Breeze)
    } else {
        None
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gpu_selection_routes_saved_qwen_and_rejects_mixed_gpu_catalogs() {
        let breeze = VoiceSpec::default();
        let mut qwen = VoiceSpec::default();
        qwen.qwen = true;
        let mut cpu = VoiceSpec::default();
        cpu.supertonic_style = Some("F1".into());

        assert_eq!(gpu_engine_for(&[&qwen, &cpu]).unwrap(), Some(Engine::Qwen));
        assert_eq!(gpu_engine_for(&[&cpu]).unwrap(), None);
        assert_eq!(gpu_engine_for(&[&breeze]).unwrap(), Some(Engine::Breeze));
        assert!(gpu_engine_for(&[&breeze, &qwen]).is_err());
    }
}

pub struct Providers {
    pub gpu: Option<NativeProvider>,
    pub cpu: Option<SupertonicProvider>,
}
impl Providers {
    pub fn new(bundles: Bundles, storage: PathBuf) -> anyhow::Result<Self> {
        Ok(Self {
            gpu: bundles
                .gpu
                .map(|b| NativeProvider::new(b, Duration::from_secs(240), Duration::from_secs(120)))
                .transpose()?,
            cpu: bundles
                .cpu
                .map(|b| SupertonicProvider::new(b, storage.join("supertonic-jobs")))
                .transpose()?,
        })
    }
}
