package com.example.hallpass.pass;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;

import com.example.hallpass.card.CardWallet;
import com.example.hallpass.card.ClientCertificate;
import com.example.hallpass.card.IdCard;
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

    // A wallet with two pretend cards. No certificate files are needed.
    private final IdCard teacherCard = new IdCard("teacher", "Teacher", "A teacher's card", "teacher-card",
            new ClientCertificate("CN=teacher-card,O=Maple Street School", "teacher-fingerprint"));
    private final IdCard studentCard = new IdCard("student", "Student", "A student's card", "student-card",
            new ClientCertificate("CN=student-card,O=Maple Street School", "student-fingerprint"));
    private final CardWallet wallet = new CardWallet(List.of(teacherCard, studentCard));

    /** Builds a service whose pretend Keycloak always hands back a token with this content. */
    private HallPassService serviceAnswering(String tokenJson) {
        TokenClient pretendKeycloak = card -> new TokenResponse(TestTokens.jwt(tokenJson), "Bearer", 300, "profile");
        return new HallPassService(wallet, pretendKeycloak, reader, clock);
    }

    @Test
    void buildsAPassFromTheToken() {
        HallPass pass = serviceAnswering("""
                {
                  "iss": "https://localhost:8443/realms/school",
                  "client_id": "teacher-card",
                  "preferred_username": "service-account-teacher-card",
                  "iat": 1767268800,
                  "exp": 1767269100,
                  "cnf": { "x5t#S256": "teacher-fingerprint" },
                  "realm_access": { "roles": ["teacher"] }
                }
                """).requestPass("teacher");

        assertThat(pass.cardLabel()).isEqualTo("Teacher");
        assertThat(pass.clientId()).isEqualTo("teacher-card");
        assertThat(pass.username()).isEqualTo("service-account-teacher-card");
        assertThat(pass.roles()).isEqualTo(List.of("teacher"));
        assertThat(pass.rolesText()).isEqualTo("teacher");
        assertThat(pass.issuer()).isEqualTo("https://localhost:8443/realms/school");
        assertThat(pass.issuedAt()).isEqualTo(Instant.parse("2026-01-01T12:00:00Z"));
        assertThat(pass.expiresAt()).isEqualTo(Instant.parse("2026-01-01T12:05:00Z"));
        assertThat(pass.certificateSubject()).isEqualTo("CN=teacher-card,O=Maple Street School");
        assertThat(pass.boundToCertificate()).isTrue();
    }

    @Test
    void showsTheCardThatBelongsToTheButton() {
        // Remember which card the service handed to the pretend Keycloak.
        List<String> shownCards = new ArrayList<>();
        TokenClient pretendKeycloak = card -> {
            shownCards.add(card.clientId());
            return new TokenResponse(TestTokens.jwt("{\"azp\":\"" + card.clientId() + "\"}"), "Bearer", 300, "profile");
        };
        HallPassService service = new HallPassService(wallet, pretendKeycloak, reader, clock);

        service.requestPass("student");
        service.requestPass("teacher");

        assertThat(shownCards).isEqualTo(List.of("student-card", "teacher-card"));
    }

    @Test
    void doorsFollowTheRoleInTheTokenNotTheButton() {
        // The student button is pressed, but the token says "teacher".
        // The doors must follow the token.
        HallPass pass = serviceAnswering("{\"azp\":\"student-card\",\"realm_access\":{\"roles\":[\"teacher\"]}}")
                .requestPass("student");

        assertThat(pass.roles()).isEqualTo(List.of("teacher"));
        assertThat(pass.doors()).isEqualTo(Door.check(List.of("teacher")));
    }

    @Test
    void aTokenWithoutRolesOpensNoDoor() {
        HallPass pass = serviceAnswering("{\"azp\":\"student-card\"}").requestPass("student");

        assertThat(pass.roles()).isEqualTo(List.of());
        assertThat(pass.rolesText()).isEqualTo("none");
        assertThat(pass.doors().stream().noneMatch(DoorAccess::open)).isTrue();
    }

    @Test
    void passIsNotTiedToTheCardWhenTheFingerprintsDiffer() {
        HallPass pass = serviceAnswering("{\"azp\":\"teacher-card\",\"cnf\":{\"x5t#S256\":\"student-fingerprint\"}}")
                .requestPass("teacher");

        assertThat(pass.boundToCertificate()).isFalse();
    }

    @Test
    void passIsNotTiedToTheCardWhenTheTokenHasNoFingerprint() {
        HallPass pass = serviceAnswering("{\"azp\":\"teacher-card\"}").requestPass("teacher");

        assertThat(pass.boundToCertificate()).isFalse();
    }

    @Test
    void fallsBackToOtherFactsWhenSomeAreMissing() {
        HallPass pass = serviceAnswering("{\"azp\":\"teacher-card\"}").requestPass("teacher");

        // No client_id claim: use azp. No exp claim: use "now + expires_in".
        assertThat(pass.clientId()).isEqualTo("teacher-card");
        assertThat(pass.issuedAt()).isEqualTo(NOW);
        assertThat(pass.expiresAt()).isEqualTo(NOW.plusSeconds(300));
    }

    @Test
    void refusesACardThatIsNotInTheWallet() {
        HallPassService service = serviceAnswering("{}");

        assertThatThrownBy(() -> service.requestPass("janitor")).isInstanceOf(UnknownCardException.class);
    }

    @Test
    void theTokenNeverShowsUpWhenATokenResponseIsPrinted() {
        TokenResponse response = new TokenResponse("super-secret-token", "Bearer", 300, "profile");

        assertThat(response.toString()).doesNotContain("super-secret-token");
    }
}
