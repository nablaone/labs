# Tang Nano 20K reference

Everything here is read from the vendor documents in `vendor/` (run
`./fetch.sh` to download them; they are git-ignored). Pin numbers come from
the schematic `Tang_Nano_20K_3923_Schematics.pdf` (rev 1.31, 2026-10-28),
whose net names carry the FPGA pin number (`PIN15_SYS_LED0` = pin 15), and
agree with Sipeed's own example `.cst` files and the pin label image.
Boards 3921/3922 and 3923 have the same FPGA pin assignments; the 3923 notes
only fix wrong labels in the drawing.

| File in `vendor/` | What |
|---|---|
| `Tang_Nano_20K_3923_Schematics.pdf` | board schematic, current |
| `Tang_Nano_20K_3921_Schematics.pdf` | board schematic, boards 3921/3922 |
| `*_Schematic_Update_Note.txt` | what changed in each |
| `Tang_Nano_20K_Datasheet_V1.3.pdf` | Sipeed board datasheet |
| `DS226E_GW2AR_datasheet.pdf` | Gowin GW2AR FPGA family datasheet |
| `MS5351M.pdf` | clock generator |
| `MAX98357A.pdf` | I2S audio amplifier |
| `tang_nano_20k_pinlabel.png` | header pinout drawing |
| `example-cst/` | Sipeed's example constraint files |
| `sipeed-wiki-nano-20k.txt` | text of the Sipeed wiki page |

## FPGA: GW2AR-LV18QN88C8/I7

Totals from the Sipeed wiki and from nextpnr's utilisation report
(`01-uart-echo/build/nextpnr.log`).

| Resource | Count |
|---|---|
| LUT4 | 20 736 |
| Flip-flops | 15 552 |
| Shadow SRAM (LUT RAM) | 41 472 bits (648 x RAM16SDP4) |
| Block SRAM | 46 blocks, 828 Kbit |
| 18x18 multipliers | 48 (nextpnr: also 96 x 9x9 or 12 x 36x36, 24 x ALU54D) |
| PLLs | 2 |
| I/O banks | 8, all at 3.3 V on this board |
| SDRAM in the package | 64 Mbit, 32-bit SDR |
| Package | QFN88 |

## Clocks

| Source | FPGA pin | Notes |
|---|---|---|
| 27 MHz oscillator (U3) | 4 | through 22 Ω; LPLL1 input |
| MS5351 CLK0 | 10 | GCLKT_6. MS5351 has a 25 MHz crystal and is set over I2C by the BL616, not the FPGA |
| MS5351 CLK1 | 11 | GCLKC_6 |
| MS5351 CLK2 | 13 | LPLL2 input; shared with the BL616 SPI clock |

## On-board parts

| Part | Signal | Pin | Notes |
|---|---|---|---|
| LEDs (orange) | LED0..LED5 | 15, 16, 17, 18, 19, 20 | pin -> 510 Ω -> LED -> 3V3: **lit when LOW** |
| Button S1 | KEY1 | 88 | switch to 3V3 through 330 Ω, 1 kΩ pull-down, 100 nF: **HIGH when pressed** |
| Button S2 | KEY2 | 87 | same; 87/88 are also the MODE0/MODE1 config pins |
| RGB LED WS2812B | DIN | 79 | through 100 Ω, powered from 5 V |
| BL616 UART | FPGA TX -> PC | 69 | `/dev/cu.usbserial-…1` |
| | PC -> FPGA RX | 70 | |
| BL616 SPI | SCLK, MOSI, MISO, DIR | 13, 76, 75, 86 | USB-to-SPI link to the PC |
| BL616 JTAG | TMS, TCK, TDI, TDO | 5, 6, 7, 8 | dedicated; also on test points TP3-TP6 |
| Reconfig | RECONFIG_N | 9 | test point TP1 |
| SPI flash XT25F64F (64 Mbit) | | 52-63 (MSPI) | holds the bitstream (`make flash`) |

## microSD (J7)

| Signal | CLK | CMD | D0 | D1 | D2 | D3 |
|---|---|---|---|---|---|---|
| Pin | 83 | 82 | 84 | 85 | 80 | 81 |

