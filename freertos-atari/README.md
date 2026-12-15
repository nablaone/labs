# freertos-atari

FreeRTOS on the Atari 800: a 1.77 MHz 6502 with 48 KB of RAM. The kernel is
the unmodified FreeRTOS V11.3.3 compiled with cc65; this directory adds a
6502 port (`port/`) and lessons in the style of `../freertos-edu`, run in the
atari800 emulator. Each lesson checks itself and ends with `PASS` or `FAIL`.

## Requirements

```
brew install cc65 atari800
make check
```

No ROM files are needed: by default the emulator's built-in AltirraOS is used.

## Usage

```
make                  # first run fetches FreeRTOS into third_party/, then builds every lesson
make test             # run every lesson headless and fast, print a summary
make 02-tasks         # run one lesson in an emulator window (quit: F9 or close the window)
make test OS=osb      # the same on another machine/OS (below)
make clean            # remove every lesson's build/
make distclean        # also remove third_party/
```

`OS=` selects the emulated machine and operating system:

| `OS=` | Machine | OS |
|---|---|---|
| `altirra` (default) | Atari 800 | AltirraOS, built into the emulator |
| `altirraxl` | Atari 800XL | AltirraOS |
| `osb` | Atari 800 | original OS-B: needs `roms/ATARIOSB.ROM` |
| `xl` | Atari 800XL | original XL OS: needs `roms/ATARIXL.ROM` |

`roms/` is gitignored: the original ROMs are Atari's, so supply your own dumps.
All lessons pass on all four.

Avoid the emulator's monitor (F8) when atari800 runs inside a tool without a
terminal, such as a Claude Code `!` command. The monitor reads commands from
the terminal, and without one it prints "Invalid command!" forever.

Each lesson builds `build/<lesson>.xex` (22-30 KB), a linker map, and the
compiler's assembly output (`build/*.s`), which shows what cc65 made of the C.
`make test` runs atari800 with SDL's dummy video and audio drivers and
`-turbo`. The program writes its output to the screen and also to
`H1:LOG.TXT`. The emulator maps H1: to `build/h/` on the host. When it
finishes, it writes `H1:RESULT.TXT`. The emulator never exits by itself, so the
test waits for that file and then kills it. If a lesson has a `test.in`, the
test copies it to `H1:INPUT.TXT`, and the program reads it as typed input.

## Lessons

| Dir | Shows |
|---|---|
| `01-hello` | one task, `vTaskDelay`, the 10 Hz tick |
| `02-tasks` | two busy tasks at equal priority time-sliced by the tick IRQ; a higher-priority monitor preempts them |
| `03-queue` | a queue between two tasks; blocking receive; `xTaskDelayUntil` |
| `04-shell` | three tasks: a command line, a seconds counter in the top right corner, prime search in the background. Commands look inside the running kernel (below) |

### 04-shell

| Task | Priority | Does |
|---|---|---|
| `clock` | 3 | counts seconds once a second, in the status line |
| `shell` | 2 | reads the keyboard every tick (100 ms), echoes, runs commands |
| `bg` | 1 | searches for primes forever, never blocks: it gets all the time the others leave, and the idle task starves |

