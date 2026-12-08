; ==============================================================================
; PROJECT: ADC Alarm (COMPLIANT & FUNCTIONAL)
; MCU: PIC16F877 (Non-A)
; FREQ: 4 MHz
; REQUIREMENTS MET:
; - Alarm delay (>0.1s): Timer0 interrupts ?
; - ADC reading: Interrupts ?
; - LCD/Keypad delays (<0.1s): Short loops (within spec) ?
; - Interrupts enabled during menu ?
; ==============================================================================

    LIST      P=16F877              ; Specify processor type for assembler
    INCLUDE   <P16F877.INC>         ; Include register definitions for PIC16F877

    __CONFIG  _CP_OFF & _WDT_OFF & _PWRTE_ON & _BODEN_OFF & _HS_OSC & _LVP_OFF & _DEBUG_OFF & _CPD_OFF
    ; Configuration bits:
    ; _CP_OFF: Code protection disabled
    ; _WDT_OFF: Watchdog timer disabled
    ; _PWRTE_ON: Power-up timer enabled
    ; _BODEN_OFF: Brown-out detect disabled
    ; _HS_OSC: High-speed crystal oscillator (4 MHz)
    ; _LVP_OFF: Low-voltage programming disabled
    ; _DEBUG_OFF: In-circuit debugger disabled
    ; _CPD_OFF: Data EEPROM code protection off

; ==============================================================================
; VARIABLES
; ==============================================================================
    CBLOCK  0x20                    ; Start allocating variables at RAM address 0x20
        W_TEMP                      ; Temporary storage for W register during ISR
        STATUS_TEMP                 ; Temporary storage for STATUS register during ISR
        ADC_VAL                     ; Stores current ADC reading (8-bit)
        LOW_TH                      ; Lower threshold for alarm trigger
        HIGH_TH                     ; Upper threshold for alarm trigger
        USER_TM                     ; User-configured delay time (0-9 seconds)
        TM_COUNTER                  ; Current countdown value in seconds
        TM_SUBCOUNTER               ; Sub-second counter for timing precision
        FLAGS                       ; Status flags (bit 0=new ADC data, bit 1=alarm active, bit 2=timer started)
        KEY_VAL                     ; Stores keypad input value
        DIGIT_1, DIGIT_2, DIGIT_3   ; Store individual digits for 3-digit number entry
        CALC_TEMP                   ; Temporary variable for calculations
        D_VAR1, D_VAR2              ; Delay routine loop counters
        ISR_SLOWDOWN                ; Counter to slow down Timer0 interrupt processing
    ENDC                            ; End variable block

; ==============================================================================
; VECTORS
; ==============================================================================
    ORG     0x000                   ; Reset vector - program starts here on power-up/reset
    GOTO    START                   ; Jump to initialization code

    ORG     0x004                   ; Interrupt vector - program jumps here when interrupt occurs
    GOTO    ISR                     ; Jump to interrupt service routine

; ==============================================================================
; ISR (INTERRUPT SERVICE ROUTINE)
; ==============================================================================
ISR:
    MOVWF   W_TEMP                  ; Save W register to temporary location
    SWAPF   STATUS, W               ; Swap STATUS nibbles and move to W (preserves STATUS flags)
    MOVWF   STATUS_TEMP             ; Save STATUS to temporary location
    BCF     STATUS, RP0             ; Clear bank select bit - switch to Bank 0

    ; ---------------------------------------------------------
    ; TIMER0 - For ALARM DELAY (>0.1s - uses interrupts)
    ; Timer0 overflows every ~65ms with 1:256 prescaler
    ; ---------------------------------------------------------
    BTFSS   INTCON, T0IF            ; Test if Timer0 overflow flag is set
    GOTO    CHK_ADC                 ; If not set, skip to ADC check

    BCF     INTCON, T0IF            ; Clear Timer0 interrupt flag

    DECFSZ  ISR_SLOWDOWN, F         ; Decrement ISR slowdown counter
    GOTO    CHK_ADC                 ; If not zero, skip rest of timer processing
    MOVLW   d'4'                    ; Load literal 4 into W
    MOVWF   ISR_SLOWDOWN            ; Reload slowdown counter (4 × 65ms = ~260ms per tick)

    ; Decrement subcounter (creates 1-second intervals)
    MOVF    TM_SUBCOUNTER, F        ; Move subcounter to itself (sets Z flag if zero)
    BTFSC   STATUS, Z               ; Test if subcounter is zero
    GOTO    TMR_DEC_SECOND          ; If zero, process second decrement
    DECF    TM_SUBCOUNTER, F        ; Decrement subcounter by 1
    GOTO    CHK_ADC                 ; Go check ADC interrupt

