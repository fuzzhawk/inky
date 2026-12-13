#pragma once
// ============================================================================
//  X4 Pro pin map. ALL VALUES BELOW ARE UNVERIFIED PLACEHOLDERS.
//  Confirm on bring-up (see docs/BRINGUP.md): photograph the PCB, check the
//  CrossPoint X4 Pro board definition if/when upstream lands it, and probe.
// ============================================================================
// Set to 1 only after bring-up confirms the power-button pin. Until then the firmware never enters deep sleep,
// so a wrong wake pin can't leave the device asleep with no way to wake it.
#define BOARD_VERIFIED 0

// E-paper (assumed SSD1677-class controller, 800x480 panel, SPI)
#define EPD_SCK    12
#define EPD_MOSI   11
#define EPD_CS     10
#define EPD_DC      9
#define EPD_RST    46
#define EPD_BUSY    3
#define EPD_SPI_HZ  20000000
// Touch (assumed GT911-compatible, I2C)
#define TP_SDA      8
#define TP_SCL     18
#define TP_INT     17
#define TP_RST     16
#define TP_ADDR  0x5D
// Buttons: either direct GPIOs (active low) or a resistor ladder on an ADC pin (X4 style). -1 = unused
#define BTN_POWER   0
#define BTN_LADDER_PIN 1     // ADC pin for the side-button ladder, -1 if direct GPIOs
#define BTN_UP_PIN   -1
#define BTN_DOWN_PIN -1
// ladder thresholds in mV (measure each button and fill in): up, down, left, right, ok, back
static const int LADDER_MV[6] = {300, 800, 1300, 1800, 2300, 2800};
#define LADDER_TOL 180
// Front light: two LED strings on PWM
#define FL_WARM_PIN 38
#define FL_COOL_PIN 39
#define FL_PWM_BITS 14       // high resolution so we can go below the stock minimum
// Battery voltage divider
#define BAT_ADC_PIN  2
#define BAT_DIVIDER  2.0f
// microSD (SPI). Set SD_USE_MMC 1 if the board wires SDMMC instead
#define SD_USE_MMC   0
#define SD_SCK      36
#define SD_MOSI     35
#define SD_MISO     37
#define SD_CS       34
