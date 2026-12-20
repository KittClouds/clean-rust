use serde::Serialize;

#[derive(Clone, Copy, Debug, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Geometry {
    Isotropic = 0,
    Clustered = 1,
    Anisotropic = 2,
    NearTied = 3,
}

impl Geometry {
    pub const ALL: [Self; 4] = [
        Self::Isotropic,
        Self::Clustered,
        Self::Anisotropic,
        Self::NearTied,
    ];

    pub fn id(self) -> &'static str {
        match self {
            Self::Isotropic => "isotropic",
            Self::Clustered => "clustered",
            Self::Anisotropic => "anisotropic",
            Self::NearTied => "near_tied",
        }
    }

    pub fn seed(self, rows: usize) -> u64 {
        20_261_204 + rows as u64 + self as u64
    }
}

struct Rng(u64);

impl Rng {
    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn unit(&mut self) -> f64 {
        ((self.next_u64() >> 11) as f64 + 0.5) / ((1u64 << 53) as f64)
    }

    fn normal(&mut self) -> f32 {
        let radius = (-2.0 * self.unit().ln()).sqrt();
        let angle = std::f64::consts::TAU * self.unit();
        (radius * angle.cos()) as f32
    }
}

/// Mirrors II-02A V03's deterministic fixture generator without any model or
/// corpus access. Its source file is bound in SOURCE-MANIFEST.json.
pub fn make_vectors(geometry: Geometry, rows: usize, dimension: usize) -> Vec<f32> {
    let mut rng = Rng(geometry.seed(rows));
    let mut centers = Vec::new();
    if matches!(geometry, Geometry::Clustered) {
        for _ in 0..16 {
            let mut center = (0..dimension).map(|_| rng.normal()).collect::<Vec<_>>();
            normalize(&mut center);
            centers.push(center);
        }
    }
    let mut vectors = Vec::with_capacity(rows * dimension);
    for row_idx in 0..rows {
        let start = vectors.len();
        match geometry {
            Geometry::Clustered => {
                let center = &centers[row_idx % centers.len()];
                for center_value in center {
                    vectors.push(*center_value * 2.0 + rng.normal() * 0.25);
                }
            }
            Geometry::Anisotropic => {
                for column in 0..dimension {
                    let weight = 1.0 / (1.0 + 7.0 * column as f32 / dimension as f32);
                    vectors.push(rng.normal() * weight);
                }
            }
            Geometry::Isotropic | Geometry::NearTied => {
                vectors.extend((0..dimension).map(|_| rng.normal()));
            }
        }
        normalize(&mut vectors[start..]);
    }
    if matches!(geometry, Geometry::NearTied) && rows > 1 {
        let first = vectors[..dimension].to_vec();
        vectors[dimension..2 * dimension].copy_from_slice(&first);
    }
    vectors
}

pub fn hash_vectors(values: &[f32]) -> String {
    let mut hash = blake3::Hasher::new();
    for value in values {
        hash.update(&value.to_bits().to_le_bytes());
    }
    hash.finalize().to_hex().to_string()
}

fn normalize(values: &mut [f32]) {
    let norm = values
        .iter()
        .map(|x| f64::from(*x) * f64::from(*x))
        .sum::<f64>()
        .sqrt();
    if norm > 0.0 {
        let inv = (1.0 / norm) as f32;
        for value in values {
            *value *= inv;
        }
    }
}