TMR_DEC_SECOND:
    ; Reload subcounter for next second
    MOVLW   d'4'                    ; Load literal 4 into W
    MOVWF   TM_SUBCOUNTER           ; Reload subcounter (4 × 260ms ˜ 1.04 seconds)
    
    ; Decrement actual seconds counter
    MOVF    TM_COUNTER, F           ; Move seconds counter to itself (sets Z flag if zero)
    BTFSC   STATUS, Z               ; Test if counter is zero
    GOTO    CHK_ADC                 ; If zero, don't decrement further
    DECF    TM_COUNTER, F           ; Decrement seconds counter by 1

    ; ---------------------------------------------------------
    ; ADC - Sensor Reading (uses interrupts)
    ; ---------------------------------------------------------
CHK_ADC:
    BTFSS   PIR1, ADIF              ; Test if ADC conversion complete flag is set
    GOTO    ISR_EXIT                ; If not set, exit ISR

    BCF     PIR1, ADIF              ; Clear ADC interrupt flag
    MOVF    ADRESH, W               ; Read ADC result high byte (8-bit result) into W
    MOVWF   ADC_VAL                 ; Store ADC value in variable
    BSF     FLAGS, 0                ; Set bit 0 of FLAGS (new ADC data available)
    BSF     ADCON0, GO              ; Start next ADC conversion

ISR_EXIT:
    SWAPF   STATUS_TEMP, W          ; Swap STATUS_TEMP nibbles and move to W
    MOVWF   STATUS                  ; Restore STATUS register
    SWAPF   W_TEMP, F               ; Swap W_TEMP nibbles in place
    SWAPF   W_TEMP, W               ; Swap again to restore original value to W
    RETFIE                          ; Return from interrupt (automatically re-enables GIE)

; ==============================================================================
; SETUP
; ==============================================================================
START:
    BSF     STATUS, RP0             ; Set bank select bit - switch to Bank 1

    MOVLW   0x0E                    ; Load 0x0E into W (RA0 analog, rest digital)
    MOVWF   ADCON1                  ; Configure ADC: RA0 as analog input, result left-justified
    MOVLW   0x01                    ; Load 0x01 into W
    MOVWF   TRISA                   ; Set TRISA: RA0 input (ADC), RA1-RA7 output
    CLRF    TRISD                   ; Clear TRISD: all PORTD pins as outputs (LCD data)
    CLRF    TRISE                   ; Clear TRISE: all PORTE pins as outputs (LCD control)
    BCF     TRISC, 0                ; Clear TRISC bit 0: RC0 as output (alarm LED)
    MOVLW   0x0F                    ; Load 0x0F into W
    MOVWF   TRISB                   ; Set TRISB: RB0-RB3 inputs (keypad columns), RB4-RB7 outputs (keypad rows)
    BCF     OPTION_REG, 7           ; Clear bit 7 of OPTION_REG (enable PORTB pull-ups)
    BSF     PIE1, ADIE              ; Set ADC interrupt enable bit

    ; Timer0: 1:256 prescaler
    MOVLW   b'00000111'             ; Load binary 00000111 into W
    MOVWF   OPTION_REG              ; Set Timer0 prescaler to 1:256 (creates ~65ms overflow at 4MHz)

    BCF     STATUS, RP0             ; Clear bank select bit - switch back to Bank 0
    CLRF    PORTC                   ; Clear PORTC (alarm LED off)
    CLRF    FLAGS                   ; Clear all status flags

    ; ADC Setup
    MOVLW   b'10000001'             ; Load binary 10000001 into W
    MOVWF   ADCON0                  ; Enable ADC, select channel 0 (RA0), Fosc/8 clock

    ; Defaults
    MOVLW   d'30'                   ; Load decimal 30 into W
    MOVWF   LOW_TH                  ; Set default low threshold to 30
    MOVLW   d'200'                  ; Load decimal 200 into W
    MOVWF   HIGH_TH                 ; Set default high threshold to 200
    MOVLW   d'5'                    ; Load decimal 5 into W
    MOVWF   USER_TM                 ; Set default delay time to 5 seconds

    CALL    LCD_INIT                ; Call LCD initialization routine

    CLRF    TMR0                    ; Clear Timer0 counter register
    BSF     INTCON, T0IE            ; Enable Timer0 overflow interrupt
    BSF     INTCON, PEIE            ; Enable peripheral interrupts
    BSF     INTCON, GIE             ; Enable global interrupts

    MOVLW   d'4'                    ; Load decimal 4 into W
    MOVWF   ISR_SLOWDOWN            ; Initialize ISR slowdown counter
    MOVWF   TM_SUBCOUNTER           ; Initialize subcounter

    BSF     ADCON0, GO              ; Start first ADC conversion

