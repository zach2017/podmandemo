package com.example.hallpass.config;

import java.net.URI;
import java.time.Duration;
import java.util.Objects;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;
import org.springframework.web.util.UriComponentsBuilder;

/**
 * Settings for talking to Keycloak. They come from {@code application.yaml}
 * (the "keycloak:" block) and can be changed with environment variables.
 *
 * @param baseUrl        where Keycloak lives, for example https://localhost:8443
 * @param realm          which "school" inside Keycloak
 * @param clientId       the name Keycloak knows this app by
 * @param sslBundle      name of the Spring SSL bundle that holds our certificate files
 * @param connectTimeout how long to wait for Keycloak to pick up
 * @param readTimeout    how long to wait for Keycloak to answer
 */
@ConfigurationProperties(prefix = "keycloak")
public record KeycloakProperties(
        URI baseUrl,
        String realm,
        String clientId,
        @DefaultValue("keycloak") String sslBundle,
        @DefaultValue("3s") Duration connectTimeout,
        @DefaultValue("5s") Duration readTimeout) {

    /** Checks the settings once, at startup. A wrong setting stops the app right away. */
    public KeycloakProperties {
        Objects.requireNonNull(baseUrl, "keycloak.base-url is required");
        if (!"https".equalsIgnoreCase(baseUrl.getScheme())) {
            throw new IllegalArgumentException("keycloak.base-url must start with https://");
        }
        requireText(realm, "keycloak.realm");
        requireText(clientId, "keycloak.client-id");
        requireText(sslBundle, "keycloak.ssl-bundle");
    }

    /** The address where Keycloak hands out tokens for our realm. */
    public URI tokenUri() {
        return UriComponentsBuilder.fromUri(baseUrl)
                .pathSegment("realms", realm, "protocol", "openid-connect", "token")
                .build()
                .toUri();
    }

    private static void requireText(String value, String name) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException(name + " is required");
        }
    }
}
