// Minimal 3D renderer on top of Canvas 2D: orbit camera, near-plane clipping,
// projected polygons / line segments. World: x = along the pitch (length),
// y = up, z = across the pitch (width). Units are metres.
(function () {
  'use strict';

  const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const norm = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
  const lerp = (a, b, t) => a + (b - a) * t;
  const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
  const wrapAngle = (a) => Math.atan2(Math.sin(a), Math.cos(a));

  class Camera {
    constructor() {
      this.target = [0, 0, 0];
      this.yaw = Math.PI / 2;   // camera sits on +z side looking towards -z
      this.pitch = 0.6;
      this.dist = 110;
      this.fov = 45 * Math.PI / 180;
      this.near = 0.3;
      this.anim = null;
      this.w = 1; this.h = 1;
    }

    update(w, h) {
      this.w = w; this.h = h;
      const cp = Math.cos(this.pitch);
      this.pos = [
        this.target[0] + this.dist * cp * Math.cos(this.yaw),
        this.target[1] + this.dist * Math.sin(this.pitch),
        this.target[2] + this.dist * cp * Math.sin(this.yaw),
      ];
      this.fwd = norm(sub(this.target, this.pos));
      this.right = norm(cross(this.fwd, [0, 1, 0]));
      this.up = cross(this.right, this.fwd);
      this.f = (h / 2) / Math.tan(this.fov / 2);
    }

    toCam(p) {
      const d = sub(p, this.pos);
      return [dot(d, this.right), dot(d, this.up), dot(d, this.fwd)];
    }

    proj(c) {
      return [this.w / 2 + this.f * c[0] / c[2], this.h / 2 - this.f * c[1] / c[2], c[2]];
    }

    // world point -> [sx, sy, depth] or null when behind the near plane
    project(p) {
      const c = this.toCam(p);
      return c[2] < this.near ? null : this.proj(c);
    }

    flyTo(view, ms = 900) {
      const from = { target: this.target.slice(), yaw: this.yaw, pitch: this.pitch, dist: this.dist };
      // unspecified fields keep the destination of a flight already in progress
      const base = this.anim ? this.anim.to : from;
      const yaw = view.yaw !== undefined ? view.yaw : base.yaw;
      const to = {
        target: view.target || base.target,
        yaw: from.yaw + wrapAngle(yaw - from.yaw),
        pitch: view.pitch !== undefined ? view.pitch : base.pitch,
        dist: view.dist !== undefined ? view.dist : base.dist,
      };
      this.anim = { from, to, t: 0, dur: ms / 1000 };
    }

    tick(dt) {
      if (!this.anim) return;
      const a = this.anim;
      a.t = Math.min(1, a.t + dt / a.dur);
      const k = ease(a.t);
      this.target = [0, 1, 2].map((i) => lerp(a.from.target[i], a.to.target[i], k));
      this.yaw = lerp(a.from.yaw, a.to.yaw, k);
      this.pitch = lerp(a.from.pitch, a.to.pitch, k);
      this.dist = Math.exp(lerp(Math.log(a.from.dist), Math.log(a.to.dist), k));
      if (a.t >= 1) this.anim = null;
    }
  }

  // Sutherland–Hodgman against the near plane (camera-space points).
  function clipPoly(cs, near) {
    const out = [];
    for (let i = 0; i < cs.length; i++) {
      const a = cs[i], b = cs[(i + 1) % cs.length];
      const ain = a[2] >= near, bin = b[2] >= near;
      if (ain) out.push(a);
      if (ain !== bin) {
        const t = (near - a[2]) / (b[2] - a[2]);
        out.push([lerp(a[0], b[0], t), lerp(a[1], b[1], t), near]);
      }
    }
    return out;
  }

  function clipSeg(a, b, near) {
    const ain = a[2] >= near, bin = b[2] >= near;
    if (!ain && !bin) return null;
    if (ain && bin) return [a, b];
    const t = (near - a[2]) / (b[2] - a[2]);
    const m = [lerp(a[0], b[0], t), lerp(a[1], b[1], t), near];
    return ain ? [a, m] : [m, b];
  }

  // Fill a world-space polygon. Returns false when fully clipped.
  function fillPoly(ctx, cam, pts) {
    const cs = clipPoly(pts.map((p) => cam.toCam(p)), cam.near);
    if (cs.length < 3) return false;
    ctx.beginPath();
    cs.forEach((c, i) => {
      const s = cam.proj(c);
      i ? ctx.lineTo(s[0], s[1]) : ctx.moveTo(s[0], s[1]);
    });
    ctx.closePath();
    ctx.fill();
    return true;
  }

  // Stroke a world-space segment with a width given in metres
  // (perspective-scaled, never thinner than minPx).
  function strokeSeg(ctx, cam, a, b, widthM, minPx = 1) {
    const seg = clipSeg(cam.toCam(a), cam.toCam(b), cam.near);
    if (!seg) return;
    const sa = cam.proj(seg[0]), sb = cam.proj(seg[1]);
    const depth = (seg[0][2] + seg[1][2]) / 2;
    ctx.lineWidth = Math.max(minPx, widthM * cam.f / depth);
    ctx.beginPath();
    ctx.moveTo(sa[0], sa[1]);
    ctx.lineTo(sb[0], sb[1]);
    ctx.stroke();
  }

  // Ground-plane circle (y = 0) as a polygon.
  function groundCircle(x, z, r, n = 16) {
    const pts = [];
    for (let i = 0; i < n; i++) {
      const a = (i / n) * Math.PI * 2;
      pts.push([x + Math.cos(a) * r, 0.01, z + Math.sin(a) * r]);
    }
    return pts;
  }

  // Split a ground line into short pieces (better perspective width + clipping);
  // optional dash pattern [on, off] in metres.
  function splitLine(x0, z0, x1, z1, dash, maxLen = 4) {
    const len = Math.hypot(x1 - x0, z1 - z0);
    const dx = (x1 - x0) / len, dz = (z1 - z0) / len;
    const out = [];
    const push = (s, e) => {
      const n = Math.max(1, Math.ceil((e - s) / maxLen));
      for (let i = 0; i < n; i++) {
        const a = s + ((e - s) * i) / n, b = s + ((e - s) * (i + 1)) / n;
        out.push([[x0 + dx * a, 0.02, z0 + dz * a], [x0 + dx * b, 0.02, z0 + dz * b]]);
      }
    };
    if (!dash) push(0, len);
    else for (let s = 0; s < len; s += dash[0] + dash[1]) push(s, Math.min(len, s + dash[0]));
    return out;
  }

  // Orbit / pan / zoom with mouse, touch and pen.
  function attachControls(canvas, cam, opts = {}) {
    const pointers = new Map();
    let lastPinch = null, moved = 0, mode = null;

    canvas.addEventListener('contextmenu', (e) => e.preventDefault());

    canvas.addEventListener('pointerdown', (e) => {
      canvas.setPointerCapture(e.pointerId);
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
      moved = 0;
      mode = (e.button === 2 || e.shiftKey || e.ctrlKey || e.metaKey) ? 'pan' : 'orbit';
      cam.anim = null;
    });

    canvas.addEventListener('pointermove', (e) => {
      if (!pointers.has(e.pointerId)) { opts.onHover && opts.onHover(e); return; }
      const p = pointers.get(e.pointerId);
      const dx = e.clientX - p.x, dy = e.clientY - p.y;
      p.x = e.clientX; p.y = e.clientY;
      moved += Math.abs(dx) + Math.abs(dy);

      if (pointers.size === 2) {
        const [a, b] = [...pointers.values()];
        const d = Math.hypot(a.x - b.x, a.y - b.y);
        if (lastPinch) cam.dist = clampDist(cam.dist * (lastPinch / d));
        lastPinch = d;
        pan(dx / 2, dy / 2);
        return;
      }
      if (mode === 'pan') pan(dx, dy);
      else {
        cam.yaw -= dx * 0.006;
        cam.pitch = Math.min(1.5, Math.max(0.04, cam.pitch + dy * 0.005));
      }
    });

    const end = (e) => {
      const wasClick = pointers.size === 1 && moved < 5;
      pointers.delete(e.pointerId);
      if (pointers.size < 2) lastPinch = null;
      if (wasClick && opts.onClick) opts.onClick(e);
    };
    canvas.addEventListener('pointerup', end);
    canvas.addEventListener('pointercancel', (e) => { pointers.delete(e.pointerId); lastPinch = null; });

    canvas.addEventListener('wheel', (e) => {
      e.preventDefault();
      cam.anim = null;
      cam.dist = clampDist(cam.dist * Math.exp(e.deltaY * 0.0012));
    }, { passive: false });

    function clampDist(d) { return Math.min(260, Math.max(4, d)); }

    function pan(dx, dy) {
      // move the target over the ground plane, scaled to the current distance
      const k = cam.dist / cam.f * 1.2;
      const r = [cam.right[0], 0, cam.right[2]];
      const f = norm([cam.fwd[0], 0, cam.fwd[2]]);
      cam.target[0] = clamp(cam.target[0] - (r[0] * dx - f[0] * dy) * k, -80, 80);
      cam.target[2] = clamp(cam.target[2] - (r[2] * dx - f[2] * dy) * k, -60, 60);
    }
    const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
  }

  window.R3 = { Camera, clipPoly, clipSeg, fillPoly, strokeSeg, groundCircle, splitLine, attachControls, lerp };
})();