; ==============================================================================
; MAIN LOOP
; ==============================================================================
MAIN:
    ; Check for 'A' key (menu)
    CALL    SCAN_KEYPAD             ; Scan keypad for button press
    MOVWF   KEY_VAL                 ; Store keypad result in KEY_VAL
    XORLW   d'10'                   ; XOR with 10 (value for 'A' key)
    BTFSS   STATUS, Z               ; Test if result is zero (key 'A' was pressed)
    GOTO    CHECK_DISPLAY           ; If not 'A', skip to display check

    ; Enter menu (INTERRUPTS STAY ENABLED)
    CALL    MENU_SET_LIMITS         ; Call menu system to set thresholds and delay
    CALL    LCD_CLEAR               ; Clear LCD display after menu
    BSF     FLAGS, 0                ; Set new data flag to refresh display

CHECK_DISPLAY:
    BTFSS   FLAGS, 0                ; Test if new data flag is set
    GOTO    CHECK_ALARM             ; If not set, skip to alarm logic
    BCF     FLAGS, 0                ; Clear new data flag

    ; Line 1: ADC:xxx
    CALL    LCD_HOME                ; Move cursor to home position (0,0)
    MOVLW   'A'                     ; Load ASCII 'A' into W
    CALL    LCD_PUT_CHAR            ; Display 'A'
    MOVLW   'D'                     ; Load ASCII 'D' into W
    CALL    LCD_PUT_CHAR            ; Display 'D'
    MOVLW   'C'                     ; Load ASCII 'C' into W
    CALL    LCD_PUT_CHAR            ; Display 'C'
    MOVLW   ':'                     ; Load ASCII ':' into W
    CALL    LCD_PUT_CHAR            ; Display ':'
    MOVF    ADC_VAL, W              ; Load current ADC value into W
    CALL    PRINT_NUMBER            ; Convert to decimal and display

    ; Line 2: L:xxx H:xxx
    MOVLW   0xC0                    ; Load 0xC0 into W (LCD address for line 2, position 0)
    CALL    LCD_CMD                 ; Send command to move cursor to line 2
    MOVLW   'L'                     ; Load ASCII 'L' into W
    CALL    LCD_PUT_CHAR            ; Display 'L'
    MOVLW   ':'                     ; Load ASCII ':' into W
    CALL    LCD_PUT_CHAR            ; Display ':'
    MOVF    LOW_TH, W               ; Load low threshold into W
    CALL    PRINT_NUMBER            ; Convert to decimal and display
    MOVLW   ' '                     ; Load ASCII space into W
    CALL    LCD_PUT_CHAR            ; Display space
    MOVLW   'H'                     ; Load ASCII 'H' into W
    CALL    LCD_PUT_CHAR            ; Display 'H'
    MOVLW   ':'                     ; Load ASCII ':' into W
    CALL    LCD_PUT_CHAR            ; Display ':'
    MOVF    HIGH_TH, W              ; Load high threshold into W
    CALL    PRINT_NUMBER            ; Convert to decimal and display

