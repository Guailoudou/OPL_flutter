package com.easytier.jni;

public final class EasyTierJNI {
    static {
        System.loadLibrary("easytier_android_jni");
    }

    private EasyTierJNI() {}

    public static native int setTunFd(String instanceName, int fd);
    public static native int parseConfig(String config);
    public static native int runNetworkInstance(String config);
    public static native int retainNetworkInstance(String[] instanceNames);
    public static native int deleteNetworkInstance(String instanceName);
    public static native String collectNetworkInfos(int maxLength);
    public static native String listInstances(int maxLength);
    public static native String getLastError();
}
