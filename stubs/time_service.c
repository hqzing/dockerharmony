/*
 * Stub for the OpenHarmony time service NDK API.
 *
 * Some programs dlopen libtime_service_ndk.so to query the device time zone.
 * In a container there is no time service, so return a fixed value.
 */
#include <stdint.h>
#include <stdio.h>

uint32_t OH_TimeService_GetTimeZone(char *timeZone, uint32_t len)
{
    if (timeZone != NULL && len > 0) {
        snprintf(timeZone, len, "Asia/Shanghai");
    }
    return 0;
}
