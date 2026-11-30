package com.example.hallpass.keycloak;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;

import org.junit.jupiter.api.Test;

import tools.jackson.databind.json.JsonMapper;

class TokenClaimsReaderTest {

    private final TokenClaimsReader reader = new TokenClaimsReader(JsonMapper.builder().build());

    @Test
    void readsTheFactsInsideAToken() {
        String token = TestTokens.jwt("""
                {
                  "iss": "https://localhost:8443/realms/school",
                  "sub": "1111-2222",
                  "azp": "teacher-card",
                  "client_id": "teacher-card",
                  "preferred_username": "service-account-teacher-card",
                  "jti": "pass-number-7",
                  "iat": 1000,
                  "exp": 1300,
                  "cnf": { "x5t#S256": "fingerprint-in-token" },
                  "realm_access": { "roles": ["teacher"] },
                  "a_claim_we_do_not_know": true
                }
                """);

        TokenClaims claims = reader.read(token);

        assertThat(claims.issuer()).isEqualTo("https://localhost:8443/realms/school");
        assertThat(claims.authorizedParty()).isEqualTo("teacher-card");
        assertThat(claims.clientId()).isEqualTo("teacher-card");
        assertThat(claims.username()).isEqualTo("service-account-teacher-card");
        assertThat(claims.tokenId()).isEqualTo("pass-number-7");
        assertThat(claims.issuedAt()).isEqualTo(1000L);
        assertThat(claims.expiresAt()).isEqualTo(1300L);
        assertThat(claims.confirmation().certificateThumbprint()).isEqualTo("fingerprint-in-token");
        assertThat(claims.realmRoles()).isEqualTo(List.of("teacher"));
    }

    @Test
    void leavesMissingFactsEmpty() {
        TokenClaims claims = reader.read(TestTokens.jwt("{\"iss\":\"someone\"}"));

        assertThat(claims.issuer()).isEqualTo("someone");
        assertThat(claims.expiresAt()).isNull();
        assertThat(claims.confirmation()).isNull();
        // No roles in the token means an empty list, never null.
        assertThat(claims.realmRoles()).isEqualTo(List.of());
    }

    @Test
    void rejectsTextThatIsNotAToken() {
        assertThatThrownBy(() -> reader.read("just-some-text")).isInstanceOf(KeycloakException.class);
        assertThatThrownBy(() -> reader.read("only.two")).isInstanceOf(KeycloakException.class);
        assertThatThrownBy(() -> reader.read("aaa.!!!.ccc")).isInstanceOf(KeycloakException.class);
        assertThatThrownBy(() -> reader.read("aaa." + TestTokens.encode("this is not json") + ".ccc"))
                .isInstanceOf(KeycloakException.class);
    }
}