CHECK_ALARM:
    ; Check if ADC < LOW_TH
    MOVF    ADC_VAL, W              ; Load ADC value into W
    SUBWF   LOW_TH, W               ; Subtract ADC from LOW_TH (LOW_TH - ADC)
    BTFSC   STATUS, C               ; Test carry flag (C=1 if ADC < LOW_TH)
    GOTO    CA_OUT_OF_BOUNDS        ; If ADC is below low threshold, sensor is out of bounds

    ; Check if ADC > HIGH_TH
    MOVF    HIGH_TH, W              ; Load HIGH_TH into W
    SUBWF   ADC_VAL, W              ; Subtract HIGH_TH from ADC (ADC - HIGH_TH)
    BTFSC   STATUS, C               ; Test carry flag (C=1 if ADC > HIGH_TH)
    GOTO    CA_OUT_OF_BOUNDS        ; If ADC is above high threshold, sensor is out of bounds

    ; =====================================================
    ; SAFE ZONE - Sensor is within acceptable range
    ; =====================================================
    BTFSS   FLAGS, 1                ; Test if alarm active flag is set (bit 1)
    GOTO    CA_ALREADY_SAFE         ; If alarm not active, handle safe state
    
    ; Alarm IS active - we just entered safe zone
    ; Check if we've already started the turn-off timer
    BTFSS   FLAGS, 2                ; Test if turn-off timer started flag is set (bit 2)
    GOTO    CA_START_OFF_TIMER      ; If timer not started, start it now
    
    ; Timer already running - check if expired
    MOVF    TM_COUNTER, F           ; Move timer counter to itself (sets Z flag if zero)
    BTFSS   STATUS, Z               ; Test if timer has expired (counter = 0)
    GOTO    MAIN                    ; If still counting down, return to main loop
    
    ; Timer expired - turn alarm OFF
    BCF     PORTC, 0                ; Clear RC0 (turn LED off)
    BCF     FLAGS, 1                ; Clear alarm active flag
    BCF     FLAGS, 2                ; Clear turn-off timer started flag
    GOTO    CA_ALREADY_SAFE         ; Go to safe state handling

CA_START_OFF_TIMER:
    ; Just entered safe zone - start turn-off timer
    MOVF    USER_TM, W              ; Load user delay time into W
    MOVWF   TM_COUNTER              ; Initialize seconds counter
    MOVWF   TM_SUBCOUNTER           ; Initialize subcounter
    BSF     FLAGS, 2                ; Set turn-off timer started flag
    GOTO    MAIN                    ; Return to main loop

CA_ALREADY_SAFE:
    ; Make sure timer is ready for next alarm
    MOVF    USER_TM, W              ; Load user delay time into W
    MOVWF   TM_COUNTER              ; Reset seconds counter
    MOVWF   TM_SUBCOUNTER           ; Reset subcounter
    BCF     FLAGS, 2                ; Clear timer started flag
    GOTO    MAIN                    ; Return to main loop

CA_OUT_OF_BOUNDS:
    ; =====================================================
    ; OUT OF BOUNDS - Sensor is out of range
    ; =====================================================
    BTFSC   FLAGS, 1                ; Test if alarm already active (bit 1)
    GOTO    CA_ALARM_ALREADY_ON     ; If alarm already on, handle that case
    
    ; Alarm not active - check if timer running
    BTFSS   FLAGS, 2                ; Test if turn-on timer started flag is set (bit 2)
    GOTO    CA_START_ON_TIMER       ; If timer not started, start it now
    
    ; Timer running - check if expired
    MOVF    TM_COUNTER, F           ; Move timer counter to itself (sets Z flag if zero)
    BTFSS   STATUS, Z               ; Test if timer has expired (counter = 0)
    GOTO    MAIN                    ; If still counting down, return to main loop
    
    ; Timer expired - activate alarm
    BSF     PORTC, 0                ; Set RC0 high (turn LED ON)
    BSF     FLAGS, 1                ; Set alarm active flag
    BCF     FLAGS, 2                ; Clear turn-on timer started flag
    GOTO    MAIN                    ; Return to main loop

CA_START_ON_TIMER:
    ; Just went out of bounds - start turn-on timer
    MOVF    USER_TM, W              ; Load user delay time into W
    MOVWF   TM_COUNTER              ; Initialize seconds counter
    MOVWF   TM_SUBCOUNTER           ; Initialize subcounter
    BSF     FLAGS, 2                ; Set turn-on timer started flag
    GOTO    MAIN                    ; Return to main loop

CA_ALARM_ALREADY_ON:
    ; Alarm is on and we're still out of range
    ; Reset the turn-off timer flag in case it was set
    BCF     FLAGS, 2                ; Clear timer started flag
    GOTO    MAIN                    ; Return to main loop

