package com.example.hallpass.keycloak;

import java.util.Base64;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.json.JsonMapper;

import org.springframework.stereotype.Component;

/**
 * Opens a token and reads the facts inside.
 *
 * <p>A Keycloak token is a JWT. It looks like {@code header.payload.signature}:
 * three parts with dots between. The middle part is plain JSON, packed as Base64.
 *
 * <p>We do not check the signature here, and we do not need to. We got the token
 * straight from Keycloak, over a connection where Keycloak already proved who it
 * is. We only read the facts so we can show them. (An app that <em>receives</em>
 * tokens from strangers is different: it must always check the signature.)
 */
@Component
public class TokenClaimsReader {

    private final JsonMapper jsonMapper;

    public TokenClaimsReader(JsonMapper jsonMapper) {
        this.jsonMapper = jsonMapper;
    }

    public TokenClaims read(String accessToken) {
        String[] parts = accessToken.split("\\.");
        if (parts.length != 3) {
            throw new KeycloakException("The token from Keycloak could not be read.");
        }
        try {
            byte[] payload = Base64.getUrlDecoder().decode(parts[1]);
            return jsonMapper.readValue(payload, TokenClaims.class);
        }
        catch (IllegalArgumentException | JacksonException ex) {
            throw new KeycloakException("The token from Keycloak could not be read.", ex);
        }
    }
}
