use std::cmp::Ordering;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash)]
pub struct Fraction {
    pub num: i128,
    pub den: i128,
}
impl Fraction {
    pub fn new(mut num: i128, mut den: i128) -> Result<Self, &'static str> {
        if den == 0 {
            return Err("zero denominator");
        }
        if den < 0 {
            num = num.checked_neg().ok_or("fraction sign overflow")?;
            den = den.checked_neg().ok_or("fraction denominator overflow")?;
        }
        let g = gcd(num.unsigned_abs(), den as u128) as i128;
        Ok(Self {
            num: num / g,
            den: den / g,
        })
    }
    pub fn cmp(self, other: Self) -> Result<Ordering, &'static str> {
        let a = self
            .num
            .checked_mul(other.den)
            .ok_or("fraction comparison overflow")?;
        let b = other
            .num
            .checked_mul(self.den)
            .ok_or("fraction comparison overflow")?;
        Ok(a.cmp(&b))
    }
    pub fn midpoint(self, other: Self) -> Result<Self, &'static str> {
        let n = self
            .num
            .checked_mul(other.den)
            .and_then(|x| {
                other
                    .num
                    .checked_mul(self.den)
                    .and_then(|y| x.checked_add(y))
            })
            .ok_or("midpoint numerator overflow")?;
        let d = self
            .den
            .checked_mul(other.den)
            .and_then(|x| x.checked_mul(2))
            .ok_or("midpoint denominator overflow")?;
        Self::new(n, d)
    }
}
fn gcd(mut a: u128, mut b: u128) -> u128 {
    while b != 0 {
        let r = a % b;
        a = b;
        b = r;
    }
    a.max(1)
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct AtlasCell {
    pub left: Option<Fraction>,
    pub right: Option<Fraction>,
    pub top_k: Vec<usize>,
    pub cell_kind: String,
}
impl serde::Serialize for Fraction {
    fn serialize<S>(&self, s: S) -> Result<S::Ok, S::Error>
    where
        S: serde::Serializer,
    {
        serde::Serialize::serialize(&(self.num, self.den), s)
    }
}

pub fn exact_line_atlas(
    vectors: &[Vec<i64>],
    q0: &[i64],
    direction: &[i64],
    min: Fraction,
    max: Fraction,
    k: usize,
) -> Result<Vec<AtlasCell>, &'static str> {
    if vectors.is_empty()
        || vectors.len() > 64
        || vectors.iter().any(|v| v.len() != q0.len())
        || q0.len() != direction.len()
        || k == 0
        || k > vectors.len()
    {
        return Err("atlas input outside bounded contract");
    }
    if min.cmp(max)? == Ordering::Greater {
        return Err("reversed atlas interval");
    }
    let intercepts: Vec<i128> = vectors
        .iter()
        .map(|v| dot(v, q0))
        .collect::<Result<_, _>>()?;
    let slopes: Vec<i128> = vectors
        .iter()
        .map(|v| dot(v, direction))
        .collect::<Result<_, _>>()?;
    let mut points = vec![min, max];
    for i in 0..vectors.len() {
        for j in i + 1..vectors.len() {
            let den = slopes[i] - slopes[j];
            if den == 0 {
                continue;
            }
            let point = Fraction::new(intercepts[j] - intercepts[i], den)?;
            if point.cmp(min)? != Ordering::Less && point.cmp(max)? != Ordering::Greater {
                points.push(point);
            }
        }
    }
    points.sort_by(|a, b| a.cmp(*b).unwrap_or(Ordering::Equal));
    points.dedup();
    let mut cells = Vec::with_capacity(points.len() * 2);
    for (i, &point) in points.iter().enumerate() {
        cells.push(AtlasCell {
            left: Some(point),
            right: Some(point),
            top_k: rank_at(&intercepts, &slopes, point, k)?,
            cell_kind: "boundary_point_inclusive_id_tie".into(),
        });
        if let Some(&right) = points.get(i + 1) {
            let mid = point.midpoint(right)?;
            cells.push(AtlasCell {
                left: Some(point),
                right: Some(right),
                top_k: rank_at(&intercepts, &slopes, mid, k)?,
                cell_kind: "open_interval".into(),
            });
        }
    }
    Ok(cells)
}
fn dot(a: &[i64], b: &[i64]) -> Result<i128, &'static str> {
    a.iter().zip(b).try_fold(0i128, |s, (&x, &y)| {
        s.checked_add(i128::from(x) * i128::from(y))
            .ok_or("atlas dot overflow")
    })
}
fn rank_at(
    intercepts: &[i128],
    slopes: &[i128],
    t: Fraction,
    k: usize,
) -> Result<Vec<usize>, &'static str> {
    let mut ranks = Vec::with_capacity(intercepts.len());
    for i in 0..intercepts.len() {
        let score = intercepts[i]
            .checked_mul(t.den)
            .and_then(|x| slopes[i].checked_mul(t.num).and_then(|y| x.checked_add(y)))
            .ok_or("atlas score overflow")?;
        ranks.push((i, score));
    }
    ranks.sort_unstable_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    Ok(ranks.into_iter().take(k).map(|(i, _)| i).collect())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn preserves_boundary_ties_and_open_cells() {
        let v = vec![vec![2, 0], vec![0, 2], vec![1, 1]];
        let cells = exact_line_atlas(
            &v,
            &[0, 0],
            &[1, -1],
            Fraction::new(-2, 1).unwrap(),
            Fraction::new(2, 1).unwrap(),
            1,
        )
        .unwrap();
        assert!(
            cells
                .iter()
                .any(|c| c.cell_kind.starts_with("boundary") && c.top_k == vec![0])
        );
        assert!(cells.len() >= 3);
    }
}
