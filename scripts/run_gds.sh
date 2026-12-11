#!/usr/bin/env bash
# RTL -> sky130 GDS-II, end to end, inside the open-source IC container.
#
#   docker run ... hpretl/iic-osic-tools  (has OpenROAD, Yosys, KLayout, sky130A PDK)
#
# Stages: Yosys synth to sky130 cells, OpenROAD place-and-route to DEF/ODB,
# KLayout DEF -> GDS with the PDK layer map, then STA at several periods.
set -euo pipefail
cd "$(dirname "$0")/.."

IMG=${IMG:-docker.io/hpretl/iic-osic-tools:latest}
RUN="podman run --rm --userns=keep-id -v $PWD:/w:Z -w /w -e PDK_ROOT=/foss/pdks"
OLD=$IMG

mkdir -p build/openlane gds
# Keep the previous routed database aside so a failed run can never look like a
# fresh one.
if [ -e build/openlane/qrs_detector.odb ]; then
  mkdir -p build/openlane/prev
  mv build/openlane/qrs_detector.odb build/openlane/prev/qrs_detector.odb
fi
: > build/openlane/openroad_pnr.log

$RUN $IMG --skip bash -c '
set -eo pipefail
LIB=/foss/pdks/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib.gz
zcat $LIB > /tmp/sky.lib

echo "== yosys synth to sky130 cells"
yosys -p "read_verilog rtl/qrs_detector.v; hierarchy -top qrs_detector; synth -top qrs_detector; dfflibmap -liberty /tmp/sky.lib; abc -liberty /tmp/sky.lib; hilomap -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO; opt_clean; write_verilog -noattr build/openlane/qrs_detector_synth.v; stat" 2>&1 | grep -E "^=== qrs_detector|cells$" | head -4

echo "== openroad place and route"
openroad -no_init -exit scripts/openroad_pnr.tcl 2>&1 | tee build/openlane/openroad_pnr.log | grep -vE "^\[INFO ODB|^\[WARNING ODB" | tail -12
[ -s build/openlane/qrs_detector.odb ] || { echo "PnR produced no database; see build/openlane/openroad_pnr.log"; exit 1; }
grep -qiE "detailed_route_cmd|ERROR" build/openlane/openroad_pnr.log && {
  echo "PnR reported an error"; grep -iE -A3 "detailed_route_cmd|ERROR" build/openlane/openroad_pnr.log | head -12; exit 1; }

echo "== klayout def to gds"
klayout -b -zz -rm scripts/def2gds.py 2>&1 | grep -vE "^\[INFO|Warning: Invalid via" | tail -4

echo "== sta sweep"
openroad -no_init -exit scripts/sta_sweep.tcl 2>&1 | grep RESULT
'

cp build/openlane/qrs_detector.gds gds/qrs_detector.gds
cp build/openlane/qrs_detector_synth.v gds/qrs_detector_synth.v
echo "== wrote gds/qrs_detector.gds"
ls -lh gds/qrs_detector.gds
