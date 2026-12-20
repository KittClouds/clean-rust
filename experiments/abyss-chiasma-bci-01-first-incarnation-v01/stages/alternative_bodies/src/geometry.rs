use num_bigint::BigInt;
use num_rational::BigRational;
use num_traits::{One, Signed, Zero};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::BTreeSet;

type Rat = BigRational;
type Point = [Rat; 2];
type Constraint = [i64; 3];

#[derive(Clone, Debug, Deserialize)]
pub struct GeometryPopulation {
    pub models: Vec<GeometryModel>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct GeometryModel {
    pub id: String,
    pub map_rank: u8,
    pub matrix: [[i64; 2]; 2],
    pub offset: [i64; 2],
    pub post_receipt: [i64; 3],
    pub direction: [i64; 2],
    pub components: Vec<GeometryComponent>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct GeometryComponent {
    pub constraints: Vec<Constraint>,
}

fn rat(value: i64) -> Rat {
    Rat::from_integer(BigInt::from(value))
}

fn rat_s(value: &str) -> Result<Rat, String> {
    if let Some((n, d)) = value.split_once('/') {
        let n = n.parse::<BigInt>().map_err(|e| e.to_string())?;
        let d = d.parse::<BigInt>().map_err(|e| e.to_string())?;
        if d.is_zero() {
            return Err("zero rational denominator".into());
        }
        Ok(Rat::new(n, d))
    } else {
        Ok(Rat::from_integer(
            value.parse::<BigInt>().map_err(|e| e.to_string())?,
        ))
    }
}

fn show(value: &Rat) -> String {
    if value.denom().is_one() {
        value.numer().to_string()
    } else {
        format!("{}/{}", value.numer(), value.denom())
    }
}

fn det(a: [i64; 2], b: [i64; 2]) -> i128 {
    i128::from(a[0]) * i128::from(b[1]) - i128::from(a[1]) * i128::from(b[0])
}

fn pair_intersection(a: Constraint, b: Constraint) -> Option<Point> {
    let d = det([a[0], a[1]], [b[0], b[1]]);
    if d == 0 {
        return None;
    }
    let d = BigInt::from(d);
    let x_n = BigInt::from(a[2]) * BigInt::from(b[1]) - BigInt::from(a[1]) * BigInt::from(b[2]);
    let y_n = BigInt::from(a[0]) * BigInt::from(b[2]) - BigInt::from(a[2]) * BigInt::from(b[0]);
    Some([Rat::new(x_n, d.clone()), Rat::new(y_n, d)])
}

fn satisfies(point: &Point, constraints: &[Constraint]) -> bool {
    constraints
        .iter()
        .all(|c| rat(c[0]) * point[0].clone() + rat(c[1]) * point[1].clone() <= rat(c[2]))
}

fn transformed(model: &GeometryModel) -> (Vec<Constraint>, [i64; 2], i64) {
    let pullback = [
        model.post_receipt[0] * model.matrix[0][0] + model.post_receipt[1] * model.matrix[1][0],
        model.post_receipt[0] * model.matrix[0][1] + model.post_receipt[1] * model.matrix[1][1],
        model.post_receipt[2]
            - model.post_receipt[0] * model.offset[0]
            - model.post_receipt[1] * model.offset[1],
    ];
    let v = [
        model.direction[0] * model.matrix[0][0] + model.direction[1] * model.matrix[1][0],
        model.direction[0] * model.matrix[0][1] + model.direction[1] * model.matrix[1][1],
    ];
    let constant = model.direction[0] * model.offset[0] + model.direction[1] * model.offset[1];
    (vec![pullback], v, constant)
}

fn vertices(constraints: &[Constraint]) -> BTreeSet<Point> {
    let mut out = BTreeSet::new();
    for i in 0..constraints.len() {
        for j in (i + 1)..constraints.len() {
            if let Some(point) = pair_intersection(constraints[i], constraints[j]) {
                if satisfies(&point, constraints) {
                    out.insert(point);
                }
            }
        }
    }
    out
}

fn objective(point: &Point, direction: [i64; 2]) -> Rat {
    rat(direction[0]) * point[0].clone() + rat(direction[1]) * point[1].clone()
}

fn support_multipliers(constraints: &[Constraint], v: [i64; 2], upper: &Rat) -> Option<Vec<Rat>> {
    let mut zero = vec![Rat::zero(); constraints.len()];
    if v == [0, 0] {
        return Some(zero);
    }
    for (i, c) in constraints.iter().enumerate() {
        let k = if c[0] != 0 {
            Rat::new(BigInt::from(v[0]), BigInt::from(c[0]))
        } else if c[1] != 0 && v[0] == 0 {
            Rat::new(BigInt::from(v[1]), BigInt::from(c[1]))
        } else {
            continue;
        };
        if k.is_negative()
            || rat(c[0]) * k.clone() != rat(v[0])
            || rat(c[1]) * k.clone() != rat(v[1])
        {
            continue;
        }
        if rat(c[2]) * k.clone() == *upper {
            zero[i] = k;
            return Some(zero);
        }
    }
    for i in 0..constraints.len() {
        for j in (i + 1)..constraints.len() {
            let a = constraints[i];
            let b = constraints[j];
            let d = det([a[0], a[1]], [b[0], b[1]]);
            if d == 0 {
                continue;
            }
            let d = BigInt::from(d);
            let li = Rat::new(
                BigInt::from(v[0]) * BigInt::from(b[1]) - BigInt::from(v[1]) * BigInt::from(b[0]),
                d.clone(),
            );
            let lj = Rat::new(
                BigInt::from(a[0]) * BigInt::from(v[1]) - BigInt::from(a[1]) * BigInt::from(v[0]),
                d,
            );
            if li.is_negative() || lj.is_negative() {
                continue;
            }
            if rat(a[2]) * li.clone() + rat(b[2]) * lj.clone() == *upper {
                zero[i] = li;
                zero[j] = lj;
                return Some(zero);
            }
        }
    }
    None
}

fn empty_multipliers(constraints: &[Constraint]) -> Option<Vec<Rat>> {
    for (i, c) in constraints.iter().enumerate() {
        if c[0] == 0 && c[1] == 0 && c[2] < 0 {
            let mut lambda = vec![Rat::zero(); constraints.len()];
            lambda[i] = Rat::one();
            return Some(lambda);
        }
    }
    for i in 0..constraints.len() {
        for j in (i + 1)..constraints.len() {
            let a = constraints[i];
            let b = constraints[j];
            if det([a[0], a[1]], [b[0], b[1]]) != 0 {
                continue;
            }
            let axis = if a[0] != 0 { 0 } else { 1 };
            if a[axis] == 0 || b[axis] == 0 || a[axis].signum() == b[axis].signum() {
                continue;
            }
            let li = rat(b[axis].abs());
            let lj = rat(a[axis].abs());
            if rat(a[2]) * li.clone() + rat(b[2]) * lj.clone() >= Rat::zero() {
                continue;
            }
            let mut lambda = vec![Rat::zero(); constraints.len()];
            lambda[i] = li;
            lambda[j] = lj;
            return Some(lambda);
        }
    }
    for i in 0..constraints.len() {
        for j in (i + 1)..constraints.len() {
            for k in (j + 1)..constraints.len() {
                let a = [constraints[i][0], constraints[i][1]];
                let b = [constraints[j][0], constraints[j][1]];
                let c = [constraints[k][0], constraints[k][1]];
                let mut coefficients = [
                    i128::from(b[0]) * i128::from(c[1]) - i128::from(b[1]) * i128::from(c[0]),
                    i128::from(c[0]) * i128::from(a[1]) - i128::from(c[1]) * i128::from(a[0]),
                    i128::from(a[0]) * i128::from(b[1]) - i128::from(a[1]) * i128::from(b[0]),
                ];
                if coefficients.iter().all(|&x| x == 0) {
                    continue;
                }
                if coefficients.iter().all(|&x| x <= 0) {
                    coefficients.iter_mut().for_each(|x| *x = -*x);
                }
                if coefficients.iter().any(|&x| x < 0) {
                    continue;
                }
                let rhs = rat(constraints[i][2]) * Rat::from_integer(coefficients[0].into())
                    + rat(constraints[j][2]) * Rat::from_integer(coefficients[1].into())
                    + rat(constraints[k][2]) * Rat::from_integer(coefficients[2].into());
                if rhs >= Rat::zero() {
                    continue;
                }
                let mut lambda = vec![Rat::zero(); constraints.len()];
                lambda[i] = Rat::from_integer(coefficients[0].into());
                lambda[j] = Rat::from_integer(coefficients[1].into());
                lambda[k] = Rat::from_integer(coefficients[2].into());
                return Some(lambda);
            }
        }
    }
    None
}

fn certify_component(constraints: &[Constraint], v: [i64; 2]) -> Result<Value, String> {
    let feasible = vertices(constraints);
    if feasible.is_empty() {
        let lambda = empty_multipliers(constraints)
            .ok_or("empty component had no enumerated Farkas certificate")?;
        let packet = json!({
            "status": "EMPTY",
            "multipliers": lambda.iter().map(show).collect::<Vec<_>>()
        });
        if !verify_component(constraints, v, &packet) {
            return Err("generated Farkas certificate failed independent verifier".into());
        }
        return Ok(packet);
    }
    let mut best_point = None;
    let mut best_value = None;
    for point in feasible {
        let value = objective(&point, v);
        if best_value.as_ref().is_none_or(|best| value > *best) {
            best_value = Some(value);
            best_point = Some(point);
        }
    }
    let point = best_point.ok_or("nonempty vertex set disappeared")?;
    let upper = best_value.ok_or("support value disappeared")?;
    let lambda = support_multipliers(constraints, v, &upper)
        .ok_or("supporting dual multipliers not found")?;
    let packet = json!({
        "status": "SUPPORT",
        "point": [show(&point[0]), show(&point[1])],
        "upper": show(&upper),
        "multipliers": lambda.iter().map(show).collect::<Vec<_>>()
    });
    if !verify_component(constraints, v, &packet) {
        return Err("generated support certificate failed independent verifier".into());
    }
    Ok(packet)
}

pub fn verify_component(constraints: &[Constraint], v: [i64; 2], packet: &Value) -> bool {
    let Some(status) = packet["status"].as_str() else {
        return false;
    };
    let Some(values) = packet["multipliers"].as_array() else {
        return false;
    };
    if values.len() != constraints.len() {
        return false;
    }
    let parsed: Result<Vec<Rat>, _> = values
        .iter()
        .map(|x| {
            x.as_str()
                .ok_or_else(|| "not a rational string".to_string())
                .and_then(rat_s)
        })
        .collect();
    let Ok(lambda) = parsed else {
        return false;
    };
    if lambda.iter().any(Signed::is_negative) {
        return false;
    }
    let lhs_x: Rat = constraints
        .iter()
        .zip(&lambda)
        .map(|(c, l)| rat(c[0]) * l.clone())
        .sum();
    let lhs_y: Rat = constraints
        .iter()
        .zip(&lambda)
        .map(|(c, l)| rat(c[1]) * l.clone())
        .sum();
    let rhs: Rat = constraints
        .iter()
        .zip(&lambda)
        .map(|(c, l)| rat(c[2]) * l.clone())
        .sum();
    match status {
        "EMPTY" => lhs_x.is_zero() && lhs_y.is_zero() && rhs.is_negative(),
        "SUPPORT" => {
            let Some(point) = packet["point"].as_array() else {
                return false;
            };
            if point.len() != 2 {
                return false;
            }
            let parsed_point = (|| -> Result<Point, String> {
                Ok([
                    rat_s(point[0].as_str().ok_or("point x not string")?)?,
                    rat_s(point[1].as_str().ok_or("point y not string")?)?,
                ])
            })();
            let Ok(point) = parsed_point else {
                return false;
            };
            let Ok(upper) = packet["upper"]
                .as_str()
                .ok_or_else(|| "upper not string".to_string())
                .and_then(rat_s)
            else {
                return false;
            };
            satisfies(&point, constraints)
                && objective(&point, v) == upper
                && lhs_x == rat(v[0])
                && lhs_y == rat(v[1])
                && rhs == upper
        }
        _ => false,
    }
}

fn ref_support(constraints: &[Constraint], v: [i64; 2]) -> Option<Rat> {
    vertices(constraints)
        .iter()
        .map(|point| objective(point, v))
        .max()
}

fn model_result(model: &GeometryModel) -> Result<Value, String> {
    let (pullbacks, v, constant) = transformed(model);
    let mut packets = Vec::with_capacity(model.components.len());
    let mut ref_union: Option<Rat> = None;
    let mut candidate_union: Option<Rat> = None;
    let mut empty_components = 0usize;
    let mut rejected_corruptions = 0usize;
    for (index, component) in model.components.iter().enumerate() {
        let mut constraints = component.constraints.clone();
        constraints.extend(pullbacks.iter().copied());
        let packet = certify_component(&constraints, v)?;
        let reference = ref_support(&constraints, v);
        let expected = match packet["status"].as_str() {
            Some("EMPTY") => {
                empty_components += 1;
                if reference.is_some() {
                    return Err(format!("{} component {index}: false empty proof", model.id));
                }
                None
            }
            Some("SUPPORT") => {
                let value = rat_s(packet["upper"].as_str().ok_or("missing upper")?)?;
                if reference.as_ref() != Some(&value) {
                    return Err(format!(
                        "{} component {index}: support differs from exact reference",
                        model.id
                    ));
                }
                let translated = value.clone() + rat(constant);
                candidate_union = Some(
                    candidate_union
                        .map_or_else(|| translated.clone(), |old| old.max(translated.clone())),
                );
                ref_union = Some(ref_union.map_or_else(
                    || reference.clone().unwrap() + rat(constant),
                    |old| old.max(reference.clone().unwrap() + rat(constant)),
                ));
                Some(value)
            }
            _ => return Err("unknown geometric certificate status".into()),
        };
        if reference != expected {
            return Err(format!(
                "{} component {index}: empty/support reference mismatch",
                model.id
            ));
        }

        let mut corrupt = packet.clone();
        if let Some(first) = corrupt["multipliers"]
            .as_array_mut()
            .and_then(|x| x.first_mut())
        {
            *first = Value::String("-1".into());
            if !verify_component(&constraints, v, &corrupt) {
                rejected_corruptions += 1;
            }
        }
        let mut corrupt = packet.clone();
        if packet["status"] == "SUPPORT" {
            corrupt["upper"] = Value::String("999999".into());
        } else {
            corrupt["status"] = Value::String("SUPPORT".into());
        }
        if !verify_component(&constraints, v, &corrupt) {
            rejected_corruptions += 1;
        }
        packets.push(json!({
            "component_index": index,
            "constraints": constraints,
            "certificate": packet,
            "source_support": expected.as_ref().map(show),
            "translated_support": expected.as_ref().map(|x| show(&(x.clone() + rat(constant))))
        }));
    }
    let candidate_union_s = candidate_union.as_ref().map(show);
    let reference_union_s = ref_union.as_ref().map(show);
    if candidate_union_s != reference_union_s {
        return Err(format!("{}: component-union support mismatch", model.id));
    }
    Ok(json!({
        "model_id": model.id,
        "map_rank": model.map_rank,
        "components": packets,
        "component_count": model.components.len(),
        "empty_components": empty_components,
        "union_support": candidate_union_s,
        "union_empty": candidate_union.is_none(),
        "corruption_rejections": rejected_corruptions,
        "mismatches": 0
    }))
}

pub fn evaluate(population: &GeometryPopulation) -> Result<Value, String> {
    if population.models.len() != 192 {
        return Err("frozen Geometric population must contain 192 models".into());
    }
    let mut rank_counts = [0usize; 3];
    let mut results = Vec::with_capacity(population.models.len());
    let mut component_count = 0usize;
    let mut empty_components = 0usize;
    let mut corruption_rejections = 0usize;
    for model in &population.models {
        if model.map_rank > 2 {
            return Err(format!("{}: invalid map rank", model.id));
        }
        rank_counts[usize::from(model.map_rank)] += 1;
        let result = model_result(model)?;
        component_count += result["component_count"].as_u64().unwrap() as usize;
        empty_components += result["empty_components"].as_u64().unwrap() as usize;
        corruption_rejections += result["corruption_rejections"].as_u64().unwrap() as usize;
        results.push(result);
    }
    if rank_counts != [64, 64, 64] || component_count != 380 {
        return Err("geometric frozen population strata changed".into());
    }
    Ok(json!({
        "schema": "CHIASMA-BCI01-GEOMETRIC-NATIVE-ATLAS-V01",
        "models": population.models.len(),
        "map_rank_counts": rank_counts,
        "component_count": component_count,
        "empty_components": empty_components,
        "corruption_rejections": corruption_rejections,
        "mismatches": 0,
        "all_certificates_independently_verified": true,
        "support_reference": "exact rational pairwise boundary intersections over admitted bounded halfplanes",
        "model_results": results
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn support_certificate_and_corruption_controls() {
        let constraints = vec![[1, 0, 1], [-1, 0, 1], [0, 1, 1], [0, -1, 1]];
        let packet = certify_component(&constraints, [1, 1]).unwrap();
        assert_eq!(packet["status"], "SUPPORT");
        assert!(verify_component(&constraints, [1, 1], &packet));
        let mut bad = packet.clone();
        bad["upper"] = Value::String("9".into());
        assert!(!verify_component(&constraints, [1, 1], &bad));
    }

    #[test]
    fn empty_farkas_packet_and_degenerate_point() {
        let empty = vec![[1, 0, 0], [-1, 0, -1], [0, 1, 1], [0, -1, 1]];
        let packet = certify_component(&empty, [0, 0]).unwrap();
        assert_eq!(packet["status"], "EMPTY");
        assert!(verify_component(&empty, [0, 0], &packet));
        let point = vec![[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0]];
        let packet = certify_component(&point, [1, 0]).unwrap();
        assert_eq!(packet["upper"], "0");
        assert!(verify_component(&point, [1, 0], &packet));
    }
}
