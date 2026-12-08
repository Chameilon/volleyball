"""Reference implementation of the Stage 2 rally simulation (serve, receive, set, attack, block, dig, scoring).

This is the design-validation twin of scripts/sim/match_sim.gd. Keep the two structurally identical.
Run: python3 -I tools/rally_ref.py            (runs the verification report)

Coordinates: x along the court (net at 0), z across, y up. team 0 = HOME (x<0, side -1), team 1 = AWAY (x>0, side +1).
Outcomes come from trajectories meeting players/lines. The RNG is used ONLY for execution error (aim/speed noise whose
size comes from skill, difficulty and quality of the previous contact), never to pick results.
"""
import math, random

G = 9.81; R = 0.105
DRAG_K = 0.5 * 1.2 * 0.45 * math.pi * R * R / 0.27
NET_H = 2.43; NET_BOTTOM = NET_H - 1.0
HALF_L = 9.0; HALF_W = 4.5
DT = 1.0 / 120.0

# ---------------------------------------------------------------- ball physics (generalised to both directions)
def accel(v):
    s = math.sqrt(v[0]**2 + v[1]**2 + v[2]**2)
    return (-DRAG_K*s*v[0], -G - DRAG_K*s*v[1], -DRAG_K*s*v[2])

def trace(p0, v0, dt=DT, tmax=6.0):
    p = list(p0); v = list(v0); t = 0.0; net_y = None
    while t < tmax:
        prev = list(p)
        a = accel(v); v = [v[i] + a[i]*dt for i in range(3)]; p = [p[i] + v[i]*dt for i in range(3)]; t += dt
        if net_y is None and prev[0] * p[0] <= 0.0 and prev[0] != p[0]:
            f = -prev[0] / (p[0] - prev[0]); net_y = prev[1] + f*(p[1]-prev[1])
        if p[1] <= R:
            f = (prev[1]-R) / (prev[1]-p[1]); p = [prev[i] + f*(p[i]-prev[i]) for i in range(3)]
            return p, net_y, t
    return p, net_y, t

def trace_to_height(p0, v0, h, tmax=5.0):
    """Where/when the ball is next at height h while descending (or the floor if it lands first)."""
    p = list(p0); v = list(v0); t = 0.0
    if p[1] <= h and v[1] < 0: return p[0], p[2], 0.0
    while t < tmax:
        prev = list(p)
        a = accel(v); v = [v[i] + a[i]*DT for i in range(3)]; p = [p[i] + v[i]*DT for i in range(3)]; t += DT
        if v[1] < 0 and p[1] <= max(h, R):
            return p[0], p[2], t
    return p[0], p[2], t

def launch(speed, ang, ux, uz):
    return [speed*math.cos(ang)*ux, speed*math.sin(ang), speed*math.cos(ang)*uz]

def solve_speed(p0, ang_deg, tx, tz, vmax=45.0, iters=14):
    dx, dz = tx - p0[0], tz - p0[2]; d = math.hypot(dx, dz)
    if d < 0.01: return None
    ux, uz = dx/d, dz/d; ang = math.radians(ang_deg); lo, hi = 3.0, vmax
    for _ in range(iters):
        mid = 0.5*(lo+hi); p, _, _ = trace(p0, launch(mid, ang, ux, uz))
        if math.hypot(p[0]-p0[0], p[2]-p0[2]) < d: lo = mid
        else: hi = mid
    v0 = launch(hi, ang, ux, uz); p, ny, t = trace(p0, v0)
    return {"speed": hi, "v": v0, "net_y": ny, "pos": p, "angle": ang_deg}

def solve_clearing(p0, tx, tz, margin=0.12, lo=-25.0, hi=75.0, step=2.0):
    a = lo
    while a <= hi:
        s = solve_speed(p0, a, tx, tz)
        if s and s["net_y"] is not None and s["net_y"] >= NET_H + R + margin: return s
        a += step
    return None

def solve_attack(p0, tx, tz, max_speed=32.0, margin=0.05, step=2.0):
    a = -45.0
    while a <= 5.0:
        s = solve_speed(p0, a, tx, tz)
        if s and s["net_y"] is not None and s["net_y"] >= NET_H + R + margin and s["speed"] <= max_speed \
           and math.hypot(s["pos"][0]-tx, s["pos"][2]-tz) < 0.15: return s
        a += step
    return None