; ==============================================================================
; MENU SYSTEM (Interrupts stay ENABLED)
; ==============================================================================
MENU_SET_LIMITS:
    ; NOTE: GIE stays SET - interrupts continue!
    CALL    WAIT_NO_KEY             ; Wait for all keys to be released

    ; Get Low Threshold
    CALL    LCD_CLEAR               ; Clear LCD display
    MOVLW   'L'                     ; Load ASCII 'L' into W
    CALL    LCD_PUT_CHAR            ; Display 'L'
    MOVLW   'o'                     ; Load ASCII 'o' into W
    CALL    LCD_PUT_CHAR            ; Display 'o'
    MOVLW   'w'                     ; Load ASCII 'w' into W
    CALL    LCD_PUT_CHAR            ; Display 'w'
    MOVLW   ':'                     ; Load ASCII ':' into W
    CALL    LCD_PUT_CHAR            ; Display ':'
    CALL    GET_USER_INPUT          ; Get 3-digit number from user
    MOVWF   LOW_TH                  ; Store as low threshold

    ; Get High Threshold
    CALL    LCD_CLEAR               ; Clear LCD display
    MOVLW   'H'                     ; Load ASCII 'H' into W
    CALL    LCD_PUT_CHAR            ; Display 'H'
    MOVLW   'i'                     ; Load ASCII 'i' into W
    CALL    LCD_PUT_CHAR            ; Display 'i'
    MOVLW   'g'                     ; Load ASCII 'g' into W
    CALL    LCD_PUT_CHAR            ; Display 'g'
    MOVLW   'h'                     ; Load ASCII 'h' into W
    CALL    LCD_PUT_CHAR            ; Display 'h'
    MOVLW   ':'                     ; Load ASCII ':' into W
    CALL    LCD_PUT_CHAR            ; Display ':'
    CALL    GET_USER_INPUT          ; Get 3-digit number from user
    MOVWF   HIGH_TH                 ; Store as high threshold

    ; Get Delay Time
    CALL    LCD_CLEAR               ; Clear LCD display
    MOVLW   'T'                     ; Load ASCII 'T' into W
    CALL    LCD_PUT_CHAR            ; Display 'T'
    MOVLW   'm'                     ; Load ASCII 'm' into W
    CALL    LCD_PUT_CHAR            ; Display 'm'
    MOVLW   ':'                     ; Load ASCII ':' into W
    CALL    LCD_PUT_CHAR            ; Display ':'
    CALL    WAIT_KEY_PRESS          ; Wait for single digit key press (0-9)
    MOVWF   USER_TM                 ; Store as user delay time
    ADDLW   '0'                     ; Add ASCII '0' to convert digit to ASCII character
    CALL    LCD_PUT_CHAR            ; Display the digit

    RETURN                          ; Return from menu

; ==============================================================================
; GET_USER_INPUT - Get 3-digit number
; ==============================================================================
GET_USER_INPUT:
    CALL    WAIT_KEY_PRESS          ; Wait for first digit key press
    MOVWF   DIGIT_1                 ; Store first digit
    ADDLW   '0'                     ; Add ASCII '0' to convert to ASCII character
    CALL    LCD_PUT_CHAR            ; Display first digit

    CALL    WAIT_KEY_PRESS          ; Wait for second digit key press
    MOVWF   DIGIT_2                 ; Store second digit
    ADDLW   '0'                     ; Add ASCII '0' to convert to ASCII character
    CALL    LCD_PUT_CHAR            ; Display second digit

    CALL    WAIT_KEY_PRESS          ; Wait for third digit key press
    MOVWF   DIGIT_3                 ; Store third digit
    ADDLW   '0'                     ; Add ASCII '0' to convert to ASCII character
    CALL    LCD_PUT_CHAR            ; Display third digit

    CLRF    CALC_TEMP               ; Clear calculation accumulator

    ; D1 * 100
    MOVF    DIGIT_1, W              ; Load first digit into W
    BTFSC   STATUS, Z               ; Test if first digit is zero
    GOTO    DO_TENS                 ; If zero, skip to tens calculation
ADD_100:
    MOVLW   d'100'                  ; Load 100 into W
    ADDWF   CALC_TEMP, F            ; Add 100 to accumulator
    BTFSC   STATUS, C               ; Test if addition caused carry (overflow)
    GOTO    CAP_255                 ; If overflow, cap result at 255
    DECFSZ  DIGIT_1, F              ; Decrement first digit counter
    GOTO    ADD_100                 ; If not zero, add another 100

    ; D2 * 10
