package com.example.hallpass.card;

import java.security.KeyStore;
import java.security.KeyStoreException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.cert.Certificate;
import java.security.cert.CertificateEncodingException;
import java.security.cert.X509Certificate;
import java.util.Base64;
import java.util.Collections;

import org.springframework.boot.ssl.SslBundle;

/**
 * What we know about one client certificate (one ID card).
 *
 * @param subject    the name printed on the card, for example "CN=teacher-card,O=Maple Street School"
 * @param thumbprint the card's fingerprint: SHA-256 of the certificate, written as
 *                   Base64-URL without padding. Keycloak writes the same value into
 *                   the token as {@code cnf.x5t#S256}.
 */
public record ClientCertificate(String subject, String thumbprint) {

    /** Reads the client certificate out of a Spring SSL bundle. */
    public static ClientCertificate from(SslBundle bundle) {
        KeyStore keyStore = bundle.getStores().getKeyStore();
        if (keyStore == null) {
            throw new IllegalStateException("The SSL bundle has no client certificate (keystore is missing).");
        }
        try {
            for (String alias : Collections.list(keyStore.aliases())) {
                Certificate certificate = keyStore.getCertificate(alias);
                if (keyStore.isKeyEntry(alias) && certificate instanceof X509Certificate x509) {
                    return from(x509);
                }
            }
        }
        catch (KeyStoreException ex) {
            throw new IllegalStateException("Could not read the client certificate from the SSL bundle.", ex);
        }
        throw new IllegalStateException("The SSL bundle has no client certificate with a private key.");
    }

    public static ClientCertificate from(X509Certificate certificate) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded());
            String thumbprint = Base64.getUrlEncoder().withoutPadding().encodeToString(hash);
            return new ClientCertificate(certificate.getSubjectX500Principal().getName(), thumbprint);
        }
        catch (NoSuchAlgorithmException | CertificateEncodingException ex) {
            throw new IllegalStateException("Could not compute the certificate fingerprint.", ex);
        }
    }
}
