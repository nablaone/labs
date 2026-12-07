#!/usr/bin/env python3
"""Model tools for the integer-only llama2.c runtime (common/sw/llm).

  export.py export  <model.bin> <tok.bin> <outdir> [--ctx N] [--prompt TEXT]
      Writes <outdir>/model.h and <outdir>/model.c: int8 weights with
      per-row scales, Q16 norm gains, Q30 RoPE tables, exp2 and sigmoid
      lookup tables, the vocabulary and the encoded prompt.
      Also <outdir>/model_w4.h/.c: the layer matrices (wq..w3) again as
      int4 (per-row scale, -7..7), two per byte, rows padded to a
      multiple of 8 elements, for the int4 builds (exp 13).

  export.py ref     <model.bin> <tok.bin> <steps> <out.tokens> [--prompt TEXT]
      Float32 reference forward pass (numpy, mirrors llama2.c run.c), greedy.
      Writes the token ids, one per line, and prints the text.

  export.py encode  <tok.bin> <vocab> <text>
      Token ids of <text> (BOS + BPE), one line, for checking the C encoder.

  export.py compare <ref.tokens> <int.tokens> <forced.argmax> <tok.bin>
      Accuracy of the integer runtime against the float reference:
      teacher-forced top-1 agreement, and the first divergence of the
      free-running integer generation.

Runs in the riscv-lab container (python3 + numpy).
"""
import struct
import sys

import numpy as np

# ---------------------------------------------------------------- reading


def read_model(path):
    b = open(path, "rb").read()
    dim, hidden, n_layers, n_heads, n_kv, vocab, seq = struct.unpack("7i", b[:28])
    shared = vocab > 0
    vocab = abs(vocab)
    w = np.frombuffer(b[28:], dtype=np.float32)
    hs = dim // n_heads
    kv_dim = dim * n_kv // n_heads
    cfg = dict(dim=dim, hidden=hidden, n_layers=n_layers, n_heads=n_heads,
               n_kv=n_kv, vocab=vocab, seq=seq, hs=hs, kv_dim=kv_dim)
    p = 0

    def take(*shape):
        nonlocal p
        n = int(np.prod(shape))
        a = w[p:p + n].reshape(shape)
        p += n
        return a

    W = {}
    W["emb"] = take(vocab, dim)
    W["rms_att"] = take(n_layers, dim)
    W["wq"] = take(n_layers, dim, dim)
    W["wk"] = take(n_layers, kv_dim, dim)
    W["wv"] = take(n_layers, kv_dim, dim)
    W["wo"] = take(n_layers, dim, dim)
    W["rms_ffn"] = take(n_layers, dim)
    W["w1"] = take(n_layers, hidden, dim)
    W["w2"] = take(n_layers, dim, hidden)
    W["w3"] = take(n_layers, hidden, dim)
    W["rms_final"] = take(dim)
    p += seq * hs  # legacy freq_cis_real + freq_cis_imag
    W["cls"] = W["emb"] if shared else take(vocab, dim)
    assert p == len(w), (p, len(w))
    return cfg, W


def read_tokenizer(path, vocab):
    b = open(path, "rb").read()
    (max_len,) = struct.unpack("i", b[:4])
    p = 4
    pieces, scores = [], []
    for _ in range(vocab):
        score, n = struct.unpack("fi", b[p:p + 8])
        p += 8
        pieces.append(b[p:p + n])
        p += n
        scores.append(score)
    return pieces, scores


def encode(text, pieces, scores):
    """llama2.c encode(): BOS, dummy-prefix space, bytes, greedy BPE merges."""
    lookup = {s: i for i, s in enumerate(pieces)}
    toks = [1]  # BOS
    if text:
        toks.append(lookup[b" "])
    for ch in text.encode("utf-8"):
        c = bytes([ch])
        toks.append(lookup[c] if c in lookup else ch + 3)
    while True:
        best, best_i, best_id = -1e10, -1, -1
        for i in range(1, len(toks) - 1):
            m = pieces[toks[i]] + pieces[toks[i + 1]]
            if m in lookup and scores[lookup[m]] > best:
                best, best_i, best_id = scores[lookup[m]], i, lookup[m]
        if best_i < 0:
            break
        toks[best_i:best_i + 2] = [best_id]
    return toks