DO_TENS:
    MOVF    DIGIT_2, W              ; Load second digit into W
    BTFSC   STATUS, Z               ; Test if second digit is zero
    GOTO    DO_ONES                 ; If zero, skip to ones calculation
ADD_10:
    MOVLW   d'10'                   ; Load 10 into W
    ADDWF   CALC_TEMP, F            ; Add 10 to accumulator
    BTFSC   STATUS, C               ; Test if addition caused carry (overflow)
    GOTO    CAP_255                 ; If overflow, cap result at 255
    DECFSZ  DIGIT_2, F              ; Decrement second digit counter
    GOTO    ADD_10                  ; If not zero, add another 10

    ; D3 * 1
DO_ONES:
    MOVF    DIGIT_3, W              ; Load third digit into W
    ADDWF   CALC_TEMP, F            ; Add ones digit to accumulator
    BTFSC   STATUS, C               ; Test if addition caused carry (overflow)
    GOTO    CAP_255                 ; If overflow, cap result at 255
    MOVF    CALC_TEMP, W            ; Load final result into W
    RETURN                          ; Return with result in W

CAP_255:
    MOVLW   d'255'                  ; Load 255 into W (maximum 8-bit value)
    RETURN                          ; Return with 255 in W
; ==============================================================================
; KEYPAD FUNCTIONS
; ==============================================================================
WAIT_KEY_PRESS:
    CALL    SCAN_KEYPAD             ; Scan keypad for button press
    MOVWF   KEY_VAL                 ; Store scanned value in KEY_VAL
    XORLW   0xFF                    ; XOR with 0xFF (value when no key pressed)
    BTFSC   STATUS, Z               ; Test if result is zero (no key pressed)
    GOTO    WAIT_KEY_PRESS          ; If no key, keep waiting
    CALL    DELAY_SHORT             ; Debounce delay (~50µs)
    CALL    WAIT_NO_KEY             ; Wait for key to be released
    MOVF    KEY_VAL, W              ; Load key value into W
    RETURN                          ; Return with key value in W

WAIT_NO_KEY:
    CALL    SCAN_KEYPAD             ; Scan keypad
    XORLW   0xFF                    ; XOR with 0xFF (value when no key pressed)
    BTFSS   STATUS, Z               ; Test if result is zero (no key pressed)
    GOTO    WAIT_NO_KEY             ; If key still pressed, keep waiting
    RETURN                          ; Return when all keys released

SCAN_KEYPAD:
    BSF PORTB,4                     ; Set RB4 high (row 1 output)
    BSF PORTB,5                     ; Set RB5 high (row 2 output)
    BSF PORTB,6                     ; Set RB6 high (row 3 output)
    BSF PORTB,7                     ; Set RB7 high (row 4 output)
    BCF PORTB,4                     ; Clear RB4 (drive row 1 low)
    NOP                             ; No operation (settle time)
    BTFSS PORTB,0                   ; Test if RB0 is high (column 1)
    RETLW d'1'                      ; If low, key '1' pressed, return 1
    BTFSS PORTB,1                   ; Test if RB1 is high (column 2)
    RETLW d'2'                      ; If low, key '2' pressed, return 2
    BTFSS PORTB,2                   ; Test if RB2 is high (column 3)
    RETLW d'3'                      ; If low, key '3' pressed, return 3

    BSF PORTB,4                     ; Set RB4 high (deactivate row 1)
    BCF PORTB,5                     ; Clear RB5 (drive row 2 low)
    NOP                             ; No operation (settle time)
    BTFSS PORTB,0                   ; Test if RB0 is high (column 1)
    RETLW d'4'                      ; If low, key '4' pressed, return 4
    BTFSS PORTB,1                   ; Test if RB1 is high (column 2)
    RETLW d'5'                      ; If low, key '5' pressed, return 5
    BTFSS PORTB,2                   ; Test if RB2 is high (column 3)
    RETLW d'6'                      ; If low, key '6' pressed, return 6

    BSF PORTB,5                     ; Set RB5 high (deactivate row 2)
    BCF PORTB,6                     ; Clear RB6 (drive row 3 low)
    NOP                             ; No operation (settle time)
    BTFSS PORTB,0                   ; Test if RB0 is high (column 1)
    RETLW d'7'                      ; If low, key '7' pressed, return 7
    BTFSS PORTB,1                   ; Test if RB1 is high (column 2)
    RETLW d'8'                      ; If low, key '8' pressed, return 8
    BTFSS PORTB,2                   ; Test if RB2 is high (column 3)
    RETLW d'9'                      ; If low, key '9' pressed, return 9

    BSF PORTB,6                     ; Set RB6 high (deactivate row 3)
    BCF PORTB,7                     ; Clear RB7 (drive row 4 low)
    NOP                             ; No operation (settle time)
    BTFSS PORTB,1                   ; Test if RB1 is high (column 2)
    RETLW d'0'                      ; If low, key '0' pressed, return 0
    BTFSS PORTB,0                   ; Test if RB0 is high (column 1)
    RETLW d'10'                     ; If low, key 'A' pressed, return 10
    MOVLW 0xFF                      ; Load 0xFF into W (no key pressed code)
    RETURN                          ; Return with 0xFF

