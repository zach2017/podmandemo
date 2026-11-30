package com.example.hallpass.keycloak;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * The JSON Keycloak sends back when it hands out a token.
 *
 * @param accessToken the token itself (the hall pass). Treat it like a key: never log it.
 * @param tokenType   normally "Bearer"
 * @param expiresIn   how many seconds the token is good for
 * @param scope       what the token may be used for
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record TokenResponse(
        @JsonProperty("access_token") String accessToken,
        @JsonProperty("token_type") String tokenType,
        @JsonProperty("expires_in") long expiresIn,
        @JsonProperty("scope") String scope) {

    /** Hides the token so it cannot slip into a log file by accident. */
    @Override
    public String toString() {
        return "TokenResponse[accessToken=<hidden>, tokenType=" + tokenType
                + ", expiresIn=" + expiresIn + ", scope=" + scope + "]";
    }
}
