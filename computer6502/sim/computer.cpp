// The whole computer, simulated with Verilator (rtl/soc.v and the real
// firmware; only the PLL and the HDMI pins are left out).
//
// Around it:
//   - a PC with a serial terminal: types commands, reads the replies;
//   - a monitor: captures whole frames from the video signals;
//   - a REFERENCE screen: the bytes seen on the UART go into a 40x25 terminal
//     written again here, and the clock is drawn again here. Every pixel of
//     the captured frame must match, which also proves that the UART and the
//     screen show the same text.
//
// Eight independent parts, so that they can run at the same time (make sim):
//   shell   every command          clock   a step a second, no traces
//   load    pasting and scrolling  reset   midnight, clear, reboot
//   boot    the boot ROM: an empty machine, bad frames, a whole upload
//   mctest  one pass of the multicore test program (test/mc.c)
//   rtostest  the same for FreeRTOS on two cores (test/rtos.c)
//   card    booting from an SD card, good ones and bad ones, and the command save
// All but boot start with the program already in RAM, as after a reset.
// Vsoc PART [-v]: -v prints the UART text. The screenshots go to build/*.ppm.
#include "Vsoc.h"
#include "Vsoc___024root.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <deque>

static const int BIT = 16 * 14;                   // clocks per UART bit
static const long HZ = 25200000, FRAME = 800L * 525;

static Vsoc *top;
static long now_ = 0;
static bool verbose = false;
static int errors = 0;

// ---- terminal model, fed by the UART ----
struct Term {
    char cell[25][40]; int r = 0, c = 0, esc = 0;
    Term() { wipe(); }
    void wipe() { memset(cell, ' ', sizeof cell); r = c = 0; }
    void nl() { c = 0; if (r < 24) r++; else { memmove(cell[0], cell[1], 24 * 40); memset(cell[24], ' ', 40); } }
    void put(char ch) {
        if (esc) { if (ch == 'J') wipe(); if (ch != '[' && (ch < '0' || ch > '9')) esc = 0; return; }
        if (ch == 27) esc = 1;
        else if (ch == '\n') nl();
        else if (ch == '\b') { if (c) c--; }
        else if (ch >= ' ') { cell[r][c] = ch; if (++c == 40) nl(); }
    }
} term;

// ---- UART ----
static std::string text;                          // everything received
static std::deque<unsigned char> txq;
static void uart_step() {
    static int rs = 0, rt = 0; static unsigned rsh = 0;
    if (rs == 0) { if (!top->uart_tx) { rs = 1; rt = BIT / 2; } }
    else if (--rt == 0) {
        rt = BIT;
        if (rs == 1) { if (top->uart_tx) rs = 0; else rs = 2; }
        else if (rs < 10) { rsh = (rsh >> 1) | (top->uart_tx << 7); rs++; }
        else {
            rs = 0; rsh &= 0xFF; text += (char)rsh; term.put((char)rsh);
            static const std::string hello = "\r\n6502 boot ROM";                   // it starts on a clean screen
            if (text.size() >= hello.size() && !text.compare(text.size() - hello.size(), hello.size(), hello)) { term.wipe(); for (char ch : hello) term.put(ch); }
            if (verbose) { putchar(rsh); fflush(stdout); }
        }
    }
    static int ts = 0, tt = 0; static unsigned tsh;
    if (ts == 0) { if (!txq.empty()) { tsh = (txq.front() << 1) | 0x200; txq.pop_front(); ts = 10; tt = 0; } }
    if (ts) {
        if (tt == 0) { top->uart_rx = tsh & 1; tsh >>= 1; tt = BIT; }
        if (--tt == 0) ts--;
    }
}

