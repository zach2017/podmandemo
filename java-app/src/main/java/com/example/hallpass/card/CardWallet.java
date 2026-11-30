package com.example.hallpass.card;

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import com.example.hallpass.config.KeycloakProperties;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.ssl.SslBundles;
import org.springframework.stereotype.Component;

/**
 * The wallet: every ID card this app holds.
 *
 * <p>The cards are listed in {@code application.yaml} under {@code keycloak.cards}.
 * For each one, the certificate files are read from the Spring SSL bundle with
 * the name given there. If a file is missing, the app stops at startup and says
 * which one.
 */
@Component
public class CardWallet {

    private final Map<String, IdCard> cards;

    @Autowired
    public CardWallet(KeycloakProperties properties, SslBundles sslBundles) {
        this(properties.cards().stream()
                .map(card -> new IdCard(card.id(), card.label(), card.description(), card.clientId(),
                        ClientCertificate.from(sslBundles.getBundle(card.sslBundle()))))
                .toList());
    }

    /** For tests: a wallet filled by hand. */
    public CardWallet(List<IdCard> cards) {
        Map<String, IdCard> byId = new LinkedHashMap<>();
        for (IdCard card : cards) {
            byId.put(card.id(), card);
        }
        this.cards = Collections.unmodifiableMap(byId);
    }

    /** All cards, in the order they were listed. */
    public List<IdCard> all() {
        return List.copyOf(cards.values());
    }

    /** The card with this id, if the wallet has one. */
    public Optional<IdCard> find(String id) {
        return Optional.ofNullable(cards.get(id));
    }
}
