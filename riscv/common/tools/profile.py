#!/usr/bin/env python3
"""Turn a testbench profile (common/sim/prof.v) into a hotspot report.

  profile.py <prof.txt> <prog.elf> [top_n]

prof.txt lines: "pc instr n cycles" (hex pc and instr). Every cycle is
charged to the instruction that retired at the end of it, stalls,
bubbles and vector waits included, so "cycles - n" per instruction is
time lost to the pipeline.

Source attribution uses addr2line with inlining (-i): a cycle is charged
to the innermost function and source line, so a kernel inlined into
llm_forward still shows up under its own name.
Runs in the riscv-lab container (needs riscv64-unknown-elf-addr2line, objdump).
"""
import collections
import subprocess
import sys

CROSS = "riscv64-unknown-elf-"


def classify(ins):
    op, f3, f7 = ins & 0x7F, (ins >> 12) & 7, ins >> 25
    if op == 0x03: return "load"
    if op == 0x23: return "store"
    if op == 0x63: return "branch"
    if op in (0x6F, 0x67): return "jump"
    if op == 0x13: return "alu-imm"
    if op == 0x33: return "mul" if f7 == 1 else "alu-reg"
    if op in (0x37, 0x17): return "lui/auipc"
    if op == 0x73: return "csr"
    if op == 0x0B: return "custom (mac)"
    if op in (0x57, 0x07, 0x27): return "vector"
    return "other"


def main():
    prof, elf = sys.argv[1], sys.argv[2]
    top = int(sys.argv[3]) if len(sys.argv) > 3 else 25
    rows = []
    for line in open(prof):
        pc, ins, n, cyc = line.split()
        rows.append((int(pc, 16), int(ins, 16), int(n), int(cyc)))
    total_c = sum(r[3] for r in rows)
    total_n = sum(r[2] for r in rows)

    # addr2line: innermost function + file:line for every pc
    pcs = "\n".join("%x" % r[0] for r in rows) + "\n"
    # -a prints each address before its frames; with -i one pc can have
    # several (function, location) pairs, the first is the innermost
    out = subprocess.run([CROSS + "addr2line", "-e", elf, "-a", "-f", "-i", "-C"],
                         input=pcs, capture_output=True, text=True).stdout.splitlines()
    where = {}
    i = 0
    while i < len(out):
        addr = int(out[i], 16)
        func, loc = out[i + 1], out[i + 2]
        where[addr] = (func, loc)
        i += 3
        while i < len(out) and not out[i].startswith("0x"):
            i += 1  # outer inline frames

    disasm = {}
    for l in subprocess.run([CROSS + "objdump", "-d", "--no-show-raw-insn", elf],
                            capture_output=True, text=True).stdout.splitlines():
        p = l.split(":", 1)
        if len(p) == 2 and p[0].strip() and all(c in "0123456789abcdef" for c in p[0].strip()):
            disasm[int(p[0].strip(), 16)] = p[1].strip()

    src_cache = {}

    def src(loc):
        path, _, ln = loc.partition(":")
        ln = ln.split()[0] if ln else "?"
        if path not in src_cache:
            try:
                src_cache[path] = open(path).read().splitlines()
            except OSError:
                src_cache[path] = []
        try:
            return src_cache[path][int(ln) - 1].strip()
        except (ValueError, IndexError):
            return ""

    def pct(c):
        return 100.0 * c / total_c

    print("== total: %d cycles, %d instructions retired, CPI %.3f" % (total_c, total_n, total_c / total_n))

    print("\n== by function (innermost, after inlining)")
    print("   cycles      %%    instrs        CPI   lost to stalls")
    agg = collections.defaultdict(lambda: [0, 0])
    for pc, ins, n, c in rows:
        f = where.get(pc, ("?", "?"))[0]
        agg[f][0] += c
        agg[f][1] += n
    for f, (c, n) in sorted(agg.items(), key=lambda kv: -kv[1][0])[:15]:
        print("%12d %5.1f%% %10d %7.2f %10d  %s" % (c, pct(c), n, c / n, c - n, f))

    print("\n== by source line (top %d)" % top)
    agg = collections.defaultdict(lambda: [0, 0])
    for pc, ins, n, c in rows:
        loc = where.get(pc, ("?", "?"))[1]
        agg[loc][0] += c
        agg[loc][1] += n
    for loc, (c, n) in sorted(agg.items(), key=lambda kv: -kv[1][0])[:top]:
        short = loc.split("/")[-1].split(" ")[0]
        print("%12d %5.1f%%  CPI %5.2f  %-16s %s" % (c, pct(c), c / n, short, src(loc)[:70]))

    print("\n== instruction mix")
    print("   class          retired      %%     cycles      %%")
    mix_n = collections.Counter()
    mix_c = collections.Counter()
    for pc, ins, n, c in rows:
        k = classify(ins)
        mix_n[k] += n
        mix_c[k] += c
    for k, c in mix_c.most_common():
        print("   %-13s %10d %5.1f%% %10d %5.1f%%" % (k, mix_n[k], 100.0 * mix_n[k] / total_n, c, pct(c)))

    print("\n== hottest instructions (top %d), with their loop context" % top)
    for pc, ins, n, c in sorted(rows, key=lambda r: -r[3])[:top]:
        f, loc = where.get(pc, ("?", "?"))
        print("%5.1f%%  %08x  n=%-9d cyc/exec %5.2f  %-28s %s:%s" % (
            pct(c), pc, n, c / n, disasm.get(pc, "?")[:28], f, loc.split("/")[-1].split(" ")[0]))


if __name__ == "__main__":
    main()