def solve_loft(p0, tx, tz, min_apex):
    """Passes and sets: lowest steep arc whose apex reaches min_apex (m)."""
    for a in (55.0, 60.0, 65.0, 70.0, 75.0, 80.0):
        s = solve_speed(p0, a, tx, tz)
        if s:
            vy = s["speed"] * math.sin(math.radians(a))
            if p0[1] + vy*vy/(2*G) >= min_apex: return s
    return solve_speed(p0, 80.0, tx, tz)

# ---------------------------------------------------------------- court helpers
def side_of(team): return -1 if team == 0 else 1
def mirror(team, x, z): return (x, z) if team == 0 else (-x, -z)

FORMATION = {1: (-6.5, 3.2), 2: (-2.2, 3.2), 3: (-2.2, 0.0), 4: (-2.2, -3.2), 5: (-6.5, -3.2), 6: (-6.5, 0.0)}
ANCHOR = {2: (-1.0, 3.6), 3: (-1.0, 0.0), 4: (-1.0, -3.6)}          # attack/set anchors by net zone, home frame
SETTER_SPOT = (-1.0, 1.8)
SERVE_SPOT = (-10.0, 3.2)
FRONT = (2, 3, 4)

def formation(team, zone):
    x, z = FORMATION[zone]; return mirror(team, x, z)
def anchor(team, zone):
    x, z = ANCHOR[zone]; return mirror(team, x, z)

def in_court(x, z): return abs(x) <= HALF_L + R and abs(z) <= HALF_W + R

# ---------------------------------------------------------------- players
class P:
    def __init__(s, team, role, zone, height, vmax, acc, lat, react, vert, skills):
        s.team = team; s.role = role; s.zone = zone; s.height = height
        s.vmax = vmax; s.acc = acc; s.lat = lat; s.react = react; s.vert = vert
        s.reach = height * 1.31; s.sk = dict(skills)
        s.x, s.z = formation(team, zone); s.vx = s.vz = 0.0
        s.tx, s.tz = s.x, s.z; s.react_until = 0.0; s.block_until = 0.0
    def block_reach(s): return s.reach + 0.85 * s.vert
    def hit_max(s): return min(3.05, s.reach + 0.85 * s.vert)
    def front(s): return s.zone in FRONT
    def hitter(s): return s.front() and s.role != "Setter"

def default_roster(team, boost=0.0):
    def sk(**kw):
        base = dict(reception=0.55, dig=0.55, setting=0.35, spike_power=0.55, spike_acc=0.55,
                    serve_acc=0.6, serve_power=0.5, block=0.5, tip=0.5)
        for k, v in kw.items(): base[k] = v
        return {k: max(0.05, min(1.0, v + boost)) for k, v in base.items()}
    return [
        P(team, "Setter",   1, 1.88, 5.4, 9.5, 0.95, 0.22, 0.55, sk(setting=0.85, reception=0.5, serve_power=0.45)),
        P(team, "Opposite", 2, 1.98, 5.2, 8.8, 0.85, 0.25, 0.70, sk(spike_power=0.75, block=0.55, reception=0.35)),
        P(team, "Middle",   3, 2.05, 4.9, 8.0, 0.75, 0.27, 0.65, sk(block=0.75, spike_acc=0.65, reception=0.3, serve_power=0.55)),
        P(team, "Outside",  4, 1.93, 5.5, 9.0, 0.90, 0.24, 0.72, sk(reception=0.7, dig=0.6, spike_power=0.65)),
        P(team, "Outside2", 5, 1.91, 5.5, 9.2, 0.92, 0.23, 0.68, sk(reception=0.75, dig=0.7, spike_power=0.6, serve_power=0.65)),
        P(team, "Middle2",  6, 2.03, 4.9, 8.0, 0.75, 0.27, 0.65, sk(block=0.7, spike_acc=0.6, reception=0.3)),
    ]

