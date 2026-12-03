`timescale 1ns / 1ps
// ============================================================================
//  Системний тестбенч верхнього модуля uart_top (режим "луна")
// ----------------------------------------------------------------------------
//  Модель ПК надсилає байти на rxd зі швидкістю 115200 бод, а незалежний
//  монітор декодує все, що плата передає по txd. Той самий тестбенч
//  використовується для RTL-опису, для нетлиста після синтезу та для
//  нетлиста, відновленого з конфігурації після трасування (POST_IMPL).
// ============================================================================
module tb_uart_top;

    localparam real CLK_PERIOD = 1.0e9 / 12_000_000;   // нс
    localparam real BIT_TIME   = 1.0e9 / 115_200;      // нс

    reg clk = 1'b0;
    always #(CLK_PERIOD / 2.0) clk = ~clk;

    reg        rxd = 1'b1;
    wire       txd;
    wire [7:0] led;

`ifdef POST_IMPL
    // нетлист, отриманий утилітою icebox_vlog з розміщеного проєкту
    chip dut (.clk(clk), .rxd(rxd), .txd(txd),
              .\led[0] (led[0]), .\led[1] (led[1]), .\led[2] (led[2]),
              .\led[3] (led[3]), .\led[4] (led[4]), .\led[5] (led[5]),
              .\led[6] (led[6]), .\led[7] (led[7]));
`else
    uart_top dut (.clk(clk), .rxd(rxd), .txd(txd), .led(led));
`endif

    // ----------------------------------------------------- монітор луни
    reg [7:0] echo [0:63];
    reg [7:0] d;
    integer   n_echo = 0, n_bad = 0, i;

    initial begin
        #(20 * CLK_PERIOD);                     // чекаємо кінця скидання
        forever begin
            @(negedge txd);
            #(BIT_TIME / 2.0) if (txd !== 1'b0) n_bad = n_bad + 1;
            for (i = 0; i < 8; i = i + 1)
                #(BIT_TIME) d[i] = txd;
            #(BIT_TIME) if (txd !== 1'b1) n_bad = n_bad + 1;
            echo[n_echo[5:0]] = d;
            n_echo = n_echo + 1;
        end
    end

    // ----------------------------------------------------- модель ПК
    task send(input [7:0] v);
        integer j;
        begin
            rxd = 1'b0; #(BIT_TIME);
            for (j = 0; j < 8; j = j + 1) begin
                rxd = v[j]; #(BIT_TIME);
            end
            rxd = 1'b1; #(BIT_TIME);
        end
    endtask

    integer checks = 0, errors = 0;
    `define CHECK(cond, msg) \
        begin \
            checks = checks + 1; \
            if ((cond) === 1'b1) $display("      OK    ", msg); \
            else begin errors = errors + 1; $display("      FAIL  ", msg); end \
        end

    // ----------------------------------------------------- сценарії
    reg [47:0] text = "KI-403";
    reg [63:0] burst = 64'h00_FF_55_AA_12_34_C7_01;
    reg [7:0]  c;
    integer    k, bad;

    initial begin
`ifdef POST_IMPL
        $dumpfile("build/tb_uart_top_impl.vcd");
        $dumpvars(1, tb_uart_top);
`elsif GATE_SIM
        $dumpfile("build/tb_uart_top_gate.vcd");
        $dumpvars(1, tb_uart_top);
`else
        $dumpfile("build/tb_uart_top.vcd");
        $dumpvars(0, tb_uart_top);
`endif
        $timeformat(-6, 2, " мкс", 12);
        repeat (20) @(posedge clk);
        $display("[%t] Тест 1. Стан після увімкнення", $realtime);
        `CHECK(txd === 1'b1 && led === 8'h00, "txd = 1, світлодіоди погашені")

        $display("[%t] Тест 2. Луна рядка \"KI-403\"", $realtime);
        for (k = 0; k < 6; k = k + 1) begin
            c = text[8 * (5 - k) +: 8];
            send(c);
            #(12 * BIT_TIME);
            $display("      '%s' (0x%h): led = 0x%h, луна = 0x%h", c, c, led, echo[k]);
            `CHECK(n_echo == k + 1 && echo[k] === c && led === c, "байт показано та повернуто")
        end

        $display("[%t] Тест 3. 8 байт впритул (без пауз між кадрами)", $realtime);
        for (k = 0; k < 8; k = k + 1)
            send(burst[8 * (7 - k) +: 8]);
        #(12 * BIT_TIME);
        bad = 0;
        for (k = 0; k < 8; k = k + 1)
            if (echo[6 + k] !== burst[8 * (7 - k) +: 8]) bad = bad + 1;
        `CHECK(n_echo == 14 && bad == 0 && n_bad == 0, "усі 8 байт повернуто по порядку")
        `CHECK(led === 8'h01, "на світлодіодах останній байт 0x01")

        $display("Перевірок: %0d, помилок: %0d", checks, errors);
        if (errors == 0) $display("РЕЗУЛЬТАТ: УСІ ТЕСТИ ПРОЙДЕНО");
        else             $display("РЕЗУЛЬТАТ: Є ПОМИЛКИ");
        $finish;
    end

    initial begin
        #50_000_000;
        $display("РЕЗУЛЬТАТ: Є ПОМИЛКИ (перевищено час симуляції)");
        $finish;
    end
endmodule
