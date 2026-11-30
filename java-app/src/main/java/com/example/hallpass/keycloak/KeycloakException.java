package com.example.hallpass.keycloak;

import java.io.Serial;

/**
 * Thrown when we could not get a token from Keycloak.
 *
 * <p>The message is written for the person looking at the web page, so it must
 * never contain secrets or technical details. Those go to the server log.
 */
public class KeycloakException extends RuntimeException {

    @Serial
    private static final long serialVersionUID = 1L;

    public KeycloakException(String message) {
        super(message);
    }

    public KeycloakException(String message, Throwable cause) {
        super(message, cause);
    }
}
