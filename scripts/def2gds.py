"""Stream the routed DEF to a sky130 GDS-II using the PDK's KLayout layer map."""
import pya

pdk = "/foss/pdks/sky130A/libs.ref/sky130_fd_sc_hd"
dmap = "/foss/pdks/sky130A/libs.tech/klayout/tech/sky130A.map"

layout = pya.Layout()
opts = pya.LoadLayoutOptions()
opts.lef_files = [pdk + "/techlef/sky130_fd_sc_hd__nom.tlef",
                  pdk + "/lef/sky130_fd_sc_hd.lef"]
opts.def_files = ["build/openlane/qrs_detector.def"]
opts.lefdef_config.macro_resolution_mode = 1
opts.lefdef_config.map_file = dmap
layout.read("build/openlane/qrs_detector.def", opts)
layout.write("build/openlane/qrs_detector.gds")

top = layout.top_cell()
print("GDS written:", top.name, top.dbbox(), "cells:", layout.cells())
for li in layout.layer_infos():
    print(f"  {li.layer}/{li.datatype} {li.name}")
