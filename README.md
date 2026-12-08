# ADC Alarm (PIC16F877)

A sensor alarm written in assembly for the **PIC16F877** microcontroller running at **4 MHz**. It reads an analog sensor through the ADC, shows the reading on a 16x2 LCD, and turns on an alarm LED when the value stays outside a safe range for longer than a configurable delay. The safe range and the delay are set from a keypad.

## Features

- **Interrupt-driven ADC.** Conversions run continuously and the ADC interrupt stores each new 8-bit result.
- **Interrupt-driven alarm delay.** Timer0 (1:256 prescaler) counts the delay in seconds, so the main loop is never blocked while waiting.
- **Delayed alarm in both directions.** The alarm turns on only if the reading stays out of range for the full delay, and turns off only if it stays in range for the full delay. Short spikes are ignored.
- **Live LCD display** of the current reading and the active thresholds.
- **Keypad setup menu** for the low threshold, the high threshold and the delay time. Interrupts stay enabled while the menu is open.

## How it works

1. On power-up the defaults are loaded: low threshold **30**, high threshold **200**, delay **5 seconds**.
2. The ADC reads the sensor on RA0 and the interrupt routine stores the result and starts the next conversion.
3. The main loop refreshes the LCD whenever new data arrives:

   ```
   ADC:123
   L:030 H:200
   ```

4. If the reading is outside the range (a reading equal to a threshold counts as outside), a countdown starts. When it reaches zero while the reading is still out of range, the LED on RC0 turns on.
5. When the reading comes back into range, the same countdown runs again before the LED turns off.

### Setting the thresholds

Press **A** on the keypad at any time to open the menu, then enter:

| Prompt  | Input                                | Meaning                       |
| ------- | ------------------------------------ | ----------------------------- |
| `Low:`  | 3 digits, e.g. `050`                 | Lower threshold (0-255)       |
| `High:` | 3 digits, e.g. `200`                 | Upper threshold (0-255)       |
| `Tm:`   | 1 digit, `0`-`9`                     | Alarm delay in seconds        |

Always enter all three digits for a threshold (use leading zeros). Values above 255 are capped at 255.

## Hardware

| Part                    | Pin(s)                                            |
| ----------------------- | ------------------------------------------------- |
| Analog sensor           | RA0 (AN0), 0-5 V mapped to 0-255                  |
| Alarm LED               | RC0                                               |
| LCD data bus (8-bit)    | PORTD (RD0-RD7)                                   |
| LCD Enable              | RE0                                               |
| LCD Register Select     | RE1                                               |
| Keypad rows (outputs)   | RB4-RB7                                           |
| Keypad columns (inputs) | RB0-RB3, with the internal PORTB pull-ups enabled |

The LCD is a standard HD44780-compatible 16x2 display in 8-bit mode. The code only drives Enable and Register Select, so the R/W pin should be tied to ground.

### Keypad layout

The keypad is scanned as a matrix. The keys used are:

```
 1  2  3
 4  5  6
 7  8  9
 A  0
```

`A` opens the menu and `0`-`9` enter digits.

### Clock and configuration

- 4 MHz crystal, HS oscillator
- Watchdog timer off, power-up timer on, brown-out detect off
- Low-voltage programming off, code protection off

## Building and flashing

The project was built with **MPLAB** using the **MPASM** assembler (`P16F877.INC`).

1. Open `finalproject.mcp` in MPLAB, or assemble `finalproject.asm` directly with MPASM.
2. Program the resulting `finalproject.HEX` onto a PIC16F877.

A prebuilt `finalproject.HEX` is included in the repository so it can be flashed without building.

## Notes on real hardware vs. simulation

Some delays in the code (in the LCD driver, the keypad scan and the alarm timing) were tuned by trial and error on the real board, because the timing on the physical hardware did not match the simulator. If you change the clock speed or use a different LCD or keypad, expect to retune them.

## Notes

- While the setup menu is open, the alarm LED holds its current state. The ADC and timer interrupts keep running, so readings and any running countdown carry on, and the alarm updates as soon as the menu is closed.
- The menu does not check that the low threshold is below the high threshold.

## Project files

| File                | Purpose                      |
| ------------------- | ---------------------------- |
| `finalproject.asm`  | Source code                  |
| `finalproject.HEX`  | Prebuilt program for flashing |
| `finalproject.mcp`  | MPLAB project file           |

## Author

Add your name here.

## License

Add a license here (MIT is a common choice for student projects).