10 kΩ pull-ups on CMD and D0-D3; 22 Ω in series on CLK.

## Audio: MAX98357A I2S amplifier -> speaker connector J4

| Signal | BCLK | LRCK | DIN | PA_EN (SD_MODE) |
|---|---|---|---|---|
| Pin | 56 | 55 | 54 | 51 |

## HDMI (J3), driven directly from FPGA pins (TMDS, `IO_TYPE=LVDS25`)

| Pair | Clock | D0 | D1 | D2 |
|---|---|---|---|---|
| P, N | 33, 34 | 35, 36 | 37, 38 | 39, 40 |

Also: HPD on pin 26 (2.2 kΩ), CEC on pin 25 (100 Ω), DDC SCL/SDA on pins
53/52 through a 2N7002 level shifter to 5 V.

## RGB LCD (J2, 40-pin 0.5 mm FPC)

The LCD shares pins with HDMI (32-40), with the LEDs (touch pins) and with
the HDMI HPD/CEC (HS/VS): you use one or the other.

| Signal | Pins |
|---|---|
| R3..R7 | 42, 41, 40, 39, 38 |
| G2..G7 | 37, 36, 35, 34, 33, 32 |
| B3..B7 | 31, 30, 29, 28, 27 |
| CLK, HS, VS, DE | 77, 25, 26, 48 |
| Backlight enable | 49 (LP3320 boost driver) |
| Touch XR, YD, XL, YU | 18, 19, 20, 17 (= LED3, LED4, LED5, LED2) |

The low colour bits (R0-R2, G0-G1, B0-B2) are tied to GND.

## Headers (2 x 20, 2.54 mm)

Pin 1 of each header is next to the USB-C connector. A number in the pin's
column is the FPGA pin.

**J6** (left side, USB-C up)

| # | FPGA | Shared with |
|---|---|---|
| 1 | 73 | BL616 HSPI D2 |
| 2 | 74 | BL616 HSPI D3 |
| 3 | 75 | BL616 SPI MISO |
| 4 | 85 | SD D1 |
| 5 | 77 | LCD CLK |
| 6 | 15 | LED0 |
| 7 | 16 | LED1 |
| 8 | 27 | LCD B7 |
| 9 | 28 | LCD B6 |
| 10 | 25 | LCD HS, HDMI CEC |
| 11 | 26 | LCD VS, HDMI HPD |
| 12 | 29 | LCD B5 |
| 13 | 30 | LCD B4 |
| 14 | 31 | LCD B3 |
| 15 | 17 | LED2, joystick 1 CLK |
| 16 | 20 | LED5, joystick 1 MOSI |
| 17 | 19 | LED4, joystick 1 MISO |
| 18 | 18 | LED3, joystick 1 CS |
| 19 | 3V3 | |
| 20 | GND | |

**J5** (right side)

| # | FPGA | Shared with |
|---|---|---|
| 1 | 5V | |
| 2 | GND | |
| 3 | 76 | BL616 SPI MOSI |
| 4 | 80 | SD D2 |
| 5 | 42 | LCD R3 |
| 6 | 41 | LCD R4 |
| 7 | 56 | I2S BCLK |
| 8 | 54 | I2S DIN |
| 9 | 51 | amplifier enable |
| 10 | 48 | LCD DE |
| 11 | 55 | I2S LRCK |
| 12 | 49 | LCD backlight |
| 13 | 86 | BL616 SPI DIR |
| 14 | 79 | WS2812 |
| 15 | GND | |
| 16 | 3V3 | |
| 17 | 72 | BL616 HSPI D1, joystick 2 CS |
| 18 | 71 | BL616 HSPI D0, joystick 2 MISO |
| 19 | 53 | HDMI DDC SCL, joystick 2 MOSI |
| 20 | 52 | HDMI DDC SDA, joystick 2 CLK |

There are no free pins: every header pin is shared with something on the
board. Pins 71-74 and 85/80 are the least busy if the BL616 high-speed SPI
and the SD card are unused.

## Power

USB-C 5 V (2 A fuse) -> two MT3520B bucks to 3.3 V and 1.0 V (core), plus
ME6211 LDOs for the VCCO_4/VCCO_5 banks.
