# OpenROAD place-and-route: sky130_fd_sc_hd, qrs_detector gate netlist -> GDS-II.
#
# Input is the Yosys-synthesized gate netlist (sky130 cells) written by
# scripts/synth.sh, so OpenROAD only does the physical side: floorplan, place,
# CTS, route, finish. Runs inside the iic-osic-tools container.

set script_dir [file normalize [file dirname [info script]]]
set outdir "$script_dir/../build/openlane"
file mkdir $outdir

set PDK $::env(PDK_ROOT)
set LIBDIR $PDK/sky130A/libs.ref/sky130_fd_sc_hd
set lib /tmp/sky.lib
set lef $LIBDIR/lef/sky130_fd_sc_hd.lef
set tlef $LIBDIR/techlef/sky130_fd_sc_hd__nom.tlef

puts "== reading libraries"
read_lef $tlef
read_lef $lef
read_liberty $lib

puts "== reading netlist"
read_verilog "$outdir/qrs_detector_synth.v"
link_design qrs_detector

create_clock -name clk -period 20.0 [get_ports clk]
# Input/output delays on every port except the clock. OR's remove_from_collection
# is not loaded in a bare -no_init session, so build the list explicitly.
set in_ports {}
foreach p [all_inputs] {
    if {[get_full_name $p] ne "clk"} { lappend in_ports $p }
}
set_input_delay  2.0 -clock clk $in_ports
set_output_delay 2.0 -clock clk [all_outputs]

puts "== floorplan"
initialize_floorplan -utilization 35 -aspect_ratio 1.0 -core_space 2.0 -site unithd
make_tracks
# Place the I/O pins on the die boundary before global placement; the placer
# requires a located top-level port.
place_pins -hor_layers met3 -ver_layers met2

set_wire_rc -signal -layer met2
set_wire_rc -clock -layer met3

puts "== place"
global_placement -density 0.55
detailed_placement
estimate_parasitics -placement
repair_design -max_wire_length 1500
repair_timing -setup -skip_last_gasp -max_passes 20 -max_iterations 30

puts "== cts"
clock_tree_synthesis -buf_list {sky130_fd_sc_hd__buf_2} -root_buf sky130_fd_sc_hd__buf_2
detailed_placement

# link_design leaves an empty constant net typed GROUND; TritonRoute refuses it
# (DRT-0305) even though it has no pins. Drop it before routing.
foreach const_net {zero_ one_} {
    if {![catch {get_nets $const_net} nets] && [llength $nets] > 0} {
        delete_net $nets
    }
}

puts "== route"
global_route
detailed_route -output_drc "$outdir/drc.rpt"

puts "== finish"
filler_placement {sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 \
                  sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8}
check_placement

write_def "$outdir/qrs_detector.def"
write_db  "$outdir/qrs_detector.odb"

report_design_area
report_power
puts "== flow complete"
