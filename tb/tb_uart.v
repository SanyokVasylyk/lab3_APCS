`timescale 1ns / 1ps
// ============================================================================
//  Тестбенч модулів uart_tx та uart_rx
// ----------------------------------------------------------------------------
//  Зовнішнє середовище:
//    * генератор тактового сигналу 12 МГц і сигнал скидання;
//    * подача тестових слів на вхід передавача;
//    * незалежна модель "іншого пристрою" з точною швидкістю 115200 бод:
//      декодує лінію txd і сама передає кадри на вхід приймача.
//  Кожна перевірка рахується; наприкінці друкується підсумок.
// ============================================================================
module tb_uart;

    localparam integer CLK_FREQ_HZ  = 12_000_000;
    localparam integer BAUD_RATE    = 115_200;
    localparam integer HS_BAUD      = 1_500_000;           // гранична для 12 МГц
    localparam integer CLKS_PER_BIT = (CLK_FREQ_HZ + BAUD_RATE / 2) / BAUD_RATE;
    localparam real    CLK_PERIOD   = 1.0e9 / CLK_FREQ_HZ; // нс
    localparam real    BIT_TIME     = 1.0e9 / BAUD_RATE;   // нс, ідеальний пристрій

    // ----------------------------------------------------- такт і скидання
    reg clk = 1'b0;
    always #(CLK_PERIOD / 2.0) clk = ~clk;
    reg rst = 1'b1;

    // ----------------------------------------------------- DUT: формат 8N1
    reg        tx_start = 1'b0;
    reg  [7:0] tx_data  = 8'h00;
    wire       txd, tx_busy, tx_done;

    reg        ext_line = 1'b1;            // лінія від зовнішнього пристрою
    reg        loopback = 1'b0;            // 1 - приймач слухає свій передавач
    wire       rxd = loopback ? txd : ext_line;
    wire [7:0] rx_data;
    wire       rx_valid, frame_err, parity_err, rx_busy;

    uart_tx #(.CLK_FREQ_HZ(CLK_FREQ_HZ), .BAUD_RATE(BAUD_RATE)) dut_tx (
        .clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_data),
        .txd(txd), .tx_busy(tx_busy), .tx_done(tx_done));

    uart_rx #(.CLK_FREQ_HZ(CLK_FREQ_HZ), .BAUD_RATE(BAUD_RATE)) dut_rx (
        .clk(clk), .rst(rst), .rxd(rxd), .rx_data(rx_data), .rx_valid(rx_valid),
        .frame_err(frame_err), .parity_err(parity_err), .rx_busy(rx_busy));

    // ----------------------------------------------------- DUT: 8E1 та 8O1
    reg        p_start = 1'b0;
    reg  [7:0] p_data  = 8'h00;
    reg        p_loop  = 1'b1;
    reg        ext_even = 1'b1, ext_odd = 1'b1;
    wire       txd_e, txd_o, done_e, done_o;
    wire [7:0] data_e, data_o;
    wire       valid_e, valid_o, perr_e, perr_o, ferr_e, ferr_o;

    uart_tx #(.PARITY(2)) tx_even (
        .clk(clk), .rst(rst), .tx_start(p_start), .tx_data(p_data),
        .txd(txd_e), .tx_busy(), .tx_done(done_e));
    uart_rx #(.PARITY(2)) rx_even (
        .clk(clk), .rst(rst), .rxd(p_loop ? txd_e : ext_even), .rx_data(data_e),
        .rx_valid(valid_e), .frame_err(ferr_e), .parity_err(perr_e), .rx_busy());

    uart_tx #(.PARITY(1)) tx_odd (
        .clk(clk), .rst(rst), .tx_start(p_start), .tx_data(p_data),
        .txd(txd_o), .tx_busy(), .tx_done(done_o));
    uart_rx #(.PARITY(1)) rx_odd (
        .clk(clk), .rst(rst), .rxd(p_loop ? txd_o : ext_odd), .rx_data(data_o),
        .rx_valid(valid_o), .frame_err(ferr_o), .parity_err(perr_o), .rx_busy());

    // ----------------------------------------------------- DUT: 1,5 Мбод
    reg        hs_start = 1'b0;
    reg  [7:0] hs_data  = 8'h00;
    wire       hs_line, hs_done, hs_valid, hs_ferr;
    wire [7:0] hs_rx;

    uart_tx #(.BAUD_RATE(HS_BAUD)) tx_fast (
        .clk(clk), .rst(rst), .tx_start(hs_start), .tx_data(hs_data),
        .txd(hs_line), .tx_busy(), .tx_done(hs_done));
    uart_rx #(.BAUD_RATE(HS_BAUD)) rx_fast (
        .clk(clk), .rst(rst), .rxd(hs_line), .rx_data(hs_rx),
        .rx_valid(hs_valid), .frame_err(hs_ferr), .parity_err(), .rx_busy());

    // ----------------------------------------------------- лічильники подій
    integer n_valid, n_ferr, n_perr;       // приймач 8N1
    integer n_valid_e, n_perr_e, n_valid_o, n_perr_o, n_ferr_p;
    integer n_valid_hs, n_ferr_hs;
    reg [7:0] got [0:511];                 // прийняті слова 8N1
    reg [7:0] last_e, last_o, last_hs;

    always @(posedge clk) begin
        if (rx_valid) begin got[n_valid[8:0]] = rx_data; n_valid = n_valid + 1; end
        if (frame_err)  n_ferr = n_ferr + 1;
        if (parity_err) n_perr = n_perr + 1;
        if (valid_e) begin last_e = data_e; n_valid_e = n_valid_e + 1; end
        if (valid_o) begin last_o = data_o; n_valid_o = n_valid_o + 1; end
        if (perr_e)  n_perr_e = n_perr_e + 1;
        if (perr_o)  n_perr_o = n_perr_o + 1;
        if (ferr_e || ferr_o) n_ferr_p = n_ferr_p + 1;
        if (hs_valid) begin last_hs = hs_rx; n_valid_hs = n_valid_hs + 1; end
        if (hs_ferr)  n_ferr_hs = n_ferr_hs + 1;
    end

    task clear_counters;
        begin
            n_valid = 0; n_ferr = 0; n_perr = 0;
            n_valid_e = 0; n_perr_e = 0; n_valid_o = 0; n_perr_o = 0; n_ferr_p = 0;
            n_valid_hs = 0; n_ferr_hs = 0;
        end
    endtask

    // ----------------------------------------------------- облік перевірок
    integer checks = 0, errors = 0;

    // Макрос (а не task), бо Icarus спотворює кириличні рядки в регістрах
    `define CHECK(cond, msg) \
        begin \
            checks = checks + 1; \
            if ((cond) === 1'b1) $display("      OK    ", msg); \
            else begin \
                errors = errors + 1; \
                $display("      FAIL  ", msg, "  (t = %t)", $realtime); \
            end \
        end

    // ----------------------------------------------------- допоміжні задачі
    task wait_clk(input integer n);
        repeat (n) @(posedge clk);
    endtask

    task do_reset;
        begin
            @(negedge clk) rst = 1'b1;
            wait_clk(5);
            @(negedge clk) rst = 1'b0;
            wait_clk(5);
        end
    endtask

    // імпульс tx_start тривалістю один такт разом із даними
    task dut_send(input [7:0] d);
        begin
            @(negedge clk) begin tx_data = d; tx_start = 1'b1; end
            @(negedge clk) tx_start = 1'b0;
        end
    endtask

    task par_send(input [7:0] d);
        begin
            @(negedge clk) begin p_data = d; p_start = 1'b1; end
            @(negedge clk) p_start = 1'b0;
        end
    endtask

    // модель приймача зовнішнього пристрою: декодує лінію з точними 115200 бод
    integer mon_sel = 0;                       // 0 - 8N1, 2 - even, 1 - odd
    wire    mon_line = (mon_sel == 2) ? txd_e : (mon_sel == 1) ? txd_o : txd;

    task ext_receive(output [7:0] d, output pbit, output ok);
        integer i;
        begin
            @(negedge mon_line);               // початок стартового біта
            #(BIT_TIME / 2.0);
            ok = (mon_line === 1'b0);
            for (i = 0; i < 8; i = i + 1) begin
                #(BIT_TIME) d[i] = mon_line;   // відлік у середині біта
            end
            pbit = 1'bx;
            if (mon_sel != 0) #(BIT_TIME) pbit = mon_line;
            #(BIT_TIME) ok = ok && (mon_line === 1'b1);   // стоповий біт
        end
    endtask

    // модель передавача зовнішнього пристрою
    task drive(input integer par, input v);
        if      (par == 2) ext_even = v;
        else if (par == 1) ext_odd  = v;
        else               ext_line = v;
    endtask

    task ext_send(input integer par, input [7:0] d, input real bit_ns,
                  input bad_stop, input bad_par);
        integer i;
        begin
            drive(par, 1'b0);                  // стартовий біт
            #(bit_ns);
            for (i = 0; i < 8; i = i + 1) begin
                drive(par, d[i]);
                #(bit_ns);
            end
            if (par != 0) begin                // біт парності
                drive(par, ((par == 1) ? ~^d : ^d) ^ bad_par);
                #(bit_ns);
            end
            drive(par, !bad_stop);             // стоповий біт
            #(bit_ns);
            drive(par, 1'b1);
        end
    endtask

    // кадр із завадою: у середині кожного біта даних лінія на 1/8 біта інверсна
    task ext_send_noisy(input [7:0] d);
        integer i;
        begin
            ext_line = 1'b0;
            #(BIT_TIME);
            for (i = 0; i < 8; i = i + 1) begin
                ext_line =  d[i]; #(BIT_TIME * 0.4375);
                ext_line = ~d[i]; #(BIT_TIME * 0.125);
                ext_line =  d[i]; #(BIT_TIME * 0.4375);
            end
            ext_line = 1'b1;
            #(BIT_TIME);
        end
    endtask

    // 4 кадри з тривалістю біта bit_ns і паузою gap_ns між ними
    task tolerance_run(input real bit_ns, input real gap_ns, output ok);
        begin
            do_reset;
            clear_counters;
            ext_send(0, 8'h00, bit_ns, 1'b0, 1'b0); #(gap_ns);
            ext_send(0, 8'hFF, bit_ns, 1'b0, 1'b0); #(gap_ns);
            ext_send(0, 8'h55, bit_ns, 1'b0, 1'b0); #(gap_ns);
            ext_send(0, 8'hAA, bit_ns, 1'b0, 1'b0);
            #(14 * BIT_TIME);
            ok = (n_valid == 4 && n_ferr == 0 && got[0] == 8'h00 &&
                  got[1] == 8'hFF && got[2] == 8'h55 && got[3] == 8'hAA);
        end
    endtask

    // ----------------------------------------------------- сценарії
    integer  i, k, seed, bad, dev, lo, hi, lo2, hi2;
    reg      ok_gap [0:32];                   // результати тесту 12
    reg      ok_b2b [0:32];
    reg [7:0] rnd [0:15];
    reg [7:0] mon_d;
    reg       mon_pbit, mon_ok;
    realtime  t_start, t_rise, t_done;
    real      bit_ns;
    reg [7:0] list [0:5];

    initial begin
        $dumpfile("build/tb_uart.vcd");
        $dumpvars(0, tb_uart);
        $timeformat(-6, 2, " мкс", 12);
        clear_counters;
        list[0] = 8'hA3; list[1] = 8'h55; list[2] = 8'h00;
        list[3] = 8'hFF; list[4] = 8'h80; list[5] = 8'h01;

        $display("UART testbench: clk = %0d Гц, %0d бод, %0d тактів на біт",
                 CLK_FREQ_HZ, BAUD_RATE, CLKS_PER_BIT);

        // ---------------------------------------------------------------- 1
        $display("[%t] Тест 1. Скидання", $realtime);
        wait_clk(5);
        do_reset;
        `CHECK(txd === 1'b1 && !tx_busy && !rx_busy,
              "лінія в 1, передавач і приймач вільні")

        // ---------------------------------------------------------------- 2
        $display("[%t] Тест 2. Передавач -> незалежний приймач 115200 бод", $realtime);
        for (i = 0; i < 4; i = i + 1) begin
            fork
                dut_send(list[i]);
                ext_receive(mon_d, mon_pbit, mon_ok);
                begin
                    @(negedge txd) t_start = $realtime;
                    @(posedge txd) t_rise  = $realtime;
                end
                @(posedge tx_done) t_done = $realtime;
            join
            wait_clk(2);
            $display("      передано 0x%h, декодовано 0x%h, кадр %0d тактів",
                     list[i], mon_d, $rtoi((t_done - t_start) / CLK_PERIOD + 0.5));
            `CHECK(mon_ok && mon_d == list[i], "старт, дані та стоп-біт коректні")
            `CHECK($rtoi((t_done - t_start) / CLK_PERIOD + 0.5) == 10 * CLKS_PER_BIT,
                  "тривалість кадру рівно 10 бітових інтервалів")
            if (list[i][0])
                `CHECK($rtoi((t_rise - t_start) / CLK_PERIOD + 0.5) == CLKS_PER_BIT,
                      "стартовий біт триває рівно CLKS_PER_BIT тактів")
            #(BIT_TIME);
        end

        // ---------------------------------------------------------------- 3
        $display("[%t] Тест 3. Зовнішній пристрій -> приймач", $realtime);
        for (i = 0; i < 6; i = i + 1) begin
            clear_counters;
            ext_send(0, list[i], BIT_TIME, 1'b0, 1'b0);
            #(2 * BIT_TIME);
            $display("      надіслано 0x%h, прийнято 0x%h", list[i], rx_data);
            `CHECK(n_valid == 1 && got[0] == list[i] && n_ferr == 0,
                  "один rx_valid, дані збігаються")
        end

        // ---------------------------------------------------------------- 4
        $display("[%t] Тест 4. Зв'язка TX -> RX: усі 256 значень", $realtime);
        $dumpoff;
        clear_counters;
        loopback = 1'b1;
        for (i = 0; i < 256; i = i + 1) begin
            dut_send(i[7:0]);
            @(posedge tx_done);
            wait_clk(2);
        end
        bad = 0;
        for (i = 0; i < 256; i = i + 1)
            if (got[i] !== i[7:0]) bad = bad + 1;
        `CHECK(n_valid == 256 && bad == 0 && n_ferr == 0,
              "прийнято 256 з 256 без жодної помилки")
        loopback = 1'b0;
        $dumpon;

        // ---------------------------------------------------------------- 5
        $display("[%t] Тест 5. 16 кадрів впритул від зовнішнього пристрою", $realtime);
        clear_counters;
        seed = 403;
        for (i = 0; i < 16; i = i + 1) rnd[i] = $random(seed);
        for (i = 0; i < 16; i = i + 1) ext_send(0, rnd[i], BIT_TIME, 1'b0, 1'b0);
        #(2 * BIT_TIME);
        bad = 0;
        for (i = 0; i < 16; i = i + 1)
            if (got[i] !== rnd[i]) bad = bad + 1;
        `CHECK(n_valid == 16 && bad == 0 && n_ferr == 0, "усі 16 кадрів прийнято по порядку")

        // ---------------------------------------------------------------- 6
        $display("[%t] Тест 6. Хибний старт: імпульс 0 тривалістю 0,4 біта", $realtime);
        clear_counters;
        ext_line = 1'b0; #(0.4 * BIT_TIME); ext_line = 1'b1;
        #(12 * BIT_TIME);
        `CHECK(n_valid == 0 && n_ferr == 0 && !rx_busy, "заваду відкинуто, кадр не прийнято")
        ext_send(0, 8'h3C, BIT_TIME, 1'b0, 1'b0);
        #(2 * BIT_TIME);
        `CHECK(n_valid == 1 && got[0] == 8'h3C, "наступний кадр 0x3C прийнято")

        // ---------------------------------------------------------------- 7
        $display("[%t] Тест 7. Завади в середині кожного біта даних", $realtime);
        clear_counters;
        ext_send_noisy(8'h96);
        #(2 * BIT_TIME);
        ext_send_noisy(8'h69);
        #(2 * BIT_TIME);
        `CHECK(n_valid == 2 && got[0] == 8'h96 && got[1] == 8'h69,
              "мажоритарний вибір відновив обидва байти")

        // ---------------------------------------------------------------- 8
        $display("[%t] Тест 8. Помилка кадру (стоповий біт = 0)", $realtime);
        clear_counters;
        ext_send(0, 8'h5A, BIT_TIME, 1'b1, 1'b0);
        #(3 * BIT_TIME);
        `CHECK(n_ferr == 1 && n_valid == 0, "сформовано frame_err, дані не видано")
        ext_send(0, 8'hC3, BIT_TIME, 1'b0, 1'b0);
        #(2 * BIT_TIME);
        `CHECK(n_valid == 1 && got[0] == 8'hC3, "після помилки кадр 0xC3 прийнято")

        // ---------------------------------------------------------------- 9
        $display("[%t] Тест 9. Обрив лінії (break) на 25 біт", $realtime);
        clear_counters;
        ext_line = 1'b0; #(25 * BIT_TIME); ext_line = 1'b1;
        #(3 * BIT_TIME);
        `CHECK(n_ferr == 1 && n_valid == 0, "лише один frame_err, без повторних запусків")
        ext_send(0, 8'h7E, BIT_TIME, 1'b0, 1'b0);
        #(2 * BIT_TIME);
        `CHECK(n_valid == 1 && got[0] == 8'h7E, "після відновлення лінії кадр прийнято")

        // ---------------------------------------------------------------- 10
        $display("[%t] Тест 10. Скидання посеред передачі", $realtime);
        loopback = 1'b1;
        clear_counters;
        dut_send(8'hF0);
        #(3.5 * BIT_TIME);
        @(negedge clk) rst = 1'b1;
        wait_clk(3);
        `CHECK(txd === 1'b1 && !tx_busy && !rx_busy, "скидання повернуло обидва модулі в IDLE")
        @(negedge clk) rst = 1'b0;
        #(2 * BIT_TIME);
        dut_send(8'h6E);
        @(posedge tx_done);
        wait_clk(2);
        `CHECK(n_valid == 1 && got[0] == 8'h6E && n_ferr == 0, "наступна передача 0x6E успішна")
        loopback = 1'b0;

        // ---------------------------------------------------------------- 11
        $display("[%t] Тест 11. Парність 8E1 та 8O1", $realtime);
        clear_counters;
        mon_sel = 2;                                  // 0x07: три одиниці
        fork
            par_send(8'h07);
            ext_receive(mon_d, mon_pbit, mon_ok);
            @(posedge done_e);
        join
        `CHECK(mon_ok && mon_d == 8'h07 && mon_pbit === 1'b1, "8E1: біт парності для 0x07 дорівнює 1")
        #(BIT_TIME);
        mon_sel = 1;
        fork
            par_send(8'h07);
            ext_receive(mon_d, mon_pbit, mon_ok);
            @(posedge done_o);
        join
        `CHECK(mon_ok && mon_d == 8'h07 && mon_pbit === 1'b0, "8O1: біт парності для 0x07 дорівнює 0")
        mon_sel = 0;
        #(BIT_TIME);
        clear_counters;
        bad = 0;
        for (i = 0; i < 16; i = i + 1) begin
            k = i * 17 + (i % 3);
            par_send(k[7:0]);
            @(posedge done_e);
            wait_clk(2);
            if (last_e !== k[7:0] || last_o !== k[7:0]) bad = bad + 1;
        end
        `CHECK(n_valid_e == 16 && n_valid_o == 16 && bad == 0 &&
              n_perr_e == 0 && n_perr_o == 0 && n_ferr_p == 0,
              "по 16 кадрів 8E1 та 8O1 прийнято без помилок")
        p_loop = 1'b0;
        #(2 * BIT_TIME);
        clear_counters;
        ext_send(2, 8'h5C, BIT_TIME, 1'b0, 1'b1);     // хибна парність, even
        #(2 * BIT_TIME);
        ext_send(1, 8'h5C, BIT_TIME, 1'b0, 1'b1);     // хибна парність, odd
        #(2 * BIT_TIME);
        `CHECK(n_perr_e == 1 && n_perr_o == 1 && n_valid_e == 0 && n_valid_o == 0,
              "спотворений біт парності дає parity_err без rx_valid")
        ext_send(2, 8'hB4, BIT_TIME, 1'b0, 1'b0);
        #(2 * BIT_TIME);
        ext_send(1, 8'hB4, BIT_TIME, 1'b0, 1'b0);
        #(2 * BIT_TIME);
        `CHECK(n_valid_e == 1 && n_valid_o == 1 && last_e == 8'hB4 && last_o == 8'hB4,
              "правильні кадри від зовнішнього пристрою прийнято")
        p_loop = 1'b1;

        // ---------------------------------------------------------------- 12
        $display("[%t] Тест 12. Допуск приймача за швидкістю зовнішнього пристрою", $realtime);
        $dumpoff;
        for (dev = -80; dev <= 80; dev = dev + 5) begin
            bit_ns = BIT_TIME / (1.0 + dev / 1000.0);
            tolerance_run(bit_ns, 2.0 * BIT_TIME, ok_gap[(dev + 80) / 5]);
            tolerance_run(bit_ns, 0.0,            ok_b2b[(dev + 80) / 5]);
            $write("      %5.1f %%  (%0d бод)", dev / 10.0,
                   $rtoi(BAUD_RATE * (1.0 + dev / 1000.0) + 0.5));
            if (ok_gap[(dev + 80) / 5]) $write("   окремі кадри: OK     ");
            else                        $write("   окремі кадри: помилка");
            if (ok_b2b[(dev + 80) / 5]) $display("   кадри впритул: OK");
            else                        $display("   кадри впритул: помилка");
        end
        lo  = 0; while (lo  > -80 && ok_gap[(lo  - 5 + 80) / 5]) lo  = lo  - 5;
        hi  = 0; while (hi  <  80 && ok_gap[(hi  + 5 + 80) / 5]) hi  = hi  + 5;
        lo2 = 0; while (lo2 > -80 && ok_b2b[(lo2 - 5 + 80) / 5]) lo2 = lo2 - 5;
        hi2 = 0; while (hi2 <  80 && ok_b2b[(hi2 + 5 + 80) / 5]) hi2 = hi2 + 5;
        $display("      окремі кадри:  від %.1f %% до +%.1f %%", lo / 10.0, hi / 10.0);
        $display("      кадри впритул: від %.1f %% до +%.1f %%", lo2 / 10.0, hi2 / 10.0);
        `CHECK(ok_gap[16] && ok_b2b[16] && lo2 <= -30 && hi2 >= 30,
               "приймач витримує щонайменше +/-3 %% навіть для кадрів впритул")
        do_reset;
        $dumpon;

        // ---------------------------------------------------------------- 13
        $display("[%t] Тест 13. Гранична швидкість %0d бод (DIVISOR = 1)", $realtime, HS_BAUD);
        clear_counters;
        bad = 0;
        for (i = 0; i < 64; i = i + 1) begin
            k = i * 37 + 11;
            @(negedge clk) begin hs_data = k[7:0]; hs_start = 1'b1; end
            @(negedge clk) hs_start = 1'b0;
            @(posedge hs_done);
            wait_clk(4);
            if (last_hs !== k[7:0]) bad = bad + 1;
        end
        `CHECK(n_valid_hs == 64 && bad == 0 && n_ferr_hs == 0, "64 кадри передано та прийнято")

        // ---------------------------------------------------------------- підсумок
        #(2 * BIT_TIME);
        $display("[%t] Перевірок: %0d, помилок: %0d", $realtime, checks, errors);
        if (errors == 0) $display("РЕЗУЛЬТАТ: УСІ ТЕСТИ ПРОЙДЕНО");
        else             $display("РЕЗУЛЬТАТ: Є ПОМИЛКИ");
        $finish;
    end

    // запобіжник від зависання симуляції
    initial begin
        #500_000_000;
        $display("РЕЗУЛЬТАТ: Є ПОМИЛКИ (перевищено час симуляції)");
        $finish;
    end
endmodule
