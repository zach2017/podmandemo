package com.example.hallpass.config;

import java.net.URI;
import java.time.Duration;
import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.Set;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;
import org.springframework.web.util.UriComponentsBuilder;

/**
 * Settings for talking to Keycloak. They come from {@code application.yaml}
 * (the "keycloak:" block).
 *
 * @param baseUrl        where Keycloak lives, for example https://localhost:8443
 * @param realm          which "school" inside Keycloak
 * @param connectTimeout how long to wait for Keycloak to pick up
 * @param readTimeout    how long to wait for Keycloak to answer
 * @param cards          the ID cards this app holds, in the order the buttons are shown
 */
@ConfigurationProperties(prefix = "keycloak")
public record KeycloakProperties(
        URI baseUrl,
        String realm,
        @DefaultValue("3s") Duration connectTimeout,
        @DefaultValue("5s") Duration readTimeout,
        List<Card> cards) {

    /** Checks the settings once, at startup. A wrong setting stops the app right away. */
    public KeycloakProperties {
        Objects.requireNonNull(baseUrl, "keycloak.base-url is required");
        if (!"https".equalsIgnoreCase(baseUrl.getScheme())) {
            throw new IllegalArgumentException("keycloak.base-url must start with https://");
        }
        requireText(realm, "keycloak.realm");
        if (cards == null || cards.isEmpty()) {
            throw new IllegalArgumentException("keycloak.cards must list at least one card");
        }
        Set<String> seen = new HashSet<>();
        for (Card card : cards) {
            if (!seen.add(card.id())) {
                throw new IllegalArgumentException("keycloak.cards has two cards with the id '" + card.id() + "'");
            }
        }
        cards = List.copyOf(cards);
    }

    /** The address where Keycloak hands out tokens for our realm. */
    public URI tokenUri() {
        return UriComponentsBuilder.fromUri(baseUrl)
                .pathSegment("realms", realm, "protocol", "openid-connect", "token")
                .build()
                .toUri();
    }

    /**
     * One ID card as written in {@code application.yaml}.
     *
     * @param id          short name used in the web address and for the button, for example "teacher"
     * @param label       the word on the button, for example "Teacher"
     * @param description one line under the label
     * @param clientId    the name Keycloak knows this card by, for example "teacher-card"
     * @param sslBundle   name of the Spring SSL bundle that holds this card's certificate files
     */
    public record Card(String id, String label, String description, String clientId, String sslBundle) {

        public Card {
            requireText(id, "keycloak.cards[].id");
            if (!id.matches("[a-z][a-z0-9-]{0,30}")) {
                throw new IllegalArgumentException(
                        "keycloak.cards[].id may only use small letters, digits and '-', but was '" + id + "'");
            }
            requireText(label, "keycloak.cards[].label");
            requireText(clientId, "keycloak.cards[].client-id");
            requireText(sslBundle, "keycloak.cards[].ssl-bundle");
            description = description == null ? "" : description;
        }
    }

    private static void requireText(String value, String name) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException(name + " is required");
        }
    }
}
