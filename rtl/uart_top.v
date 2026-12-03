`default_nettype none
// ============================================================================
//  uart_top - верхній модуль для плати Lattice iCE40-HX8K Breakout
// ----------------------------------------------------------------------------
//  Режим "луна": кожен прийнятий по UART байт показується на восьми
//  світлодіодах і передається назад. Лінії rxd/txd під'єднані до
//  перетворювача USB-UART (FTDI), встановленого на платі.
// ============================================================================
module uart_top #(
    parameter integer CLK_FREQ_HZ = 12_000_000,  // генератор плати, Гц
    parameter integer BAUD_RATE   = 115_200      // швидкість обміну, бод
) (
    input  wire       clk,   // 12 МГц, вивід J3
    input  wire       rxd,   // дані від ПК (FTDI -> FPGA), вивід B10
    output wire       txd,   // дані до ПК (FPGA -> FTDI), вивід B12
    output reg  [7:0] led    // останній прийнятий байт, світлодіоди D2..D9
);
    // ---------------------------------------------- скидання після ввімкнення
    // Тригери iCE40 стартують з нуля, тому перші 8 тактів rst = 1
    reg [3:0] por_cnt = 4'd0;
    wire      rst = ~por_cnt[3];

    always @(posedge clk)
        if (rst)
            por_cnt <= por_cnt + 1'b1;

    // ---------------------------------------------- приймач і передавач
    wire [7:0] rx_data;        // прийнятий байт
    wire       rx_valid;       // імпульс: байт прийнято
    wire       tx_busy;        // передавач зайнятий
    wire       tx_line;        // вихід передавача
    reg  [7:0] echo_data;      // байт, що чекає на відправлення
    reg        echo_pending;   // є невідправлений байт
    wire       tx_start = echo_pending && !tx_busy;

    // Під час скидання лінія гарантовано в спокої (1): тригер виходу
    // після конфігурації містить 0 і лише скидання встановлює його в 1
    assign txd = rst | tx_line;

    /* verilator lint_off PINCONNECTEMPTY */
    uart_rx #(.CLK_FREQ_HZ(CLK_FREQ_HZ), .BAUD_RATE(BAUD_RATE)) u_rx (
        .clk        (clk),
        .rst        (rst),
        .rxd        (rxd),
        .rx_data    (rx_data),
        .rx_valid   (rx_valid),
        .frame_err  (),            // пошкоджені кадри відкидаються
        .parity_err (),
        .rx_busy    ()
    );

    uart_tx #(.CLK_FREQ_HZ(CLK_FREQ_HZ), .BAUD_RATE(BAUD_RATE)) u_tx (
        .clk      (clk),
        .rst      (rst),
        .tx_start (tx_start),
        .tx_data  (echo_data),
        .txd      (tx_line),
        .tx_busy  (tx_busy),
        .tx_done  ()
    );
    /* verilator lint_on PINCONNECTEMPTY */

    // ---------------------------------------------- логіка "луни"
    always @(posedge clk) begin
        if (rst) begin
            led          <= 8'h00;
            echo_data    <= 8'h00;
            echo_pending <= 1'b0;
        end else if (rx_valid) begin
            led          <= rx_data;
            echo_data    <= rx_data;
            echo_pending <= 1'b1;
        end else if (tx_start) begin
            echo_pending <= 1'b0;   // передавач забрав байт
        end
    end
endmodule
`default_nettype wire
