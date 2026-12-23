# Firmware size: cc65 and llvm-mos

Measured on 2026-12-23 with cc65 2.18/2.19 (`cc65 --version` says 2.18, Homebrew's
package is 2.19), llvm-mos SDK v23.4.0 and FreeRTOS V11.3.3 for two cores.
Nothing described here is applied to the project yet.

**Decision:** stay with cc65. Look at llvm-mos again when the fix for its bug #636
(PR #649) is in a release, and if we want the speed: it doesn't make the image smaller.

## Where the bytes go

The image was 38.6 KB when this was broken down:

| Part | Code |
|---|---|
| `tasks.c` | 18.6 KB |
| `queue.c` | 5.9 KB |
| `list.c`, `heap_4.c` | 3.0 KB |
| our firmware, C and assembly | 7.6 KB |
| cc65 runtime library | 2.3 KB |
| constants and strings | 1.1 KB |

- **Unused functions, 8.3 KB.** ld65 drops only whole object files. 45 of 191 C
  functions are never called.
- **Asserts, 3.9 KB.** About 100 `configASSERT`s, each with file name and line number.
- **Locals on the software stack.** Most accesses are `ldy` + `jsr ldaxysp`.
- **Not 32-bit integers.** With every `uint32_t` made 16 bits wide, the image
  shrinks by only 0.9 KB, and `tasks.c` by 57 bytes.

## Making it smaller with cc65

| Build | Image, bytes | Tested |
|---|---|---|
| as it is | 38770 | |
| `register` variables | 36485 | `make sim` passes; not run on the board |
| unused functions removed | 30492 | only linked |
| both | 28657 | only linked |

Measured separately, against a baseline of 38753: asserts without file and line
save 1.4 KB, no asserts 3.9 KB, no run-time statistics 0.7 KB (`top` needs them).

**`register` variables.** `-Or` only allows them: cc65 uses zero page just for
locals and parameters declared `register`, and neither FreeRTOS nor our code
declares any. There are 6 bytes (`regbank`), and the port already saves them on
every task switch. Functions save and restore what they use, so it doesn't always
pay. A script tried each declaration in turn and kept it only if the object file got
smaller: 77 kept, 68 of them in the kernel. A bigger `regbank` isn't worth it: 12 bytes
save 13 bytes more, 20 save 19.
In `rtostest`, a notification there and back went from 7061 to 6793 us.
The kernel is fetched and gitignored, so its changes would have to be a patch that
the Makefile applies.

**Removing unused functions.** Between cc65 and ca65: collect which `.proc` refers to
which `_name` in all `.s` files, start from the names used in the assembly files and
outside any `.proc` (tables of function pointers), and leave out the `.proc`s that
can't be reached, with their `.export`s. Do it for each program separately, because
`rtostest` uses functions that the firmware doesn't.

**What doesn't help.** `-O` and `-Or` give the same size today. `-Oi` and `-Oirs` add
5.3 KB. `-Cl` (static locals) adds 0.9 KB and is unsafe with several tasks.

## llvm-mos

Clang/LLVM for the 6502: <https://github.com/llvm-mos/llvm-mos-sdk>. It uses zero page as
registers by itself, optimizes the whole program and drops unused functions.

**Size.** All C files, 6502, software stack, workaround for #636. Without our assembly
files, which would add about 0.9 KB. These builds only measure size, they can't run.

| Flags | Bytes |
|---|---|
| `-Oz`, whole program (LTO) | 30878 |
| the same, asserts without file and line | 30259 |
| the same, no asserts | 28885 |
| `-Oz -fno-lto` | 35478 |
| `-O2`, LTO | 48812 |

So about 31.8 KB complete, against 28.7 KB for cc65 with both changes.

**Speed.** FreeRTOS's `list.c` in the compilers' own simulators: insert 8 items in
order, walk the list, remove them. All results were the same. It is one small test, so
don't expect this factor from the whole system.

| | Cycles per round |
|---|---|
| cc65 | 25300 |
| cc65, `register` | 22700 |
| llvm-mos `-Oz` | 9900 |

**Maturity.** Actively developed: six releases in 2026, while cc65's last one is from
2020. But [#636](https://github.com/llvm-mos/llvm-mos/issues/636) is open: at `-O1` and above,
a live variable on the software stack can be overwritten. v23.4.0 has the bug. The fix,
[#649](https://github.com/llvm-mos/llvm-mos/pull/649), isn't merged. The workaround was
confirmed on the one reported case, and costs us about 120 bytes.

**Flags**

    -Oz -fno-static-stack -mllvm -enable-subreg-liveness=false
    -Wl,-mllvm,-enable-subreg-liveness=false        # LTO generates the code in the linker

`-fno-static-stack` matters: otherwise locals may get fixed addresses, which two tasks or
two cores in the same function would overwrite.

**What a port needs**

- `crt0.s`, `time.s`, `portasm.s`, `smp.s` and `sd.s` in its assembler syntax and
  calling convention. `boot/boot.s` can stay with ca65, except that it also uses `sd.s`.
- A context switch that saves its 32 zero-page registers (`__rc0`-`__rc31`, with the
  software stack pointer in `__rc0`/`__rc1`) instead of cc65's 26 bytes, and a new
  `pxPortInitialiseStack`.
- `portmacro.h`: `sei` and `cli` as compiler barriers (`volatile`, clobber `"memory"`), and
  `port_nesting` in zero page without `#pragma zpsym`.
- `jmpvec` isn't needed if indirect calls don't use shared RAM: check.
- A linker script for the image header, and two stacks.
- The plain 6502 target. `-mcpu=mosw65c02` saves 1.2 KB, but the CPU doesn't have those
  instructions.

## When to look again

1. #649 is in a release.
2. Build `list.c` and `queue.c` first, and compare size and cycles again.
3. Port, then `make sim`, and `make mctest` and `make rtostest` on the board.