| Command | Shows |
|---|---|
| `tasks` | every task: state (`run rdy blk sus`), priority, fewest stack bytes ever free, the address of its task control block (TCB), and of its saved context (the TCB's first field, `pxTopOfStack`) |
| `top` | CPU share and time per task: FreeRTOS run-time stats, timed by the OS's 50 Hz frame counter |
| `heap` | heap size, free now, least ever free |
| `uptime` | seconds and tick count |
| `bg` | primes found so far |
| `suspend NAME`, `resume NAME` | stop and restart a task. A suspended `clock` stops counting; resumed, it catches up at once, because `xTaskDelayUntil` keeps the missed wake-up times |
| `mem HEXADDR` | 64 bytes of memory. Try a `ctx` address from `tasks`: 26 zero-page bytes (`sp` first), then n, then the n bytes of that task's hardware stack. Or `mem 1c0`: the top of the running shell's own hardware stack |
| `sleep SECONDS`, `exit` | block the shell; end the program |

Exercise: add `prio NAME N` (`vTaskPrioritySet`) and raise `bg` above the
shell. What happens to the keyboard?

## How the port works

A running cc65 task has state in three places:

1. the CPU registers A, X, Y, P and PC;
2. the hardware stack, page `$0100`. The 6502 has only one, at a fixed
   address, and it holds return addresses and pushed bytes;
3. cc65's 26 zero-page bytes: the C stack pointer `sp` and the runtime's
   temporaries (`ptr1-4`, `tmp1-4`, `sreg`, `regsave`, `regbank`), which a tick
   may interrupt in the middle of use.

Locals and arguments live on the task's C stack, which is the stack FreeRTOS
allocated for the task.

**Context switch: copy the whole stack.** `port/portasm.s` copies the used
part of page `$0100` (S+1 to `$01FF`) and the zero-page block onto the task's
own C stack, below `sp`. The used part includes the interrupt frame Y X A P
PC. The address of the copy goes into the first field of the task's control
block (`pxTopOfStack`). Restoring copies both back, so every task gets the
whole hardware stack page while it runs. The copy is about 26 + n bytes, where
n is the task's hardware-stack depth, usually a few dozen bytes.

```
pxTopOfStack -> [26 zero-page bytes, sp first] [n] [Y X A P PCL PCH ...rest of the task's hw stack] [C stack ...]
```

**Tick: a POKEY timer IRQ.** Channels 1 and 2 are joined into one 16-bit
counter clocked at 64 kHz, and timer 2's IRQ fires at 10 Hz through the OS
vector `VTIMR2` (`$0212`). The OS's IRQ dispatcher has already pushed A, so
the frame on entry is A P PC. The handler pushes X and Y, which makes a frame
the same shape as a yield, and one `restore` (`pla`… `rti`) serves both.
The vertical blank interrupt (VBI) was not used: it is an NMI, which `sei`
cannot mask.

**Yield** (`vPortYield`, called from C) builds the same frame by hand:
`php`, `sei`, then it pushes A, X and Y. It also adds 1 to the return
address that `jsr` pushed, because `rti` doesn't add 1 the way `rts` does.

**Critical sections** nest on the hardware stack, like the AVR port:
`php; sei` … `plp`. A task that yields inside a critical section carries the
pushed byte in its saved stack.

**Kernel calls from the ISR** (`xTaskIncrementTick`, `vTaskSwitchContext`)
run after the context is saved, with an empty hardware stack and a private
256-byte C stack.

**NMIs during the copy**: the VBI still arrives. While saving, S stays below
the bytes being read. While restoring, S is set to its final value *before*
the bytes above it are written. Either way, anything an NMI pushes lands below
the data.

## Memory (lesson 04, the largest)

| Range | What |
|---|---|
| `$0082-$009D` | cc65 zero page (26 bytes) + the port's copy pointer |
| `$2000-$8F80` | code: kernel, cc65 runtime + stdio, port, board, lesson |
| `$8F81-$A663` | constants, data and BSS, including the 4 KB FreeRTOS heap (all task stacks and TCBs) |
| up to `$BC1F` | about 3.5 KB free, then cc65's 2 KB main C stack under the screen |

To save room, the build compiles with `-Or` rather than the faster `-Oirs`,
which inlines runtime calls and is about 4 KB bigger. It also links the
kernel as a library (`build/freertos.lib`), so a lesson without queues doesn't
carry `queue.c`. Lessons 01 and 02 are 22 KB, 03 and 04 are 28-30 KB.

## Running on real hardware

Each `build/<lesson>.xex` is an ordinary Atari executable that runs on top of
the Atari OS, so it loads like any other program:

- **Loading:** from DOS (DOS 2.5: `L`, Binary Load) or straight from a
  disk/SD device that boots executables: SIO2SD, SDrive, FujiNet, or SIO2PC
  with a PC-side program loader.
- **48 KB RAM and BASIC off.** The larger lessons reach past `$A000`, where
  the BASIC ROM would be. On an XL/XE, hold OPTION while switching
  on; on an 800, remove the BASIC cartridge.
- **Output:** screen only. Real machines have no `H:` device, so the log file
  isn't written. After `PASS` the program halts: press RESET or switch off.
- **Keyboard** (04): read from the OS's key register `CH` and translated with
  a table in `board.c`. The OS keyboard routine is not used, because it can
  wait for a second key (after CAPS or the Atari key) and would freeze the
  machine inside a critical section. No key click. Lower case is the default.
  Shift gives capitals and symbols, and Delete is backspace.
- **PAL vs NTSC:** the tick divider assumes PAL (`configPOKEY_CLOCK_HZ
  63337`). On an NTSC machine (63920 Hz) the tick runs about 1% fast; change
  the value in `common/FreeRTOSConfig.h` for exact timing.
- **Disk I/O while FreeRTOS runs** (for when you expand the demo): the OS's
  serial routine (SIO, used for disk, cassette and printer) reprograms POKEY's
  `AUDCTL` and channels for the serial clock. That breaks the joined
  channel 1+2 tick timer. Do I/O before `vTaskStartScheduler()`, or set the
  timer up again (`AUDCTL`, `AUDF1/2`, `STIMER`) after each SIO call.

The emulator matrix (`make test OS=…`) covers both original OS ROMs, the 800's
OS-B and the XL OS, which real machines run.

## Files

| File | Purpose |
|---|---|
| `port/portmacro.h` | 8-bit types, 16-bit ticks, critical sections, yield |
| `port/port.c` | initial task frame, POKEY timer setup |
| `port/portasm.s` | context save/restore, yield, tick ISR |
| `common/FreeRTOSConfig.h` | 10 Hz tick, 256-byte task stacks, 4 KB heap, no timers or mutexes. A lesson adds settings in its own `lesson_config.h` |
| `common/board.c`, `board.h` | screen driver: status line + scrolling rows, own cursor, copy to `H1:LOG.TXT`. Keyboard / `H1:INPUT.TXT` input, number formatting, run-time stats clock, `lesson_done`, hooks |
| `common.mk`, `deps.mk` | build/run/test rules; fetching FreeRTOS; tools and emulator flags |

## Things that tripped us up

- cc65 2.18 doesn't expand the kernel's default `portYIELD_WITHIN_API` (an
  object-like alias of a function-like macro), so `portmacro.h` defines it
  directly.
- `pdMS_TO_TICKS` in V11 uses `uint64_t`, which cc65 lacks, so the config
  overrides it with 32-bit maths.
- `configSTACK_DEPTH_TYPE` defaults to `StackType_t`, which is 8 bits here
  and would cap stacks at 255 bytes, so the config sets it to `uint16_t`.
- `cl65 -c -o x.o` ignores `-o`, so the build calls `cc65` and `ca65`
  separately.
- Atari text ends lines with `$9B`, which isn't valid UTF-8, so macOS `tr`
  and `grep` need `LC_ALL=C`.
- An empty `.SECONDARY:` (meant to keep the `.s` files) marks *every* target
  as secondary, and make then skips relinking when a missing secondary file
  (a new `freertos.lib`) is all that changed. List the files instead.
