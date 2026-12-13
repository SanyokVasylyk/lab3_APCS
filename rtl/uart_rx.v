`default_nettype none
// ============================================================================
//  uart_rx - приймач UART з передискретизацією
// ----------------------------------------------------------------------------
//  1. Вхід rxd асинхронний, тому проходить через два тригери синхронізатора.
//  2. Спад 1 -> 0 у стані IDLE означає можливий стартовий біт: дільник
//     частоти перезапускається і далі видає OVERSAMPLE відліків на біт.
//  3. Значення біта визначається мажоритарним вибором 2 з 3 за відліками
//     в середині біта, що відсіює короткі завади.
//  4. Якщо в середині стартового біта лінія знову 1, це хибний старт.
//  5. Стоповий біт має бути 1, інакше формується frame_err. Після рішення
//     в середині стопового біта приймач одразу повертається в IDLE і може
//     синхронізуватися за наступним стартовим бітом.
// ============================================================================
module uart_rx #(
    parameter integer CLK_FREQ_HZ = 12_000_000,  // частота clk, Гц
    parameter integer BAUD_RATE   = 115_200,     // швидкість обміну, бод
    parameter integer OVERSAMPLE  = 8,           // відліків на біт (4, 8, 16)
    parameter integer DATA_BITS   = 8,           // кількість біт даних (5..9)
    parameter integer PARITY      = 0            // 0 - немає, 1 - odd, 2 - even
) (
    input  wire                 clk,         // системна тактова частота
    input  wire                 rst,         // синхронне скидання, активний 1
    input  wire                 rxd,         // асинхронна послідовна лінія
    output reg  [DATA_BITS-1:0] rx_data,     // прийняте слово (після rx_valid)
    output reg                  rx_valid,    // імпульс: прийнято коректний кадр
    output reg                  frame_err,   // імпульс: стоповий біт не 1
    output reg                  parity_err,  // імпульс: невірна парність
    output wire                 rx_busy      // 1 - триває прийом кадру
);
    // Дільник частоти для відліків (OVERSAMPLE * BAUD_RATE <= CLK_FREQ_HZ)
    localparam integer SAMPLE_HZ = BAUD_RATE * OVERSAMPLE;
    localparam integer DIVISOR   = (CLK_FREQ_HZ + SAMPLE_HZ / 2) / SAMPLE_HZ;

    localparam integer CNT_W    = $clog2(OVERSAMPLE);
    localparam integer IDX_W    = $clog2(DATA_BITS);
    localparam integer DECIDE   = OVERSAMPLE / 2;   // відлік, на якому рішення
    localparam integer BIT_END  = OVERSAMPLE - 1;   // останній відлік біта
    localparam integer LAST_BIT = DATA_BITS - 1;

    // Стани кінцевого автомата приймача
    localparam [2:0] S_IDLE   = 3'd0,   // чекаємо спад на лінії
                     S_START  = 3'd1,   // перевіряємо стартовий біт
                     S_DATA   = 3'd2,   // збираємо біти даних
                     S_PARITY = 3'd3,   // перевіряємо парність
                     S_STOP   = 3'd4;   // перевіряємо стоповий біт

    // ---------------------------------------------- синхронізатор входу
    reg rxd_meta;   // перший тригер (може бути в метастабільному стані)
    reg rxd_sync;   // другий тригер: безпечне значення лінії
    reg rxd_prev;   // значення в попередньому такті, для пошуку спаду

    always @(posedge clk) begin
        if (rst) begin
            rxd_meta <= 1'b1;
            rxd_sync <= 1'b1;
            rxd_prev <= 1'b1;
        end else begin
            rxd_meta <= rxd;
            rxd_sync <= rxd_meta;
            rxd_prev <= rxd_sync;
        end
    end

    wire start_edge = rxd_prev & ~rxd_sync;         // спад 1 -> 0

    // ---------------------------------------------- внутрішні регістри
    reg [2:0]           state;      // поточний стан автомата
    reg [CNT_W-1:0]     os_cnt;     // номер відліку в поточному біті
    reg [IDX_W-1:0]     bit_idx;    // номер біта даних, що приймається
    reg [DATA_BITS-1:0] shreg;      // регістр зсуву прийнятих бітів
    reg [1:0]           samples;    // два попередні відліки лінії
    reg                 parity_ok;  // результат перевірки парності

    // ---------------------------------------------- дільник частоти відліків
    wire restart = (state == S_IDLE) && start_edge;  // прив'язка до фронту
    wire os_tick;

    uart_baud_gen #(.DIVISOR(DIVISOR)) u_sample_timer (
        .clk     (clk),
        .rst     (rst),
        .restart (restart),
        .tick    (os_tick)
    );

    // Мажоритарний вибір: два попередні відліки та поточний
    wire maj = (samples[1] & samples[0]) |
               (samples[1] & rxd_sync)   |
               (samples[0] & rxd_sync);

    wire decide  = os_tick && (os_cnt == DECIDE[CNT_W-1:0]);   // середина біта
    wire bit_end = os_tick && (os_cnt == BIT_END[CNT_W-1:0]);  // кінець біта

    wire parity_exp = (PARITY == 1) ? ~^shreg : ^shreg;  // очікувана парність

    assign rx_busy = (state != S_IDLE);

    // ---------------------------------------------- автомат приймача
    always @(posedge clk) begin
        if (rst) begin
            state      <= S_IDLE;
            os_cnt     <= {CNT_W{1'b0}};
            bit_idx    <= {IDX_W{1'b0}};
            shreg      <= {DATA_BITS{1'b0}};
            samples    <= 2'b11;
            parity_ok  <= 1'b1;
            rx_data    <= {DATA_BITS{1'b0}};
            rx_valid   <= 1'b0;
            frame_err  <= 1'b0;
            parity_err <= 1'b0;
        end else begin
            rx_valid   <= 1'b0;            // прапорці тривають один такт
            frame_err  <= 1'b0;
            parity_err <= 1'b0;

            if (os_tick) begin             // запам'ятовуємо відлік
                samples <= {samples[0], rxd_sync};
                os_cnt  <= bit_end ? {CNT_W{1'b0}} : os_cnt + 1'b1;
            end

            case (state)
                S_IDLE: begin
                    os_cnt  <= {CNT_W{1'b0}};
                    bit_idx <= {IDX_W{1'b0}};
                    if (start_edge)
                        state <= S_START;
                end

                S_START: begin
                    if (decide && maj)     // лінія повернулась в 1: завада
                        state <= S_IDLE;
                    else if (bit_end)
                        state <= S_DATA;
                end

                S_DATA: begin
                    if (decide)            // молодший біт приходить першим
                        shreg <= {maj, shreg[DATA_BITS-1:1]};
                    if (bit_end) begin
                        if (bit_idx == LAST_BIT[IDX_W-1:0])
                            state <= (PARITY != 0) ? S_PARITY : S_STOP;
                        else
                            bit_idx <= bit_idx + 1'b1;
                    end
                end

                S_PARITY: begin
                    if (decide)
                        parity_ok <= (maj == parity_exp);
                    if (bit_end)
                        state <= S_STOP;
                end

                S_STOP: if (decide) begin
                    if (!maj)
                        frame_err <= 1'b1;
                    else if ((PARITY != 0) && !parity_ok)
                        parity_err <= 1'b1;
                    else begin
                        rx_data  <= shreg;
                        rx_valid <= 1'b1;
                    end
                    state <= S_IDLE;       // не чекаємо кінця стопового біта
                end

                default: state <= S_IDLE;  // захист від недопустимого стану
            endcase
        end
    end
endmodule
`default_nettype wire