# ---------------------------------------------------------------- the simulation
class Sim:
    def __init__(self, rosters, seed=1, serving=0):
        self.rng = random.Random(seed)
        self.players = rosters
        self.score = [0, 0]; self.serving = serving; self.t = 0.0
        self.p = [0.0, 1.3, 0.0]; self.v = [0.0, 0.0, 0.0]; self.in_play = False
        self.contacts = [0, 0]; self.last_team = -1; self.last_player = None; self.last_kind = ""
        self.set_target = None      # (team, hitter, (x, z))
        self.set_q = 1.0
        self.traj_id = 0; self.plan_id = [-1, -1]; self.plan = [None, None]
        self.phase = "pre_serve"; self.phase_t = 0.0
        self.stats = {}; self.contact_log = []; self.rally_contacts = 0
        self.events = []
        self._new_rally()

    # ---- helpers
    def noise(self, sigma): return self.rng.gauss(0.0, sigma)
    def count(self, key): self.stats[key] = self.stats.get(key, 0) + 1
    def server(self): return next(p for p in self.players[self.serving] if p.zone == 1)

    def _new_rally(self):
        self.phase = "pre_serve"; self.phase_t = 0.0; self.in_play = False
        self.contacts = [0, 0]; self.last_team = -1; self.last_player = None; self.last_kind = ""
        self.set_target = None; self.rally_contacts = 0
        for team in (0, 1):
            for p in self.players[team]:
                p.x, p.z = formation(team, p.zone); p.vx = p.vz = 0.0; p.react_until = 0.0; p.block_until = 0.0
        sv = self.server(); sx, sz = mirror(self.serving, *SERVE_SPOT); sv.x, sv.z = sx, sz
        self.p = [sx, 1.3, sz]; self.v = [0.0, 0.0, 0.0]
        self.traj_id += 1

    # ---- serve
    def serve(self, target=None, jump=None):
        sv = self.server(); team = self.serving; s = side_of(team)
        opp = 1 - team
        if jump is None: jump = sv.sk["serve_power"] >= 0.6
        if target is None: target = self._pick_serve_target(opp)
        start = [sv.x, 3.3 if jump else 2.6, sv.z]
        acc = sv.sk["serve_acc"]
        sigma = 0.35 + (1.0 - acc) * (2.4 if jump else 1.6)
        tx = target[0] + self.noise(sigma); tz = target[1] + self.noise(sigma)
        sol = solve_clearing(start, tx, tz, margin=0.05 if jump else 0.12)
        if sol is None: sol = solve_clearing(start, *mirror(opp, -4.5, 0.0))
        v = self._perturb(sol["v"], acc, 0.035 if jump else 0.02)
        self._set_ball(start, v, team, sv, "serve", counts=True)
        self.count("serves"); self.phase = "rally"
        for q in self.players[opp]: q.react_until += 0.18
        self.contacts = [0, 0]; self.contacts[team] = 1
        self.rally_contacts += 1

    def _pick_serve_target(self, recv):
        best = None
        for zone in (1, 2, 3, 4, 5, 6):
            x, z = FORMATION[zone]; cx, cz = mirror(recv, x, z)
            if abs(x) < 3.0 and zone not in (5, 6, 1): pass
            nearest = min(self.players[recv], key=lambda p: math.hypot(p.x - cx, p.z - cz))
            score = (1.0 - nearest.sk["reception"]) + 0.25 * (abs(x) > 5.0)
            if best is None or score > best[0]: best = (score, (cx * 1.25, cz * 1.2))
        x, z = best[1]
        return (max(-8.4, min(8.4, x)), max(-3.9, min(3.9, z)))

    def _perturb(self, v, skill, rel):
        f = 1.0 + self.noise((1.0 - skill) * rel * 2.0)
        ang = self.noise((1.0 - skill) * math.radians(1.6))
        sp = math.sqrt(v[0]**2 + v[2]**2)
        vy = v[1]*f*math.cos(ang) + sp*f*math.sin(ang) * 0.0
        return [v[0]*f, vy, v[2]*f]

    def _set_ball(self, pos, v, team, player, kind, counts=False):
        self.p = list(pos); self.v = list(v); self.last_team = team; self.last_player = player
        self.last_kind = kind; self.in_play = True; self.traj_id += 1
        for q in self.players[0] + self.players[1]: q.react_until = self.t + q.react

    # ---- contact windows
    def contact_window(self, n, p):
        if n == 0: return (0.3, 1.25)
        if n == 1: return (1.4, 2.4)
        return (1.4, p.hit_max() if p.hitter() else 2.4)

    def team_mode(self, team):
        s = side_of(team); on_side = self.p[0] * s > 0
        if self.last_team == team:
            return "building" if on_side else "defending"
        if on_side: return "receiving"
        if self.last_kind in ("serve", "attack", "free"): return "receiving"
        return "defending"

    def next_n(self, team): return self.contacts[team] if self.last_team == team else 0

    # ---- planning (who takes the next contact, where players should go)
    def make_plan(self, team):
        n = self.next_n(team)
        if n >= 3: return None
        p0, v0 = self.p, self.v
        h = {0: 1.0, 1: 2.1}.get(n, 3.0 if any(q.hitter() for q in self.players[team]) else 2.1)
        ix, iz, tb = trace_to_height(p0, v0, h)
        best = None
        for q in self.players[team]:
            if q is self.last_player and self.last_team == team and self.last_kind != "block": continue
            if n >= 2 and not q.hitter() and any(r.hitter() for r in self.players[team]) and not (self.set_target and self.set_target[1] is q): continue
            d = math.hypot(q.x - ix, q.z - iz)
            tr = max(0.0, d - 0.85) / q.vmax + max(0.0, q.react_until - self.t)
            if n == 1 and q.role == "Setter": tr -= 0.5
            if n >= 2 and self.set_target and self.set_target[1] is q: tr -= 0.6
            if best is None or tr < best[0]: best = (tr, q)
        if best is None: return None
        return {"n": n, "who": best[1], "ix": ix, "iz": iz, "tb": tb}

    def compute_targets(self, team):
        s = side_of(team); mode = self.team_mode(team); tg = {}
        mates = self.players[team]
        plan = None
        if mode in ("receiving", "building"):
            if self.plan_id[team] != self.traj_id:
                self.plan[team] = self.make_plan(team); self.plan_id[team] = self.traj_id
            plan = self.plan[team]
        for q in mates:
            if plan and q is plan["who"]:
                tg[q] = (plan["ix"], plan["iz"]); continue
            fx, fz = formation(team, q.zone)
            if mode == "receiving":
                if q.role == "Setter": tg[q] = mirror(team, *SETTER_SPOT)
                elif q.hitter(): tg[q] = mirror(team, -3.0, ANCHOR[q.zone][1])
                else: tg[q] = (fx, fz)
            elif mode == "building":
                n = self.next_n(team)
                if q.role == "Setter" and n <= 1: tg[q] = mirror(team, *SETTER_SPOT)
                elif q.hitter(): tg[q] = anchor(team, q.zone) if n >= 1 else mirror(team, -3.0, ANCHOR[q.zone][1])
                else: tg[q] = (fx, fz)
            else:  # defending: block at the net, back row reads cross-court
                zr = self._read_hitter_z(team)
                if q.front():
                    tg[q] = (s * 0.5, self._block_z(team, q, zr))
                else:
                    shift = max(-0.8, min(0.8, -0.2 * zr))
                    tg[q] = (fx * 0.82, max(-4.2, min(4.2, fz + shift)))
        return tg

    def _read_hitter_z(self, team):
        opp = 1 - team
        if self.set_target and self.set_target[0] == opp:
            return self.set_target[2][1] + 0.3 * math.sin(self.t * 7.0)  # imperfect read
        return 0.0

    def _block_z(self, team, q, zr):
        front = sorted([m for m in self.players[team] if m.front()], key=lambda m: abs(m.z - zr))
        if q is front[0]: return zr
        if len(front) > 1 and q is front[1]:
            off = -math.copysign(0.9, zr) if abs(zr) > 0.9 else 0.9
            return zr + off
        return anchor(team, q.zone)[1]

    def move(self, q, tx, tz, dt):
        dx, dz = tx - q.x, tz - q.z; d = math.hypot(dx, dz)
        if d < 0.03: dsx = dsz = 0.0
        else:
            sp = min(q.vmax, d / 0.12); dsx = dx/d*sp; dsz = dz/d*sp*q.lat
        ax, az = dsx - q.vx, dsz - q.vz; m = math.hypot(ax, az); lim = q.acc * dt
        if m > lim: ax *= lim/m; az *= lim/m
        q.vx += ax; q.vz += az; q.x += q.vx*dt; q.z += q.vz*dt
        s = side_of(q.team)
        lo, hi = (-12.0, -0.2) if s < 0 else (0.2, 12.0)
        q.x = max(lo, min(hi, q.x)); q.z = max(-7.5, min(7.5, q.z))

    # ---- step
    def step(self, dt=1.0/60.0):
        self.t += dt; self.phase_t += dt
        if self.phase == "pre_serve":
            if self.phase_t >= 0.5: self.serve()
            return
        if self.phase == "point":
            if self.phase_t >= 1.0: self._new_rally()
            return
        for team in (0, 1):
            tg = self.compute_targets(team)
            for q in self.players[team]:
                if self.t >= q.react_until or q.role == "":
                    q.tx, q.tz = tg[q]
                self.move(q, q.tx, q.tz, dt)
        for _ in range(2):
            self._ball_substep(dt / 2.0)
            if self.phase != "rally": break

    def _ball_substep(self, dt):
        prev = list(self.p)
        a = accel(self.v); self.v = [self.v[i] + a[i]*dt for i in range(3)]
        self.p = [self.p[i] + self.v[i]*dt for i in range(3)]
        if prev[0] * self.p[0] < 0.0 and abs(self.p[2]) <= HALF_W + 0.5:
            if self._net_crossing(prev): return
        if self.p[1] <= R and self.v[1] < 0.0:
            f = (prev[1]-R) / max(prev[1]-self.p[1], 1e-6)
            self.p = [prev[i] + f*(self.p[i]-prev[i]) for i in range(3)]
            self._landed(); return
        # contacts: team whose half the ball is in
        team = 0 if self.p[0] < 0 else 1
        if self.v[1] < 0.0: self._try_contact(team)

    def _net_crossing(self, prev):
        """Block touch, net deflection, or clean crossing. Returns True if the ball was deflected/blocked."""
        defenders = 1 if prev[0] < 0 else 0          # team receiving the ball across the net
        s = side_of(defenders)
        if self.last_team != defenders:
            cands = []
            for q in self.players[defenders]:
                if q.block_until < self.t or not q.front(): continue
                dz = abs(self.p[2] - q.z)
                if dz <= 0.6 and self.p[1] <= q.block_reach() and abs(q.x) < 1.2 and self.p[1] >= NET_H - 0.6:
                    cands.append((dz, q))
            if cands:
                dz, q = min(cands, key=lambda c: c[0])
                qb = q.sk["block"] * (1.0 - dz/0.75) * (1.0 - 0.25 * max(0.0, min(1.0, (self.p[1]-NET_H)/0.9)))
                sg = 1.0 if self.v[0] > 0 else -1.0
                spd = math.sqrt(sum(c*c for c in self.v))
                if qb >= 0.3 and spd > 8.0:       # stuff: hard rebound downward
                    nv = [-sg*abs(self.v[0])*0.25, -(abs(self.v[1])*0.4 + 4.0), self.v[2]*0.3]
                    self.count("block_stuffs")
                else:                             # soft touch: ball loops back up, playable
                    nv = [-sg*max(abs(self.v[0])*0.3, 2.0), 4.0, self.v[2]*0.3]
                    self.count("block_soft")
                self.p[0] = -sg * 0.1 * 0 + (-sg) * R
                self._set_ball(self.p, nv, defenders, None, "block")
                self.contacts = [0, 0]; self.set_target = None
                return True
        if self.p[1] < NET_H + R and self.p[1] > NET_BOTTOM - R and self.last_team == (1 - defenders):
            sg = 1.0 if self.v[0] > 0 else -1.0
            self.p[0] = -sg * R
            self.v = [-self.v[0]*0.15, self.v[1]*0.6, self.v[2]*0.8]
            self.traj_id += 1; self.count("net_hits")
            return True
        return False

    # ---- contacts
    def _try_contact(self, team):
        n = self.next_n(team)
        if n >= 3: return
        best = None
        for q in self.players[team]:
            if q is self.last_player and self.last_team == team and self.last_kind != "block": continue
            lo, hi = self.contact_window(n, q)
            if not (lo <= self.p[1] <= hi): continue
            d = math.hypot(q.x - self.p[0], q.z - self.p[2])
            reach = 1.0 if n == 0 else 1.25
            dive = False
            if n == 0 and d > reach and d <= 1.8 and self.p[1] <= 1.1: dive = True
            elif d > reach: continue
            if best is None or d < best[0]: best = (d, q, dive)
        if best: self._do_contact(team, n, *best[1:], best[0])

    def _speed(self): return math.sqrt(sum(c*c for c in self.v))

    def _quality(self, skill, d, dive, hdelta=0.0):
        qv = skill * (1.0 - 0.3 * min(d, 1.7) / 0.9) * (1.0 - 0.35 * max(0.0, min(1.0, (self._speed() - 8.0) / 25.0)))
        qv *= (1.0 - 0.4 * max(0.0, hdelta))
        if dive: qv *= 0.45
        return max(0.03, min(1.0, qv))

    def _do_contact(self, team, n, q, dive, d):
        if self.last_team != team: self.contacts = [0, 0]
        self.contacts[team] += 1; self.rally_contacts += 1
        pos = list(self.p); opp = 1 - team; s = side_of(team)
        if n == 0:
            kind = "dig" if self.last_kind in ("attack", "block") or self._speed() > 14 else "pass"
            skill = q.sk["dig"] if kind == "dig" else q.sk["reception"]
            qq = self._quality(skill, d, dive); sig = 0.25 + (1.0 - qq) * 2.0
            tx, tz = mirror(team, *SETTER_SPOT); tx += self.noise(sig); tz += self.noise(sig)
            sol = solve_loft(pos, tx, tz, 4.0)
            v = self._perturb(sol["v"], max(skill, 0.3), 0.03)
            self.set_q = qq; self.set_target = None
            self._set_ball(pos, v, team, q, kind); self.count(kind + "s"); self.contact_log.append((kind, round(qq, 2)))
            self.count("recv_q_sum_x100"); self.stats["recv_q_sum_x100"] += int(qq * 100)
        elif n == 1:
            hitter, a_xz = self._choose_set()
            if hitter is None:
                tx, tz = self._free_target(opp); sol = self._over(pos, tx, tz, opp)
                self._set_ball(pos, sol["v"], team, q, "free"); self.count("frees"); return
            qq = self._quality(q.sk["setting"], d, dive) * (0.5 + 0.5 * self.set_q)
            sig = 0.15 + (1.0 - qq) * 1.1
            tx, tz = a_xz[0] + self.noise(sig), a_xz[1] + self.noise(sig)
            sol = solve_loft(pos, tx, tz, 3.6 if hitter.zone == 3 else 4.0)
            v = self._perturb(sol["v"], max(q.sk["setting"], 0.3), 0.02)
            self.set_target = (team, hitter, a_xz); self.set_q = qq
            self._set_ball(pos, v, team, q, "set"); self.count("sets")
            self.stats["set_" + hitter.role] = self.stats.get("set_" + hitter.role, 0) + 1
        else:
            if q.hitter() and pos[1] >= NET_H + 0.35:
                self._attack(team, q, pos, d)
            else:
                tx, tz = self._free_target(opp); sol = self._over(pos, tx, tz, opp)
                self._set_ball(pos, sol["v"], team, q, "free"); self.count("frees")

    def _choose_set(self):
        team = self.last_team
        if not self.players[team]: return None, None
        cands = [q for q in self.players[team] if q.hitter()]
        if not cands: return None, None
        opp = 1 - team; blockers = [m for m in self.players[opp] if m.front()]
        weights = {"Outside": 0.9, "Outside2": 0.9, "Opposite": 0.85, "Middle": 0.6, "Middle2": 0.6}
        best = None
        for h in cands:
            ax, az = anchor(team, h.zone)
            w = weights.get(h.role, 0.5) * (0.45 + 0.55 * (h.sk["spike_power"] + h.sk["spike_acc"]) / 2)
            near = sum(1 for b in blockers if abs(b.z - az) < 1.0)
            w *= (1.0 - 0.3 * near)
            if h.zone == 3 and self.set_q < 0.55: w *= 0.3     # no quick set off a bad pass
            if self.last_player is not None and h is self.last_player: continue
            if best is None or w > best[0]: best = (w, h, (ax, az))
        if best is None: return None, None
        return best[1], best[2]

    def _over(self, pos, tx, tz, opp):
        """Free ball over the net. Falls back to steeper arcs, then a high lob, so a legal trajectory always exists."""
        sol = solve_clearing(pos, tx, tz)
        if sol is None: sol = solve_clearing(pos, *mirror(opp, -4.5, 0.0), margin=0.0)
        if sol is None: sol = solve_speed(pos, 82.0, *mirror(opp, -3.0, 0.0))
        return sol

    def _free_target(self, opp):
        best = None
        for tx, tz in ((-4.5, 0.0), (-6.0, 2.5), (-6.0, -2.5), (-3.5, 3.0), (-3.5, -3.0)):
            cx, cz = mirror(opp, tx, tz)
            md = min(math.hypot(m.x - cx, m.z - cz) for m in self.players[opp])
            if best is None or md > best[0]: best = (md, (cx, cz))
        return best[1]

    def _attack(self, team, q, pos, d):
        opp = 1 - team; s = side_of(team)
        qq = self._quality(q.sk["spike_acc"], d, False) * (0.55 + 0.45 * self.set_q)
        sig = 0.2 + (1.0 - qq) * 1.9
        blockers = [m for m in self.players[opp] if m.front()]
        floor_def = [m for m in self.players[opp] if not m.front()]
        best = None
        for tx, tz, kind in self._attack_candidates(opp):
            zc = pos[2] + (tz - pos[2]) * abs(pos[0]) / (abs(pos[0]) + abs(tx) + 1e-6)
            sc = min(math.hypot(m.x - tx, m.z - tz) for m in self.players[opp] if (m not in blockers or kind == "tip"))
            sc = min(math.hypot(m.x - tx, m.z - tz) for m in floor_def) if kind == "spike" else sc
            if kind == "spike" and any(abs(b.z - zc) < 0.7 for b in blockers[:3]): sc -= 1.6
            margin = min(HALF_L - abs(tx), HALF_W - abs(tz))
            sc -= max(0.0, 1.2 * sig - margin) * 2.0
            if kind == "tip": sc -= 1.3 + 1.0 * (1.0 - q.sk["tip"])
            if best is None or sc > best[0]: best = (sc, tx, tz, kind)
        _, tx, tz, kind = best
        tx += self.noise(sig); tz += self.noise(sig)
        if kind == "tip":
            sol = solve_clearing(pos, tx, tz, lo=-12.0)
        else:
            sol = solve_attack(pos, tx, tz, max_speed=22.0 + 12.0 * q.sk["spike_power"])
            if sol is None: sol = solve_clearing(pos, tx, tz)
        if sol is None: sol = solve_clearing(pos, *mirror(opp, -5.0, 0.0))
        v = self._perturb(sol["v"], q.sk["spike_acc"], 0.05 if kind == "spike" else 0.03)
        self._set_ball(pos, v, team, q, "attack"); self.count("attacks"); self.count("attack_" + kind)
        self.set_target = None
        for m in self.players[opp]: m.block_until = self.t + 0.8

    def _attack_candidates(self, opp):
        out = []
        for tx, tz in ((7.5, 3.8), (7.5, -3.8), (7.5, 0.0), (5.0, 3.8), (5.0, -3.8), (5.0, 0.0), (3.4, 2.0), (3.4, -2.0)):
            x, z = mirror(opp, -tx, tz) if False else (tx * side_of(opp), tz)
            out.append((x, z, "spike"))
        for tx, tz in ((2.0, 3.0), (2.0, -3.0), (2.0, 0.0)):
            out.append((tx * side_of(opp), tz, "tip"))
        return out

    # ---- rally end
    def _landed(self):
        x, z = self.p[0], self.p[2]; L = self.last_team; K = self.last_kind
        inside = in_court(x, z); owner = 0 if x < 0 else 1
        if inside:
            winner = 1 - owner
            if K == "serve": reason = "ace" if owner != L else "serve_error"
            elif K == "attack": reason = "kill" if owner != L else "attack_error"
            elif K == "block": reason = "block_point" if owner != L else "block_error"
            else: reason = "free_ball_won" if owner != L else "dropped"
        else:
            winner = 1 - L; reason = "out_" + K
        self.count("pt_" + reason); self.in_play = False
        self.score[winner] += 1; self.phase = "point"; self.phase_t = 0.0
        self.events.append((winner, reason, self.rally_contacts, self.serving))
        if winner != self.serving:                      # side-out: serve changes, winner rotates
            self.serving = winner
            for q in self.players[winner]: q.zone = q.zone - 1 if q.zone > 1 else 6

    def play_rally(self, max_steps=60*150):
        s0 = sum(self.score)
        for _ in range(max_steps):
            self.step()
            if sum(self.score) > s0: return self.events[-1]
        raise RuntimeError("rally did not finish: " + str((self.p, self.v, self.last_kind, self.contacts)))


