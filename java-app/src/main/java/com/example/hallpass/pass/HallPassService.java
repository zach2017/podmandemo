package com.example.hallpass.pass;

import java.time.Clock;
import java.time.Instant;

import com.example.hallpass.keycloak.ClientCertificate;
import com.example.hallpass.keycloak.TokenClaims;
import com.example.hallpass.keycloak.TokenClaimsReader;
import com.example.hallpass.keycloak.TokenClient;
import com.example.hallpass.keycloak.TokenResponse;

import org.springframework.stereotype.Service;

/**
 * Gets a token from Keycloak and turns it into a {@link HallPass} we can show.
 */
@Service
public class HallPassService {

    private final TokenClient tokenClient;
    private final TokenClaimsReader claimsReader;
    private final ClientCertificate clientCertificate;
    private final Clock clock;

    public HallPassService(TokenClient tokenClient, TokenClaimsReader claimsReader,
            ClientCertificate clientCertificate, Clock clock) {
        this.tokenClient = tokenClient;
        this.claimsReader = claimsReader;
        this.clientCertificate = clientCertificate;
        this.clock = clock;
    }

    /**
     * Shows our certificate to Keycloak, gets a token back, and reads it.
     *
     * @throws com.example.hallpass.keycloak.KeycloakException if Keycloak says no or cannot be reached
     */
    public HallPass requestPass() {
        TokenResponse token = tokenClient.requestToken();
        TokenClaims claims = claimsReader.read(token.accessToken());

        Instant now = clock.instant();
        Instant issuedAt = claims.issuedAt() != null ? Instant.ofEpochSecond(claims.issuedAt()) : now;
        Instant expiresAt = claims.expiresAt() != null
                ? Instant.ofEpochSecond(claims.expiresAt())
                : now.plusSeconds(token.expiresIn());

        // Keycloak wrote our certificate's fingerprint into the token.
        // If it equals the fingerprint we computed ourselves, the token is tied to our certificate.
        String thumbprintInToken = claims.confirmation() != null ? claims.confirmation().certificateThumbprint() : null;
        boolean bound = clientCertificate.thumbprint().equals(thumbprintInToken);

        return new HallPass(
                firstText(claims.clientId(), claims.authorizedParty()),
                claims.username(),
                claims.issuer(),
                token.scope(),
                token.tokenType(),
                claims.tokenId(),
                issuedAt,
                expiresAt,
                clientCertificate.subject(),
                clientCertificate.thumbprint(),
                bound);
    }

    private static String firstText(String first, String second) {
        return first != null && !first.isBlank() ? first : second;
    }
}
