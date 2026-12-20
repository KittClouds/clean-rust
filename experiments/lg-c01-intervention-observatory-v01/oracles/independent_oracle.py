"""Independent analytical and fine-step numerical reference oracles for C01-00.
Strictly decoupled from sim/terra01.py implementation.
"""

from __future__ import annotations

import math
from typing import Dict, List, Tuple

import numpy as np


def analytical_isolated_cooling(T0: float, T_amb: float, C: float, g: float, t: float) -> float:
    """Closed-form Newton cooling/heating T(t) = T_amb + (T0 - T_amb) * exp(-g*t/C)."""
    return T_amb + (T0 - T_amb) * math.exp(-(g / C) * t)


def analytical_isolated_crossing_time(
    T0: float, T_amb: float, C: float, g: float, T_thresh: float
) -> float:
    """Closed-form crossing time t* where T(t*) = T_thresh."""
    ratio = (T_thresh - T_amb) / (T0 - T_amb)
    if ratio <= 0.0 or ratio >= 1.0:
        raise ValueError("No finite positive crossing time for supplied endpoints")
    return -(C / g) * math.log(ratio)


def analytical_pulse_then_recool(
    T0: float,
    T_amb: float,
    C: float,
    g: float,
    t_pulse: float,
    delta_E: float,
    t_eval: float,
    T_melt: float | None = None,
    latent_heat: float = 0.0,
    C_liquid: float | None = None,
    g_liquid: float | None = None,
) -> Tuple[float, str, float | None]:
    """Closed-form cooling -> instantaneous pulse -> post-pulse recooling."""
    T_pre = analytical_isolated_cooling(T0, T_amb, C, g, t_pulse)
    phase = "solid"
    melt_time = None
    C_post = C
    g_post = g

    if T_melt is not None and delta_E > 0.0:
        E_to_melt = C * max(0.0, T_melt - T_pre)
        if delta_E >= E_to_melt + latent_heat:
            phase = "liquid"
            melt_time = t_pulse
            C_post = C_liquid if C_liquid is not None else C
            g_post = g_liquid if g_liquid is not None else g
            T_post_pulse = T_melt + (delta_E - E_to_melt - latent_heat) / C_post
        else:
            T_post_pulse = T_pre + delta_E / C
    else:
        T_post_pulse = T_pre + delta_E / C

    dt_after = t_eval - t_pulse
    T_final = analytical_isolated_cooling(T_post_pulse, T_amb, C_post, g_post, dt_after)
    return T_final, phase, melt_time


def analytical_thermal_jacobian_log_params(
    T0: float,
    T_amb: float,
    C: float,
    g: float,
    sample_times: List[float],
    pulse_time: float | None = None,
    delta_E: float = 0.0,
) -> Tuple[np.ndarray, np.ndarray]:
    """Closed-form sensitivity matrix J = dT / d(log C, log g) and its singular values."""
    rows = []
    for t in sample_times:
        if pulse_time is None or t < pulse_time:
            e = math.exp(-(g / C) * t)
            # d/d(log C) = C * d/dC = (T0 - T_amb) * e * (g*t/C)
            d_logC = (T0 - T_amb) * e * (g * t / C)
            d_logg = -(T0 - T_amb) * e * (g * t / C)
        else:
            # T(t) = T_amb + (T0 - T_amb)*exp(-g*t/C) + (delta_E/C)*exp(-g*(t-t_p)/C)
            e1 = math.exp(-(g / C) * t)
            dt_p = t - pulse_time
            e2 = math.exp(-(g / C) * dt_p)
            d_logC = (T0 - T_amb) * e1 * (g * t / C) + (delta_E / C) * e2 * (-1.0 + g * dt_p / C)
            d_logg = -(T0 - T_amb) * e1 * (g * t / C) - (delta_E / C) * e2 * (g * dt_p / C)
        rows.append([d_logC, d_logg])
    J = np.array(rows, dtype=np.float64)
    svals = np.linalg.svd(J, compute_uv=False)
    return J, svals


def independent_rk4_coupled_thermal(
    T0: np.ndarray,
    C: np.ndarray,
    g_amb: np.ndarray,
    T_amb: float,
    K_mat: np.ndarray,
    t_total: float,
    dt: float,
) -> np.ndarray:
    """Completely independent fixed-step RK4 solver for coupled thermal ODEs."""
    T = np.array(T0, dtype=np.float64).copy()
    n_steps = int(round(t_total / dt))
    h = t_total / n_steps

    def rhs(state: np.ndarray) -> np.ndarray:
        # dT_i/dt = (-g_i*(T_i - T_amb) + sum_j K_ij*(T_j - T_i)) / C_i
        diff_mat = state[None, :] - state[:, None]  # T_j - T_i
        exchange = np.sum(K_mat * diff_mat, axis=1)
        return (-g_amb * (state - T_amb) + exchange) / C

    for _ in range(n_steps):
        k1 = rhs(T)
        k2 = rhs(T + 0.5 * h * k1)
        k3 = rhs(T + 0.5 * h * k2)
        k4 = rhs(T + h * k3)
        T = T + (h / 6.0) * (k1 + 2.0 * k2 + 2.0 * k3 + k4)
    return T
