// SIM ONLY. Bench model of the machine-side FIFO interface that cores/cpm/rtl/trx/cpm_swift_cdc.v (step 3) provides: a TX capture list and an RX FIFO the bench pushes into.
// tx_room is always 1 (until `tx_full` is set by the bench), tx_empty_all 1, DCD/DSR/CTS/present set by the bench. rx_data is the FIFO head (first word fall through).
`timescale 1ns / 1ps
module cpm_sio_model (
    input  wire       clk,
    input  wire       rst,
    input  wire       tx_wr,
    input  wire [7:0] tx_data,
    input  wire       rx_rd,
    output wire       tx_room,
    output wire [7:0] rx_data,
    output wire       rx_avail,
    output wire       tx_empty_all
);
    reg [7:0] txlog [0:255];
    integer   ntx = 0;
    reg [7:0] rxf [0:255];
    integer   rw = 0, rr = 0;
    reg       tx_full = 1'b0;
    assign tx_room = !tx_full;
    assign tx_empty_all = 1'b1;
    assign rx_avail = (rw != rr);
    assign rx_data = rx_avail ? rxf[rr % 256] : 8'h00;
    always @(posedge clk) begin
        if (rst) begin ntx = 0; rw = 0; rr = 0; end
        else begin
            if (tx_wr) begin txlog[ntx % 256] = tx_data; ntx = ntx + 1; end
            if (rx_rd && rx_avail) rr = rr + 1;
        end
    end
    task push(input [7:0] b);
        begin rxf[rw % 256] = b; rw = rw + 1; end
    endtask
endmodule
