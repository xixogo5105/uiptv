package com.uiptv.server;

import com.uiptv.util.Platform;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.mockito.MockedStatic;

import java.net.InetAddress;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.X509Certificate;
import java.util.Collection;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.mockStatic;

class LocalHttpsCertificateStoreTest {
    @TempDir
    Path temporaryDirectory;

    @Test
    void certificateIsExtendedForLanHostsWithoutChangingItsKeyPair() throws Exception {
        try (MockedStatic<Platform> platform = mockStatic(Platform.class)) {
            platform.when(Platform::getUserHomeDirPath).thenReturn(temporaryDirectory.toString());

            String loopbackFingerprint = LocalHttpsCertificateStore.fingerprint(List.of("127.0.0.1"));
            KeyStore loopbackStore = loadKeyStore();
            X509Certificate loopbackCertificate = (X509Certificate) loopbackStore.getCertificate("uiptv-local-https");

            String lanFingerprint = LocalHttpsCertificateStore.fingerprint(List.of("127.0.0.1", "192.168.1.20"));
            KeyStore lanStore = loadKeyStore();
            X509Certificate lanCertificate = (X509Certificate) lanStore.getCertificate("uiptv-local-https");

            assertNotEquals(loopbackFingerprint, lanFingerprint);
            assertEquals(loopbackCertificate.getPublicKey(), lanCertificate.getPublicKey());
            assertContainsIp(lanCertificate.getSubjectAlternativeNames(), "192.168.1.20");
            assertEquals(lanFingerprint,
                    LocalHttpsCertificateStore.fingerprint(List.of("127.0.0.1", "192.168.1.20")));
        }
    }

    private KeyStore loadKeyStore() throws Exception {
        Path passwordFile = temporaryDirectory.resolve("uiptv-local-https.bin");
        char[] password = Files.readString(passwordFile).trim().toCharArray();
        KeyStore keyStore = KeyStore.getInstance("PKCS12");
        try (var input = Files.newInputStream(temporaryDirectory.resolve("uiptv-local-https.p12"))) {
            keyStore.load(input, password);
        }
        return keyStore;
    }

    private void assertContainsIp(Collection<List<?>> names, String expectedIp) throws Exception {
        byte[] expected = InetAddress.getByName(expectedIp).getAddress();
        assertTrue(names.stream().anyMatch(entry -> entry.size() >= 2 && Integer.valueOf(7).equals(entry.getFirst())
                && (expectedIp.equals(entry.get(1))
                || entry.get(1) instanceof byte[] actual && java.util.Arrays.equals(expected, actual))));
    }
}
