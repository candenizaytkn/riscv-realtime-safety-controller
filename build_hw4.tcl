# build_hw4.tcl : EHB326E Homework 4, Vivado 2023.2 project (simulation only)
#
# Usage, in the Vivado Tcl Console:
#   cd <this repository>
#   source build_hw4.tcl
# Copy the uBee_soc IP package to IP/uBee_soc first (see README).
# Then: Flow Navigator > Run Simulation > Run Behavioral Simulation.
# The testbench stops by itself at the end of the scenario (about 9.1 ms).
#
# Block design (design_1):
#   clk_100MHz -> clk_wiz_0 (20 MHz) -> uBee_soc_0, hw4_periph_0
#   reset_rtl_0 (active high) -> clk_wiz_0 / proc_sys_reset_0 -> rst_ni, aresetn
#   uBee_soc_0/M_AXI -> hw4_periph_0/s_axi   0x6000_0000, 512 KB
#   hw4_periph_0/irq_o     -> uBee_soc_0/ext_irq_i (PLIC ID 4, 5, 6)
#   hw4_periph_0/gpio_in_o -> uBee_soc_0/gpio_in_i (scenario flags)
#   outputs for the testbench: uart_tx_0, gpio_out_o_0, scen_o_0, obs_o_0, clk_sys_0
# hw4_periph is a module reference (rtl/hw4_periph.v): our AXI4-Lite crossbar
# and the 7 peripherals. No Xilinx AXI Interconnect is used, so a bus access
# takes the same number of clocks here and in the Verilator model.

set here [file normalize [file dirname [info script]]]
set proj_dir $here/proj

create_project hw4 $proj_dir -part xc7a100tcsg324-1 -force
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]

# uBee IP (the same package as in Homework 2 and 3)
set_property ip_repo_paths [list $here/IP] [current_project]
update_ip_catalog -rebuild

# sources and testbench
add_files -norecurse [glob $here/rtl/*.v]
add_files -fileset sim_1 -norecurse [list $here/tb/rt_monitor.sv $here/tb/tb_rt.sv]
update_compile_order -fileset sources_1

# ---------------------------------------------------------------- block design
create_bd_design design_1

create_bd_cell -type ip -vlnv uBee.org:user:uBee_soc:1.0 uBee_soc_0
set_property -dict [list \
    CONFIG.IMEM_INIT_FILE "$here/mem/imem.hex" \
    CONFIG.DMEM_INIT_FILE "$here/mem/dmem.hex" \
] [get_bd_cells uBee_soc_0]

create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0
set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {100.000} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {20.000} \
    CONFIG.USE_LOCKED {true} \
    CONFIG.USE_RESET {true} \
    CONFIG.RESET_TYPE {ACTIVE_HIGH} \
] [get_bd_cells clk_wiz_0]

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 uart_rx_idle
set_property -dict [list CONFIG.CONST_VAL {1} CONFIG.CONST_WIDTH {1}] [get_bd_cells uart_rx_idle]

create_bd_cell -type module -reference hw4_periph hw4_periph_0

# external ports (names used by tb_rt)
create_bd_port -dir I -type clk -freq_hz 100000000 clk_100MHz
create_bd_port -dir I -type rst reset_rtl_0
set_property CONFIG.POLARITY ACTIVE_HIGH [get_bd_ports reset_rtl_0]
create_bd_port -dir O uart_tx_0
create_bd_port -dir O -from 31 -to 0 gpio_out_o_0
create_bd_port -dir O -from 31 -to 0 scen_o_0
create_bd_port -dir O -from 31 -to 0 obs_o_0
create_bd_port -dir O clk_sys_0

# clock and reset
connect_bd_net [get_bd_ports clk_100MHz] [get_bd_pins clk_wiz_0/clk_in1]
connect_bd_net [get_bd_ports reset_rtl_0] [get_bd_pins clk_wiz_0/reset] \
               [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins clk_wiz_0/clk_out1] \
               [get_bd_pins proc_sys_reset_0/slowest_sync_clk] \
               [get_bd_pins uBee_soc_0/clk_i] \
               [get_bd_pins hw4_periph_0/s_axi_aclk] \
               [get_bd_ports clk_sys_0]
connect_bd_net [get_bd_pins clk_wiz_0/locked] [get_bd_pins proc_sys_reset_0/dcm_locked]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] \
               [get_bd_pins uBee_soc_0/rst_ni] \
               [get_bd_pins hw4_periph_0/s_axi_aresetn]

# bus, interrupts, GPIO, UART
connect_bd_intf_net [get_bd_intf_pins uBee_soc_0/M_AXI] [get_bd_intf_pins hw4_periph_0/s_axi]
connect_bd_net [get_bd_pins hw4_periph_0/irq_o]     [get_bd_pins uBee_soc_0/ext_irq_i]
connect_bd_net [get_bd_pins hw4_periph_0/gpio_in_o] [get_bd_pins uBee_soc_0/gpio_in_i]
connect_bd_net [get_bd_pins uart_rx_idle/dout]      [get_bd_pins uBee_soc_0/uart_rx_i]
connect_bd_net [get_bd_pins hw4_periph_0/uart_tx_o] [get_bd_ports uart_tx_0]
connect_bd_net [get_bd_pins uBee_soc_0/gpio_out_o]  [get_bd_ports gpio_out_o_0]
connect_bd_net [get_bd_pins hw4_periph_0/scen_o]    [get_bd_ports scen_o_0]
connect_bd_net [get_bd_pins hw4_periph_0/obs_o]     [get_bd_ports obs_o_0]

# address map: all peripherals in one 512 KB window
assign_bd_address -offset 0x60000000 -range 512K \
    -target_address_space [get_bd_addr_spaces uBee_soc_0/Reg] \
    [get_bd_addr_segs hw4_periph_0/s_axi/reg0]

regenerate_bd_layout
validate_bd_design
save_bd_design

# wrapper and simulation settings
set bd_file [get_files design_1.bd]
generate_target all $bd_file
set wrapper [make_wrapper -files $bd_file -top]
add_files -norecurse $wrapper
set_property top design_1_wrapper [get_filesets sources_1]
set_property top tb_rt [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]
set_property -name {xsim.simulate.log_all_signals} -value {false} -objects [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "HW4: project ready in $proj_dir. Run Behavioral Simulation (about 9.1 ms simulated)."