// ---- SD card, SPI mode: strict about what a real card is strict about ----
struct Card {
    bool present = false, blocks = false, v1 = false;         // blocks: SDHC; v1: before CMD8 existed
    int wake = 0, busy_starts = 5, fail_read = -1, spoil = -1; // fail_read: this sector gives an error
    // spoil: this byte of the disk is written wrong
    bool idle = true, ready = false, app = false;
    std::vector<unsigned char> disk = std::vector<unsigned char>(400 * 512);
    std::deque<unsigned char> out; std::vector<unsigned char> in;
    unsigned char sh = 0, tx = 0xFF; int bits = 0, wr = -1, lastsck = 0, starts = 0, writes = 0;
    long lastedge = 0; const char *wrong = nullptr;
    void bad(const char *w) { if (!wrong) { wrong = w; printf("FAIL SD card: %s\n", w); errors++; } }
    void power(bool there) { present = there; wake = 0; idle = true; ready = app = false; out.clear(); in.clear(); wr = -1; bits = 0; starts = 0; tx = 0xFF; wrong = nullptr; }
    static unsigned char crc7(const unsigned char *p, int n) { int c = 0; while (n--) for (int i = 7, b = *p++; i >= 0; i--) { c = (c << 1) ^ (((c >> 6) ^ (b >> i)) & 1 ? 9 : 0); c &= 127; } return c << 1 | 1; }
    void command() {
        int c = in[0] & 63; unsigned a = in[1] << 24 | in[2] << 16 | in[3] << 8 | in[4]; bool acmd = app; app = false;
        if ((c == 0 || (c == 8 && !v1)) && in[5] != crc7(in.data(), 5)) bad("CMD0 or CMD8 with a wrong CRC");
        out.push_back(0xFF);                                  // answers one byte late
        if (c == 0) { if (wake < 74) bad("less than 74 clocks before CMD0"); idle = true; ready = false; starts = 0; out.push_back(1); return; }
        if (c == 8) { if (v1) { out.push_back(5); return; } out.push_back(1); for (int b : {0, 0, 1, (int)(a & 255)}) out.push_back(b); return; }
        if (c == 55) { app = true; out.push_back(idle); return; }
        if (c == 41 && acmd) { if (blocks && !(a >> 30 & 1)) return out.push_back(1); if (++starts > busy_starts) { idle = false; ready = true; } out.push_back(idle); return; }
        if (c == 58) { out.push_back(idle); for (int b : {ready ? (blocks ? 0xC0 : 0x80) : 0, 0xFF, 0x80, 0}) out.push_back(b); return; }
        if (!ready) { bad("command before the card is ready"); out.push_back(5); return; }
        if (c == 16) { if (a != 512) bad("sector size"); out.push_back(0); return; }
        if (c == 17 || c == 24) {
            if (!blocks && a % 512) { bad("address in the middle of a sector"); out.push_back(0x20); return; }
            size_t s = blocks ? a : a / 512;
            if (s * 512 >= disk.size()) { bad("address behind the end"); out.push_back(0x40); return; }
            out.push_back(0);
            if (c == 24) { wr = s; return; }
            for (int i = 0; i < 40; i++) out.push_back(0xFF); // looks for it
            if ((int)s == fail_read) { out.push_back(0x08); return; }
            out.push_back(0xFE); out.insert(out.end(), &disk[s * 512], &disk[s * 512] + 512); out.push_back(0x12); out.push_back(0x34);
            return;
        }
        bad("unknown command"); out.push_back(5);
    }
    void byte(unsigned char b) {
        if (wr >= 0) {                                        // the data of a write
            if (in.empty() && b != 0xFE) { if (b != 0xFF) bad("write: no start token"); return; }
            in.push_back(b);
            if (in.size() == 1 + 512 + 2) { std::copy(in.begin() + 1, in.begin() + 513, &disk[wr * 512]); if (spoil >= 0 && spoil / 512 == wr) disk[spoil] ^= 4; writes++; in.clear(); wr = -1; out.push_back(0xE5); for (int i = 0; i < 300; i++) out.push_back(0); }
            return;
        }
        if (in.empty() && (b & 0xC0) != 0x40) { if (b != 0xFF && out.empty()) bad("not a command"); return; }
        if (in.empty() && !out.empty()) bad("command while the card is still sending");
        in.push_back(b); if (in.size() == 6) { command(); in.clear(); }
    }
    void step() {
        bool sel = present && !top->sd_cs_n; int s = top->sd_sck;
        if (!sel) { if (present && (bits || !in.empty())) { bad("deselected in the middle of something"); in.clear(); } bits = 0; nb = false; tx = 0xFF; out.clear(); }
        if (s && !lastsck) {                                  // rising: both sides sample
            if (now_ - lastedge < 62 && !ready && present) bad("faster than 400 kHz before it is ready");
            lastedge = now_;
            if (!sel) wake++;
            else { sh = sh << 1 | top->sd_mosi; if (++bits == 8) { bits = 0; byte(sh); nb = true; } }
        } else if (!s && lastsck && sel) {                      // falling: the next bit
            tx = tx << 1 | 1;
            if (nb) { nb = false; tx = 0xFF; if (!out.empty()) { tx = out.front(); out.pop_front(); } }
        }
        lastsck = s; top->sd_miso = sel ? tx >> 7 : 1;
    }
    bool nb = false;
    // a partition table: FAT at 135, ours of `type` at `first`; the program there
    void format(int entry, int type, unsigned first, const std::vector<unsigned char> &image) {
        std::fill(disk.begin(), disk.end(), 0xE5); std::fill(&disk[446], &disk[510], 0);
        auto e = [&](int n, int t, unsigned f, unsigned c) { unsigned char *p = &disk[446 + 16 * n]; p[4] = t; for (int i = 0; i < 4; i++) { p[8 + i] = f >> 8 * i; p[12 + i] = c >> 8 * i; } };
        e(entry ? 0 : 1, 6, 135, 100000); e(entry, type, first, 134); disk[510] = 0x55; disk[511] = 0xAA;
        std::copy(image.begin(), image.end(), &disk[first * 512]);
    }
} card;

