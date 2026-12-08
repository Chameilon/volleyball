"""Reference check of the ball integrator constants used in scripts/sim/ball_physics.gd.

Coordinates (metres): x along court length (-9..9, net at x=0), z across width (-4.5..4.5), y up.
Run: python3 -I tools/physics_check.py
"""
import math

G = 9.81
RADIUS = 0.105
MASS = 0.27
RHO = 1.2
CD = 0.45
DRAG_K = 0.5 * RHO * CD * math.pi * RADIUS**2 / MASS   # 1/m, quadratic drag
NET_H = 2.43
NET_X = 0.0
REST_FLOOR = 0.75

def step(p, v, dt):
    sp = math.sqrt(v[0]**2 + v[1]**2 + v[2]**2)
    a = [-DRAG_K*sp*v[0], -G - DRAG_K*sp*v[1], -DRAG_K*sp*v[2]]
    v = [v[i] + a[i]*dt for i in range(3)]          # semi-implicit Euler
    p = [p[i] + v[i]*dt for i in range(3)]
    return p, v

def fly(p0, v0, dt=1/120, tmax=6.0):
    p, v, t = list(p0), list(v0), 0.0
    crossed = None
    while t < tmax:
        prev = list(p)
        p, v = step(p, v, dt)
        t += dt
        if prev[0] < NET_X <= p[0] and crossed is None:
            f = (NET_X - prev[0]) / (p[0] - prev[0])
            crossed = prev[1] + f*(p[1]-prev[1])      # height at net plane
        if p[1] <= RADIUS:
            f = (prev[1] - RADIUS) / (prev[1] - p[1])      # interpolate to the exact floor-contact point
            p = [prev[i] + f*(p[i]-prev[i]) for i in range(3)]
            return p, crossed, t
    return p, crossed, t

def solve_speed(p0, angle_deg, target):
    """Bisect launch speed so the ball lands at target (x,z) for a fixed launch angle.
    This mirrors BallPhysics.solve_launch() in the game: callers choose the arc, physics finds the speed."""
    dx, dz = target[0]-p0[0], target[1]-p0[2]
    d = math.hypot(dx, dz); ux, uz = dx/d, dz/d
    ang = math.radians(angle_deg)
    lo, hi = 3.0, 45.0
    for _ in range(14):
        mid = (lo+hi)/2
        v0 = [mid*math.cos(ang)*ux, mid*math.sin(ang), mid*math.cos(ang)*uz]
        p, cross, t = fly(p0, v0)
        # horizontal distance travelled from the server decides over/undershoot
        trav = math.hypot(p[0]-p0[0], p[2]-p0[2])
        if trav < d: lo = mid
        else: hi = mid
    v0 = [hi*math.cos(ang)*ux, hi*math.sin(ang), hi*math.cos(ang)*uz]
    p, cross, t = fly(p0, v0)
    return hi, p, cross, t

def solve_clearing(p0, target, margin=0.12, lo_deg=-25.0, hi_deg=75.0, floor_deg=None):
    """Lowest launch angle (flattest arc) whose speed-solved trajectory clears the net by `margin`.
    Port target: BallPhysics.solve_launch(). Returns (angle, speed, landing, netY, t) or None."""
    ang = floor_deg if floor_deg is not None else lo_deg
    while ang <= hi_deg:
        sp, p, cross, t = solve_speed(p0, ang, target)
        if cross is not None and cross >= NET_H + RADIUS + margin:
            return ang, sp, p, cross, t
        ang += 2.0
    return None

def solve_attack(p0, target, max_speed=32.0, margin=0.05):
    """Spike arcs: try steepest downward angle first, accept first that clears the net, lands on target within
    max_speed. Port target: BallPhysics.solve_attack()."""
    best = None
    ang = -45.0
    while ang <= 5.0:
        sp, p, cross, t = solve_speed(p0, ang, target)
        err = math.hypot(p[0]-target[0], p[1]-target[1]) if False else math.hypot(p[0]-target[0], p[2]-target[1])
        if cross is not None and cross >= NET_H + RADIUS + margin and sp <= max_speed and err < 0.15:
            return ang, sp, p, cross, t
        ang += 2.0
    return None

def report(name, p0, angle, target):
    if name.startswith("spike"):
        sol = solve_attack(p0, target)
        if sol is None:
            print(f"{name:26s} NO attack arc within speed cap"); return False
        angle, sp, p, cross, t = sol
        ok_net = True
        err = math.hypot(p[0]-target[0], p[2]-target[1])
        print(f"{name:26s} angle={angle:5.1f}deg speed={sp:5.1f} m/s land=({p[0]:5.2f},{p[2]:5.2f}) err={err:4.2f}m netY={round(cross,2)} t={t:4.2f}s")
        return True
    return _report_clear(name, p0, angle, target)

def _report_clear(name, p0, angle, target):
    sol = solve_clearing(p0, target, floor_deg=None)
    if sol is None:
        print(f"{name:26s} NO clearing arc"); return False
    angle, sp, p, cross, t = sol
    ok_net = cross is not None and cross > NET_H + RADIUS
    ok_in = 0 < p[0] <= 9 and abs(p[2]) <= 4.5
    err = math.hypot(p[0]-target[0], p[2]-target[1])
    print(f"{name:26s} angle={angle:5.1f}deg speed={sp:5.1f} m/s land=({p[0]:5.2f},{p[2]:5.2f}) "
          f"err={err:4.2f}m netY={None if cross is None else round(cross,2)} t={t:4.2f}s net={ok_net} in={ok_in}")
    return ok_net and ok_in

if __name__ == "__main__":
    print(f"drag k = {DRAG_K:.4f} 1/m")
    cases = [
        ("float serve to zone 5m",  [-9.5, 2.6, 0.0], 0,  (5.0, 0.0)),
        ("float serve deep",        [-9.5, 2.6, 0.0], 6.0,  (8.0, 1.5)),
        ("jump serve deep corner",  [-10.5, 3.4, 0.5], -2.0, (8.0, -3.5)),
        ("jump serve short zone",   [-10.5, 3.4, 0.5], -6.0, (3.5, 2.0)),
        ("spike, high ball, cross", [-1.2, 3.1, 3.5], -12.0, (7.5, -3.5)),
        ("spike, line",             [-1.2, 3.1, 3.5], -9.0,  (7.0, 4.0)),
    ]
    results = [report(*c) for c in cases]
    # Step-size sensitivity (justifies 120 Hz ball tick)
    v0 = [20*math.cos(math.radians(8)), 20*math.sin(math.radians(8)), 0.0]
    xs = {int(1/dt): fly([-9.5, 2.5, 0.0], v0, dt)[0][0] for dt in (1/60, 1/120, 1/240)}
    print("landing x by tick rate:", {k: round(v, 3) for k, v in xs.items()},
          "| 120 vs 240 Hz diff =", round(abs(xs[120]-xs[240]), 3), "m")
    p, v = [0, 600.0, 0], [0, 0, 0]
    for _ in range(1200): p, v = step(p, v, 1/120)
    print("terminal speed:", round(abs(v[1]), 2), "m/s (analytic", round(math.sqrt(G/DRAG_K), 2), ")")
    print("ALL OK" if all(results) else "FAILURES")
