#pragma once
// ============================================================================
//  X4 Pro pin map.
//  [probe]  = confirmed on our unit by the inky probe (docs/BRINGUP.md)
//  [comm]   = from community bring-up notes (calendula-os X4 Pro issue, x4prosim emulator),
//             consistent with our probe's idle levels but not yet exercised by inky.
// ============================================================================
// Set to 1 only after the bring-up wizard's hardware check passes. Until then the firmware never enters
// deep sleep, so a wrong wake pin can't leave the device asleep with no way to wake it.
#define BOARD_VERIFIED 1     // wizard hardware check passed 2026-12-13

// Peripheral power. GPIO1 must be driven HIGH early in boot, before touching any peripheral. [comm]
#define PWR_RAIL      1

// E-paper, 800x480, SPI, no MISO. [comm] The controller differs by production batch: SSD1677 on early units,
// UC8179/UC8279 on later ones (ours: UC81xx, BUSY_N idles high). hal_esp32.cpp detects which at boot.
#define EPD_SCK      12
#define EPD_MOSI     11
#define EPD_CS       13
#define EPD_DC       18
#define EPD_RST      14
#define EPD_BUSY      6
#define EPD_SPI_HZ   10000000
#define EPD_ROW0_LEFT 0      // panel row 0 is the RIGHT edge in portrait, column 0 the top (confirmed by the probe test pattern)

// Touch: GT911 on I2C0, shared with the RTC and fuel gauge. [probe: confirmed]
#define I2C_SDA      39
#define I2C_SCL      38
#define TP_INT       10      // idles low, pulses high per report
#define TP_RST        4      // active low
#define TP_PWR        2      // active low: LOW = touch controller powered
#define TP_ADDR    0x5D
// The capacitive Home key is reported by the GT911 (status register 0x814E, bit 4), not a GPIO. [probe: confirmed]

// Buttons: separate GPIOs, active low, external pull-ups. [probe]
#define BTN_POWER     3      // right side, upper (deep-sleep wake pin)
#define BTN_NEXT      7      // right side, lower
#define BTN_PREV      0      // left side. GPIO0 is the boot strap: hold Previous + press Reset = download mode
#define BTN_ACTIVE_LOW 1

// Front light: two LED strings, LEDC PWM, active high. [probe: on/off, warm/cool and dimming confirmed]
#define FL_COOL_PIN   8
#define FL_WARM_PIN   9
#define FL_PWM_HZ  19000
#define FL_PWM_BITS  10      // 12 bits at 19 kHz is rejected by the LEDC driver on this chip (seen in the boot log); 10 works (probe)

// Battery: CW2017 fuel gauge (no battery ADC pin). RTC: BM8563. Both on the touch I2C bus. [probe: confirmed]
#define GAUGE_ADDR 0x63
#define RTC_ADDR   0x51
#define CHG_STAT     21      // charger status; polarity unconfirmed

// microSD: native SDMMC, 1-bit (the slot does not work in SPI mode). Power is active low. [probe: confirmed]
#define SD_PWR        5
#define SD_CLK       41
#define SD_CMD       42
#define SD_D0        40
#define SD_KHZ    20000