// ---- the SDRAM: refuses what the real one doesn't promise to do ----
struct Dram {
    std::vector<unsigned char> mem = std::vector<unsigned char>(8 << 20);
    const double NS = 1e9 / HZ;
    int open[4] = {-1, -1, -1, -1}; long act[4] = {-99, -99, -99, -99}, closed[4] = {-99, -99, -99, -99};
    long t = 0, ref = -99, refs = 0, window = 0; bool all_closed = false, mode = false;
    int next_row = 0; std::vector<long> fresh = std::vector<long>(2048, 0);
    unsigned out = 0, later = 0; bool have = false, have_later = false; int faults = 0;
    void bad(const char *w) { if (faults++ < 5) printf("FAIL SDRAM: %s (clock %ld)\n", w, t); errors++; }
    double since(long x) { return (t - x) * NS; }
    void step() {                                             // the chip's rising edge: our falling one
        t++;
        have = have_later; out = later; have_later = false;
        for (int b = 0; b < 4; b++) if (open[b] == -2 && t >= closed[b]) open[b] = -1;   // auto-precharge has begun
        int cmd = top->dram_ras_n << 2 | top->dram_cas_n << 1 | top->dram_we_n, b = top->dram_ba, a = top->dram_a;
        if (top->dram_cs_n || !top->dram_cke) cmd = 7;
        if (cmd != 7 && !mode && t < 200e3 / NS) bad("command in the first 200 us");
        if (cmd != 7 && since(ref) < 60) bad("command during a refresh");
        size_t base = (size_t)b << 21 | (size_t)(open[b] & 2047) << 10 | (a & 255) << 2;
        switch (cmd) {
        case 3:                                               // ACTIVE
            if (!mode) bad("ACTIVE before the mode is set");
            if (open[b] != -1) bad("ACTIVE: the bank is open"); if (since(closed[b]) < 18) bad("ACTIVE too soon after closing"); if (since(act[b]) < 60) bad("ACTIVE too soon after ACTIVE");
            if (since(fresh[a]) > 64e6) { bad("a row was not refreshed for 64 ms: its data is gone"); for (int i = 0; i < 1024; i++) mem[(size_t)b << 21 | a << 10 | i] = rand(); }
            open[b] = a; act[b] = t; break;
        case 5: case 4:                                       // READ, WRITE
            if (open[b] < 0) { bad("READ or WRITE: no open row"); break; }
            if (since(act[b]) < 18) bad("READ or WRITE too soon after ACTIVE");
            if (cmd == 5) { if (top->dram_dqm) bad("READ with DQM"); if (top->dram_dq_oe) bad("READ while we drive the wires"); have_later = true; later = 0; for (int i = 0; i < 4; i++) later |= (unsigned)mem[base + i] << 8 * i; }
            else { if (!top->dram_dq_oe) bad("WRITE without data"); if (have) bad("both sides drive the wires"); for (int i = 0; i < 4; i++) if (!(top->dram_dqm >> i & 1)) mem[base + i] = top->dram_dq_o >> 8 * i; }
            if (a >> 10 & 1) { closed[b] = std::max(t + (cmd == 5 ? 1 : 2), act[b] + (long)ceil(42 / NS)); open[b] = -2; }
            break;
        case 2: for (int i = 0; i < 4; i++) if (a >> 10 & 1 || i == b) { open[i] = -1; closed[i] = t; } all_closed = true; break;
        case 1:                                               // refresh: the next row, in all banks
            for (int i = 0; i < 4; i++) if (open[i] != -1 || since(closed[i]) < 18) bad("refresh with an open row");
            if (!all_closed) bad("refresh before the first precharge");
            ref = t; fresh[next_row] = t; next_row = (next_row + 1) & 2047;
            if (++refs % 4096 == 0) { if (refs > 4096 && since(window) > 64e6) bad("less than 4096 refreshes in 64 ms"); window = t; }
            break;
        case 0: if (refs < 8) bad("mode set before 8 refreshes"); if (a != 0x20 || b) bad("unexpected mode"); mode = true; break;
        case 6: bad("burst stop");
        }
        top->dram_dq_i = have ? out : (unsigned)rand() * 2654435761u;       // nothing is sent: garbage
    }
} dram;
// The test changes RAM directly: then the cache's copies are wrong.
static void uncache() { for (auto &t : top->rootp->soc__DOT__u_cache__DOT__tags.m_storage) t = 0; }

