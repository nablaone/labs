# How PIKO SmartControl switches accessories, and how the semafor listens

These are notes on controlling the test semafor ([semafor.md](semafor.md))
from the PIKO command station over DCC. They are based on the two PIKO
manuals (PDFs in `piko/`, URLs in [README.md](README.md)):

- **PIKO SmartControl**, handbook 59112-90-7002, firmware SC V1.1.0 /
  SB V4.1.3 (2016). This is the touchscreen handset with the app and
  the SmartBox.
- **PIKO SmartControl light**, manual 55016-90-7003 (2021). This is the
  keypad handset.

Status: **the 8-aspect design below isn't implemented yet.** What is
built is the simplest case: one address, red → S1, green → S2 (see
[semafor.md](semafor.md), "Controlling it over DCC"). The address offset
was checked with the sniffer: RCN-213 numbering, no offset (see the
end of this note).

## What the manuals say

**Neither manual mentions extended accessory packets or signal
aspects** (RCN-213 §2.2, `10AAAAAA 0AAA0AA1 DDDDDDDD`). Both controllers
switch accessories only with **basic accessory packets** (RCN-213 §2.1),
the same packets used for turnouts. Each address has two states: red
(R=0, "Abzweig", diverging) and green (R=1, "Gerade", straight).
Newer firmware might have added more, but nothing we have describes it.

### SmartControl light (keypad)

- It handles addresses 1–2048. The state of addresses 1–1024 is saved
  permanently.
- [mode] [2] opens accessory mode (*Magnetartikelmodus*). **Keys 1–8
  switch the base address … base+7.** [▲]/[▼] move the base by ±8, and
  [↩] lets you type a new base address.
- **Every key press toggles** that address between red and green: *"bei
  jeder Betätigung … umgeschaltet"*.
- In "LISTE" mode, the keys switch addresses from four user-made
  turnout lists instead of a block of 8.

### SmartControl (app)

- A two-state article (turnout, 2-aspect signal) flips on every tap.
- An article with **more than two states takes consecutive
  addresses**, one per state (handbook p. 40, *"Logik der
  Adressvergabe"*):

  > Sie vergeben eine Adresse für den ersten Zustand des Artikels. Der
  > zweite Zustand ist Ihre vergebene Adresse +1 … Der dritte Zustand
  > ist Ihre Grundadresse +2, und so weiter.

  Tapping the article opens a pop-up where you choose the state.
- The handbook **does not say** whether red or green is sent with each
  state's address.
- An article is set to either "Impuls" or "Umschalten" (toggle), and
  has a switching time.

## The plan: one address per aspect, red/green ignored

A "coarse" signal shows 8 common aspects, one per consecutive address
starting at `SEM_DCC_ADDRESS`. **A packet to any of these addresses
shows its aspect, whatever its red/green bit is.**

This one rule works with both controllers:

- **SmartControl light:** one key group (keys 1–8) is the whole signal.
  Every key press toggles red/green, but since the semafor ignores that
  bit, the same key always shows the same aspect.
- **SmartControl app:** make a multi-state article with 8 states, using
  the same base address. Its state *k* sends address base + *k* − 1,
  which is exactly this layout. The unknown red/green detail doesn't
  matter.
- Only "activate" packets count (RCN-213: the C bit, `1AAACAAR` with
  C=1). The follow-up "deactivate" packet, which a turnout coil needs,
  is ignored.

| Key / state | Address | Aspect | Lamps | Typical use |
|---|---|---|---|---|
| 1 | base | **S1** | red | Stop |
| 2 | base+1 | **S2** | green | line speed, next signal clear too |
| 3 | base+2 | **S4** | flashing orange | line speed, next signal 40/60 |
| 4 | base+3 | **S5** | orange | line speed, next signal Stop |
| 5 | base+4 | **S10** | green + lower orange | 40 km/h over diverging turnouts, then line speed |
| 6 | base+5 | **S12** | flashing orange + lower orange | 40 km/h, next signal 40/60 |
| 7 | base+6 | **S13** | orange + lower orange | 40 km/h into a station track, next signal Stop |
| 8 | base+7 | **Sz** | red + flashing white | substitute signal: pass red at 40 km/h |

Why these eight: they cover the two everyday routes, straight through
(S2/S4/S5) and over diverging turnouts at 40 km/h (S10/S12/S13), plus
Stop and the substitute signal. The 100 km/h and 60 km/h aspects, the
ones with light strips, are left out, and so are S3 and the dark
signal. All 19 aspects stay available from `led sem` and the web page.

Choose a **base at the start of a light key group** (1, 9, 17, … =
8k + 1), so that one key group on the controller is exactly one signal.

## Why not the alternatives

- **Extended accessory packets** (one address, aspect number in a data
  byte) are the clean DCC way to drive signals, but neither manual says
  the SmartControl can send them. The decoder can still accept them
  later as an extra, since the sniffer already decodes them
  (`ACC-EXT` in `dcc sniff`).
- **Using the red/green bit too** (address = aspect pair, R = which of
  the two) would fit 16 aspects into 8 addresses. But the light
  controller toggles R on every press, so you couldn't choose an
  aspect directly; pressing a key would alternate between two of them.

## Before building: check the address offset

Command stations disagree about where "accessory address 1" sits on
the wire. RCN-213 maps user address 1 to wire address 4, while some
Roco/Lenz-style stations send it 4 lower (primer §4). To see what the
SmartControl does:

1. On the CLI: `dcc sniff`.
2. On the controller, switch accessory address 1, then address 9.
3. Note the `ACC <n> R=… ON (wire …)` lines. `<n>` is the address the
   semafor will compare with `SEM_DCC_ADDRESS`. If it doesn't match
   the number on the controller, the station uses the other
   numbering, and the decoder has to apply the offset.

At the same time, note the R bit sent on each press, and (with the app)
whether a multi-state article sends one packet or several per state
change.

### Result (2026-12-07, SmartControl app, 2-state signal at address 0)

```
749.805    80 FE 7E    ACC 2048 R=0 diverging / red ON
751.285    80 FF 7F    ACC 2048 R=1 straight / green ON
```

- Address 0 on the controller went out as **wire 3**. That means
  wire = address + 3, which is the **RCN-213 numbering, no offset**:
  address 1 will be wire 4, as RCN-213 says. PIKO also allows address
  0, which RCN-213 calls 2048 (that's why the sniffer prints 2048).
- A 2-state article toggles R on every tap (red, then green), and only
  ON packets showed up. Ignoring R and acting on ON packets only, as
  planned above, fits what the station sends.
- Still to check: how an 8-state article sends its states.
