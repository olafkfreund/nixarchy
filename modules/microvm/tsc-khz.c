/* Multi-vCPU TCG guests need the host TSC rate when early PIT calibration fails (#2193). */
#ifndef __x86_64__
#error "tsc-khz requires x86-64"
#else

#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <x86intrin.h>

static int compare_rates(const void *left, const void *right)
{
    uint64_t a = *(const uint64_t *)left;
    uint64_t b = *(const uint64_t *)right;
    return (a > b) - (a < b);
}

int main(void)
{
    const struct timespec delay = { .tv_nsec = 20000000 };
    uint64_t rates[5];

    for (size_t i = 0; i < 5; i++) {
        struct timespec start, end;
        if (clock_gettime(CLOCK_MONOTONIC_RAW, &start) != 0) {
            perror("clock_gettime");
            return 1;
        }
        uint64_t first = __rdtsc();
        if (nanosleep(&delay, NULL) != 0) {
            perror("nanosleep");
            return 1;
        }
        uint64_t last = __rdtsc();
        if (clock_gettime(CLOCK_MONOTONIC_RAW, &end) != 0) {
            perror("clock_gettime");
            return 1;
        }

        int64_t ns = (end.tv_sec - start.tv_sec) * INT64_C(1000000000)
                     + end.tv_nsec - start.tv_nsec;
        if (ns <= 0 || last <= first) {
            fputs("tsc-khz: invalid clock sample\n", stderr);
            return 1;
        }
        rates[i] = (last - first) * 1000000 / (uint64_t)ns;
    }

    qsort(rates, 5, sizeof(rates[0]), compare_rates);
    if (rates[2] < 100000 || rates[2] > 10000000) {
        fputs("tsc-khz: measured rate out of range\n", stderr);
        return 1;
    }
    printf("%" PRIu64 "\n", rates[2]);
    return 0;
}
#endif
