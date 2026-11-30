/* Minimal canvas line charts with crosshair tooltip and a live cursor. */
(function (root) {
  'use strict';

  const INK = { primary: '#f0efec', secondary: '#c3c2b7', muted: '#8f8e86', grid: '#2e2e2b', axis: '#4a4a46', surface: '#1f1f1d' };

  function niceStep(range, target) {
    const raw = range / target;
    const mag = Math.pow(10, Math.floor(Math.log10(raw)));
    const n = raw / mag;
    return (n < 1.5 ? 1 : n < 3 ? 2 : n < 7 ? 5 : 10) * mag;
  }

  class LineChart {
    constructor(container, opts) {
      this.opts = Object.assign({ xFmt: v => v, yFmt: v => v, yMin: 0 }, opts);
      this.el = container;
      this.canvas = document.createElement('canvas');
      this.tip = document.createElement('div');
      this.tip.className = 'chart-tip';
      container.appendChild(this.canvas);
      container.appendChild(this.tip);
      this.series = [];
      this.refs = [];
      this.cursorX = null;
      this.hoverX = null;
      this.canvas.addEventListener('mousemove', e => this.onMove(e));
      this.canvas.addEventListener('mouseleave', () => { this.hoverX = null; this.tip.style.display = 'none'; this.draw(); });
      new ResizeObserver(() => this.draw()).observe(container);
    }
    set(series, refs, labels) {
      this.series = series; this.refs = refs || [];
      if (labels) Object.assign(this.opts, labels);
      this.draw();
    }
    setCursor(xs) { this.cursorX = xs; this.draw(); }

    layout() {
      const r = this.el.getBoundingClientRect();
      const dpr = window.devicePixelRatio || 1;
      const w = Math.max(200, r.width), h = Math.max(140, r.height);
      if (this.canvas.width !== Math.round(w * dpr) || this.canvas.height !== Math.round(h * dpr)) {
        this.canvas.width = Math.round(w * dpr); this.canvas.height = Math.round(h * dpr);
        this.canvas.style.width = w + 'px'; this.canvas.style.height = h + 'px';
      }
      const pad = { l: 66, r: 14, t: 10, b: 34 };
      return { w, h, dpr, pad, pw: w - pad.l - pad.r, ph: h - pad.t - pad.b };
    }

    extent() {
      let x0 = Infinity, x1 = -Infinity, y1 = -Infinity, y0 = this.opts.yMin;
      for (const s of this.series) for (const [x, y] of s.points) {
        if (x < x0) x0 = x; if (x > x1) x1 = x; if (y > y1) y1 = y; if (this.opts.yMin == null && y < y0) y0 = y;
      }
      for (const r of this.refs) if (r.y != null && r.y > y1 && r.y < y1 * (this.opts.refMaxStretch || 1.6)) y1 = r.y;
      if (this.opts.xMin != null) x0 = this.opts.xMin;
      if (this.opts.xMax != null) x1 = this.opts.xMax;
      if (!isFinite(x0)) { x0 = 0; x1 = 1; y1 = 1; }
      if (x1 <= x0) x1 = x0 + 1;
      if (!(y1 > y0)) y1 = y0 + 1;
      return { x0, x1, y0: y0 == null ? 0 : y0, y1: y1 * 1.08 };
    }

    draw() {
      const L = this.layout();
      const ctx = this.canvas.getContext('2d');
      ctx.setTransform(L.dpr, 0, 0, L.dpr, 0, 0);
      ctx.clearRect(0, 0, L.w, L.h);
      const E = this.extent();
      this.E = E; this.L = L;
      const X = v => L.pad.l + (v - E.x0) / (E.x1 - E.x0) * L.pw;
      const Y = v => L.pad.t + L.ph - (v - E.y0) / (E.y1 - E.y0) * L.ph;
      this.X = X; this.Y = Y;

      // grid + axes
      ctx.font = '11px ui-sans-serif, system-ui, sans-serif';
      ctx.lineWidth = 1;
      const ys = niceStep(E.y1 - E.y0, 4);
      ctx.textAlign = 'right'; ctx.textBaseline = 'middle';
      for (let v = Math.ceil(E.y0 / ys) * ys; v <= E.y1; v += ys) {
        ctx.strokeStyle = INK.grid; ctx.beginPath(); ctx.moveTo(L.pad.l, Math.round(Y(v)) + 0.5); ctx.lineTo(L.pad.l + L.pw, Math.round(Y(v)) + 0.5); ctx.stroke();
        ctx.fillStyle = INK.muted; ctx.fillText(this.opts.yFmt(v), L.pad.l - 6, Y(v));
      }
      const xs = niceStep(E.x1 - E.x0, 6);
      ctx.textAlign = 'center'; ctx.textBaseline = 'top';
      for (let v = Math.ceil(E.x0 / xs) * xs; v <= E.x1 + 1e-9; v += xs) {
        ctx.fillStyle = INK.muted; ctx.fillText(this.opts.xFmt(v), X(v), L.pad.t + L.ph + 6);
        ctx.strokeStyle = INK.axis; ctx.beginPath(); ctx.moveTo(Math.round(X(v)) + 0.5, L.pad.t + L.ph); ctx.lineTo(Math.round(X(v)) + 0.5, L.pad.t + L.ph + 4); ctx.stroke();
      }
      ctx.strokeStyle = INK.axis; ctx.beginPath(); ctx.moveTo(L.pad.l, L.pad.t + L.ph + 0.5); ctx.lineTo(L.pad.l + L.pw, L.pad.t + L.ph + 0.5); ctx.stroke();
      ctx.fillStyle = INK.secondary; ctx.textAlign = 'right'; ctx.textBaseline = 'bottom';
      ctx.fillText(this.opts.xLabel || '', L.pad.l + L.pw, L.h - 2);
      ctx.save(); ctx.translate(11, L.pad.t + L.ph / 2); ctx.rotate(-Math.PI / 2); ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(this.opts.yLabel || '', 0, 0); ctx.restore();

      // reference lines (e.g. MAP)
      for (const r of this.refs) {
        if (r.y == null || r.y > E.y1) continue;
        ctx.strokeStyle = r.color || '#d03b3b'; ctx.setLineDash([5, 4]); ctx.lineWidth = 1.25;
        ctx.beginPath(); ctx.moveTo(L.pad.l, Y(r.y)); ctx.lineTo(L.pad.l + L.pw, Y(r.y)); ctx.stroke(); ctx.setLineDash([]);
        ctx.fillStyle = INK.secondary; ctx.textAlign = 'left'; ctx.textBaseline = 'bottom';
        ctx.fillText(r.label, L.pad.l + 4, Y(r.y) - 2);
      }
      for (const r of this.refs) {
        if (r.x == null) continue;
        ctx.strokeStyle = r.color || INK.muted; ctx.setLineDash([3, 3]); ctx.lineWidth = 1;
        ctx.beginPath(); ctx.moveTo(X(r.x), L.pad.t); ctx.lineTo(X(r.x), L.pad.t + L.ph); ctx.stroke(); ctx.setLineDash([]);
        if (r.label) { ctx.fillStyle = INK.secondary; ctx.textAlign = 'left'; ctx.textBaseline = 'top'; ctx.fillText(r.label, X(r.x) + 3, L.pad.t + 2); }
      }

      // series (draw back-to-front so the current run sits on top)
      ctx.save();
      ctx.beginPath(); ctx.rect(L.pad.l, L.pad.t - 2, L.pw, L.ph + 4); ctx.clip();
      for (let i = this.series.length - 1; i >= 0; i--) {
        const s = this.series[i];
        ctx.strokeStyle = s.color; ctx.lineWidth = 2; ctx.lineJoin = 'round';
        if (s.dash) ctx.setLineDash(s.dash);
        ctx.beginPath();
        s.points.forEach(([x, y], k) => { k ? ctx.lineTo(X(x), Y(y)) : ctx.moveTo(X(x), Y(y)); });
        ctx.stroke(); ctx.setLineDash([]);
        if (s.marker) this.dot(ctx, X(s.marker[0]), Y(s.marker[1]), s.color, 4.5);
      }
      ctx.restore();

      // live cursor (animation time)
      if (this.cursorX) {
        this.cursorX.forEach((cx, i) => {
          const s = this.series[i];
          if (cx == null || !s) return;
          const y = this.valueAt(s, cx);
          if (y == null) return;
          this.dot(ctx, X(cx), Y(y), s.color, 4);
        });
        const c0 = this.cursorX.find(c => c != null);
        if (c0 != null && c0 >= E.x0 && c0 <= E.x1) {
          ctx.strokeStyle = 'rgba(240,239,236,0.25)'; ctx.lineWidth = 1;
          ctx.beginPath(); ctx.moveTo(X(c0) + 0.5, L.pad.t); ctx.lineTo(X(c0) + 0.5, L.pad.t + L.ph); ctx.stroke();
        }
      }
      // hover crosshair
      if (this.hoverX != null) {
        ctx.strokeStyle = 'rgba(240,239,236,0.45)'; ctx.lineWidth = 1;
        ctx.beginPath(); ctx.moveTo(X(this.hoverX) + 0.5, L.pad.t); ctx.lineTo(X(this.hoverX) + 0.5, L.pad.t + L.ph); ctx.stroke();
        this.series.forEach(s => { const y = this.valueAt(s, this.hoverX); if (y != null) this.dot(ctx, X(this.hoverX), Y(y), s.color, 4); });
      }
    }
    dot(ctx, x, y, color, r) {
      ctx.beginPath(); ctx.arc(x, y, r + 2, 0, Math.PI * 2); ctx.fillStyle = INK.surface; ctx.fill();
      ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fillStyle = color; ctx.fill();
    }
    valueAt(s, x) {
      const p = s.points;
      if (!p.length || x < p[0][0] || x > p[p.length - 1][0]) return null;
      let lo = 0, hi = p.length - 1;
      while (hi - lo > 1) { const m = (lo + hi) >> 1; if (p[m][0] <= x) lo = m; else hi = m; }
      const [x0, y0] = p[lo], [x1, y1] = p[hi];
      return x1 === x0 ? y0 : y0 + (y1 - y0) * (x - x0) / (x1 - x0);
    }
    onMove(e) {
      if (!this.E) return;
      const r = this.canvas.getBoundingClientRect();
      const px = e.clientX - r.left;
      const L = this.L, E = this.E;
      if (px < L.pad.l || px > L.pad.l + L.pw) { this.hoverX = null; this.tip.style.display = 'none'; this.draw(); return; }
      this.hoverX = E.x0 + (px - L.pad.l) / L.pw * (E.x1 - E.x0);
      this.draw();
      const rows = this.series.map(s => {
        const y = this.valueAt(s, this.hoverX);
        return y == null ? '' : `<div><i style="background:${s.color}"></i>${s.label}<b>${this.opts.yFmtTip ? this.opts.yFmtTip(y) : this.opts.yFmt(y)}</b></div>`;
      }).join('');
      this.tip.innerHTML = `<div class="tip-x">${this.opts.xFmtTip ? this.opts.xFmtTip(this.hoverX) : this.opts.xFmt(this.hoverX)}</div>${rows}`;
      this.tip.style.display = 'block';
      const tw = this.tip.offsetWidth;
      this.tip.style.left = (px + 14 + tw > r.width ? px - tw - 10 : px + 14) + 'px';
      this.tip.style.top = '8px';
    }
  }

  /** 100%-stacked horizontal bars (energy budget), one bar per run. */
  class StackBars {
    constructor(container) {
      this.el = container;
    }
    set(rows, cats) {
      this.el.innerHTML = '';
      const legend = document.createElement('div');
      legend.className = 'stack-legend';
      legend.innerHTML = cats.map(c => `<span><i style="background:${c.color}${c.pattern ? ';background-image:' + c.pattern : ''}"></i>${c.label}</span>`).join('');
      this.el.appendChild(legend);
      for (const r of rows) {
        const row = document.createElement('div');
        row.className = 'stack-row';
        const total = cats.reduce((a, c) => a + Math.max(0, r.values[c.key] || 0), 0) || 1;
        row.innerHTML = `<div class="stack-label"><i style="background:${r.color}"></i>${r.label}</div><div class="stack-bar">` +
          cats.map(c => {
            const f = Math.max(0, r.values[c.key] || 0) / total;
            if (f <= 0.002) return '';
            const pct = (f * 100).toFixed(f < 0.1 ? 1 : 0) + '%';
            return `<div class="seg" style="flex:${f};background:${c.color}${c.pattern ? ';background-image:' + c.pattern : ''}" title="${c.label}: ${pct}">${f > 0.075 ? pct : ''}</div>`;
          }).join('') + '</div>';
        this.el.appendChild(row);
      }
    }
  }

  root.Charts = { LineChart, StackBars, INK };
})(window);
