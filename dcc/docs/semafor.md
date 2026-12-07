# The test semafor: PKP light-signal aspects on 4 LEDs

The 4-LED WS2812B strip works as a PKP light signal (*semafor świetlny*).
It shows every aspect of a Polish main signal, and later it will show
what the DCC decoder hears. The firmware is in `main/semafor.c`, and the
`led sem` command drives it (`docs/leds.md` covers the LED wiring).

## Source

The aspects come from the PKP signalling rules, PKP PLK instruction
**Ie-1**, § 2 "Sygnały nadawane przez semafory". PLK's own PDFs
weren't downloadable (they return 404 to automated downloads), so the
wording below was checked against **PKM-03** (Pomorska Kolej
Metropolitalna, June 2025). PKM is a Polish operator that uses the same
PKP signal system and quotes the same signal descriptions. In both
documents the descriptions are text such as *"Dwa światła na semaforze
w jednym pionie: dolne światło pomarańczowe ciągłe, a pod nim świetlny
pas zielony poziomy, górne światło – zielone migające"* (S7).

Two things the operating rules **don't** state, so they're our choices:

- **The order of lamps on the head.** The usual PKP main signal is,
  top to bottom: green, upper orange, red, lower orange, white (Sz),
  with the horizontal light strip below the lower orange.
- **The flashing rate.** Ie-1 only says *migające* (flashing). We use
  1 Hz (`LEDS_BLINK_HALF_MS` in `leds.h`), which is what PKP signals
  look like.

## How the aspects are built

A PKP aspect is two independent messages:

```
  upper light  ── what the NEXT signal shows ─────────────────────────────
                  green          = line speed (Vmax)
                  green flashing = 100 km/h
                  orange flashing= 40 or 60 km/h
                  orange         = Stop

  lower light  ── the speed allowed HERE ──────────────────────────────────
                  (none)                       = line speed (Vmax)
                  lower orange                 = 40 km/h
                  lower orange + orange strip  = 60 km/h
                  lower orange + green strip   = 100 km/h
```

Combine any upper light with any lower one and you get 4 × 4 = 16
aspects, S2–S13a. S1 (red) and Sz complete the set. It's the same idea
as a two-digit display: one digit is "speed now", the other is "speed
at the next signal". A driver can therefore always brake in time,
because each signal warns about the next one.

## Four LEDs are enough

A real head has five lamps and a strip. Ours has four RGB LEDs, and two
of them change colour depending on the aspect:

| LED | Lamp | Shows | Why one LED is enough |
|---|---|---|---|
| `SEM_LED_TOP` (0) | upper light | green **or** orange | no aspect lights green and upper orange together |
| `SEM_LED_RED` (1) | red | red | |
| `SEM_LED_LOWER` (2) | lower orange | orange | |
| `SEM_LED_BOTTOM` (3) | strip / Sz | green strip, orange strip **or** white | the strip comes only with proceed aspects, Sz only with red |

The LED numbers are in `main/node_config.h`. If the strip is mounted the
other way up, change them there.

## All aspects

Capital letter = steady, small letter = flashing, `.` = dark. This is
also what `led sem` prints.

| Aspect | top | red | lower | strip/Sz | Meaning (Ie-1) |
|---|---|---|---|---|---|
| S1 | . | R | . | . | Stop ("Stój") |
| S2 | G | . | . | . | Vmax; next signal: Vmax |
| S3 | g | . | . | . | Vmax; next signal: ≤ 100 km/h (or, on automatic block: two block sections clear) |
| S4 | o | . | . | . | Vmax; next signal: 40 or 60 km/h |
| S5 | O | . | . | . | Vmax; next signal: Stop |
| S6 | G | . | O | G | 100 km/h; next signal: Vmax |
| S7 | g | . | O | G | 100 km/h; next signal: 100 km/h |
| S8 | o | . | O | G | 100 km/h; next signal: 40 or 60 km/h |
| S9 | O | . | O | G | 100 km/h; next signal: Stop |
| S10 | G | . | O | . | 40 km/h; next signal: Vmax |
| S10a | G | . | O | O | 60 km/h; next signal: Vmax |
| S11 | g | . | O | . | 40 km/h; next signal: 100 km/h |
| S11a | g | . | O | O | 60 km/h; next signal: 100 km/h |
| S12 | o | . | O | . | 40 km/h; next signal: 40 or 60 km/h |
| S12a | o | . | O | O | 60 km/h; next signal: 40 or 60 km/h |
| S13 | O | . | O | . | 40 km/h; next signal: Stop |
| S13a | O | . | O | O | 60 km/h; next signal: Stop |
| Sz | . | R | . | w | Substitute signal: pass the red (or dark or doubtful) signal without a written order, at most 40 km/h |
| off | . | . | . | . | Dark signal: a driver treats it as Stop |

Watch out for S4 and S5. The steady orange is the *stronger* warning
("next is Stop"), and the flashing orange is the milder one ("next is
40/60"). That's the opposite of what many people guess.

## Controlling it over DCC

The semafor listens on one basic accessory address, `SEM_DCC_ADDRESS`
in `main/node_config.h` (0, as set on the PIKO SmartControl), like a
2-aspect signal:

| Controller | Packet | Aspect |
|---|---|---|
| red | `ACC 0 R=0 ON` | **S1**, red: Stop |
| green | `ACC 0 R=1 ON` | **S2**, green: line speed |

`acc` on the CLI shows the address and packet counters, and `acc addr
<n>` moves it to another address until the next reboot. The code is in
`main/acc.c`. The idea for later, 8 aspects on 8 addresses, is in
[smartcontrol-accessories.md](smartcontrol-accessories.md).

## Using it

CLI:

```
led sem              list all aspects; ">" marks the one shown now
led sem S8           show S8 (names are case-insensitive: s8 works too)
led sem demo         step through every aspect, 3 s each, ending on S1
led <n> blink        any LED can blink on its own too ("steady" to stop)
```

Web page: under the LEDs there's one button per aspect. The current one
is highlighted, and its meaning is shown below the buttons. Hover over
a button to see what that aspect means. The bulbs flash on the page as
well.

## How it works

- **Flashing** lives in the LED driver, not here. The LEDs can't blink
  by themselves (they hold the last colour sent), so a 500 ms timer
  re-sends the frame with blinking LEDs alternately lit and dark. One
  timer drives all of them, so the flashing lamps stay in step. It only
  re-sends when something is actually blinking.
- **An aspect is one frame.** `semafor_set()` builds all four lamps,
  then hands them to `leds_set_states()` in one go. The aspect changes
  at once, not lamp by lamp, and the page gets one notification.
- **The current aspect is worked out, not stored.** `semafor_current()`
  compares the LEDs with each row of the table. Change an LED by hand
  (`led 0 blue`, or a colour picker on the page) and the aspect becomes
  "custom" without the two modules ever having to notify each other.
- **BLE**: write `04 <aspect>` to the LED characteristic to set an
  aspect. The read value carries a blink flag per LED and the current
  aspect number (format in `main/ble_link.h`).
