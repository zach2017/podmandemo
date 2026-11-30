package com.example.hallpass.pass;

import java.time.Clock;
import java.time.Instant;
import java.util.List;

import com.example.hallpass.card.CardWallet;
import com.example.hallpass.card.IdCard;
import com.example.hallpass.keycloak.TokenClaims;
import com.example.hallpass.keycloak.TokenClaimsReader;
import com.example.hallpass.keycloak.TokenClient;
import com.example.hallpass.keycloak.TokenResponse;

import org.springframework.stereotype.Service;

/**
 * Shows one ID card to Keycloak and turns the answer into a {@link HallPass}.
 */
@Service
public class HallPassService {

    private final CardWallet wallet;
    private final TokenClient tokenClient;
    private final TokenClaimsReader claimsReader;
    private final Clock clock;

    public HallPassService(CardWallet wallet, TokenClient tokenClient, TokenClaimsReader claimsReader, Clock clock) {
        this.wallet = wallet;
        this.tokenClient = tokenClient;
        this.claimsReader = claimsReader;
        this.clock = clock;
    }

    /**
     * Takes the card with the given id out of the wallet, shows it to Keycloak,
     * gets a token back, and reads it.
     *
     * @throws UnknownCardException if the wallet has no such card
     * @throws com.example.hallpass.keycloak.KeycloakException if Keycloak says no or cannot be reached
     */
    public HallPass requestPass(String cardId) {
        IdCard card = wallet.find(cardId).orElseThrow(UnknownCardException::new);

        TokenResponse token = tokenClient.requestToken(card);
        TokenClaims claims = claimsReader.read(token.accessToken());

        Instant now = clock.instant();
        Instant issuedAt = claims.issuedAt() != null ? Instant.ofEpochSecond(claims.issuedAt()) : now;
        Instant expiresAt = claims.expiresAt() != null
                ? Instant.ofEpochSecond(claims.expiresAt())
                : now.plusSeconds(token.expiresIn());

        // Keycloak wrote the fingerprint of the certificate it saw into the token.
        // If it equals the fingerprint of the card we showed, the token is tied to that card.
        String thumbprintInToken = claims.confirmation() != null ? claims.confirmation().certificateThumbprint() : null;
        boolean bound = card.certificate().thumbprint().equals(thumbprintInToken);

        // The roles come from the TOKEN, not from the button. Keycloak decides who is what.
        List<String> roles = claims.realmRoles().stream().sorted().toList();

        return new HallPass(
                card.label(),
                firstText(claims.clientId(), claims.authorizedParty()),
                claims.username(),
                roles,
                claims.issuer(),
                issuedAt,
                expiresAt,
                card.certificate().subject(),
                card.certificate().thumbprint(),
                bound,
                Door.check(roles));
    }

    private static String firstText(String first, String second) {
        return first != null && !first.isBlank() ? first : second;
    }
}
