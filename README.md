# Лабораторна робота №3. Послідовні комунікаційні протоколи на ПЛІС

**Варіант 4: UART, Verilog.**
Студент: Василик Олександр Романович, група КІ-403, НУ «Львівська політехніка».

## Реалізовано

- UART 115200 бод, формат 8N1; парність (odd/even) вмикається параметром `PARITY`;
- окремі модулі передавача `uart_tx` і приймача `uart_rx` зі спільним дільником частоти `uart_baud_gen`;
- приймач: двотригерний синхронізатор, 8-кратна передискретизація, мажоритарний вибір «2 з 3», відсікання хибного старту, прапорці `frame_err` і `parity_err`;
- верхній модуль `uart_top` («луна») для плати Lattice iCE40-HX8K Breakout (12 МГц);
- самоперевірні тестбенчі з незалежною моделлю іншого пристрою.

## Структура

```
rtl/    модулі Verilog: uart_baud_gen, uart_tx, uart_rx, uart_top
tb/     тестбенчі tb_uart (модулі) і tb_uart_top (система)
sim/    збережені види осцилограм GTKWave
docs/   аналіз протоколу, діаграми FSM, верифікація, журнали
```

- [Етап 1. Аналіз протоколу та кінцеві автомати](docs/01-protocol-analysis.md)
- [Етап 3. Верифікація та осцилограми](docs/02-verification.md)

## Запуск

Потрібні Icarus Verilog, GTKWave, Verilator (для `lint`) і `make`.

**Linux (Ubuntu):**

```bash
sudo apt install iverilog gtkwave verilator make
make                      # lint + обидва тестбенчі
make wave VIEW=tx_frame   # осцилограми: tx_frame, tx_bit, rx_frame, rx_start_zoom,
                          # rx_noise, rx_errors, rx_parity, top_echo
```

**Windows ([OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build), термінал `start.bat`):**

```bat
chcp 65001
mkdir build
iverilog -g2005 -o build/tb_uart.vvp tb/tb_uart.v rtl/uart_baud_gen.v rtl/uart_tx.v rtl/uart_rx.v
vvp -n build/tb_uart.vvp
iverilog -g2005 -o build/tb_uart_top.vvp tb/tb_uart_top.v rtl/uart_baud_gen.v rtl/uart_tx.v rtl/uart_rx.v rtl/uart_top.v
vvp -n build/tb_uart_top.vvp
gtkwave sim/waves/rx_frame.gtkw
```

Результат симуляції: 36 перевірок модулів і 9 системних перевірок, помилок немає.