def play_match(seed, boost_b=0.0, rallies=60):
    sim = Sim([default_roster(0), default_roster(1, boost_b)], seed=seed)
    for _ in range(rallies): sim.play_rally()
    return sim

if __name__ == "__main__":
    import sys, time
    t0 = time.time()
    # 1) equal teams: sanity of flow and outcome mix
    tot = {}; ev = []; w = [0, 0]
    for seed in range(1, 9):
        s = play_match(seed, 0.0, 60)
        for k, v in s.stats.items(): tot[k] = tot.get(k, 0) + v
        ev += s.events; w[0] += s.score[0]; w[1] += s.score[1]
    n = len(ev)
    print(f"[equal teams] rallies={n} points home/away={w[0]}/{w[1]}  mean contacts/rally={sum(e[2] for e in ev)/n:.2f}")
    reasons = {}
    for e in ev: reasons[e[1]] = reasons.get(e[1], 0) + 1
    for k, v in sorted(reasons.items(), key=lambda kv: -kv[1]): print(f"   {k:16s} {v:4d} ({100*v/n:4.1f}%)")
    sv = tot.get("serves", 1)
    print(f"   serves={sv} aces={reasons.get('ace',0)} serve errors={sum(v for k,v in reasons.items() if k.startswith('out_serve')) + reasons.get('serve_error',0)}")
    print("   attacks:", tot.get("attacks"), "spikes", tot.get("attack_spike"), "tips", tot.get("attack_tip"),
          "| block stuffs", tot.get("block_stuffs"), "soft", tot.get("block_soft"), "net hits", tot.get("net_hits"))
    print("   mean reception quality:", round(tot.get("recv_q_sum_x100", 0) / max(1, tot.get("passs", 0) + tot.get("digs", 0)) / 100, 2))
    print("   sets by role:", {k[4:]: v for k, v in tot.items() if k.startswith("set_")})
    print("   longest rally:", max(e[2] for e in ev), "contacts;  rallies > 20 contacts:", sum(1 for e in ev if e[2] > 20))
    sideout = [0, 0]; rcv = [0, 0]
    print("   side-out/serve-win split: server wins", sum(1 for e in ev if e[3] == e[0]) if len(ev[0]) > 3 else "n/a")
    # 2) strong vs weak: attributes must matter
    sw = [0, 0]
    for seed in range(1, 9):
        s = play_match(100 + seed, 0.12, 60); sw[0] += s.score[0]; sw[1] += s.score[1]
    print(f"[away +0.12 skill] points home/away = {sw[0]}/{sw[1]}  (away share {100*sw[1]/sum(sw):.1f}%)")
    print(f"elapsed {time.time()-t0:.1f}s")
