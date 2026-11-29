// Unit test for the matrix-vector accelerator (common/sw/rt/accel.h,
// exp 12+), against a plain C dot product (xops_ref_dot4, no dot4 opcode).
// Covers:
//   - shapes: 1 row, fewer rows than lanes, exactly LANES, LANES +- 1,
//     odd row counts, 1-word and 64-word (maximum) rows, the 512-row
//     classifier shape
//   - matrices at different bank offsets, including the last words of
//     the banks, and several matrices resident at once
//   - edge values (-128 / 127 lanes) and random weights
//   - back-to-back starts on the same and on different activations
//   - the BUSY timing: exactly ceil(ROWS/LANES) * COLS/4 + 1 busy cycles
//   - a write to the registers or a start while busy is ignored
// Returns the number of failures.
#include "lib.h"
#include "accel.h"

static int fails, checks;

static void check(const char *name, uint32_t got, uint32_t want)
{
    checks++;
    if (got == want) return;
    fails++;
    if (fails > 20) return;
    puts_("FAIL "); puts_(name); puts_(" got "); puthex(got);
    puts_(" want "); puthex(want); putc_('\n');
}

static uint32_t rng = 0x2545f491;
static uint32_t rnd(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return rng; }

#define MAXR 512
#define MAXC (4 * ACCEL_ACT_WORDS)
static int8_t W[MAXR * 64] __attribute__((aligned(4)));   // up to 512 x 64 or 128 x 256
static int8_t A[MAXC] __attribute__((aligned(4)));

static int32_t ref(int r, int cols)
{
    int32_t acc = 0;
    for (int c = 0; c < cols; c += 4)
        acc = xops_ref_dot4(acc, *(const uint32_t *)(A + c), *(const uint32_t *)(W + r * cols + c));
    return acc;
}

static void fill(int8_t *p, int n, int mode)
{
    for (int i = 0; i < n; i++)
        p[i] = mode == 0 ? (int8_t)rnd() : mode == 1 ? (int8_t)-128 : mode == 2 ? 127 : (int8_t)(i & 1 ? -128 : 127);
}

static uint32_t busyc(void) { return accel_rd(ACCEL_BASE + ACCEL_BUSYC); }

// upload W (rows x cols) at *next, run, compare all rows and the busy time
static void run(const char *name, int rows, int cols, uint32_t *next, uint32_t lanes)
{
    int32_t base = accel_upload(W, rows, cols, next);
    if (base < 0) { check("upload fits", 0, 1); return; }
    uint32_t b0 = busyc();
    accel_start((uint32_t)base, rows, cols, A);
    accel_wait();
    uint32_t want = ((uint32_t)rows + lanes - 1) / lanes * (uint32_t)cols / 4 + 1;
    check(name, busyc() - b0, want);                         // busy cycles
    for (int r = 0; r < rows; r++) check(name, (uint32_t)accel_out(r), (uint32_t)ref(r, cols));
}

