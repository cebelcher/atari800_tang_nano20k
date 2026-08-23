// usb_to_atari800.sv — USB HID keycode → Atari 800 keyboard matrix
//
// Replicates the matrix interface of ps2_to_atari800.vhdl using USB HID
// keycodes (key1-key4 = up to 4 simultaneously pressed keys, 0 = empty slot).
//
// Matrix protocol (same as original VHDL):
//   keyboard_response[0] = 0  when atari_keyboard[~keyboard_scan] is set
//   keyboard_response[1] = 0  when:
//     scan[5:4]==00 and break is pressed
//     scan[5:4]==10 and "shift line" is asserted (see below)
//     scan[5:4]==11 and control is pressed
//   Default response = 2'b11 (no key)
//
// ── Glyph-matching design ──────────────────────────────────────────────────
// The Atari's own keyboard legend does NOT match a PC/USB keyboard: the
// number-row shift symbols differ (e.g. Atari Shift+8 = '@', not '*'), and
// several PC symbols (+ * - = < >) are dedicated UNSHIFTED keys on the Atari
// rather than shifted digits/punctuation. Because the target ROM decodes
// (matrix bit, shift-line) into ATASCII using its OWN fixed table, matching
// a PC keycap sometimes means sending a DIFFERENT matrix bit than the
// same-looking USB key, and/or forcing the shift line to a value that
// disagrees with whether the user is physically holding Shift.
//
// This mapping was built from Ian Chadwick's "Mapping the Atari" keyboard
// code table, and every entry has been independently cross-checked against
// the exact ICODE-in-KEYCODE-order DATA statements from Compute!'s "Reading
// the Keyboard Codes" (Program 1) - a non-OCR'd primary source - converted
// to ATASCII via its documented subroutine. Every override below matches.
//
// Known gaps (no Atari equivalent exists - left unmapped):
//   { }   - neither exists in ATASCII. The nearest candidate isn't even a
//           character: the '<' key's shifted slot produces the Shift-Clear
//           (clear screen) function code, not a '}' glyph, and the '>' key's
//           shifted slot is an explicitly unassigned KEYCODE combination.
//   ~     - no tilde in ATASCII; Grave/Tilde stays BREAK-only as before

module usb_to_atari800 (
    input  wire        clk,
    input  wire        reset_n,

    // From usb_hid_host
    input  wire [7:0]  key_modifiers,  // {RGui,RAlt,RShft,RCtrl,LGui,LAlt,LShft,LCtrl}
    input  wire [7:0]  key1,
    input  wire [7:0]  key2,
    input  wire [7:0]  key3,
    input  wire [7:0]  key4,

    // Atari keyboard matrix
    input  wire [5:0]  keyboard_scan,
    output wire [1:0]  keyboard_response,

    // Atari console keys
    output wire        consol_start,
    output wire        consol_select,
    output wire        consol_option
);

