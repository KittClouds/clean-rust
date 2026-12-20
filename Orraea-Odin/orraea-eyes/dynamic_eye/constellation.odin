package dynamic_eye

import ar "../eye_arith"

CONSTELLATION_EPS :: 1.0e-12

Constellation_Problem :: struct {
	// lane_payoff[lane][outcome], with all entries in [0,1].
	lane_payoff: [3][3]f64,
}

Constellation_Result :: struct {
	valid:    bool,
	error:    u8,
	gamma:    f64,
	weights:  [3]f64,
	vertices: u32,
}

constellation_consider :: proc "contextless" (result: ^Constellation_Result, problem: Constellation_Problem, weights: [3]f64) {
	if weights[0] < -CONSTELLATION_EPS || weights[1] < -CONSTELLATION_EPS || weights[2] < -CONSTELLATION_EPS {
		return
	}
	if abs((weights[0]+weights[1]+weights[2])-1.0) > 1.0e-9 { return }
	minimum := 1.0e300
	for outcome in 0 ..< 3 {
		payoff := weights[0]*problem.lane_payoff[0][outcome] +
		          weights[1]*problem.lane_payoff[1][outcome] +
		          weights[2]*problem.lane_payoff[2][outcome]
		minimum = min(minimum, payoff)
	}
	result.vertices += 1
	if !result.valid || minimum > result.gamma + CONSTELLATION_EPS {
		result.valid = true
		result.gamma = minimum
		result.weights = weights
	}
}

constellation_valid_problem :: proc "contextless" (problem: Constellation_Problem) -> bool {
	for lane in 0 ..< 3 {
		for outcome in 0 ..< 3 {
			value := problem.lane_payoff[lane][outcome]
			if !ar.f64_is_finite_bits(value) || value < 0 || value > 1 { return false }
		}
	}
	return true
}

// Exact vertex enumeration for max-min mixtures of up to three frozen lanes.
// The objective is piecewise linear over a simplex, so an optimum occurs at a
// simplex corner, a pairwise payoff intersection on an edge, or a triple tie.
constellation_solve :: proc "contextless" (problem: Constellation_Problem, active_mask: u8) -> Constellation_Result {
	result: Constellation_Result
	if !constellation_valid_problem(problem) || active_mask == 0 || (active_mask & 0xf8) != 0 {
		result.error = 1
		return result
	}
	active: [3]int
	active_count := 0
	for lane in 0 ..< 3 {
		if (active_mask & (u8(1) << u8(lane))) != 0 {
			active[active_count] = lane
			active_count += 1
		}
	}
	if active_count == 1 {
		weights: [3]f64
		weights[active[0]] = 1
		constellation_consider(&result, problem, weights)
		return result
	}
	if active_count == 2 {
		a := active[0]
		b := active[1]
		weights_a: [3]f64
		weights_b: [3]f64
		weights_a[a] = 1
		weights_b[b] = 1
		constellation_consider(&result, problem, weights_a)
		constellation_consider(&result, problem, weights_b)
		for i in 0 ..< 3 {
			for j in i+1 ..< 3 {
				intercept := problem.lane_payoff[b][i] - problem.lane_payoff[b][j]
				slope := (problem.lane_payoff[a][i]-problem.lane_payoff[b][i]) -
				         (problem.lane_payoff[a][j]-problem.lane_payoff[b][j])
				if abs(slope) <= CONSTELLATION_EPS { continue }
				t := -intercept/slope
				if t < -CONSTELLATION_EPS || t > 1+CONSTELLATION_EPS { continue }
				weights: [3]f64
				weights[a] = max(0.0, min(1.0, t))
				weights[b] = 1-weights[a]
				constellation_consider(&result, problem, weights)
			}
		}
		return result
	}

	// Three active lanes: use x = w0, y = w1, z = 1-x-y.
	x0 := [3]f64{1,0,0}
	x1 := [3]f64{0,1,0}
	x2 := [3]f64{0,0,1}
	constellation_consider(&result, problem, x0)
	constellation_consider(&result, problem, x1)
	constellation_consider(&result, problem, x2)
	for i in 0 ..< 3 {
		for j in i+1 ..< 3 {
			c := problem.lane_payoff[2][i] - problem.lane_payoff[2][j]
		dx := (problem.lane_payoff[0][i]-problem.lane_payoff[2][i]) -
		      (problem.lane_payoff[0][j]-problem.lane_payoff[2][j])
		dy := (problem.lane_payoff[1][i]-problem.lane_payoff[2][i]) -
		      (problem.lane_payoff[1][j]-problem.lane_payoff[2][j])
			if abs(dy) > CONSTELLATION_EPS {
				y := -c/dy
				if y >= -CONSTELLATION_EPS && y <= 1+CONSTELLATION_EPS {
					constellation_consider(&result, problem, [3]f64{0, max(0.0,min(1.0,y)), 1-max(0.0,min(1.0,y))})
				}
			}
			if abs(dx) > CONSTELLATION_EPS {
				x := -c/dx
				if x >= -CONSTELLATION_EPS && x <= 1+CONSTELLATION_EPS {
					x = max(0.0,min(1.0,x))
					constellation_consider(&result, problem, [3]f64{x,0,1-x})
				}
			}
			x_den := dx-dy
			if abs(x_den) > CONSTELLATION_EPS {
				x := -(dy+c)/x_den
				if x >= -CONSTELLATION_EPS && x <= 1+CONSTELLATION_EPS {
					x = max(0.0,min(1.0,x))
					constellation_consider(&result, problem, [3]f64{x,1-x,0})
				}
			}
		}
	}
	// Triple tie of outcome 0 with outcomes 1 and 2.
	c1 := problem.lane_payoff[2][0] - problem.lane_payoff[2][1]
	ax1 := (problem.lane_payoff[0][0]-problem.lane_payoff[2][0]) - (problem.lane_payoff[0][1]-problem.lane_payoff[2][1])
	ay1 := (problem.lane_payoff[1][0]-problem.lane_payoff[2][0]) - (problem.lane_payoff[1][1]-problem.lane_payoff[2][1])
	c2 := problem.lane_payoff[2][0] - problem.lane_payoff[2][2]
	ax2 := (problem.lane_payoff[0][0]-problem.lane_payoff[2][0]) - (problem.lane_payoff[0][2]-problem.lane_payoff[2][2])
	ay2 := (problem.lane_payoff[1][0]-problem.lane_payoff[2][0]) - (problem.lane_payoff[1][2]-problem.lane_payoff[2][2])
	det := ax1*ay2-ax2*ay1
	if abs(det) > CONSTELLATION_EPS {
		x := ((-c1)*ay2-(-c2)*ay1)/det
		y := (ax1*(-c2)-ax2*(-c1))/det
		if x >= -CONSTELLATION_EPS && y >= -CONSTELLATION_EPS && x+y <= 1+CONSTELLATION_EPS {
			x = max(0.0,min(1.0,x)); y = max(0.0,min(1.0-x,y))
			constellation_consider(&result, problem, [3]f64{x,y,1-x-y})
		}
	}
	return result
}

constellation_leave_one_out :: proc "contextless" (problem: Constellation_Problem) -> (full: Constellation_Result, deltas: [3]f64) {
	full = constellation_solve(problem, 0b111)
	if !full.valid { return }
	for lane in 0 ..< 3 {
		without := constellation_solve(problem, 0b111 & ~(u8(1) << u8(lane)))
		if without.valid { deltas[lane] = max(0.0, full.gamma-without.gamma) }
	}
	return
}