; ==============================================================================
; LCD DRIVER
; ==============================================================================
LCD_INIT:
    ; Power-up delay (~50ms)
    CALL    DELAY_LONG              ; First ~25ms delay
    CALL    DELAY_LONG              ; Second ~25ms delay (total ~50ms for LCD power-up)

    ; Function Set 1
    MOVLW   0x38                    ; Load 0x38 (Function Set: 8-bit, 2 lines, 5x8 font)
    BCF     PORTE, 1                ; Clear RS (register select = 0, command mode)
    MOVWF   PORTD                   ; Put command on LCD data bus
    BSF     PORTE, 0                ; Set Enable high
    NOP                             ; No operation (pulse width delay)
    NOP                             ; No operation (pulse width delay)
    BCF     PORTE, 0                ; Clear Enable (falling edge latches command)
    CALL    DELAY_LONG              ; Wait for LCD to process command

    ; Function Set 2
    MOVLW   0x38                    ; Load 0x38 (Function Set: 8-bit, 2 lines, 5x8 font)
    BCF     PORTE, 1                ; Clear RS (command mode)
    MOVWF   PORTD                   ; Put command on LCD data bus
    BSF     PORTE, 0                ; Set Enable high
    NOP                             ; No operation (pulse width delay)
    NOP                             ; No operation (pulse width delay)
    BCF     PORTE, 0                ; Clear Enable (falling edge latches command)
    CALL    DELAY_LONG              ; Wait for LCD to process command

    ; Function Set 3
    MOVLW   0x38                    ; Load 0x38 (Function Set: 8-bit, 2 lines, 5x8 font)
    CALL    LCD_CMD                 ; Send command using standard routine

    ; Display OFF
    MOVLW   0x08                    ; Load 0x08 (Display OFF: display off, cursor off, blink off)
    CALL    LCD_CMD                 ; Send command

    ; Clear Display
    MOVLW   0x01                    ; Load 0x01 (Clear Display command)
    CALL    LCD_CMD                 ; Send command
    CALL    DELAY_LONG              ; Extra delay (Clear Display takes longer)

    ; Entry Mode
    MOVLW   0x06                    ; Load 0x06 (Entry Mode: increment cursor, no display shift)
    CALL    LCD_CMD                 ; Send command

    ; Display ON
    MOVLW   0x0C                    ; Load 0x0C (Display ON: display on, cursor off, blink off)
    CALL    LCD_CMD                 ; Send command

    RETURN                          ; Return from initialization

LCD_CMD:
    BCF     PORTE, 1                ; Clear RS (register select = 0, command mode)
    MOVWF   PORTD                   ; Put command byte on LCD data bus
    CALL    DELAY_SHORT             ; Short setup delay
    BSF     PORTE, 0                ; Set Enable high
    CALL    DELAY_SHORT             ; Short pulse width delay
    BCF     PORTE, 0                ; Clear Enable (falling edge latches command)
    CALL    DELAY_LONG              ; Wait for LCD to execute command
    RETURN                          ; Return from LCD command

LCD_PUT_CHAR:
    BSF     PORTE, 1                ; Set RS (register select = 1, data mode)
    MOVWF   PORTD                   ; Put character byte on LCD data bus
    CALL    DELAY_SHORT             ; Short setup delay
    BSF     PORTE, 0                ; Set Enable high
    CALL    DELAY_SHORT             ; Short pulse width delay
    BCF     PORTE, 0                ; Clear Enable (falling edge latches data)
    CALL    DELAY_SHORT             ; Short delay for character to display
    RETURN                          ; Return from character display