// ── HID keycode → Atari matrix bit (0-63; 7'h7f = unmapped) ─────────────────
// Atari matrix bit = index into atari_keyboard[63:0]
// (core scans with NOT(keyboard_scan), so bit 63 = scan 0, bit 0 = scan 63)
function automatic [6:0] hid2atari;
    input [7:0] hid;
    case (hid)
        // Letters A-Z (USB 0x04-0x1D)
        8'h04: hid2atari = 7'd63;  // A
        8'h05: hid2atari = 7'd21;  // B
        8'h06: hid2atari = 7'd18;  // C
        8'h07: hid2atari = 7'd58;  // D
        8'h08: hid2atari = 7'd42;  // E
        8'h09: hid2atari = 7'd56;  // F
        8'h0A: hid2atari = 7'd61;  // G
        8'h0B: hid2atari = 7'd57;  // H
        8'h0C: hid2atari = 7'd13;  // I
        8'h0D: hid2atari = 7'd1;   // J
        8'h0E: hid2atari = 7'd5;   // K
        8'h0F: hid2atari = 7'd0;   // L
        8'h10: hid2atari = 7'd37;  // M
        8'h11: hid2atari = 7'd35;  // N
        8'h12: hid2atari = 7'd8;   // O
        8'h13: hid2atari = 7'd10;  // P
        8'h14: hid2atari = 7'd47;  // Q
        8'h15: hid2atari = 7'd40;  // R
        8'h16: hid2atari = 7'd62;  // S
        8'h17: hid2atari = 7'd45;  // T
        8'h18: hid2atari = 7'd11;  // U
        8'h19: hid2atari = 7'd16;  // V
        8'h1A: hid2atari = 7'd46;  // W
        8'h1B: hid2atari = 7'd22;  // X
        8'h1C: hid2atari = 7'd43;  // Y
        8'h1D: hid2atari = 7'd23;  // Z
        // Digits 1-9, 0
        8'h1E: hid2atari = 7'd31;  // 1
        8'h1F: hid2atari = 7'd30;  // 2
        8'h20: hid2atari = 7'd26;  // 3
        8'h21: hid2atari = 7'd24;  // 4
        8'h22: hid2atari = 7'd29;  // 5
        8'h23: hid2atari = 7'd27;  // 6
        8'h24: hid2atari = 7'd51;  // 7
        8'h25: hid2atari = 7'd53;  // 8
        8'h26: hid2atari = 7'd48;  // 9
        8'h27: hid2atari = 7'd50;  // 0
        // Control keys
        8'h28: hid2atari = 7'd12;  // Enter
        8'h29: hid2atari = 7'd28;  // Escape
        8'h2A: hid2atari = 7'd52;  // Backspace (Delete on Atari)
        8'h2B: hid2atari = 7'd44;  // Tab
        8'h2C: hid2atari = 7'd33;  // Space
        // Punctuation. Bit assignments below are each key's real Atari
        // matrix position (verified against the KEYCODE table) - these are
        // the UNSHIFTED/base-glyph targets. Shifted-glyph targets, and any
        // key whose PC glyph needs a different Atari key entirely, are
        // handled in hid_override() below, not here.
        8'h2D: hid2atari = 7'd14;  // - (minus)  [was wrongly 54 = the '<' key]
        8'h2E: hid2atari = 7'd15;  // = (equals) [was wrongly 55 = the '>' key]
        // 8'h2F ([) and 8'h30 (]) have no simple base mapping - see hid_override
        // 8'h31 (\) has no simple base mapping - both cases need hid_override
        // 8'h32 (ISO Non-US key) - not present on a US keyboard, unmapped
        8'h33: hid2atari = 7'd2;   // ; (semicolon)
        // 8'h34 (') has no simple base mapping - both cases need hid_override
        8'h36: hid2atari = 7'd32;  // , (comma)
        8'h37: hid2atari = 7'd34;  // . (period)
        8'h38: hid2atari = 7'd38;  // / (slash)
        // Caps Lock
        8'h39: hid2atari = 7'd60;  // Caps Lock
        // F1-F4 → Atari function keys
        8'h3A: hid2atari = 7'd3;   // F1
        8'h3B: hid2atari = 7'd4;   // F2
        8'h3C: hid2atari = 7'd19;  // F3
        8'h3D: hid2atari = 7'd20;  // F4
        8'h3E: hid2atari = 7'd17;  // F5 → Help
        // Insert
        8'h49: hid2atari = 7'd17;  // Insert → Help (same as F5 on Atari)
        // Arrow keys → Atari cursor keys
        8'h4F: hid2atari = 7'd7;   // Right Arrow
        8'h50: hid2atari = 7'd6;   // Left Arrow
        8'h51: hid2atari = 7'd15;  // Down Arrow
        8'h52: hid2atari = 7'd14;  // Up Arrow
        default: hid2atari = 7'h7F; // unmapped
    endcase
endfunction

// ── Shift-line override table ────────────────────────────────────────────────
// For the handful of keys where matching the PC glyph requires a DIFFERENT
// Atari matrix bit and/or a FORCED shift-line value (regardless of whether
// the user is physically holding Shift), this table gives {active, bit,
// shift_value}. Every other key (letters, most punctuation, 1/3/4/5/9/0)
// needs no override: its base bit stays the same whether shifted or not,
// and the Atari's own shift-line behavior already matches the PC glyph.
function automatic [7:0] hid_override;
    input [7:0] hid;
    input       shift;
    reg   [7:0] r; // {active, bit[5:0], shift_value}
    begin
        r = 8'b0; // inactive by default
        case (hid)
            8'h1F: if (shift) r = {1'b1, 6'd53, 1'b1}; // Shift+2 -> '@' (bit53='8' key, shifted)
            8'h23: if (shift) r = {1'b1, 6'd7,  1'b1}; // Shift+6 -> '^' (bit7 ='*' key, shifted)
            8'h24: if (shift) r = {1'b1, 6'd27, 1'b1}; // Shift+7 -> '&' (bit27='6' key, shifted)
            8'h25: if (shift) r = {1'b1, 6'd7,  1'b0}; // Shift+8 -> '*' (bit7 ='*' key, UNshifted)
            8'h2E: if (shift) r = {1'b1, 6'd6,  1'b0}; // Shift+= -> '+' (bit6 ='+' key, UNshifted)
            8'h2F: if (!shift) r = {1'b1, 6'd32, 1'b1}; // '['      -> bit32 (',' key), shifted
            8'h30: if (!shift) r = {1'b1, 6'd34, 1'b1}; // ']'      -> bit34 ('.' key), shifted
            8'h31: r = shift ? {1'b1, 6'd15, 1'b1}      // Shift+\ -> '|' (bit15='=' key, shifted)
                             : {1'b1, 6'd6,  1'b1};     // '\'      -> bit6 ('+' key), shifted
            8'h34: r = shift ? {1'b1, 6'd30, 1'b1}      // Shift+' -> '"' (bit30='2' key, shifted)
                             : {1'b1, 6'd51, 1'b1};     // '''      -> bit51 ('7' key), shifted
            8'h36: if (shift) r = {1'b1, 6'd54, 1'b0}; // Shift+, -> '<' (bit54='<' key, UNshifted)
            8'h37: if (shift) r = {1'b1, 6'd55, 1'b0}; // Shift+. -> '>' (bit55='>' key, UNshifted)
            default: r = 8'b0;
        endcase
        hid_override = r;
    end
