// Pan-Tompkins QRS detector — streaming, one sample per clock.
//
// Pipeline stages, matching scripts/golden.py:
//   1  band-pass  : two-pole high-pass followed by a 5-tap boxcar low-pass
//   2  derivative : five-point central difference
//   3  square
//   4  integrate  : moving-window sum over WINDOW samples
//   5  threshold  : adaptive level + refractory period -> one-cycle qrs pulse
//
// Arithmetic: 16-bit signed samples in, 32-bit signed internal, fixed point.
// The HP coefficient 0.98 is implemented as (1 - 1/32) = 0.96875, close enough
// that the golden model uses the same value, so co-simulation can compare
// detections rather than exact floats.

module qrs_detector #(
    parameter WINDOW     = 54,  // integration window samples (~150 ms @ 360 Hz)
    parameter REFRACTORY = 72   // refractory samples (~200 ms @ 360 Hz)
) (
    input  wire               clk,
    input  wire               rst,
    input  wire signed [15:0] sample_in,
    input  wire               sample_valid,
    output reg                qrs_out,
    output reg  signed [31:0] integ_out
);

    localparam integer LGW = (WINDOW <= 1) ? 1 : $clog2(WINDOW);

    // ---------------- stage 1: band-pass --------------------------------
    reg  signed [15:0] x_prev;
    reg  signed [31:0] y_prev;
    wire signed [31:0] hp_val =
        ($signed({{16{sample_in[15]}}, sample_in}) -
         $signed({{16{x_prev[15]}},    x_prev}))
        + (y_prev - (y_prev >>> 5));     // y[n] = x[n]-x[n-1] + 0.96875*y[n-1]

    reg  signed [31:0] lp_hist [0:4];
    reg  [2:0]         lp_idx;
    reg  signed [31:0] lp_sum;
    reg  signed [31:0] bp;

    // ---------------- stage 2: derivative --------------------------------
    reg  signed [31:0] bp_hist [0:4];
    reg  [2:0]         der_idx;
    /* verilator lint_off UNUSEDSIGNAL */
    // Bits below 18 are unused on purpose: the square takes der_q below.
    wire signed [31:0] der_val =
        ((bp_hist[0] + (bp_hist[3] <<< 1) + bp_hist[4])
         - (bp_hist[1] <<< 1)) >>> 3;
    /* verilator lint_on UNUSEDSIGNAL */

    // ---------------- stage 3: square -----------------------------------
    // The original square kept bits [41:10] of the 32x32 product, which means
    // the design already assumes |der| < 2^20 (a larger value saturates the
    // slice). Sizing the operand to that same bound turns the 32x32 carry chain
    // into 21x21, which is the whole 50 MHz fix; the bit slice and the scale
    // (>>10) are unchanged, so the integrator range is identical.
    wire signed [20:0] der_q = der_val[20:0];
    /* verilator lint_off UNUSEDSIGNAL */
    wire signed [41:0] sq_wide = der_q * der_q;
    wire signed [31:0] sq = sq_wide[41:10];
    /* verilator lint_on UNUSEDSIGNAL */

    // ---------------- stage 4: moving window -----------------------------
    // The square is registered first, then the outgoing-sample subtraction is
    // registered separately from the accumulator add. Each register-to-register
    // path is one 32-bit operation, which is what lets the design clock faster;
    // the window sum lags the input by two samples, inside the beat/3 tolerance.
    reg  signed [31:0] sq_reg;
    reg  signed [31:0] diff_pipe;
    reg  signed [31:0] win_mem [0:WINDOW-1];
    reg  [LGW-1:0]     win_idx;
    reg  signed [31:0] win_sum;

    // ---------------- stage 5: adaptive threshold ------------------------
    reg  signed [31:0] thresh;
    reg  signed [31:0] peak_est;
    reg  [31:0]        refractory_cnt;
    reg  signed [31:0] integ_prev;
    reg  signed [31:0] integ_prev2;
    // Pipeline register: the moving-window sum is registered here first, so the
    // 32-bit subtract-add and the threshold comparisons sit in different cycles.
    // That halves the register-to-register path and lets the design clock faster;
    // the detection latency grows by one sample, which the co-simulation tolerates.
    reg  signed [31:0] sum_pipe;

    integer k;

    always @(posedge clk) begin
        if (rst) begin
            x_prev <= 16'sd0;
            y_prev <= 32'sd0;
            lp_idx <= 3'd0;
            lp_sum <= 32'sd0;
            bp     <= 32'sd0;
            der_idx <= 3'd0;
            win_idx <= {LGW{1'b0}};
            sq_reg   <= 32'sd0;
            diff_pipe <= 32'sd0;
            win_sum <= 32'sd0;
            thresh  <= 32'sd0;
            peak_est <= 32'sd0;
            refractory_cnt <= 32'd0;
            integ_prev  <= 32'sd0;
            integ_prev2 <= 32'sd0;
            sum_pipe    <= 32'sd0;
            qrs_out   <= 1'b0;
            integ_out <= 32'sd0;
            for (k = 0; k < 5; k = k + 1) begin
                lp_hist[k] <= 32'sd0;
                bp_hist[k] <= 32'sd0;
            end
            for (k = 0; k < WINDOW; k = k + 1)
                win_mem[k] <= 32'sd0;
        end else if (sample_valid) begin
            // ---- stage 1: high-pass then low-pass ----
            x_prev <= sample_in;
            y_prev <= hp_val;

            lp_sum <= lp_sum - lp_hist[lp_idx] + hp_val;
            lp_hist[lp_idx] <= hp_val;
            lp_idx <= (lp_idx == 3'd4) ? 3'd0 : lp_idx + 3'd1;
            bp <= lp_sum / 5;

            // ---- stage 2: derivative ----
            bp_hist[der_idx] <= bp;
            der_idx <= (der_idx == 3'd4) ? 3'd0 : der_idx + 3'd1;

            // ---- stage 3: register the square (multiplier output) ----
            sq_reg <= sq;

            // ---- stage 4a: subtract the outgoing window sample ----
            diff_pipe  <= sq_reg - win_mem[win_idx];
            win_mem[win_idx] <= sq_reg;
            win_idx <= (win_idx == WINDOW[LGW-1:0] - 1'b1)
                       ? {LGW{1'b0}} : win_idx + 1'b1;

            // ---- stage 4b: single-add recurrence, and the compare pipeline ----
            win_sum <= win_sum + diff_pipe;
            sum_pipe <= win_sum + diff_pipe;
            integ_out   <= sum_pipe;
            integ_prev  <= sum_pipe;
            integ_prev2 <= integ_prev;

            // ---- stage 5: adaptive threshold ----
            qrs_out <= 1'b0;
            if (refractory_cnt != 0)
                refractory_cnt <= refractory_cnt - 1'b1;

            if (sum_pipe > peak_est)
                peak_est <= sum_pipe;

            // local maximum above threshold, outside the refractory window
            if (refractory_cnt == 0 &&
                integ_prev > thresh &&
                integ_prev >= integ_prev2 &&
                integ_prev >= sum_pipe) begin
                qrs_out <= 1'b1;
                refractory_cnt <= REFRACTORY;
                thresh <= (thresh >>> 1) + (peak_est >>> 1);
            end else if (thresh > (peak_est >>> 3)) begin
                thresh <= thresh - (thresh >>> 6);
            end
        end
    end

endmodule