// ---- monitor ----
static unsigned char cap[480][640], frame[480][640];
static long frames = 0;
static void video_step() {
    static int x = 0, y = 0; static bool pde = false, pvs = true;
    if (top->vid_de) { if (x < 640 && y < 480) cap[y][x] = top->vid_pixel; x++; }
    else if (pde) { if (x != 640) { printf("FAIL: line of %d pixels\n", x); errors++; } x = 0; y++; }
    if (pvs && !top->vid_vsync) { if (y == 480) { memcpy(frame, cap, sizeof cap); frames++; } y = 0; }
    pde = top->vid_de; pvs = top->vid_vsync;
}

static void tick() {
    top->clk = 1; top->eval(); top->clk = 0; top->eval();
    dram.step(); uart_step(); video_step(); card.step(); now_++;
}
static void run(long n) { while (n--) tick(); }
static void next_frame() { long f = frames; while (frames == f) tick(); }

// ---- the reference picture ----
static unsigned char font[1024], ref[200][320];
static void dot(int x, int y) { if (x >= 0 && x < 320 && y >= 0 && y < 200) ref[y][x] = 1; }
static void line(int x, int y, int xe, int ye) {
    int dx = abs(xe - x), dy = -abs(ye - y), sx = x < xe ? 1 : -1, sy = y < ye ? 1 : -1, err = dx + dy;
    for (;;) { dot(x, y); if (x == xe && y == ye) return;
        int e2 = 2 * err; if (e2 >= dy) { err += dy; x += sx; } if (e2 <= dx) { err += dx; y += sy; } }
}
static void polar(int m, int r, int &x, int &y) {
    const double A = 127.000001;                  // sin 30 degrees * 127 is a tie (63.5): always round it away from 0
    int s = (int)std::lround(A * sin(2 * M_PI * m / 60)), c = (int)std::lround(-A * cos(2 * M_PI * m / 60));
    x = 280 + (int)std::floor((s * r + 64) / 128.0); y = 40 + (int)std::floor((c * r + 64) / 128.0);
}
static bool rom_screen = false;                   // the boot ROM's: no clock, no cursor
static void draw_ref(int h, int m, int s) {
    memset(ref, 0, sizeof ref);
    if (!rom_screen) {
    int x, y, x2, y2;
    for (int i = 0; i < 60; i++) {
        polar(i, 38, x, y); polar((i + 1) % 60, 38, x2, y2); line(x, y, x2, y2);
        if (i % 5 == 0) { polar(i, 36, x, y); polar(i, i % 15 ? 34 : 31, x2, y2); line(x, y, x2, y2); }
    }
    polar(h % 12 * 5 + m / 12, 17, x, y); line(280, 40, x, y); line(281, 40, x, y); line(280, 41, x, y);
    polar(m, 26, x, y);                   line(280, 40, x, y); line(281, 40, x, y); line(280, 41, x, y);
    polar(s, 29, x, y);                   line(280, 40, x, y);
    }
    for (int r = 0; r < 25; r++) for (int c = 0; c < (r < 10 && !rom_screen ? 30 : 40); c++) {
        unsigned char ch = (r == term.r && c == term.c && !rom_screen) ? '_' : term.cell[r][c];
        for (int j = 0; j < 8; j++) for (int i = 0; i < 8; i++) if (font[ch * 8 + j] >> i & 1) dot(c * 8 + i, r * 8 + j);
    }
}
static const int INK = 0xFF, PAPER = 0x01;        // the GPU's colours after a reset
static int diff(int x0, int x1, int y0, int y1) {
    int n = 0;
    for (int y = y0; y < y1; y++) for (int x = x0; x < x1; x++) n += frame[40 + 2 * y][2 * x] != (ref[y][x] ? INK : PAPER);
    return n;
}
// The second the clock shows, if the hands are exactly right for h:m:s, or -1.
static int clock_reads(int h, int m) {
    for (int s = 0; s < 60; s++) { draw_ref(h, m, s); if (diff(240, 320, 0, 80) == 0) return s; }
    return -1;
}
static void save(const char *name) {
    std::string p = std::string("build/") + name; FILE *f = fopen(p.c_str(), "wb");
    fprintf(f, "P6\n640 480\n255\n");
    for (auto &row : frame) for (unsigned char v : row) { fputc((v >> 5) * 255 / 7, f); fputc((v >> 2 & 7) * 255 / 7, f); fputc((v & 3) * 85, f); }
    fclose(f);
}