endfunction

// ── Modifiers ─────────────────────────────────────────────────────────────
wire shift_pressed   = key_modifiers[1] | key_modifiers[5]; // LShift | RShift

// ── Resolve each key slot: {unmapped, bit[5:0]} for the matrix, plus the
// shift-line value THIS key needs asserted (only meaningful while pressed).
function automatic [7:0] resolve; // {unmapped, bit[5:0], shift_needed}
    input [7:0] hid;
    input       shift;
    reg   [6:0] base;
    reg   [7:0] ovr;
    begin
        base = hid2atari(hid);
        ovr  = hid_override(hid, shift);
        if (ovr[7])
            resolve = {1'b0, ovr[6:1], ovr[0]};       // override: {unmapped=0, bit, shift_needed}
        else
            resolve = {base[6], base[5:0], shift};    // natural passthrough of physical shift
    end
endfunction

wire [7:0] r1 = resolve(key1, shift_pressed);
wire [7:0] r2 = resolve(key2, shift_pressed);
wire [7:0] r3 = resolve(key3, shift_pressed);
wire [7:0] r4 = resolve(key4, shift_pressed);

wire [6:0] p1 = r1[7:1];
wire [6:0] p2 = r2[7:1];
wire [6:0] p3 = r3[7:1];
wire [6:0] p4 = r4[7:1];

// OR in each valid key as a one-hot bit in the 64-bit keyboard state
wire [63:0] atari_keyboard =
    ((p1[6] == 0) ? (64'd1 << p1[5:0]) : 64'd0) |
    ((p2[6] == 0) ? (64'd1 << p2[5:0]) : 64'd0) |
    ((p3[6] == 0) ? (64'd1 << p3[5:0]) : 64'd0) |
    ((p4[6] == 0) ? (64'd1 << p4[5:0]) : 64'd0) |
    // Right Alt (modifier[6]) → Atari Inverse Video (bit 39)
    (key_modifiers[6] ? 64'h0000_0080_0000_0000 : 64'd0);

// The shift line actually sent to the matrix: whichever pressed key carries
// an explicit shift_needed wins (there's only one shared shift line, same
// hardware limitation the real POKEY has); with nothing pressed, or nothing
// requiring a specific value, it simply follows the physical Shift key.
wire p1_valid = (p1[6] == 0);
wire p2_valid = (p2[6] == 0);
wire p3_valid = (p3[6] == 0);
wire p4_valid = (p4[6] == 0);

wire atari_shift_line =
    p1_valid ? r1[0] :
    p2_valid ? r2[0] :
    p3_valid ? r3[0] :
    p4_valid ? r4[0] :
    shift_pressed;

// Arrow keys imply CTRL: on the Atari the cursor keys ARE -/=/+/*-with-CTRL, so a
// PC arrow key should move the cursor directly instead of typing the bare key.
// Safe by construction: this module sees keys only AFTER the joystick-mode arrow
// suppression and the OSD input mask, so the implied CTRL never fires during
// stick play or menu navigation. Real CTRL still works identically. The [ ] \ '
// raw-key mappings to the same Atari codes are unaffected (HID arrows only).
wire arrow_held = (key1 >= 8'h4F && key1 <= 8'h52) |
                  (key2 >= 8'h4F && key2 <= 8'h52) |
                  (key3 >= 8'h4F && key3 <= 8'h52) |
                  (key4 >= 8'h4F && key4 <= 8'h52);
wire control_pressed = key_modifiers[0] | key_modifiers[4] | arrow_held; // LCtrl | RCtrl | arrows

// Break: Grave/Tilde (0x35) or Num Lock (0x53)
wire break_pressed =
    (key1 == 8'h35) | (key2 == 8'h35) | (key3 == 8'h35) | (key4 == 8'h35) |
    (key1 == 8'h53) | (key2 == 8'h53) | (key3 == 8'h53) | (key4 == 8'h53);

// Console keys: F6=Start F7=Select F8=Option
assign consol_start  = (key1==8'h3F)|(key2==8'h3F)|(key3==8'h3F)|(key4==8'h3F);
assign consol_select = (key1==8'h40)|(key2==8'h40)|(key3==8'h40)|(key4==8'h40);
assign consol_option = (key1==8'h41)|(key2==8'h41)|(key3==8'h41)|(key4==8'h41);

// ── Keyboard matrix response (combinational, identical logic to VHDL) ─────────
wire       key_hit = atari_keyboard[~keyboard_scan];

assign keyboard_response[0] = ~key_hit;
assign keyboard_response[1] =
    ~( (keyboard_scan[5:4] == 2'b00 && break_pressed)      |
       (keyboard_scan[5:4] == 2'b10 && atari_shift_line)   |
       (keyboard_scan[5:4] == 2'b11 && control_pressed) );

endmodule
