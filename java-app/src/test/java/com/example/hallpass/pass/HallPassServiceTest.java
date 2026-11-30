package com.example.hallpass.pass;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;

import com.example.hallpass.keycloak.ClientCertificate;
import com.example.hallpass.keycloak.TestTokens;
import com.example.hallpass.keycloak.TokenClaimsReader;
import com.example.hallpass.keycloak.TokenClient;
import com.example.hallpass.keycloak.TokenResponse;

import org.junit.jupiter.api.Test;

import tools.jackson.databind.json.JsonMapper;

class HallPassServiceTest {

    private static final Instant NOW = Instant.parse("2026-01-01T12:00:00Z");

    private final Clock clock = Clock.fixed(NOW, ZoneOffset.UTC);
    private final TokenClaimsReader reader = new TokenClaimsReader(JsonMapper.builder().build());
    private final ClientCertificate ourCertificate =
            new ClientCertificate("CN=java-app,O=Maple Street School", "our-fingerprint");

    private HallPass passFor(String tokenJson) {
        // A pretend Keycloak: it always hands back the same token.
        TokenClient pretendKeycloak = () -> new TokenResponse(TestTokens.jwt(tokenJson), "Bearer", 300, "profile email");
        return new HallPassService(pretendKeycloak, reader, ourCertificate, clock).requestPass();
    }

    @Test
    void buildsAPassFromTheToken() {
        HallPass pass = passFor("""
                {
                  "iss": "https://localhost:8443/realms/school",
                  "client_id": "java-app",
                  "preferred_username": "service-account-java-app",
                  "jti": "pass-number-7",
                  "iat": 1767268800,
                  "exp": 1767269100,
                  "cnf": { "x5t#S256": "our-fingerprint" }
                }
                """);

        assertThat(pass.clientId()).isEqualTo("java-app");
        assertThat(pass.username()).isEqualTo("service-account-java-app");
        assertThat(pass.issuer()).isEqualTo("https://localhost:8443/realms/school");
        assertThat(pass.scope()).isEqualTo("profile email");
        assertThat(pass.tokenType()).isEqualTo("Bearer");
        assertThat(pass.tokenId()).isEqualTo("pass-number-7");
        assertThat(pass.issuedAt()).isEqualTo(Instant.parse("2026-01-01T12:00:00Z"));
        assertThat(pass.expiresAt()).isEqualTo(Instant.parse("2026-01-01T12:05:00Z"));
        assertThat(pass.certificateSubject()).isEqualTo("CN=java-app,O=Maple Street School");
        assertThat(pass.boundToCertificate()).isTrue();
    }

    @Test
    void passIsNotTiedToOurCertificateWhenTheFingerprintsDiffer() {
        HallPass pass = passFor("{\"azp\":\"java-app\",\"cnf\":{\"x5t#S256\":\"someone-elses-fingerprint\"}}");

        assertThat(pass.boundToCertificate()).isFalse();
    }

    @Test
    void passIsNotTiedToOurCertificateWhenTheTokenHasNoFingerprint() {
        HallPass pass = passFor("{\"azp\":\"java-app\"}");

        assertThat(pass.boundToCertificate()).isFalse();
    }

    @Test
    void fallsBackToOtherFactsWhenSomeAreMissing() {
        HallPass pass = passFor("{\"azp\":\"java-app\"}");

        // No client_id claim: use azp. No exp claim: use "now + expires_in".
        assertThat(pass.clientId()).isEqualTo("java-app");
        assertThat(pass.issuedAt()).isEqualTo(NOW);
        assertThat(pass.expiresAt()).isEqualTo(NOW.plusSeconds(300));
    }

    @Test
    void shortThumbprintShowsOnlyTheFirstTwelveLetters() {
        HallPass pass = new HallPass("java-app", null, null, null, "Bearer", null, NOW, NOW,
                "CN=java-app", "2vHuAV1MJm2tr-Nu9gLNLbPWdYYfSYM4", true);

        assertThat(pass.shortThumbprint()).isEqualTo("2vHuAV1MJm2t");
    }

    @Test
    void theTokenNeverShowsUpWhenATokenResponseIsPrinted() {
        TokenResponse response = new TokenResponse("super-secret-token", "Bearer", 300, "profile");

        assertThat(response.toString()).doesNotContain("super-secret-token");
    }
}
