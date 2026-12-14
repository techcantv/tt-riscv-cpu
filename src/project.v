/*
 * TechCan RV32I: a RISC-V CPU for Tiny Tapeout.
 * Program in the QSPI Pmod's flash, data in its two PSRAMs, UART TX + 8-bit GPIO.
 * Copyright (c) 2026 TechCan
 * SPDX-License-Identifier: Apache-2.0
 */
`default_nettype none
module tt_um_techcan_rv32i (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
    wire        mreq, mfetch, mseq, mwe, halted, retire;
    wire [31:0] maddr, mwdata, q_rdata;
    wire [1:0]  msize;
    wire        q_done;
    reg         p_done;
    wire [31:0] p_rdata;

    tcr_core core (
        .clk(clk), .rst_n(rst_n),
        .mreq(mreq), .mfetch(mfetch), .mseq(mseq), .mwe(mwe), .maddr(maddr), .msize(msize), .mwdata(mwdata),
        .mdone(maddr[31] ? p_done : q_done), .mrdata(maddr[31] ? p_rdata : q_rdata),
        .halted(halted), .retire(retire)
    );

    // ---- QSPI Pmod ----
    wire       sck;
    wire [2:0] cs_n;
    wire [3:0] sd_out, sd_oe;
    wire [3:0] sd_in = {uio_in[5], uio_in[4], uio_in[2], uio_in[1]};
    tcr_qspi qspi (
        .clk(clk), .rst_n(rst_n),
        .req(mreq & ~maddr[31]), .fetch(mfetch), .seq(mseq), .we(mwe),
        .sel(maddr[25:24] == 2'd0 ? 2'd0 : maddr[25:24] == 2'd1 ? 2'd1 : 2'd2),
        .addr(maddr[23:0]), .size(msize), .wdata(mwdata),
        .done(q_done), .rdata(q_rdata),
        .sck(sck), .cs_n(cs_n), .sd_out(sd_out), .sd_oe(sd_oe), .sd_in(sd_in)
    );
    assign uio_out = {cs_n[2], cs_n[1], sd_out[3], sd_out[2], sck, sd_out[1], sd_out[0], cs_n[0]};
    assign uio_oe  = {1'b1,    1'b1,    sd_oe[3],  sd_oe[2],  1'b1, sd_oe[1],  sd_oe[0],  1'b1};

    // ---- peripherals at 0x8000_0000: +0 UART data/busy, +4 GPIO out, +8 GPIO in, +C UART divisor ----
    reg  [7:0]  gpio_out;
    reg  [11:0] div;
    reg  [11:0] bcnt;
    reg  [9:0]  tx_sr;
    reg  [3:0]  tx_bits;
    wire        tx_busy = (tx_bits != 4'd0);
    wire        p_sel   = mreq & maddr[31];
    reg  [31:0] p_word;
    always @(*) begin
        case (maddr[3:2])
        2'd0: p_word = {31'd0, tx_busy};
        2'd1: p_word = {24'd0, gpio_out};
        2'd2: p_word = {24'd0, ui_in};
        default: p_word = {20'd0, div};
        endcase
    end
    assign p_rdata = (msize == 2'd0) ? {24'd0, p_word[7:0]} : (msize == 2'd1) ? {16'd0, p_word[15:0]} : p_word;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpio_out <= 8'd0; div <= 12'd433; bcnt <= 12'd0; tx_sr <= 10'h3FF; tx_bits <= 4'd0; p_done <= 1'b0;
        end else begin
            p_done <= p_sel & ~p_done;
            if (p_sel & ~p_done & mwe) begin
                case (maddr[3:2])
                2'd0: if (!tx_busy) begin tx_sr <= {1'b1, mwdata[7:0], 1'b0}; tx_bits <= 4'd10; bcnt <= div; end
                2'd1: gpio_out <= mwdata[7:0];
                2'd3: div <= mwdata[11:0];
                default: ;
                endcase
            end
            if (tx_busy) begin
                if (bcnt == 12'd0) begin
                    bcnt <= div; tx_sr <= {1'b1, tx_sr[9:1]}; tx_bits <= tx_bits - 4'd1;
                end else bcnt <= bcnt - 12'd1;
            end
        end
    end

    // uo[4] = UART TX (TT standard), uo[7] = halted, the rest = GPIO out
    assign uo_out = {halted, gpio_out[6:5], tx_sr[0], gpio_out[3:0]};

    wire _unused = &{ena, retire, uio_in[0], uio_in[3], uio_in[6], uio_in[7], gpio_out[7], 1'b0};
endmodule
