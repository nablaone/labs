# freertos-edu

FreeRTOS on 32-bit RISC-V (`rv32imac`), running bare-metal on QEMU's `virt`
machine, as a series of small lessons. Each lesson is a separate directory with:

- `main.c`: the program, with a comment at the top explaining what it shows,
- a `Makefile` that includes the shared rules in `common.mk`,
- optionally `test.in`: input that `make test` types into the UART.

Every lesson checks itself and ends by printing `PASS` or `FAIL` and exiting
QEMU with status 0 or 1, so `make test` works like the testbenches in
`../verilog-edu`.

## Requirements

```
brew install llvm lld qemu
make check            # verifies the tools
```

## Usage

```
make                  # first run fetches FreeRTOS into third_party/, then builds every lesson
make test             # run every lesson in QEMU, print a summary
make 03-queue         # run one lesson interactively (quit: Ctrl-A then X)
make clean            # remove every lesson's build/
make distclean        # also remove third_party/

cd 04-uart-irq
make run              # build and run interactively; type 'help'
make test             # run with test.in as input; pass if QEMU exits with status 0
make clean
```

The FreeRTOS kernel is fetched once from GitHub at the version pinned in
`deps.mk` (`FREERTOS_KERNEL_REF`) and shared by all lessons. Each lesson
compiles its own copy of the kernel into its `build/` directory, so a lesson can
use its own `FreeRTOSConfig.h` (a local copy replaces `common/FreeRTOSConfig.h`).
`build/` and `third_party/` are gitignored.

## Lessons

| Dir | Shows |
|---|---|
| `01-hello` | the smallest program: `xTaskCreate`, `vTaskStartScheduler`, `vTaskDelay` and the tick |
| `02-tasks` | priorities, preemption and time slicing: two busy tasks at equal priority share the CPU tick by tick, a higher-priority task preempts them; the idle task starves |
| `03-queue` | passing data between tasks through a queue; blocking receive; `vTaskDelayUntil` for a fixed period |
| `04-uart-irq` | interrupt-driven UART receive: PLIC claim/complete, a strong `freertos_risc_v_application_interrupt_handler` (top half) feeding a stream buffer, a shell task (bottom half) |

## Shared files

| File | Purpose |
|---|---|
| `common.mk` | Build, run and test rules included by every lesson |
| `deps.mk` | Fetching pinned packages into `third_party/`; tool paths and QEMU flags |
| `common/board.h`, `board.c` | QEMU `virt` device addresses, polled UART output, `qemu_exit`, `lesson_done`, libc functions, FreeRTOS hooks |
| `common/FreeRTOSConfig.h` | Kernel configuration; CLINT `mtime`/`mtimecmp` addresses for QEMU `virt` |
| `common/start.S` | Reset code: park other harts, set stack and `mtvec`, zero `.bss`, call `main` |
| `common/link.ld` | Memory layout: everything in RAM at `0x80000000` (where QEMU starts with `-bios none`) |
| `common/libc/` | Minimal `string.h` / `stdlib.h` for the freestanding build (no C library) |

## QEMU `virt` devices used

| Address | Device |
|---|---|
| `0x00100000` | SiFive test device (exit QEMU with a status code) |
| `0x02004000`, `0x0200BFF8` | CLINT `mtimecmp`, `mtime` (10 MHz): FreeRTOS tick |
| `0x0C000000` | PLIC (UART is source 10, context 0 = hart 0 M-mode) |
| `0x10000000` | NS16550A UART |
| `0x80000000` | RAM |

## Adding a lesson

Make a directory `NN-name/` with `main.c` and a one-line `Makefile`
(`include ../common.mk`). End the program with `lesson_done(ok)`. The top-level
Makefile finds it by its number.
