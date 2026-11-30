package com.example.hallpass.keycloak;

import java.net.URI;
import java.util.HashMap;
import java.util.Map;

import com.example.hallpass.card.IdCard;
import com.example.hallpass.config.KeycloakProperties;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.http.client.ClientHttpRequestFactoryBuilder;
import org.springframework.boot.http.client.HttpClientSettings;
import org.springframework.boot.http.client.HttpRedirects;
import org.springframework.boot.ssl.SslBundle;
import org.springframework.boot.ssl.SslBundles;
import org.springframework.http.MediaType;
import org.springframework.http.client.ClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;

/**
 * Asks Keycloak for a token, the "client credentials" way: whoever holds the
 * card logs in as itself.
 *
 * <p>There is <b>one HTTPS client per ID card</b>. Each is built from its own
 * SSL bundle. A bundle is a small box holding:
 * <ul>
 *   <li>one client certificate and its private key (the ID card and its secret), and</li>
 *   <li>the CA certificate (the one stamp we trust when Keycloak shows us its card).</li>
 * </ul>
 * Keeping the clients apart means the teacher's card can never be shown by
 * accident when the student button was pressed.
 *
 * <p>Look at the form we send: there is no password and no client secret in it.
 * The proof of who we are is the certificate, shown during the HTTPS handshake.
 */
@Component
class KeycloakTokenClient implements TokenClient {

    private static final Logger log = LoggerFactory.getLogger(KeycloakTokenClient.class);

    private final URI tokenUri;
    private final Map<String, RestClient> restClients;

    KeycloakTokenClient(RestClient.Builder builder, SslBundles sslBundles, KeycloakProperties properties) {
        this.tokenUri = properties.tokenUri();

        Map<String, RestClient> clients = new HashMap<>();
        for (KeycloakProperties.Card card : properties.cards()) {
            SslBundle bundle = sslBundles.getBundle(card.sslBundle());

            HttpClientSettings settings = HttpClientSettings.ofSslBundle(bundle)
                    .withConnectTimeout(properties.connectTimeout())
                    .withReadTimeout(properties.readTimeout())
                    // A token address should answer directly. Never follow it somewhere else.
                    .withRedirects(HttpRedirects.DONT_FOLLOW);

            ClientHttpRequestFactory requestFactory = ClientHttpRequestFactoryBuilder.detect().build(settings);
            clients.put(card.id(), builder.clone().requestFactory(requestFactory).build());
        }
        this.restClients = Map.copyOf(clients);
    }

    @Override
    public TokenResponse requestToken(IdCard card) {
        RestClient restClient = restClients.get(card.id());
        if (restClient == null) {
            throw new IllegalArgumentException("No HTTPS client was built for the card '" + card.id() + "'");
        }

        MultiValueMap<String, String> form = new LinkedMultiValueMap<>();
        form.add("grant_type", "client_credentials");
        form.add("client_id", card.clientId());

        TokenResponse response;
        try {
            response = restClient.post()
                    .uri(tokenUri)
                    .contentType(MediaType.APPLICATION_FORM_URLENCODED)
                    .accept(MediaType.APPLICATION_JSON)
                    .body(form)
                    .retrieve()
                    .body(TokenResponse.class);
        }
        catch (RestClientResponseException ex) {
            // Keycloak answered, but with an error such as 401 "invalid_client".
            log.warn("Keycloak refused the token request for {}: HTTP {} {}",
                    card.clientId(), ex.getStatusCode().value(), ex.getResponseBodyAsString());
            throw new KeycloakException("Keycloak did not accept the " + card.label() + " card.", ex);
        }
        catch (RestClientException ex) {
            // We never got an answer: Keycloak is down, or the HTTPS handshake failed.
            log.warn("Could not reach Keycloak at {}: {}", tokenUri, ex.getMessage());
            throw new KeycloakException("Could not reach Keycloak. Is it running?", ex);
        }

        if (response == null || response.accessToken() == null || response.accessToken().isBlank()) {
            throw new KeycloakException("Keycloak answered, but did not send a token.");
        }
        return response;
    }
}
