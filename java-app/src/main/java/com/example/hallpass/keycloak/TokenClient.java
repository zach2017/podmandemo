package com.example.hallpass.keycloak;

import com.example.hallpass.card.IdCard;

/**
 * Something that can fetch a token. The real one calls Keycloak; tests use a fake.
 */
@FunctionalInterface
public interface TokenClient {

    /**
     * Shows the given ID card and asks for a fresh token.
     *
     * @throws KeycloakException if no token could be fetched
     */
    TokenResponse requestToken(IdCard card);
}