def piece_bytes(pieces, prev, tok):
    """llama2.c decode(): strip the space after BOS, turn <0xHH> into a byte."""
    s = pieces[tok]
    if prev == 1 and s.startswith(b" "):
        s = s[1:]
    if len(s) == 6 and s.startswith(b"<0x") and s.endswith(b">"):
        s = bytes([int(s[3:5], 16)])
    return s


# ---------------------------------------------------------------- float reference


def ref_forward_factory(cfg, W):
    dim, hs, kv_dim = cfg["dim"], cfg["hs"], cfg["kv_dim"]
    kv_mul = cfg["n_heads"] // cfg["n_kv"]
    L, seq = cfg["n_layers"], cfg["seq"]
    kc = np.zeros((L, seq, kv_dim), np.float32)
    vc = np.zeros((L, seq, kv_dim), np.float32)
    f32 = np.float32

    def rmsnorm(x, g):
        ss = f32(np.mean(x * x, dtype=np.float32)) + f32(1e-5)
        return g * (x * f32(1.0 / np.sqrt(ss)))

    def forward(tok, pos):
        x = W["emb"][tok].copy()
        for l in range(L):
            xb = rmsnorm(x, W["rms_att"][l])
            q = W["wq"][l] @ xb
            k = W["wk"][l] @ xb
            v = W["wv"][l] @ xb
            for i in range(0, dim, 2):
                freq = 1.0 / (10000.0 ** ((i % hs) / hs))
                val = pos * freq
                c, s = np.cos(val), np.sin(val)
                for vec in ((q, k) if i < kv_dim else (q,)):
                    v0, v1 = vec[i], vec[i + 1]
                    vec[i], vec[i + 1] = v0 * c - v1 * s, v0 * s + v1 * c
            kc[l, pos], vc[l, pos] = k, v
            out = np.zeros(dim, np.float32)
            for h in range(cfg["n_heads"]):
                kh = (h // kv_mul) * hs
                qh = q[h * hs:(h + 1) * hs]
                sc = kc[l, :pos + 1, kh:kh + hs] @ qh / np.sqrt(hs)
                e = np.exp(sc - sc.max())
                a = e / e.sum()
                out[h * hs:(h + 1) * hs] = a @ vc[l, :pos + 1, kh:kh + hs]
            x = x + W["wo"][l] @ out
            xb = rmsnorm(x, W["rms_ffn"][l])
            h1 = W["w1"][l] @ xb
            h3 = W["w3"][l] @ xb
            hb = h1 * (1.0 / (1.0 + np.exp(-h1))) * h3
            x = x + W["w2"][l] @ hb.astype(np.float32)
        x = rmsnorm(x, W["rms_final"])
        return W["cls"] @ x

    return forward


# ---------------------------------------------------------------- export


def qrows(m, qmax=127):
    """Per-row symmetric int8 (qmax 127) or int4 (qmax 7). Row scale
    s = max|row|/qmax stored as multiplier M (31 bit) and shift E with
    s = M * 2^-E."""
    m = np.asarray(m, np.float64)
    amax = np.abs(m).max(axis=-1)
    s = np.where(amax > 0, amax / float(qmax), 1e-12)
    q = np.clip(np.round(m / s[..., None]), -qmax, qmax).astype(np.int8)
    E = 30 - np.floor(np.log2(s)).astype(np.int64)
    M = np.round(s * np.exp2(E.astype(np.float64))).astype(np.int64)
    over = M >= (1 << 31)
    M = np.where(over, M >> 1, M)
    E = np.where(over, E - 1, E)
    assert (M < (1 << 31)).all() and (E >= 0).all() and (E < 64).all()
    return q, M.astype(np.int32), E.astype(np.int8)


def c_array(ctype, name, a, per_line=16):
    a = np.asarray(a).reshape(-1)
    lines = []
    for i in range(0, len(a), per_line):
        lines.append("  " + ", ".join(str(int(v)) for v in a[i:i + per_line]) + ",")
    # word aligned: dot4 loads int8 data 4 bytes at a time
    return "const %s %s[%d] __attribute__((aligned(4))) = {\n%s\n};\n" % (
        ctype, name, len(a), "\n".join(lines))


def export(model, tokfile, outdir, ctx, prompt):
    cfg, W = read_model(model)
    pieces, scores = read_tokenizer(tokfile, cfg["vocab"])
    ptoks = encode(prompt, pieces, scores)
    assert ctx <= cfg["seq"]
    hdr, src = [], []
    hdr.append("// Generated by common/sw/llm/tools/export.py, do not edit.")
    hdr.append("#ifndef LLM_MODEL_H\n#define LLM_MODEL_H\n#include <stdint.h>")
    for k in ("dim", "hidden", "n_layers", "n_heads", "n_kv", "vocab", "hs", "kv_dim"):
        hdr.append("#define LLM_%s %d" % (k.upper(), cfg[k]))
    hdr.append("#define LLM_CTX %d          // KV cache length (model trained with %d)"
               % (ctx, cfg["seq"]))
    hdr.append("#define LLM_PROMPT_LEN %d" % len(ptoks))
    src.append('// Generated by common/sw/llm/tools/export.py, do not edit.\n#include "model.h"\n')

    total = 0
    for name in ("emb", "wq", "wk", "wv", "wo", "w1", "w2", "w3"):
        q, M, E = qrows(W[name])
        total += q.size
        src.append(c_array("int8_t", "W_%s" % name, q))
        src.append(c_array("int32_t", "M_%s" % name, M))
        src.append(c_array("int8_t", "E_%s" % name, E))
        hdr.append("extern const int8_t W_%s[%d];\nextern const int32_t M_%s[%d];\n"
                   "extern const int8_t E_%s[%d];" % (name, q.size, name, M.size, name, E.size))
    for name in ("rms_att", "rms_ffn", "rms_final"):
        g = np.round(np.asarray(W[name], np.float64) * 65536).astype(np.int64)
        assert np.abs(g).max() < 2 ** 31
        src.append(c_array("int32_t", "G_%s" % name, g))
        hdr.append("extern const int32_t G_%s[%d];" % (name, g.size))

    # RoPE: angle = pos * 10000^-(2f/hs) for f in 0..hs/2-1, Q30 cos/sin
    hs = cfg["hs"]
    f = np.arange(hs // 2)
    freq = 1.0 / (10000.0 ** (2 * f / hs))
    ang = np.arange(ctx)[:, None] * freq[None, :]
    src.append(c_array("int32_t", "ROPE_COS", np.round(np.cos(ang) * 2 ** 30)))
    src.append(c_array("int32_t", "ROPE_SIN", np.round(np.sin(ang) * 2 ** 30)))
    hdr.append("extern const int32_t ROPE_COS[%d];\nextern const int32_t ROPE_SIN[%d];"
               % (ang.size, ang.size))
    # 2^(-k/256), k = 0..256, Q16
    src.append(c_array("int32_t", "EXP2_LUT", np.round(np.exp2(-np.arange(257) / 256) * 65536)))
    # sigmoid on [-8, 8] in steps of 1/16, Q16
    xs = -8 + np.arange(257) / 16
    src.append(c_array("int32_t", "SIGMOID_LUT", np.round(65536 / (1 + np.exp(-xs)))))
    hdr.append("extern const int32_t EXP2_LUT[257];\nextern const int32_t SIGMOID_LUT[257];")
    hdr.append("#define LLM_INV_SQRT_HS_Q30 %d" % round(2 ** 30 / np.sqrt(hs)))

    # vocabulary for decode(): pieces as bytes, offsets
    blob, offs = bytearray(), []
    for p in pieces:
        offs.append(len(blob))
        blob += p + b"\0"
    src.append(c_array("uint16_t", "VOCAB_OFF", offs))
    src.append(c_array("uint8_t", "VOCAB_BLOB", list(blob), 24))
    src.append(c_array("int16_t", "PROMPT", ptoks))
    # BPE merge priority for the on-target encoder: dense rank of the
    # float scores (only their order matters; equal scores, equal rank)
    distinct = sorted(set(scores))
    rank = [distinct.index(s) for s in scores]
    src.append(c_array("int16_t", "SCORE_RANK", rank))
    hdr.append("extern const uint16_t VOCAB_OFF[%d];\nextern const uint8_t VOCAB_BLOB[%d];\n"
               "extern const int16_t PROMPT[%d];\nextern const int16_t SCORE_RANK[%d];"
               % (len(offs), len(blob), len(ptoks), len(rank)))
    hdr.append("#endif")
    open(outdir + "/model.h", "w").write("\n".join(hdr) + "\n")
    open(outdir + "/model.c", "w").write("\n".join(src))
    print("export: %d int8 weights, prompt %r -> %s, ctx %d" % (total, prompt, ptoks, ctx))
    export_w4(W, outdir)


def export_w4(W, outdir):
    """int4 copies of the layer matrices: element 2j in the low nibble of
    byte j (the lab's nibble order, common/sw/rt/xops4.h). Each row is
    padded with zeros to a multiple of 8 elements (one 32-bit word)."""
    hdr = ["// Generated by common/sw/llm/tools/export.py, do not edit.",
           "#ifndef LLM_MODEL_W4_H\n#define LLM_MODEL_W4_H\n#include <stdint.h>"]
    src = ['// Generated by common/sw/llm/tools/export.py, do not edit.\n#include "model_w4.h"\n']
    total = 0
    for name in ("wq", "wk", "wv", "wo", "w1", "w2", "w3"):
        q, M, E = qrows(W[name], 7)
        cols = q.shape[-1]
        pc = (cols + 7) // 8 * 8
        q = q.reshape(-1, cols).astype(np.int64)
        q = np.pad(q, ((0, 0), (0, pc - cols)))
        packed = (q[:, 0::2] & 0xF) | ((q[:, 1::2] & 0xF) << 4)
        total += q.size
        src.append(c_array("uint8_t", "W4_%s" % name, packed))
        src.append(c_array("int32_t", "M4_%s" % name, M))
        src.append(c_array("int8_t", "E4_%s" % name, E))
        hdr.append("extern const uint8_t W4_%s[%d];\nextern const int32_t M4_%s[%d];\n"
                   "extern const int8_t E4_%s[%d];" % (name, packed.size, name, M.size, name, E.size))
    hdr.append("#endif")
    open(outdir + "/model_w4.h", "w").write("\n".join(hdr) + "\n")
    open(outdir + "/model_w4.c", "w").write("\n".join(src))
    print("export: %d int4 weights (padded) -> model_w4.c" % total)


# ---------------------------------------------------------------- commands


def cmd_ref(model, tokfile, steps, out, prompt):
    cfg, W = read_model(model)
    pieces, scores = read_tokenizer(tokfile, cfg["vocab"])
    ptoks = encode(prompt, pieces, scores)
    fwd = ref_forward_factory(cfg, W)
    toks, tok = [ptoks[0]], ptoks[0]
    for pos in range(steps):
        logits = fwd(tok, pos)
        nxt = ptoks[pos + 1] if pos + 1 < len(ptoks) else int(np.argmax(logits))
        if nxt == 1:
            break
        toks.append(nxt)
        tok = nxt
    open(out, "w").write("\n".join(map(str, toks)) + "\n")
    text = b"".join(piece_bytes(pieces, a, b) for a, b in zip(toks, toks[1:]))
    print(text.decode("utf-8", "replace"))


def cmd_compare(ref_file, int_file, forced_file, tokfile):
    ref = [int(t) for t in open(ref_file)]
    gen = [int(t) for t in open(int_file)]
    forced = [int(t) for t in open(forced_file)]
    # forced[i] = argmax of the integer model at position i, fed ref[0..i]
    n = min(len(ref) - 1, len(forced))
    agree = sum(1 for i in range(n) if forced[i] == ref[i + 1])
    print("teacher-forced top-1 agreement: %d / %d = %.1f%%" % (agree, n, 100.0 * agree / n))
    div = next((i for i in range(min(len(ref), len(gen))) if ref[i] != gen[i]), None)
    if div is None:
        print("free-running: identical for all %d tokens" % min(len(ref), len(gen)))
    else:
        print("free-running: first divergence at token %d of %d" % (div, min(len(ref), len(gen))))


def opt(args, name, default):
    if name in args:
        i = args.index(name)
        v = args[i + 1]
        del args[i:i + 2]
        return v
    return default


if __name__ == "__main__":
    a = sys.argv[1:]
    prompt = opt(a, "--prompt", "Once upon a time")
    ctx = int(opt(a, "--ctx", "256"))
    if a[0] == "export":
        export(a[1], a[2], a[3], ctx, prompt)
    elif a[0] == "ref":
        cmd_ref(a[1], a[2], int(a[3]), a[4], prompt)
    elif a[0] == "encode":
        pieces, scores = read_tokenizer(a[1], int(a[2]))
        print(" ".join(map(str, encode(a[3], pieces, scores))))
    elif a[0] == "compare":
        cmd_compare(a[1], a[2], a[3], a[4])
    else:
        sys.exit(__doc__)
