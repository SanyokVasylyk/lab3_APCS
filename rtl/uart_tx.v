`default_nettype none
// ============================================================================
//  uart_tx - передавач UART
// ----------------------------------------------------------------------------
//  Формат кадру: стартовий біт (0), DATA_BITS біт даних молодшим бітом
//  вперед, необов'язковий біт парності, один стоповий біт (1).
//  Керування: поки tx_busy = 0, одиничний tx_start захоплює tx_data
//  і запускає передачу; після стопового біта формується імпульс tx_done.
// ============================================================================
module uart_tx #(
    parameter integer CLK_FREQ_HZ = 12_000_000,  // частота clk, Гц
    parameter integer BAUD_RATE   = 115_200,     // швидкість обміну, бод
    parameter integer DATA_BITS   = 8,           // кількість біт даних (5..9)
    parameter integer PARITY      = 0            // 0 - немає, 1 - odd, 2 - even
) (
    input  wire                 clk,       // системна тактова частота
    input  wire                 rst,       // синхронне скидання, активний 1
    input  wire                 tx_start,  // запит на передачу (діє в IDLE)
    input  wire [DATA_BITS-1:0] tx_data,   // слово для передачі
    output reg                  txd,       // послідовна лінія, у спокої 1
    output wire                 tx_busy,   // 1 - триває передача кадру
    output reg                  tx_done    // імпульс 1 такт: кадр передано
);
    // Кількість тактів clk на один біт (з округленням до найближчого цілого)
    localparam integer CLKS_PER_BIT = (CLK_FREQ_HZ + BAUD_RATE / 2) / BAUD_RATE;
    localparam integer IDX_W        = $clog2(DATA_BITS);  // розряди номера біта
    localparam integer LAST_BIT     = DATA_BITS - 1;

    // Стани кінцевого автомата передавача
    localparam [2:0] S_IDLE   = 3'd0,   // лінія вільна, чекаємо tx_start
                     S_START  = 3'd1,   // передається стартовий біт
                     S_DATA   = 3'd2,   // передаються біти даних
                     S_PARITY = 3'd3,   // передається біт парності
                     S_STOP   = 3'd4;   // передається стоповий біт

    reg [2:0]           state;       // поточний стан автомата
    reg [DATA_BITS-1:0] shreg;       // регістр зсуву, shreg[0] - поточний біт
    reg [IDX_W-1:0]     bit_idx;     // номер біта даних, що передається
    reg                 parity_bit;  // біт парності поточного слова

    wire accept = (state == S_IDLE) && tx_start;  // прийнято нове слово
    wire bit_tick;                                // останній такт біта

    // Дільник частоти перезапускається на початку кадру, тому кожен біт,
    // включно зі стартовим, триває рівно CLKS_PER_BIT тактів
    uart_baud_gen #(.DIVISOR(CLKS_PER_BIT)) u_bit_timer (
        .clk     (clk),
        .rst     (rst),
        .restart (accept),
        .tick    (bit_tick)
    );

    assign tx_busy = (state != S_IDLE);

    // Автомат передавача: перехід між бітами відбувається за bit_tick
    always @(posedge clk) begin
        if (rst) begin
            state      <= S_IDLE;
            txd        <= 1'b1;
            tx_done    <= 1'b0;
            shreg      <= {DATA_BITS{1'b0}};
            bit_idx    <= {IDX_W{1'b0}};
            parity_bit <= 1'b0;
        end else begin
            tx_done <= 1'b0;                   // імпульс триває лише один такт
            case (state)
                S_IDLE: begin
                    txd <= 1'b1;
                    if (tx_start) begin        // захоплюємо слово, починаємо кадр
                        shreg      <= tx_data;
                        parity_bit <= (PARITY == 1) ? ~^tx_data : ^tx_data;
                        bit_idx    <= {IDX_W{1'b0}};
                        txd        <= 1'b0;    // стартовий біт
                        state      <= S_START;
                    end
                end

                S_START: if (bit_tick) begin
                    txd   <= shreg[0];         // молодший біт передається першим
                    state <= S_DATA;
                end

                S_DATA: if (bit_tick) begin
                    if (bit_idx == LAST_BIT[IDX_W-1:0]) begin
                        if (PARITY != 0) begin
                            txd   <= parity_bit;
                            state <= S_PARITY;
                        end else begin
                            txd   <= 1'b1;     // стоповий біт
                            state <= S_STOP;
                        end
                    end else begin             // наступний біт даних
                        shreg   <= {1'b0, shreg[DATA_BITS-1:1]};
                        txd     <= shreg[1];
                        bit_idx <= bit_idx + 1'b1;
                    end
                end

                S_PARITY: if (bit_tick) begin
                    txd   <= 1'b1;             // стоповий біт
                    state <= S_STOP;
                end

                S_STOP: if (bit_tick) begin
                    tx_done <= 1'b1;
                    state   <= S_IDLE;
                end

                default: begin                 // захист від недопустимого стану
                    txd   <= 1'b1;
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule
`default_nettype wire
