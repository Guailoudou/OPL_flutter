package top.fastp2p.cclient;

import android.content.Context;
import android.util.Base64;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.util.Enumeration;

public final class NativeClient {
    public static final int STEP_RESTART_REQUESTED = 1;

    static {
        System.loadLibrary("fastp2p_jni");
    }

    private NativeClient() {}

    public static native long create(byte[] jsonUtf8, String decimalToken, String caPath, Object listener);
    public static native int start(long handle);
    public static native int attachSdwanTun(long handle, int fd);
    public static native int replaceSdwanTun(long handle, int fd);
    public static native int sdwanDnsReady(long handle);
    public static native int enableConfigPush(long handle);
    public static native int prepareGatewayRules(long handle, byte[] jsonUtf8);
    public static native int publicPort(long handle);
    public static native String nodeName(long handle);
    public static native int step(long handle);
    public static native void destroy(long handle);
    public static native String version();
    public static native String bootstrap();

    public static String resolveSystemCa(Context context) throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidCAStore");
        store.load(null);
        StringBuilder pem = new StringBuilder();
        Enumeration<String> aliases = store.aliases();
        while (aliases.hasMoreElements()) {
            Certificate cert = store.getCertificate(aliases.nextElement());
            if (cert == null) continue;
            pem.append("-----BEGIN CERTIFICATE-----\n")
                .append(Base64.encodeToString(cert.getEncoded(), Base64.NO_WRAP))
                .append("\n-----END CERTIFICATE-----\n");
        }
        if (pem.length() == 0) {
            return null;
        }
        File file = new File(context.getFilesDir(), "fastp2p-system-ca.pem");
        try (FileOutputStream out = new FileOutputStream(file, false)) {
            out.write(pem.toString().getBytes(StandardCharsets.US_ASCII));
        }
        return file.getAbsolutePath();
    }
}
