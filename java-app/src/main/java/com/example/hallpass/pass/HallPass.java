package com.example.hallpass.pass;

import java.io.Serializable;
import java.time.Instant;
import java.util.List;

/**
 * Everything we show on the hall pass page.
 *
 * <p>Notice what is missing: the token itself. We keep only the facts we want
 * to show. Storing less means there is less to leak.
 *
 * @param cardLabel             which ID card was shown, for example "Teacher"
 * @param clientId              the name Keycloak knows that card by, for example "teacher-card"
 * @param username              the user account Keycloak keeps for that card
 * @param roles                 the roles Keycloak wrote into the pass, for example ["teacher"]
 * @param issuer                who made the pass (Keycloak's address for our realm)
 * @param issuedAt              when it was made
 * @param expiresAt             when it stops working
 * @param certificateSubject    the name on the ID card's certificate
 * @param certificateThumbprint fingerprint of the ID card's certificate
 * @param boundToCertificate    true if the pass carries the same fingerprint, which
 *                              means it only works together with that card
 * @param doors                 which doors this pass opens
 */
public record HallPass(
        String cardLabel,
        String clientId,
        String username,
        List<String> roles,
        String issuer,
        Instant issuedAt,
        Instant expiresAt,
        String certificateSubject,
        String certificateThumbprint,
        boolean boundToCertificate,
        List<DoorAccess> doors) implements Serializable {

    public HallPass {
        roles = List.copyOf(roles);
        doors = List.copyOf(doors);
    }

    /** The roles as one line of text, or "none". */
    public String rolesText() {
        return roles.isEmpty() ? "none" : String.join(", ", roles);
    }

    /** The first few letters of the fingerprint. Enough to compare by eye. */
    public String shortThumbprint() {
        if (certificateThumbprint == null) {
            return "";
        }
        return certificateThumbprint.length() <= 12 ? certificateThumbprint : certificateThumbprint.substring(0, 12);
    }
}
