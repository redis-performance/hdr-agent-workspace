#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include "hdr_histogram.h"
#include "hdr_encoding.h"

int main(void)
{
    /* PoC 1: float->int64 cast UB at p100 when total_count is huge (craftable via decode
       or via hdr_record_values with a big count). */
    struct hdr_histogram* h;
    if (hdr_init(1, INT64_MAX, 3, &h) != 0) { printf("init fail\n"); return 1; }
    hdr_record_values(h, 1, INT64_MAX - 1); /* total_count = INT64_MAX-1 */
    volatile int64_t v = hdr_value_at_percentile(h, 100.0); /* (1.0*total)+0.5 = 2^63 -> UB cast */
    printf("p100 = %lld\n", (long long) v);

    /* PoC 2: invalid base64 char -> from_base_64 returns -22, (-22)<<18 is UB */
    char bad[4] = {'!', '!', '!', '!'};
    uint8_t out[3];
    int rc = hdr_base64_decode(bad, 4, out, 3);
    printf("base64 rc=%d out=%02x %02x %02x\n", rc, out[0], out[1], out[2]);
    hdr_close(h);
    return 0;
}
