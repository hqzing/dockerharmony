/*
 * Stub for the OpenHarmony device info NDK API.
 *
 * Some programs dlopen libdeviceinfo_ndk.z.so to read the OS version and the
 * SDK API level. In a container there is no device info service, so return
 * fixed values.
 */
const char *OH_GetOSFullName(void)
{
    return "OpenHarmony-7.0.0.109";
}

int OH_GetSdkApiVersion(void)
{
    return 26;
}