int main(void)
{
    uint32_t lanes = accel_rd(ACCEL_BASE + ACCEL_LANES);
    uint32_t bankw = accel_rd(ACCEL_BASE + ACCEL_BANKW);
    puts_("acceltest: "); puthex(lanes); puts_(" lanes, "); puthex(bankw); puts_(" words per bank\n");
    check("idle after reset", accel_rd(ACCEL_BASE + ACCEL_CTRL), 0);

    uint32_t next = 0;
    // shapes around the lane count, random data
    int shapes[][2] = {
        {1, 4}, {1, 64}, {(int)lanes - 1, 8}, {(int)lanes, 16}, {(int)lanes + 1, 12},
        {3, 4}, {37, 64}, {64, 172}, {13, 256}, {512, 64},
    };
    for (unsigned i = 0; i < sizeof shapes / sizeof shapes[0]; i++) {
        int rows = shapes[i][0], cols = shapes[i][1];
        if (rows < 1) continue;
        fill(W, rows * cols, 0);
        fill(A, cols, 0);
        run("shape", rows, cols, &next, lanes);
    }

    // edge values: all four (act, weight) sign combinations of -128 / 127
    for (int m = 1; m <= 3; m++) {
        fill(W, 9 * 64, m);
        fill(A, 64, m == 3 ? 1 : m);
        run("edge", 9, 64, &next, lanes);
        fill(A, 64, 3);
        uint32_t base = next - ((9 + lanes - 1) / lanes) * 16;   // the matrix just uploaded
        accel_start(base, 9, 64, A);
        accel_wait();
        for (int r = 0; r < 9; r++) check("edge alt act", (uint32_t)accel_out(r), (uint32_t)ref(r, 64));
    }

    // the last words of the banks
    {
        int rows = 2 * (int)lanes + 3, cols = 32;
        uint32_t groups = ((uint32_t)rows + lanes - 1) / lanes;
        uint32_t end = bankw - groups * 8;
        fill(W, rows * cols, 0);
        fill(A, cols, 0);
        run("bank end", rows, cols, &end, lanes);
        check("bank end next", end, bankw);
        uint32_t full = bankw - 1;
        check("upload past the end refused", (uint32_t)accel_upload(W, 1, 8, &full), 0xffffffffu);
    }

    // two resident matrices, alternating, without re-uploading
    {
        static int8_t W2[20 * 48] __attribute__((aligned(4)));
        fill(W, 20 * 48, 0);
        for (int i = 0; i < 20 * 48; i++) W2[i] = W[i];
        uint32_t b1 = (uint32_t)accel_upload(W, 20, 48, &next);
        fill(W, 20 * 48, 0);
        uint32_t b2 = (uint32_t)accel_upload(W, 20, 48, &next);
        for (int it = 0; it < 4; it++) {
            fill(A, 48, 0);
            accel_start(b2, 20, 48, A);                 // W holds matrix 2
            accel_wait();
            for (int r = 0; r < 20; r++) check("resident 2", (uint32_t)accel_out(r), (uint32_t)ref(r, 48));
            accel_start(b1, 20, 48, A);
            accel_wait();
            int8_t save[20 * 48];
            for (int i = 0; i < 20 * 48; i++) { save[i] = W[i]; W[i] = W2[i]; }
            for (int r = 0; r < 20; r++) check("resident 1", (uint32_t)accel_out(r), (uint32_t)ref(r, 48));
            for (int i = 0; i < 20 * 48; i++) W[i] = save[i];
        }
    }

    // writes while busy are ignored: start a long job, then try to change
    // ROWS, the act buffer and start again; the results must be unchanged
    {
        int rows = 128, cols = 256;
        fill(W, rows * cols, 0);
        fill(A, cols, 0);
        uint32_t b = (uint32_t)accel_upload(W, rows, cols, &next);
        uint32_t b0 = busyc();
        accel_start(b, rows, cols, A);
        check("busy after start", accel_rd(ACCEL_BASE + ACCEL_CTRL) & 1, 1);
        accel_wr(ACCEL_BASE + ACCEL_ROWS, 1);
        accel_wr(ACCEL_BASE + ACCEL_ACT, 0x01010101);
        accel_wr(ACCEL_BASE + ACCEL_CTRL, 1);
        accel_wait();
        check("busy writes ignored: time", busyc() - b0, ((uint32_t)rows + lanes - 1) / lanes * 64 + 1);
        check("busy writes ignored: rows", accel_rd(ACCEL_BASE + ACCEL_ROWS), (uint32_t)rows);
        for (int r = 0; r < rows; r++) check("busy writes ignored", (uint32_t)accel_out(r), (uint32_t)ref(r, cols));
    }

    puts_("acceltest: "); puthex(checks); puts_(" checks, "); puthex(fails); puts_(" failures\n");
    return fails;
}