// ---- test steps ----
static void check(bool ok, const char *what) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) errors++; fflush(stdout); }
static void check_text(const char *what) {        // the screen may still be catching up: up to 8 frames after a page of text
    int n = 0;
    for (int i = 0; i < 20; i++) { next_frame(); draw_ref(0, 0, 0); n = diff(0, 240, 0, 80) + diff(0, 320, 80, 200); if (!n) break; }
    for (int y = 0; y < 480; y++) if (y < 40 || y >= 440) for (int x = 0; x < 640; x++) n += frame[y][x] != PAPER;
    check(n == 0, what);
}
static bool at_prompt() {                         // after a new line, or after clearing the screen
    size_t n = text.size();
    return n > 3 && text.compare(n - 2, 2, "> ") == 0 && (text[n - 3] == '\n' || text[n - 3] == 'H');
}
// Type a command, wait for the next prompt, return what came in between.
static std::string cmd(const std::string &s, long timeout = HZ) {
    size_t from = text.size();
    for (char c : s) txq.push_back(c);
    txq.push_back('\r');
    long end = now_ + timeout;
    while (now_ < end) {
        tick();
        if (text.size() >= from + s.size() + 3 && at_prompt()) return text.substr(from);
    }
    printf("FAIL no prompt after \"%s\"; got: %s\n", s.c_str(), text.substr(from).c_str()); errors++;
    return "";
}
static bool has(const std::string &s, const char *w) { return s.find(w) != std::string::npos; }

