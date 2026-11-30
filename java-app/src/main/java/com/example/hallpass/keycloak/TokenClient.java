package com.example.hallpass.keycloak;

/**
 * Something that can fetch a token. The real one calls Keycloak; tests use a fake.
 */
@FunctionalInterface
public interface TokenClient {

    /**
     * Asks for a fresh token.
     *
     * @throws KeycloakException if no token could be fetched
     */
    TokenResponse requestToken();
}
