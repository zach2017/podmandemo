package com.example.hallpass.keycloak;

import java.util.List;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * The facts written inside a token ("claims"). Only the ones we use are listed.
 *
 * @param issuer          who made the token (Keycloak's address for our realm)
 * @param subject         id of the account the token belongs to
 * @param authorizedParty the client the token was made for
 * @param clientId        same idea as authorizedParty, under another name
 * @param username        the name of the user account Keycloak keeps for this card
 * @param tokenId         a unique number for this one token
 * @param issuedAt        when it was made (seconds since 1970)
 * @param expiresAt       when it stops working (seconds since 1970)
 * @param confirmation    which certificate the token is tied to, if any
 * @param realmAccess     the roles of the user, if any
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record TokenClaims(
        @JsonProperty("iss") String issuer,
        @JsonProperty("sub") String subject,
        @JsonProperty("azp") String authorizedParty,
        @JsonProperty("client_id") String clientId,
        @JsonProperty("preferred_username") String username,
        @JsonProperty("jti") String tokenId,
        @JsonProperty("iat") Long issuedAt,
        @JsonProperty("exp") Long expiresAt,
        @JsonProperty("cnf") Confirmation confirmation,
        @JsonProperty("realm_access") RealmAccess realmAccess) {

    /** The roles in the token. An empty list if Keycloak wrote none. */
    public List<String> realmRoles() {
        return realmAccess == null || realmAccess.roles() == null ? List.of() : List.copyOf(realmAccess.roles());
    }

    /**
     * @param certificateThumbprint fingerprint (SHA-256) of the client certificate
     *                              that was shown when the token was handed out
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Confirmation(@JsonProperty("x5t#S256") String certificateThumbprint) {
    }

    /**
     * Keycloak writes roles like this: {@code "realm_access": {"roles": ["teacher"]}}.
     *
     * @param roles the role names
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record RealmAccess(@JsonProperty("roles") List<String> roles) {
    }
}
