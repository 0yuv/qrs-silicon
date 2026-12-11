# Report the critical path at 50 MHz from the routed database.
set PDK $::env(PDK_ROOT)
read_liberty /tmp/sky.lib
read_db build/openlane/qrs_detector.odb
set in_ports {}
foreach p [all_inputs] { if {[get_full_name $p] ne "clk"} { lappend in_ports $p } }
create_clock -name clk -period 20 [get_ports clk]
set_input_delay  2 -clock clk $in_ports
set_output_delay 2 -clock clk [all_outputs]
puts "WNS=[sta::worst_slack -max]"
report_checks -path_delay max -digits 3
