# freertos-edu

FreeRTOS on 32-bit RISC-V (`rv32imac`), running bare-metal on QEMU's `virt`
machine. Two demo tasks pass messages through a queue, and an interrupt-driven
UART shell shows the ISR -> task ("top half / bottom half") pattern.

## Requirements

```
brew install llvm lld qemu
make check            # verifies the tools
```

## Usage

```
make                  # first run fetches FreeRTOS into third_party/, then builds build/rtos.elf
make run              # build and run; type 'help' at the prompt ('exit' or Ctrl-A X to quit)
make clean            # remove build/
make distclean        # also remove third_party/
```

The FreeRTOS kernel is fetched from GitHub at the version pinned in the
Makefile (`FREERTOS_KERNEL_REF`). `build/` and `third_party/` are gitignored.

## Files

| File | Purpose |
|---|---|
| `main.c` | Tasks, UART driver, PLIC setup, UART RX interrupt handler (`freertos_risc_v_application_interrupt_handler`), shell |
| `FreeRTOSConfig.h` | Kernel configuration; CLINT `mtime`/`mtimecmp` addresses for QEMU `virt` |
| `start.S` | Reset code: park other harts, set stack and `mtvec`, zero `.bss`, call `main` |
| `link.ld` | Memory layout: everything in RAM at `0x80000000` (where QEMU starts with `-bios none`) |
| `libc/` | Minimal `string.h` / `stdlib.h` for the freestanding build (no C library) |

## QEMU `virt` devices used

| Address | Device |
|---|---|
| `0x00100000` | SiFive test device (exit QEMU) |
| `0x02004000`, `0x0200BFF8` | CLINT `mtimecmp`, `mtime` (10 MHz): FreeRTOS tick |
| `0x0C000000` | PLIC (UART is source 10, context 0 = hart 0 M-mode) |
| `0x10000000` | NS16550A UART |
| `0x80000000` | RAM |
