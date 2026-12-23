# labs

A versioned lab: a monorepo of various experiments — small projects, prototypes,
and educational stuff, each living in its own top-level directory.

## Embedded and hardware

| Directory | What it is |
|-----------|------------|
| [avr](avr/) | Bare-metal C for AVR/ATtiny13: blinkers, timers, an annoying beeper, model railroad crossing lights and signals. |
| [canbus](canbus/) | ESP32/ESP-IDF prototyping lab for a CAN-bus control system for a rideable 7¼" gauge electric locomotive and trackside layout. |
| [dcc](dcc/) | DCC accessory (turnout) decoder for a PIKO H0 layout on an ESP32-C3 Super Mini, in plain ESP-IDF. |
| [handdetector](handdetector/) | ESP32-S3 camera firmware that runs a palm detector, with a serial CLI and BLE frame streaming to a web page. |
| [handdetector-mac](handdetector-mac/) | The same palm detector on a Mac, from model file to live camera, across CPU, GPU and Neural Engine runtimes. |
| [freertos-edu](freertos-edu/) | FreeRTOS on rv32imac in QEMU `virt`: queue demo tasks and an interrupt-driven UART shell. |
| [garmin](garmin/) | Garmin Connect IQ hello world. |

## CPU and hardware design

| Directory | What it is |
|-----------|------------|
| [computer6502](computer6502/) | A dual-6502 computer on a Tang Nano 20K FPGA: FreeRTOS, a UART shell, and an analog clock over HDMI. |
| [verilog-edu](verilog-edu/) | Small Verilog examples from gates to block RAM, each with a self-checking testbench. |
| [riscv](riscv/) | RISC-V CPU design lab in Verilog: simulate a small RV32I core, then add custom opcodes for neural inference. |

## Music and synthesizers

| Directory | What it is |
|-----------|------------|
| [blofeld-mcp](blofeld-mcp/) | MCP server that lets an LLM design patches for the Waldorf Blofeld over SysEx. |
| [blofeld-nn](blofeld-nn/) | Neural network that generates Blofeld patches from perceptual sliders, in the browser. |
| [blofeld-skill](blofeld-skill/) | Claude Code skill for reading, writing and auditioning Blofeld patches. |
| [minifreak-skill](minifreak-skill/) | Claude Code skill for designing sounds on an Arturia MiniFreak over MIDI. |
| [midi](midi/) | Go PortMIDI test. |
| [reaper-brut-theme](reaper-brut-theme/) | BRUT_ST: a brutalist, Atari-ST-Cubase-style remake of REAPER's default theme. |

## Web and browser

| Directory | What it is |
|-----------|------------|
| [autoapp](autoapp/) | Adaptive UI that watches your SQL queries and builds grids, filters, charts and forms through an agentic LLM loop. |
| [jumpingjohnny](jumpingjohnny/) | Small browser jumping game (Konva + Howler). |
| [multest](multest/) | Multiplication table quiz page. |
| [pewedu](pewedu/) | Slowed-down simulation of what happens inside a gun barrel in the first millisecond after the trigger breaks. |
| [rugby-rules](rugby-rules/) | Interactive 3D guide to rugby union laws, on a hand-written Canvas 2D renderer. |

## Go, cloud and tools

| Directory | What it is |
|-----------|------------|
| [aws](aws/) | AWS experiments: a Go Lambda, an EC2 instance start/stop tool, and a test client. |
| [go](go/) | Assorted Go: database code generators, a game, go-papagen code generator, a Telegram bot, WASM, LeetCode. |
| [k8s](k8s/) | Kubernetes basics: a pod, a job, and a Go app with deployment, service and ingress. |
| [sqlforth](sqlforth/) | Query language: a subset of ANS Forth with relational words, pipe-SQL style, over SQLite. |
| [szept](szept/) | Small end-to-end encrypted messenger for friends and family: protocol spec, Go server, Android client. |
| [thermostat](thermostat/) | Local web UI for a Tuya Wi-Fi thermostat, plus a Go cloud CLI and a Grafana collector and dashboard. |
| [x](x/) | Go scratchpad. |

## Other

| Directory | What it is |
|-----------|------------|
| [openscad](openscad/) | OpenSCAD models for 3D printing. |
| [range](range/) | Generator for a 100 m shooting target with a mil grid. |