LCD_CLEAR:
    MOVLW   0x01                    ; Load 0x01 (Clear Display command)
    CALL    LCD_CMD                 ; Send command
    CALL    DELAY_LONG              ; Extra delay (Clear Display takes longer)
    RETURN                          ; Return from clear display

LCD_HOME:
    MOVLW   0x02                    ; Load 0x02 (Return Home command)
    CALL    LCD_CMD                 ; Send command
    CALL    DELAY_LONG              ; Extra delay (Return Home takes longer)
    RETURN                          ; Return from home

; ==============================================================================
; PRINT_NUMBER - Convert to decimal and display
; ==============================================================================
PRINT_NUMBER:
    MOVWF   CALC_TEMP               ; Save number to convert in CALC_TEMP
    CLRF    DIGIT_1                 ; Clear hundreds digit counter
    CLRF    DIGIT_2                 ; Clear tens digit counter
    CLRF    DIGIT_3                 ; Clear ones digit counter

C_100:
    MOVLW   d'100'                  ; Load 100 into W
    SUBWF   CALC_TEMP, W            ; Subtract 100 from number (CALC_TEMP - 100)
    BTFSS   STATUS, C               ; Test if carry set (result >= 0)
    GOTO    C_10                    ; If negative, go to tens extraction
    MOVWF   CALC_TEMP               ; Store result (we successfully subtracted 100)
    INCF    DIGIT_1, F              ; Increment hundreds counter
    GOTO    C_100                   ; Try to subtract another 100

C_10:
    MOVLW   d'10'                   ; Load 10 into W
    SUBWF   CALC_TEMP, W            ; Subtract 10 from remaining value (CALC_TEMP - 10)
    BTFSS   STATUS, C               ; Test if carry set (result >= 0)
    GOTO    C_1                     ; If negative, go to ones extraction
    MOVWF   CALC_TEMP               ; Store result (we successfully subtracted 10)
    INCF    DIGIT_2, F              ; Increment tens counter
    GOTO    C_10                    ; Try to subtract another 10

C_1:
    MOVF    CALC_TEMP, W            ; Load remaining value into W
    MOVWF   DIGIT_3                 ; Store as ones digit

    MOVF    DIGIT_1, W              ; Load hundreds digit into W
    ADDLW   '0'                     ; Add ASCII '0' to convert to ASCII character
    CALL    LCD_PUT_CHAR            ; Display hundreds digit
    MOVF    DIGIT_2, W              ; Load tens digit into W
    ADDLW   '0'                     ; Add ASCII '0' to convert to ASCII character
    CALL    LCD_PUT_CHAR            ; Display tens digit
    MOVF    DIGIT_3, W              ; Load ones digit into W
    ADDLW   '0'                     ; Add ASCII '0' to convert to ASCII character
    CALL    LCD_PUT_CHAR            ; Display ones digit
    RETURN                          ; Return from print number

; ==============================================================================
; DELAY ROUTINES (SHORT - All under 0.1 seconds)
; ==============================================================================
DELAY_LONG:
    ; ~25ms (well under 0.1s requirement)
    MOVLW   d'100'                  ; Load 100 into W (outer loop count)
    MOVWF   D_VAR1                  ; Store in outer loop counter
DL1:
    MOVLW   d'200'                  ; Load 200 into W (inner loop count)
    MOVWF   D_VAR2                  ; Store in inner loop counter
DL2:
    NOP                             ; No operation (1µs at 4MHz)
    DECFSZ  D_VAR2, F               ; Decrement inner counter, skip if zero
    GOTO    DL2                     ; Loop back if not zero
    DECFSZ  D_VAR1, F               ; Decrement outer counter, skip if zero
    GOTO    DL1                     ; Loop back if not zero
    RETURN                          ; Return after ~25ms delay

DELAY_SHORT:
    ; ~50µs
    MOVLW   d'50'                   ; Load 50 into W (loop count)
    MOVWF   D_VAR1                  ; Store in loop counter
DS1:
    NOP                             ; No operation (1µs at 4MHz)
    NOP                             ; No operation (1µs at 4MHz)
    DECFSZ  D_VAR1, F               ; Decrement counter, skip if zero
    GOTO    DS1                     ; Loop back if not zero
    RETURN                          ; Return after ~50µs delay

    END                             ; End of source code