// ---- a loader, written again here (tools/load.py is the real one) ----
static unsigned crc16(const unsigned char *p, size_t n) {
    unsigned c = 0xFFFF;
    while (n--) { c ^= *p++ << 8; for (int i = 0; i < 8; i++) c = (c << 1 ^ (c & 0x8000 ? 0x1021 : 0)) & 0xFFFF; }
    return c;
}
static std::vector<unsigned char> frame_(char type, unsigned addr, const unsigned char *d = nullptr, unsigned n = 0) {
    std::vector<unsigned char> f = {0xA5, 0x5A, (unsigned char)type, (unsigned char)addr, (unsigned char)(addr >> 8), (unsigned char)n};
    f.insert(f.end(), d, d + n);
    unsigned c = crc16(f.data() + 2, f.size() - 2); f.push_back(c); f.push_back(c >> 8);
    return f;
}
static int ask(const std::vector<unsigned char> &f, long timeout = HZ) {      // the answer: 6, 21, or -1
    size_t from = text.size(); for (unsigned char c : f) txq.push_back(c);
    long end = now_ + timeout;
    while (now_ < end) { tick(); if (text.size() > from) return text[from]; }
    return -1;
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    std::string part, r; size_t from; long end;
    for (int i = 1; i < argc; i++) if (!strcmp(argv[i], "-v")) verbose = true; else part = argv[i];
    FILE *f = fopen("font/font8x8.hex", "r"); char ln[256]; int n = 0;
    while (f && fgets(ln, sizeof ln, f)) {
        if (char *c = strstr(ln, "//")) *c = 0;
        for (char *p = strtok(ln, " \t\r\n"); p; p = strtok(nullptr, " \t\r\n")) if (n < 1024) font[n++] = strtol(p, nullptr, 16);
    }
    if (n != 1024) { printf("FAIL: font: %d bytes\n", n); return 1; }

    std::vector<unsigned char> image;
    if (FILE *b = fopen(part == "mctest" ? "build/mctest.bin" : part == "rtostest" ? "build/rtostest.bin" : "build/computer.bin", "rb")) { int c; while ((c = fgetc(b)) != EOF) image.push_back(c); fclose(b); }
    top = new Vsoc;
    auto &ram = dram.mem;
    for (int i = 0; i < 61440; i++) ram[i] = part == "boot" ? rand() : 0;
    if (part != "boot" && part != "card") for (size_t i = 0; i < image.size(); i++) ram[0x200 + i] = image[i]; uncache();
    top->sd_miso = 1; top->uart_rx = 1; top->rst_i = 1; top->vid_rst = 1; run(20); top->rst_i = 0; top->vid_rst = 0;

    if (part == "mctest" || part == "rtostest") {
        long end = 12 * HZ;
        while (now_ < end && !has(text, "PASS\r\n") && !has(text, "\nFAIL:")) tick();
        size_t p = text.find(part == "mctest" ? "Multicore" : "FreeRTOS test"); printf("%s", p == std::string::npos ? text.c_str() : text.substr(p).c_str());
        bool ok = has(text, "PASS\r\n") && !has(text, "FAIL");
        printf("%s %s (%.1f simulated seconds)\n", ok ? "PASS" : "\nFAIL", part.c_str(), (double)now_ / HZ);
        return !ok;
    }
    if (part == "boot") {
        rom_screen = true;
        while (now_ < HZ && !has(text, "UART\r\n")) tick();
        check(text == "\r\n6502 boot ROM\r\nSD card: none\r\nWaiting for the UART\r\n", "random RAM: no program");
        next_frame(); draw_ref(0, 0, 0); next_frame(); check(diff(0, 320, 0, 200) == 0, "the same text on a clean screen");
        const unsigned char d[4] = {0xA5, 0x5A, 'W', 0x77};
        auto ramis = [&](unsigned a, const unsigned char *p, int n) { for (int i = 0; i < n; i++) if (ram[a + i] != p[i]) return false; return true; };
        check(ask(frame_('P', 0)) == 6, "ping");
        check(ask(frame_('G', 0)) == 21, "go without a program: refused");
        check(ask(frame_('W', 0xEFFC, d, 4)) == 6 && ramis(0xEFFC, d, 4), "write up to the last byte of RAM");
        check(ask(frame_('W', 0xEFFD, d, 4)) == 21 && ramis(0xEFFC, d, 4), "write across the end: refused");
        check(ask(frame_('W', 0xFFFE, d, 4)) == 21, "write around the end of memory: refused");
        check(ask(frame_('W', 0x01FF, d, 4)) == 21, "write into the stack: refused");
        check(ask(frame_('X', 0)) == 21, "unknown type: refused");
        auto f = frame_('W', 0x0300, d, 4); f[7] ^= 1; check(ask(f) == 21, "one wrong bit: refused");
        f = frame_('W', 0x0300, d, 4); f.resize(8); check(ask(f) == 21, "half a frame: refused after a while");
        check(ask(frame_('P', 0)) == 6, "ping after all that");
        // the real program, with one block damaged on the way first
        bool ok = !image.empty();
        for (size_t i = 0; i < image.size() && ok; i += 256) {
            f = frame_('W', 0x200 + i, &image[i], std::min<size_t>(256, image.size() - i));
            if (i == 0x1000) { auto g = f; g[50] ^= 0x10; ok &= ask(g) == 21; }
            ok &= ask(f) == 6;
        }
        check(ok && ramis(0x200, image.data(), image.size()), "upload of build/computer.bin");
        ram[0x2345] ^= 4; uncache(); check(ask(frame_('G', 0)) == 21, "a flipped bit in RAM: refused"); ram[0x2345] ^= 4; uncache();
        check(ask(frame_('G', 0)) == 6, "go"); rom_screen = false;
        now_ = 0;
    }
    if (part == "card") {
        // a reset with this card and nothing in RAM: what does the boot ROM say?
        int all = (image.size() + 511) / 512;
        auto boot = [&](const char *want, const char *what, int dots = -1) {
            for (int i = 0; i < 61440; i++) ram[i] = rand();
            uncache();
            text.clear(); term.wipe(); card.power(card.present); long t = now_;
            top->rst_i = 1; run(20); top->rst_i = 0;
            while (now_ < t + 3 * HZ && !has(text, "UART\r\n") && !has(text, "loaded\r\n")) tick();
            // `dots`: after how many sectors it ends (-1: before the first dot, all on one line)
            std::string line = "SD card: " + (dots < 0 ? "" : std::string(dots / 4, '.') + "\r\n") + want + "\r\n";
            check(has(text, line.c_str()), what);
            if (!has(text, want)) printf("     got: %s\n", text.c_str());
            if (has(text, "loaded")) printf("     %.2f s\n", (double)(now_ - t) / HZ);
        };
        rom_screen = true; card.present = true;
        card.format(1, 0x7F, 1, image);                       boot("Program loaded", "old card (addresses in bytes)", all);
        check(std::equal(image.begin(), image.end(), &ram[0x200]), "all of it is in RAM");
        card.blocks = true; card.format(3, 0x7F, 200, image); boot("Program loaded", "newer card, the last of 4 partitions, elsewhere", all);
        card.v1 = true; card.blocks = false;                  boot("Program loaded", "a card from before version 2", all);
        card.v1 = false; card.busy_starts = 400;              boot("Program loaded", "a card that takes long to start", all); card.busy_starts = 5;
        card.disk[(200 + 30) * 512 + 77] ^= 1;                boot("no valid program", "one wrong bit: refused", all);
        card.fail_read = 210;                                 boot("read error", "a sector that can't be read", 10); card.fail_read = -1;
        card.disk[200 * 512] = 'X';                           boot("no valid program", "something else in the partition");
        card.format(1, 0x83, 1, image);                       boot("no boot partition", "no partition of type 7F");
        card.format(1, 0x7F, 1, image); card.disk[510] = 0;   boot("no boot partition", "no partition table");
        std::fill(card.disk.begin(), card.disk.end(), 0xFF);  boot("no boot partition", "an empty card");
        card.present = false;                                 boot("none", "no card");
        card.present = true; text.clear();                    // a card without our partition must not spoil the program in RAM
        card.format(1, 0x83, 1, image); for (size_t i = 0; i < image.size(); i++) ram[0x200 + i] = image[i]; uncache();
        { long t = now_; top->rst_i = 1; run(20); top->rst_i = 0; while (now_ < t + 2 * HZ && !has(text, "RAM\r\n") && !has(text, "UART\r\n")) tick(); }
        check(has(text, "no boot partition\r\nProgram still in RAM"), "no boot partition: the program in RAM");
        card.present = false; boot("none", "no card");
        check(ask(frame_('P', 0)) == 6, "the UART loader still answers");

        // a boot partition with no program: load over the UART (here: directly), then `save`
        card.present = true; card.format(1, 0x7F, 1, {}); auto before = card.disk;
        for (int k = 0; k < 2; k++) {
            if (k == 0) { boot("no valid program", "an empty boot partition"); for (size_t i = 0; i < image.size(); i++) ram[0x200 + i] = image[i]; uncache(); text.clear(); check(ask(frame_('G', 0)) == 6, "go"); }
            else boot("Program loaded", "power-on: starts what was saved", all);
            rom_screen = false; long t = now_; while (now_ < t + 2 * HZ && !(has(text, "Type help") && at_prompt())) tick();
            check(has(text, "FreeRTOS V11.3.3") && at_prompt(), "FreeRTOS starts");
            if (k) {
                check(has(text, "Starting\r\n\r\n6502 computer"), "the boot ROM's text, then FreeRTOS"); check_text("both are on the screen");
                // the SD card comes before a program in RAM
                ram[0x200 + image.size() - 1] ^= 1; uncache(); text.clear(); for (char c : std::string("reboot\r")) txq.push_back(c);
                t = now_; while (now_ < t + 2 * HZ && !(has(text, "Type help") && at_prompt())) tick();
                check(has(text, "Program loaded") && ram[0x200 + image.size() - 1] == image.back(), "reboot: from the SD card again");
                // a loader calls all the time while the ROM loads from the card
                text.clear(); for (char c : std::string("reboot\r")) txq.push_back(c);
                run(HZ / 5); bool in = false;
                for (int i = 0; i < 20 && !in; i++) { size_t at = text.size(); for (unsigned char c : frame_('P', 0)) txq.push_back(c); run(HZ / 10); in = text.find('\6', at) != std::string::npos; }
                run(HZ * 3 / 2); check(in && !has(text, "Starting"), "make run gets in, although there is a program on the card");
                break;
            }
            r = cmd("save", 4 * HZ); check(has(r, "\nsaved"), "save"); if (!has(r, "saved")) printf("     got: %s\n", r.c_str());
            size_t n = (image.size() + 511) / 512;
            check(card.writes == (int)n && std::equal(image.begin(), image.end(), &card.disk[512]), "the card has the program");
            check(std::equal(before.begin(), before.begin() + 512, card.disk.begin()) && std::equal(before.begin() + 512 * (1 + n), before.end(), card.disk.begin() + 512 * (1 + n)), "nothing else on it has changed");
            card.spoil = 512 + image.size() - 1; r = cmd("save", 4 * HZ); check(has(r, "reads back wrong"), "save: the last byte is written wrong: noticed"); card.spoil = -1;
            r = cmd("save", 4 * HZ); check(has(r, "\nsaved"), "save again"); n = card.writes;
            card.disk[446 + 16 + 12] = 20; r = cmd("save", 4 * HZ); check(has(r, "too small") && card.writes == (int)n, "save: a partition that is too small: refused"); card.disk[446 + 16 + 12] = 134;
            card.disk[446 + 16 + 4] = 0x0C; r = cmd("save", 4 * HZ); check(has(r, "no boot partition") && card.writes == (int)n, "save: no boot partition: refused"); card.disk[446 + 16 + 4] = 0x7F;
            check_text("screen = UART"); rom_screen = true;
        }
        printf("%s card (%.1f simulated seconds)\n", errors ? "FAIL" : "PASS", (double)now_ / HZ);
        return errors != 0;
    }
    while (now_ < 2 * HZ && !at_prompt()) tick();
    long t0 = now_;
    check(has(text, "FreeRTOS V11.3.3") && has(text, "\n> "), "boots to the prompt");
    if (part != "boot") printf("     %.2f s after the reset\n", (double)now_ / HZ);
    if (errors) { printf("got: %s\n", text.c_str()); next_frame(); next_frame(); save("fail.ppm"); return 1; }
    check_text("screen = UART: boot message");
    { int s = -1; for (int i = 0; i < 20 && s < 0; i++) { next_frame(); s = clock_reads(0, 0); } check(s >= 0, "clock face starts at 00:00"); }

    if (part == "shell") {
    r = cmd("help");
    check(has(r, "uptime") && has(r, "reboot"), "help");
    r = cmd("tasks");
    check(has(r, "clock   blk") && has(r, "shell   run") && has(r, "IDLE"), "tasks: clock, shell, idle");
    check_text("screen = UART after help and tasks");
    r = cmd("time 03:20:38");
    check(has(r, "\n03:20:38\r"), "time: set");
    r = cmd("time 24:00"); check(has(r, "HH:MM"), "time: 24:00 refused");
    r = cmd("time 1:2:3x"); check(has(r, "HH:MM"), "time: trailing junk refused");
    r = cmd("led 3"); check(has(r, "on") && top->leds == 2, "led 3 lights LED3");
    r = cmd("led 3"); check(has(r, "off") && top->leds == 0, "led 3 again: off");
    r = cmd("ecox\x7f\x7fho  two  words"); check(has(r, "\ntwo  words\r"), "echo, with a corrected typo");
    r = cmd("nosuch"); check(has(r, "nosuch? Try help"), "unknown command");
    r = cmd("mem fffa"); check(has(r, "fffa: "), "mem");

    r = cmd("top"); check(has(r, "clock") && has(r, "IDLE"), "top");
    r = cmd("heap"); check(has(r, "size 8192"), "heap");
    check_text("screen = UART");
    } else if (part == "clock") {
    // the clock moves once a second, exactly, while the shell is idle
    cmd("tasks"); cmd("time 03:20:38");
    int s0 = -1, moves = 0, bad = 0; long at = 0;
    for (int i = 0; i < 200; i++) {
        next_frame(); int s = clock_reads(3, 20);
        if (verbose) printf("[%ld:%d]", frames, s);
        if (s < 0) { if (++bad > 6) break; continue; }        // caught in the middle of a redraw
        if (s != s0) {
            if (s0 >= 0) { moves++; if (s != s0 + 1) bad += 100; if (at && labs(frames - at - 60) > 1) bad += 100; at = frames; }
            s0 = s;
        }
    }
    check(moves >= 3 && bad <= 6, "clock: one step per second, no traces of old hands");
    check_text("screen = UART");
    save("screen.ppm");

    } else if (part == "load") {
    // everything pasted at once, at full line speed: nothing may get lost
    from = text.size();
    std::string paste; for (int i = 0; i < 12; i++) { char b[32]; sprintf(b, "echo line-%02d-abcd\r", i); paste += b; }
    for (char c : paste) txq.push_back(c);
    int fill = 0; bool all = false;
    for (end = now_ + HZ; now_ < end && !all;) {
        for (int i = 0; i < 1000; i++) { tick(); fill = std::max<int>(fill, top->rootp->soc__DOT__u_uart__DOT__count); }
        all = has(text.substr(from), "\nline-11-abcd\r");
    }
    printf("     %.2f s; the UART's FIFO held up to %d of 64\n", 1 - (double)(end - now_) / HZ, fill);
    check(fill <= 32, "interrupts are served in time: the FIFO stays half empty");
    all = true; for (int i = 0; i < 12; i++) { char b[32]; sprintf(b, "\nline-%02d-abcd\r", i); all &= text.find(b, from) != std::string::npos; }
    check(all, "12 commands pasted at full speed");
    for (int i = 0; i < 4; i++) cmd("mem 6800");
    check_text("screen = UART after a lot of scrolling");

    } else if (part == "reset") {
    cmd("time 23:59:59"); run(HZ * 11 / 10); r = cmd("time"); check(has(r, "\n00:00:0"), "midnight: 23:59:59 -> 00:00:00");
    r = cmd("uptime"); check(atoi(r.c_str() + r.find('\n') + 1) == (int)((now_ - t0) / HZ), "uptime = simulated seconds");
    cmd("clear"); check_text("clear");

    from = text.size(); for (char c : std::string("reboot\r")) txq.push_back(c);
    end = now_ + 2 * HZ;
    while (now_ < end && text.find("Type help\r\n> ", from) == std::string::npos) tick();
    check(text.find("FreeRTOS V11.3.3", from) != std::string::npos, "reboot");
    check_text("reboot: a clean screen");
    check(image.size() && std::equal(image.begin(), image.end(), &ram[0x200]), "the running program left its image intact");
    } else if (part != "boot") { printf("which part? shell, clock, load, reset, boot, mctest, rtostest or card\n"); return 1; }
    printf("%s %s (%.1f simulated seconds)\n", errors ? "FAIL" : "PASS", part.c_str(), (double)now_ / HZ);
    return errors != 0;
}
