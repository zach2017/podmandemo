package com.example.hallpass.keycloak;

import com.example.hallpass.config.KeycloakProperties;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;

/**
 * Asks Keycloak for a token, the "client credentials" way: the app logs in as
 * itself, not on behalf of a person.
 *
 * <p>Look at the form we send: there is no password and no client secret in it.
 * The proof of who we are is the client certificate, and that is shown during
 * the HTTPS handshake by the {@link RestClient} built in {@code KeycloakClientConfig}.
 */
@Component
class KeycloakTokenClient implements TokenClient {

    private static final Logger log = LoggerFactory.getLogger(KeycloakTokenClient.class);

    private final RestClient restClient;
    private final KeycloakProperties properties;

    KeycloakTokenClient(RestClient keycloakRestClient, KeycloakProperties properties) {
        this.restClient = keycloakRestClient;
        this.properties = properties;
    }

    @Override
    public TokenResponse requestToken() {
        MultiValueMap<String, String> form = new LinkedMultiValueMap<>();
        form.add("grant_type", "client_credentials");
        form.add("client_id", properties.clientId());

        TokenResponse response;
        try {
            response = restClient.post()
                    .uri(properties.tokenUri())
                    .contentType(MediaType.APPLICATION_FORM_URLENCODED)
                    .accept(MediaType.APPLICATION_JSON)
                    .body(form)
                    .retrieve()
                    .body(TokenResponse.class);
        }
        catch (RestClientResponseException ex) {
            // Keycloak answered, but with an error such as 401 "invalid_client".
            log.warn("Keycloak refused the token request: HTTP {} {}",
                    ex.getStatusCode().value(), ex.getResponseBodyAsString());
            throw new KeycloakException("Keycloak did not accept this app's certificate.", ex);
        }
        catch (RestClientException ex) {
            // We never got an answer: Keycloak is down, or the HTTPS handshake failed.
            log.warn("Could not reach Keycloak at {}: {}", properties.tokenUri(), ex.getMessage());
            throw new KeycloakException("Could not reach Keycloak. Is it running?", ex);
        }

        if (response == null || response.accessToken() == null || response.accessToken().isBlank()) {
            throw new KeycloakException("Keycloak answered, but did not send a token.");
        }
        return response;
    }
}
