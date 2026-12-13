# X4 Pro bring-up checklist

`firmware/src/hal/esp32/board.h` now holds the full X4 Pro pin map: the buttons are confirmed by our probe, the rest comes
from community bring-up notes and matches our probe's idle levels. The flasher's **bring-up wizard** checks the rest
on the device (touch, Home key, battery gauge, clock, SD, front light, display controller and orientation).

1. **Back up the stock firmware** (flasher → Back up full flash). Done: see below.
2. **Run the wizard** with the probe flashed, and share the report.
3. **Display.** The panel controller varies by batch: SSD1677 on early units, UC8179/UC8279 on later ones. The HAL picks
   one at boot from the BUSY idle level (override with `epd=ssd` or `epd=uc` in `inky/settings.txt`). Set the orientation
   in `rotate()` from the wizard's test-pattern answer; flip `EPD_UC_INVERT` if the image is negative.
4. **Fast waveform (the experiment).** SSD1677: a fake high temperature (`0x1A`) picks the shortest OTP waveform with a
   differential update (`0x22 0xDC`). UC81xx: a fixed temperature (`0xE0 0x02`, `0xE5`) does the same. Run Lab →
   Refresh timing and Lab → Gray/ghosting. This decides the scrolling feel.
5. **Touch.** GT911 reports portrait coordinates; check the corners in Lab → Touch sampling and the sample rate (the feed wants ~60 Hz).
6. **Deep sleep** wake on the power button (GPIO 3), then set `BOARD_VERIFIED 1`.

## Findings so far (probe report, 2026-12-13)

| Item | Result |
|---|---|
| Chip | ESP32-S3 rev 0.2 (QFN56), 8 MB octal PSRAM, 16 MB flash (JEDEC 0x18400b), MAC ec:d6:1b:c3:66:f8 |
| Stock backup | 16 MB, MD5 70658d75ac9c319e23aaa907b1ee9501 |
| Power button | **GPIO 3**, active low, external pull-up |
| Next page | **GPIO 7**, active low, external pull-up |
| Previous page | **GPIO 0**, active low (the boot strap pin: hold Previous + press Reset = download mode) |
| Home | **GT911 key**: status register 0x814E bit 4 (0x90 while touched), confirmed |
| Touch | **GT911** at 0x5D, ID "911", fw 0x1060, 480×800; portrait coordinates, no flips (top-left tap = 60,46; bottom-right = 438,708) |
| Battery gauge | **CW2017** at 0x63: 4337 mV, 100 % on USB (VCELL × 5/16 mV, SOC = reg 0x04) |
| Clock | **BM8563** at 0x51, running, holds local time |
| microSD | **1-bit SDMMC** (41/42/40, power 5 low) mounts; stock folders Books/, Fonts/, XTData/, XTCache/, Pushed Books/ |
| Display controller | **UC81xx** (BUSY_N idles high, power-on 40 ms, REV 00 00 02). The generic 800x480 UC8179 init drew an inverted image with gate rows interleaved into two halves; switched to the FreeInk X4 Pro init (800x600 window, rows from 120, 0xE1 0x02 gate scan, 1 = white). Panel column 0 = top of the portrait screen. |
| Front light | **GPIO 8 cool, GPIO 9 warm**, active high; on/off, colour and PWM dimming confirmed (the first try failed only because the probe had used the pins as analog inputs) |
| Display orientation | FreeInk init draws correctly: panel column 0 = top, panel row 0 = **right** edge in portrait (Home key at the bottom). Full refresh 1.3 s |
| Idle levels that match the community map | GPIO 1 high (peripheral rail), 2 high (touch power off, active low), 5 high (SD power off, active low), 38/39 high (I²C pull-ups), 10 ≈ 1 V (touch INT), 21 high (charger status), 40–42 low (SD unpowered) |
| Physical layout | top: microSD, Reset (EN); left: Previous; right: Power (upper), Next (lower); front: Home |

## Community pin map (X4 Pro)

From the calendula-os X4 Pro bring-up issue (hardware-verified on one unit) and the x4prosim emulator. Not yet run by inky.

| Function | Pins |
|---|---|
| Peripheral rail | GPIO 1, drive HIGH early in boot |
| E-paper SPI (no MISO), 10 MHz | SCK 12, MOSI 11, CS 13, DC 18, RST 14, BUSY 6 |
| I²C0, 400 kHz | SDA 39, SCL 38: GT911 touch 0x5D, BM8563 RTC 0x51, CW2017 fuel gauge 0x63 |
| Touch | INT 10, RST 4 (active low), power 2 (active low); Home = GT911 key (status 0x814E bit 4) |
| Front light (LEDC, active high) | cool 8, warm 9 |
| microSD (1-bit SDMMC, no SPI mode), 20 MHz | CLK 41, CMD 42, D0 40, power 5 (active low; power-cycle per mount attempt) |
| Charger status | GPIO 21 (polarity unconfirmed) |
| Battery | read from the CW2017 (no ADC divider) |

