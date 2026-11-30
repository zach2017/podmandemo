package com.example.hallpass.config;

import java.time.Clock;

import com.example.hallpass.keycloak.ClientCertificate;

import org.springframework.boot.http.client.ClientHttpRequestFactoryBuilder;
import org.springframework.boot.http.client.HttpClientSettings;
import org.springframework.boot.http.client.HttpRedirects;
import org.springframework.boot.ssl.SslBundle;
import org.springframework.boot.ssl.SslBundles;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.client.ClientHttpRequestFactory;
import org.springframework.web.client.RestClient;

/**
 * Builds the HTTP client this app uses to call Keycloak.
 *
 * <p>The important part is the SSL bundle. A bundle is a small box holding:
 * <ul>
 *   <li>our client certificate and its private key (our ID card and its secret), and</li>
 *   <li>the CA certificate (the one stamp we trust when Keycloak shows us its card).</li>
 * </ul>
 * The file locations are set in {@code application.yaml} under {@code spring.ssl.bundle}.
 */
@Configuration(proxyBeanMethods = false)
class KeycloakClientConfig {

    @Bean
    RestClient keycloakRestClient(RestClient.Builder builder, SslBundles sslBundles, KeycloakProperties properties) {
        SslBundle bundle = sslBundles.getBundle(properties.sslBundle());

        HttpClientSettings settings = HttpClientSettings.ofSslBundle(bundle)
                .withConnectTimeout(properties.connectTimeout())
                .withReadTimeout(properties.readTimeout())
                // A token address should answer directly. Never follow it somewhere else.
                .withRedirects(HttpRedirects.DONT_FOLLOW);

        ClientHttpRequestFactory requestFactory = ClientHttpRequestFactoryBuilder.detect().build(settings);
        return builder.requestFactory(requestFactory).build();
    }

    /** Our own certificate, so we can compare its fingerprint with the one inside the token. */
    @Bean
    ClientCertificate clientCertificate(SslBundles sslBundles, KeycloakProperties properties) {
        return ClientCertificate.from(sslBundles.getBundle(properties.sslBundle()));
    }

    /** A clock we can swap for a fake one in tests. */
    @Bean
    Clock clock() {
        return Clock.systemUTC();
    }
}
