# Лабораторна робота №3: UART на ПЛІС (варіант 4, Verilog).
# Усі команди запускаються з кореня репозиторію.

RTL     := rtl/uart_baud_gen.v rtl/uart_tx.v rtl/uart_rx.v
TOP_RTL := $(RTL) rtl/uart_top.v
BUILD   := build
VIEW    ?= rx_frame

.PHONY: all lint sim sim-uart sim-top wave clean

all: lint sim

$(BUILD):
	mkdir -p $(BUILD)

# статична перевірка RTL (також варіанти з бітом парності)
lint:
	verilator --lint-only -Wall --top-module uart_top $(TOP_RTL)
	verilator --lint-only -Wall --top-module uart_tx -GPARITY=1 $(RTL)
	verilator --lint-only -Wall --top-module uart_rx -GPARITY=2 $(RTL)

sim: sim-uart sim-top

# тестбенч модулів uart_tx та uart_rx (13 тестів)
sim-uart: | $(BUILD)
	iverilog -g2005 -o $(BUILD)/tb_uart.vvp tb/tb_uart.v $(RTL)
	vvp -n $(BUILD)/tb_uart.vvp | tee $(BUILD)/sim_uart.log
	@grep -q "УСІ ТЕСТИ ПРОЙДЕНО" $(BUILD)/sim_uart.log

# системний тест верхнього модуля (режим "луна")
sim-top: | $(BUILD)
	iverilog -g2005 -o $(BUILD)/tb_uart_top.vvp tb/tb_uart_top.v $(TOP_RTL)
	vvp -n $(BUILD)/tb_uart_top.vvp | tee $(BUILD)/sim_top.log
	@grep -q "УСІ ТЕСТИ ПРОЙДЕНО" $(BUILD)/sim_top.log

# осцилограми в GTKWave (спершу make sim): make wave VIEW=tx_frame
wave:
	gtkwave sim/waves/$(VIEW).gtkw

clean:
	rm -rf $(BUILD)
