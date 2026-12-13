# X4 Pro bring-up checklist

All of `firmware/src/hal/esp32/board.h` is placeholders. Do these in order:

1. **Back up the stock firmware.** Read the flash with `esptool.py read_flash 0 ALL stock.bin`, and also note the official web-flasher restore path. Run `esptool.py flash_id` to get the flash size (platformio.ini assumes 16 MB).
2. **Identify the parts.** Photograph the PCB and note the panel FPC marking (expected: SSD1677-class, 800×480), the touch IC (GT911? FT6336?), the front-light driver, and the SD wiring (SPI or SDMMC). Check whether CrossPoint has an X4 Pro board file by now and copy pins from it.
3. **Display.** Fill in the EPD_* pins and check that the Full refresh shows the launcher. If the image is rotated or mirrored, fix `rotate()` in `hal_esp32.cpp`.
4. **Fast waveform (the experiment).** `Refresh::Fast` currently writes a high fake temperature (`0x1A`) so the panel's OTP picks its shortest waveform, then runs a differential update (`0x22 0xDC`). Run Lab → Refresh timing and Lab → Gray/ghosting. If ghosting is bad, try a custom LUT (`0x32`) for a DU/A2-style 1-bit waveform. This decides the scrolling feel.
5. **Touch.** Run Lab → Touch sampling, then fix the coordinate mapping in `touchPoll()` (swap/flip). Check the sample rate; the feed needs about 60 Hz or more for smooth drags.
6. **Buttons.** Log `analogReadMilliVolts(BTN_LADDER_PIN)` for each button and fill in `LADDER_MV`, or switch to direct GPIOs.
7. **Front light.** Confirm the warm and cool pins, then check how low `light=1` goes. The cubic curve gives about 1/16384 duty at 1%.
8. **Battery** divider ratio, and **deep sleep** wake on the power button.
9. If ghosting is too strong while scrolling, fall back to snap scrolling: the feed's button paging already works that way.

## Findings so far (probe report, 2026-12-13)

| Item | Result |
|---|---|
| Chip | ESP32-S3 rev 0.2 (QFN56), 8 MB octal PSRAM, 16 MB flash (JEDEC 0x18400b), MAC ec:d6:1b:c3:66:f8 |
| Stock backup | 16 MB, MD5 70658d75ac9c319e23aaa907b1ee9501 |
| Power button | **GPIO 3**, active low, external pull-up |
| Next page | **GPIO 7**, active low, external pull-up |
| Previous page, Home | not seen yet (probe bug: digital-only pins were not configured as inputs; fixed) |
| Pins idling high (3.1 V) | GPIO 1, 2, 5, 6 (pull-ups: I²C / SPI CS / interrupt candidates), 12 (3.05 V), 11 (2.8 V) |
| Mid-level analog | GPIO 10 ≈ 1.00 V, 15 ≈ 1.19 V, 16 ≈ 0.84 V, 18 ≈ 1.02 V (battery divider candidates) |
| Physical layout | top: microSD, Reset (EN); left: Previous; right: Power (upper), Next (lower); front: Home |
