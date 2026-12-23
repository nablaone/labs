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
// Seven independent parts, so that they can run at the same time (make sim):
//   shell   every command          clock   a step a second, no traces
//   load    pasting and scrolling  reset   midnight, clear, reboot
//   boot    the boot ROM: an empty machine, bad frames, a whole upload
//   mctest  one pass of the multicore test program (test/mc.c)
//   rtostest  the same for FreeRTOS on two cores (test/rtos.c)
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
            if (text.size() >= 10 && text.compare(text.size() - 10, 10, "Starting\r\n") == 0) term.wipe();   // the program's own screen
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
    uart_step(); video_step(); now_++;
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
static int diff(int x0, int x1, int y0, int y1) {
    int n = 0;
    for (int y = y0; y < y1; y++) for (int x = x0; x < x1; x++) n += frame[40 + 2 * y][2 * x] != ref[y][x];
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
    for (auto &row : frame) for (unsigned char v : row) { fputc(v ? 255 : 0, f); fputc(v ? 255 : 0, f); fputc(v ? 255 : 96, f); }
    fclose(f);
}

// ---- test steps ----
static void check(bool ok, const char *what) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) errors++; fflush(stdout); }
static void check_text(const char *what) {        // the screen may still be catching up: up to 8 frames after a page of text
    int n = 0;
    for (int i = 0; i < 20; i++) { next_frame(); draw_ref(0, 0, 0); n = diff(0, 240, 0, 80) + diff(0, 320, 80, 200); if (!n) break; }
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
    auto &ram = top->rootp->soc__DOT__u_ram__DOT__mem;
    for (int i = 0; i < 61440; i++) ram[i] = part == "boot" ? rand() : 0;
    if (part != "boot") for (size_t i = 0; i < image.size(); i++) ram[0x200 + i] = image[i];
    top->uart_rx = 1; top->rst_i = 1; top->vid_rst = 1; run(20); top->rst_i = 0; top->vid_rst = 0;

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
        check(text == "\r\n6502 boot ROM\r\nNo program: send one on the UART\r\n", "random RAM: no program");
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
        ram[0x2345] ^= 4; check(ask(frame_('G', 0)) == 21, "a flipped bit in RAM: refused"); ram[0x2345] ^= 4;
        check(ask(frame_('G', 0)) == 6, "go"); rom_screen = false;
        now_ = 0;
    }
    while (now_ < 2 * HZ && !at_prompt()) tick();
    long t0 = now_;
    check(has(text, "FreeRTOS V11.3.3") && has(text, "\n> "), "boots to the prompt");
    if (part != "boot") printf("     %.2f s after the reset\n", (double)now_ / HZ);
    if (errors) { printf("got: %s\n", text.c_str()); next_frame(); next_frame(); save("fail.ppm"); return 1; }
    check_text("screen = UART: boot message");
    check(clock_reads(0, 0) >= 0, "clock face starts at 00:00");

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
    printf("     %.2f s; the UART's FIFO held up to %d of 16\n", 1 - (double)(end - now_) / HZ, fill);
    check(fill <= 12, "interrupts are served in time");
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
    } else if (part != "boot") { printf("which part? shell, clock, load, reset, boot, mctest or rtostest\n"); return 1; }
    printf("%s %s (%.1f simulated seconds)\n", errors ? "FAIL" : "PASS", part.c_str(), (double)now_ / HZ);
    return errors != 0;
}
