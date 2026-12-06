set PDK $::env(PDK_ROOT)
set LIBDIR $PDK/sky130A/libs.ref/sky130_fd_sc_hd
read_liberty /tmp/sky.lib
read_db build/openlane/qrs_detector.odb
create_clock -name clk -period 20.0 [get_ports clk]
set in_ports {}
foreach p [all_inputs] { if {[get_full_name $p] ne "clk"} { lappend in_ports $p } }
set_input_delay  2.0 -clock clk $in_ports
set_output_delay 2.0 -clock clk [all_outputs]
puts "== WNS/TNS =="
report_worst_slack -max
report_tns
report_wns
report_checks -path_delay max -digits 3 -format summary
report_design_area
report_power
