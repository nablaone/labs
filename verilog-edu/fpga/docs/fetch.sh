#!/bin/sh
# Download the Tang Nano 20K vendor documents into vendor/ (git-ignored).
# Sources: dl.sipeed.com (files under 10 MB are plain links), the Sipeed wiki,
# and github.com/sipeed/TangNano-20K-example (official constraint files).
set -e
cd "$(dirname "$0")"
mkdir -p vendor/example-cst
DL=https://dl.sipeed.com/TANG/Nano_20K
get() { echo "$2"; curl -fsSL -o "vendor/$2" "$1"; }

get "$DL/2_Schematic/v3923/Tang_Nano_20K_3923_Schematics.pdf"          Tang_Nano_20K_3923_Schematics.pdf
get "$DL/2_Schematic/v3923/Schematic_Update_Note.txt"                  3923_Schematic_Update_Note.txt
get "$DL/2_Schematic/v3921_3922/Tang_Nano_20K_3921_Schematics.pdf"     Tang_Nano_20K_3921_Schematics.pdf
get "$DL/2_Schematic/v3921_3922/Schematic_Update_Note.txt"             3921_Schematic_Update_Note.txt
get "$DL/1_Datasheet/Sipeed%20Tang%20nano%2020K%20Datasheet%20V1.3-en_US.pdf" Tang_Nano_20K_Datasheet_V1.3.pdf
get "$DL/6_Chip_manual/DS226E-GW2AR%20series%20of%20FPGA%20Products.pdf"     DS226E_GW2AR_datasheet.pdf
get "$DL/6_Chip_manual/MS5351M_2020-12-24.PDF"                         MS5351M.pdf
get "$DL/6_Chip_manual/MAX98357AETE%2BT_2021-01-06.PDF"                MAX98357A.pdf
get https://wiki.sipeed.com/hardware/zh/tang/tang-nano-20k/assets/nano_20k/tang_nano_20k_pinlabel.png tang_nano_20k_pinlabel.png

GH=https://raw.githubusercontent.com/sipeed/TangNano-20K-example/main
for f in audio/src/audio.cst hdmi/src/hdmi.cst led/flow_led/src/flow_led.cst \
         nestang/src/nestang.cst picorv32/src/fpga_project.cst \
         rgb_lcd/lcd_800_400/color_bar/src/Tang_nano_20K_LCD.cst \
         uart/src/top.cst ws2812/src/ws2812.cst; do
  get "$GH/$f" "example-cst/$(echo "$f" | tr / _)"
done
