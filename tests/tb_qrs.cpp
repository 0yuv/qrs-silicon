// Verilator testbench: stream a real ECG record through the RTL QRS detector and
// write the detected sample indices to a file for comparison with the golden
// model.
//
// Input : argv[1] = path to a text file of one sample per line (int16)
// Output: prints detected indices to stdout, one per line
//
// Data is produced by scripts/export_for_tb.py from a MIT-BIH record.

#include <cstdio>
#include <cstdlib>
#include <vector>

#include "Vqrs_detector.h"
#include "verilated.h"

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    if (argc < 2) {
        fprintf(stderr, "usage: %s samples.txt\n", argv[0]);
        return 1;
    }

    FILE *f = fopen(argv[1], "r");
    if (!f) {
        perror("open");
        return 1;
    }

    auto *top = new Vqrs_detector;

    // Reset for a few cycles.
    top->clk = 0;
    top->rst = 1;
    top->sample_valid = 0;
    top->sample_in = 0;
    for (int i = 0; i < 4; i++) {
        top->clk = 1;
        top->eval();
        top->clk = 0;
        top->eval();
    }
    top->rst = 0;

    int v;
    long idx = 0;
    long detections = 0;
    while (fscanf(f, "%d", &v) == 1) {
        top->sample_in = (short)v;
        top->sample_valid = 1;

        top->clk = 1;
        top->eval();
        top->clk = 0;
        top->eval();

        if (top->qrs_out) {
            printf("%ld\n", idx);
            detections++;
        }
        idx++;
    }
    fclose(f);

    fprintf(stderr, "samples=%ld detections=%ld\n", idx, detections);
    delete top;
    return 0;
}
