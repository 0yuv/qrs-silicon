set PDK $::env(PDK_ROOT)
read_liberty /tmp/sky.lib
read_db build/openlane/qrs_detector.odb
set in_ports {}
foreach p [all_inputs] { if {[get_full_name $p] ne "clk"} { lappend in_ports $p } }
foreach period {20 40 60 80 120 200} {
    create_clock -name clk_$period -period $period [get_ports clk]
    set_input_delay  [expr {$period*0.1}] -clock clk_$period $in_ports
    set_output_delay [expr {$period*0.1}] -clock clk_$period [all_outputs]
    set wns [sta::worst_slack -max]
    set mhz [expr {1000.0/$period}]
    puts "RESULT period=$period ns ([format %.1f $mhz] MHz) WNS=[format %.2f $wns] ns"
}
