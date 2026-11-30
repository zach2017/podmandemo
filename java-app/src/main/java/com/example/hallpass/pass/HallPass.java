package com.example.hallpass.pass;

import java.io.Serializable;
import java.time.Instant;

/**
 * Everything we show on the hall pass page.
 *
 * <p>Notice what is missing: the token itself. We keep only the facts we want
 * to show. Storing less means there is less to leak.
 *
 * @param clientId              who the pass was made for (this app's name in Keycloak)
 * @param username              the service account name Keycloak gave this app
 * @param issuer                who made the pass (Keycloak's address for our realm)
 * @param scope                 what the pass may be used for
 * @param tokenType             normally "Bearer"
 * @param tokenId               a unique number for this one pass
 * @param issuedAt              when it was made
 * @param expiresAt             when it stops working
 * @param certificateSubject    the name on our own client certificate
 * @param certificateThumbprint fingerprint of our own client certificate
 * @param boundToCertificate    true if the pass carries the same fingerprint, which
 *                              means it only works together with our certificate
 */
public record HallPass(
        String clientId,
        String username,
        String issuer,
        String scope,
        String tokenType,
        String tokenId,
        Instant issuedAt,
        Instant expiresAt,
        String certificateSubject,
        String certificateThumbprint,
        boolean boundToCertificate) implements Serializable {

    /** The first few letters of the fingerprint. Enough to compare by eye. */
    public String shortThumbprint() {
        if (certificateThumbprint == null) {
            return "";
        }
        return certificateThumbprint.length() <= 12 ? certificateThumbprint : certificateThumbprint.substring(0, 12);
    }
}
